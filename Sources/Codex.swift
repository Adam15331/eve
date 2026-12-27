import Foundation

/// Which AI does Eve's thinking: Claude, through Claude Code, or ChatGPT, through Codex. Each runs on the user's own plan.
enum AI: String {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "ChatGPT" }
    var program: String? {
        #if TESTING
        if let p = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], self == .claude { return p }
        if let p = ProcessInfo.processInfo.environment["JARVIS_CODEX"], self == .codex { return p }
        #endif
        let h = NSHomeDirectory(), own = "ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
        let l = self == .claude ? ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", h + "/.local/bin/claude"]
            : ["/Applications/" + own, h + "/Applications/" + own, "/opt/homebrew/bin/codex", "/usr/local/bin/codex", h + "/.local/bin/codex"]        // the ChatGPT app brings its own
        return l.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static var picked: AI? {
        get { UserDefaults.standard.string(forKey: "ai").flatMap(AI.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "ai") }
    }
    /// The one the user chose, or else whichever is on this Mac.
    static var now: AI {
        #if TESTING
        return ProcessInfo.processInfo.environment["JARVIS_AI"].flatMap(AI.init) ?? .claude
        #else
        return choose(picked) { $0.program != nil }
        #endif
    }
    static func choose(_ p: AI?, has: (AI) -> Bool) -> AI { let w = p ?? .claude, o: AI = w == .claude ? .codex : .claude; return !has(w) && has(o) ? o : w }
}

/// Speaks Codex's language on one side and Claude Code's on the other, so that everything in Brain works the same with both.
/// Codex gets no commands, files, add-ons or web of its own: with no environment it has nowhere to run them, and anything it asks leave for is refused. All it can do is ask Eve, whose rules then apply.
final class Codex {
    private static let off = ["shell_tool", "unified_exec", "apps", "plugins", "multi_agent", "browser_use", "computer_use", "image_generation", "memories", "hooks", "goals", "skill_mcp_dependency_install", "tool_suggest", "apply_patch_freeform"]
    static var arguments: [String] { ["app-server"] + (off.map { "features.\($0)=false" } + ["web_search=\"disabled\"", "project_doc_max_bytes=0", "notify=[]"]).flatMap { ["-c", $0] } }
    private static let extra = """


    About this setup: act only through the actions given here (steps and the others). You have no shell, files, web, subagents or other tools; don't try them. Notes about how to work as a coding agent, such as an AGENTS.md, don't apply. If a turn of yours was cut off right after a plan ending in done, the plan had finished and all is well.
    - A note, reminder or calendar event always means the note, remind or event step, whatever app is open. Never type it into the page in front.
    - "done" goes in 'then', next to the steps. It is not a step. Use only the kinds of step listed.
    - For a command an app has, use a menu step with the name Mac apps really use, such as Duplicate, New Tab or Zoom In.
    - Look at what is on the screen before planning: click only what is there, or what will surely be on the page your click opens. For a setting, open the section it belongs to first.
    """
    private let out: ([String: Any]) -> Void
    private var count = 0, asked: [Int: String] = [:], thread: String?, turn: String?, addons: [String] = [], model: String?, waiting: [String: Any]?, dead: String?
    private var calls: [String: Any] = [:], batch = 0, fresh = true, words = "", quiet = false, open = false, cut = false
    init(_ write: @escaping ([String: Any]) -> Void) { out = write }

    private func ask(_ m: String, _ p: [String: Any]) { count += 1; asked[count] = m; out(["id": count, "method": m, "params": p]) }
    func begin() { ask("initialize", ["clientInfo": ["name": "eve", "title": "Eve", "version": "1"], "capabilities": ["experimentalApi": true, "requestAttestation": false]]) }

    /// The quickest model that is still right. Names change, so it is picked from the list Codex gives.
    static func quickest(_ l: [[String: Any]]) -> String? {
        #if TESTING
        if let m = ProcessInfo.processInfo.environment["JARVIS_MODEL"] { return m }
        #endif
        let ids = l.compactMap { $0["id"] as? String }
for k in ["terra", "luna", "mini"] { if let m = ids.filter({ $0.contains(k) }).max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) { return m } }        // terra got 9 of 9 practice jobs, luna 7, a second quicker
        return l.first { $0["isDefault"] as? Bool == true }?["id"] as? String ?? ids.first
    }

    // MARK: What Eve says

    func send(_ o: [String: Any]) {
        switch o["type"] as? String {
        case "user":
            let parts = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            let input: [[String: Any]] = parts.compactMap { p in
                if let t = p["text"] as? String { return ["type": "text", "text": t, "text_elements": [Any]()] }
                if let s = p["source"] as? [String: Any], let d = s["data"] as? String { return ["type": "image", "url": "data:\(s["media_type"] ?? "image/jpeg");base64,\(d)"] }
                return nil
            }
            words = ""; fresh = true; open = true; cut = false
            if let t = thread { start(t, input) } else { waiting = ["input": input] }
        case "control_request" where (o["request"] as? [String: Any])?["subtype"] as? String == "interrupt": stop()
        case "control_response":
            guard let r = o["response"] as? [String: Any], let id = r["request_id"] as? String, let call = calls.removeValue(forKey: id) else { return }
            let res = ((r["response"] as? [String: Any])?["mcp_response"] as? [String: Any])?["result"] as? [String: Any] ?? [:]
            out(["id": call, "result": ["contentItems": Codex.items(res), "success": res["isError"] as? Bool != true] as [String: Any]]); if calls.isEmpty { fresh = true }
        default: break
        }
    }
    static func items(_ res: [String: Any]) -> [[String: Any]] {
        let l: [[String: Any]] = (res["content"] as? [[String: Any]] ?? []).compactMap { c in
            if let t = c["text"] as? String { return ["type": "inputText", "text": t] }
            if let d = c["data"] as? String { return ["type": "inputImage", "imageUrl": "data:\(c["mimeType"] ?? "image/jpeg");base64,\(d)"] }
            return nil
        }
        return l.isEmpty ? [["type": "inputText", "text": "Done."]] : l
    }
    private func start(_ t: String, _ input: [[String: Any]]) { turn = nil; ask("turn/start", ["threadId": t, "input": input, "effort": "low"]) }
    /// Ends the turn that is running, or the one about to.
    func stop() { if waiting != nil { waiting = nil; open = false; return }; if let t = thread, let u = turn { ask("turn/interrupt", ["threadId": t, "turnId": u]) } else { cut = true } }

    // MARK: What Codex says, in the words Brain knows

    private func result(_ text: String, bad: Bool) -> [[String: Any]] { guard open else { return [] }; open = false; turn = nil; return [["type": "result", "is_error": bad, "result": text]] }
    private func broken(_ why: String) -> [[String: Any]] { dead = why; waiting = nil; return result(why, bad: true) }

    func hear(_ o: [String: Any]) -> [[String: Any]] {
        let p = o["params"] as? [String: Any] ?? [:]
        guard let m = o["method"] as? String else { return answered(o) }
        if let id = o["id"] {
            if m == "item/tool/call", let name = p["tool"] as? String, let use = p["callId"] as? String {
                let mine = "x\(use)"; calls[mine] = id; if fresh { batch += 1; fresh = false }
                return [["type": "assistant", "message": ["id": "b\(batch)", "content": [["type": "tool_use", "id": use, "name": name]]] as [String: Any]],
                        ["type": "control_request", "request_id": mine, "request": ["subtype": "mcp_message", "message": ["id": 1, "method": "tools/call", "params": ["name": name, "arguments": p["arguments"] ?? [:], "_meta": ["claudecode/toolUseId": use]] as [String: Any]] as [String: Any]] as [String: Any]]]
            }
            out(m.hasSuffix("requestApproval") && !m.contains("permissions") ? ["id": id, "result": ["decision": "decline"]] : ["id": id, "error": ["code": -32601, "message": "Not allowed."]]); return []
        }
        guard p["threadId"] == nil || thread == nil || p["threadId"] as? String == thread else { return [] }
        let item = p["item"] as? [String: Any]
        switch m {
        case "turn/started": turn = (p["turn"] as? [String: Any])?["id"] as? String; if cut { cut = false; stop() }
        case "item/started" where item?["type"] as? String == "agentMessage":
            quiet = item?["phase"] as? String == "commentary"        // thinking aloud, not the answer
            return [["type": "stream_event", "event": ["type": "message_start"]]]
        case "item/agentMessage/delta" where !quiet: return [["type": "stream_event", "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": p["delta"] as? String ?? ""]] as [String: Any]]]
        case "item/completed" where item?["type"] as? String == "agentMessage" && item?["phase"] as? String != "commentary":
            words = item?["text"] as? String ?? ""; return [["type": "assistant", "message": ["id": "t", "content": [["type": "text", "text": words]]] as [String: Any]]]
        case "thread/tokenUsage/updated":
            let n = ((p["tokenUsage"] as? [String: Any])?["last"] as? [String: Any])?["inputTokens"] as? Int ?? 0
            return [["type": "assistant", "message": ["id": "u", "content": [Any](), "usage": ["input_tokens": n]] as [String: Any]]]
        case "error": return p["willRetry"] as? Bool == true ? [["type": "system", "subtype": "api_retry"]] : []
        case "turn/completed":
            let t = p["turn"] as? [String: Any]; guard turn == nil || t?["id"] as? String == turn else { return [] }
            if t?["status"] as? String == "failed" { return result(Codex.why(t?["error"] as? [String: Any] ?? [:]), bad: true) }
            return result(words, bad: false)
        default: break
        }
        return []
    }
    /// Codex's own error, in words Eve's messages already understand.
    static func why(_ e: [String: Any]) -> String {
        let k = e["codexErrorInfo"] as? String ?? (e["codexErrorInfo"] as? [String: Any])?.keys.first ?? ""
        switch k {
        case "unauthorized": return "Please login"
        case "usageLimitExceeded", "rateLimitExceeded", "sessionBudgetExceeded": return "usage limit reached"
        case "serverOverloaded", "internalServerError", "policyCapacityUnavailable": return "overloaded"
        case "httpConnectionFailed", "responseStreamConnectionFailed", "responseStreamDisconnected": return "can't connect"
        default: return "error: " + (e["message"] as? String ?? "unknown")
        }
    }
    private func answered(_ o: [String: Any]) -> [[String: Any]] {
        guard let id = o["id"] as? Int, let m = asked.removeValue(forKey: id) else { return [] }
        let r = o["result"] as? [String: Any] ?? [:]
        if let e = o["error"] as? [String: Any] { return ["turn/interrupt", "model/list"].contains(m) ? (m == "model/list" ? open(nil) : []) : broken("error: \(m) " + (e["message"] as? String ?? "")) }
        switch m {
        case "initialize": out(["method": "initialized"]); ask("config/read", ["includeLayers": false])
        case "config/read": addons = ((r["config"] as? [String: Any])?["mcp_servers"] as? [String: Any]).map { Array($0.keys) } ?? []; ask("model/list", [:])
        case "model/list": return open(Codex.quickest(r["data"] as? [[String: Any]] ?? []))
        case "thread/start":
            guard let t = (r["thread"] as? [String: Any])?["id"] as? String else { return broken("error: no thread") }
            thread = t; if let w = waiting?["input"] as? [[String: Any]] { waiting = nil; start(t, w) }
        case "turn/start": if open, turn == nil { turn = (r["turn"] as? [String: Any])?["id"] as? String; if cut { cut = false; stop() } }
        default: break
        }
        return []
    }
    private func open(_ model: String?) -> [[String: Any]] {
        var p: [String: Any] = ["ephemeral": true, "approvalPolicy": "never", "sandbox": "read-only", "environments": [Any](), "baseInstructions": Brain.prompt + Codex.extra, "developerInstructions": "",
                                "config": Dictionary(uniqueKeysWithValues: addons.map { ("mcp_servers.\($0).enabled", false) }),
                                "dynamicTools": Tools.spec().map { $0.merging(["type": "function"]) { $1 } }]
        if let model { p["model"] = model }; ask("thread/start", p); return []
    }
}
