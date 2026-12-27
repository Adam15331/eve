#if TESTING
import Foundation
enum CodexTests {
    static func run(_ check: (String, Bool) -> Void) {
        func t(_ w: String, _ ok: Bool) { check("codex: " + w, ok) }
        t("chosen", AI.choose(.codex) { _ in true } == .codex && AI.choose(nil) { _ in true } == .claude)
        t("only one there", AI.choose(nil) { $0 == .codex } == .codex && AI.choose(.codex) { $0 == .claude } == .claude && AI.choose(nil) { _ in false } == .claude)
        t("model", Codex.quickest([["id": "gpt-6-luna"], ["id": "gpt-6.1-terra"], ["id": "gpt-6.10-terra"], ["id": "x", "isDefault": true]]) == "gpt-6.10-terra" && Codex.quickest([["id": "a"], ["id": "b", "isDefault": true]]) == "b")
        for f in ["shell_tool", "unified_exec", "apps", "plugins", "hooks", "computer_use", "multi_agent"] { t("no \(f)", Codex.arguments.contains("features.\(f)=false")) }
        var said: [[String: Any]] = []; let c = Codex { said.append($0) }
        func last(_ m: String) -> [String: Any]? { said.last { $0["method"] as? String == m } }
        func answer(_ m: String, _ r: [String: Any]) -> [[String: Any]] { c.hear(["id": last(m)?["id"] ?? 0, "result": r]) }
        c.begin(); _ = answer("initialize", [:])
        // Asked before Codex is ready: it waits and isn't lost.
        c.send(["type": "user", "message": ["content": [["type": "image", "source": ["media_type": "image/jpeg", "data": "QQ=="]], ["type": "text", "text": "open notes"]]]]); t("waits", last("turn/start") == nil)
        _ = answer("config/read", ["config": ["mcp_servers": ["mine": [:], "other": [:]]]]); _ = answer("model/list", ["data": [["id": "gpt-6-terra"]]])
        let p = last("thread/start")?["params"] as? [String: Any] ?? [:], off = p["config"] as? [String: Bool] ?? [:]
        t("shut in", (p["environments"] as? [Any])?.isEmpty == true && p["sandbox"] as? String == "read-only" && p["approvalPolicy"] as? String == "never")
        t("add-ons off", off == ["mcp_servers.mine.enabled": false, "mcp_servers.other.enabled": false])
        t("Eve's actions", (p["dynamicTools"] as? [[String: Any]])?.count == Tools.spec().count)
        _ = answer("thread/start", ["thread": ["id": "T"]])
        let i = (last("turn/start")?["params"] as? [String: Any])?["input"] as? [[String: Any]] ?? []; t("sent once ready", i.count == 2 && i[0]["url"] as? String == "data:image/jpeg;base64,QQ==" && i[1]["text"] as? String == "open notes")
        _ = answer("turn/start", ["turn": ["id": "U"]])
        for m in ["item/commandExecution/requestApproval", "item/fileChange/requestApproval"] { _ = c.hear(["id": 90, "method": m, "params": [:]]); t("refuses \(m)", (said.last?["result"] as? [String: Any])?["decision"] as? String == "decline") }
        for m in ["item/permissions/requestApproval", "mcpServer/elicitation/request", "anything/new"] { _ = c.hear(["id": 91, "method": m, "params": [:]]); t("refuses \(m)", said.last?["error"] != nil && said.last?["result"] == nil) }
        let a = c.hear(["id": 7, "method": "item/tool/call", "params": ["threadId": "T", "turnId": "U", "callId": "k", "tool": "steps", "arguments": ["then": "done"]]])
        let r = a.last?["request"] as? [String: Any], q = (r?["message"] as? [String: Any])?["params"] as? [String: Any]; t("action", a.count == 2 && q?["name"] as? String == "steps" && (q?["arguments"] as? [String: Any])?["then"] as? String == "done")
        c.send(["type": "control_response", "response": ["request_id": a.last?["request_id"] ?? "", "response": ["mcp_response": ["result": ["isError": true, "content": [["type": "text", "text": "no"], ["type": "image", "data": "QQ==", "mimeType": "image/png"]]]]]]])
        let z = said.last?["result"] as? [String: Any]; t("answer", said.last?["id"] as? Int == 7 && z?["success"] as? Bool == false && (z?["contentItems"] as? [[String: Any]])?.last?["imageUrl"] as? String == "data:image/png;base64,QQ==")
        t("another conversation", c.hear(["method": "turn/completed", "params": ["threadId": "X", "turn": ["id": "U", "status": "completed"]]]).isEmpty)
        c.stop(); t("stop", (last("turn/interrupt")?["params"] as? [String: Any])?["turnId"] as? String == "U")
        let e = c.hear(["method": "turn/completed", "params": ["threadId": "T", "turn": ["id": "U", "status": "interrupted"]]]); t("ended", e.count == 1 && e[0]["type"] as? String == "result" && e[0]["is_error"] as? Bool == false)
        t("ended once", c.hear(["method": "turn/completed", "params": ["threadId": "T", "turn": ["id": "U", "status": "completed"]]]).isEmpty)
        // Stopped before Codex has said which turn it is.
        c.send(["type": "user", "message": ["content": [["type": "text", "text": "two"]]]]); let k = said.count; c.stop(); t("not yet", said.count == k); _ = answer("turn/start", ["turn": ["id": "V"]]); t("early stop", (last("turn/interrupt")?["params"] as? [String: Any])?["turnId"] as? String == "V")
        t("signed out", Codex.why(["codexErrorInfo": "unauthorized"]).contains("login") && "\(Why.of(Codex.why(["codexErrorInfo": "usageLimitExceeded"])).kind)" == "limit")
    }
}
#endif
