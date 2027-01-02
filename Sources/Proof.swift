import Foundation

/// Whether a plan plainly worked, judged from what each step reported and from the screen at the end. Any doubt means Claude has a look, as before.
struct Proof {
    private let start: Look
    private var before: Look?, end: Look?, kind = "", label = "", there = true, doubt = false, unmoved: Look?, left = false
    private var spot = false
    /// "Play", "Play song", "Launch": they act where they are.
    static func acts(_ s: String) -> Bool { let p = Match.plain(s), w = p.split(separator: " ").map(String.init); return onTheSpot.contains(p) || w.count < 5 && ["play", "launch"].contains(w.first ?? "") }
    static let onTheSpot: Set<String> = ["play", "pause", "shuffle", "mute", "unmute", "launch"]
    private(set) var at = Date()        // when the last step began
    private let want: Bool?        // a switch the user wants on, or off
    init(_ l: Look, _ request: String = "") {
        start = l; let w = Set(Match.plain(request).split(separator: " ").map(String.init)), on = !w.isDisjoint(with: ["on", "enable", "tick", "check"]), off = !w.isDisjoint(with: ["off", "disable", "untick", "uncheck"])
        want = on != off ? on : nil
    }

    /// Before each step. A step that changed nothing is only believed if the next one is for something that has come up since.
    mutating func next(_ s: [String: Any], _ l: Look?) {
        if let u = unmoved {
            let want = s["do"] as? String == "click" && s["id"] == nil ? s["label"] as? String ?? "" : ""
            if want.isEmpty { doubt = true } else if case .none = Match.find(want, u.items) {} else { doubt = true }
        }
        unmoved = nil; before = l ?? start; label = s["label"] as? String ?? ""; at = Date()
    }
    mutating func did(_ k: String, _ d: Tools.Done, left gone: Bool = false) {
        left = gone && ["click", "key", "open_url"].contains(k) && d.look.map { $0.loading && $0.problem == nil && !$0.dialog && Safety.isBrowser($0.bundle) } == true && !d.say.hasSuffix("Nothing visible changed.")
        kind = k; end = d.look; there = d.there
        if d.hold { doubt = true }
        // A switch Claude hadn't seen may have been the right way already, and now be wrong.
        if k == "click", !label.isEmpty, let l = d.look, case .one(let i) = Match.find(label, l.items), let now = i.on, want.map({ $0 != now }) ?? !start.items.contains(where: { $0.on != nil && $0.label == i.label }) { doubt = true }
        // Play, Like and the like often show nothing that can be read, and Claude would only see the same screen again.
        spot = k == "click" && Proof.acts(Proof.pressed([d.say]).last ?? "") && d.look.map { l in if case .one(let i) = Match.find(Proof.pressed([d.say]).last ?? "", l.items) { return i.enabled && !l.dialog && !l.loading }; return false } == true
        if d.say.hasSuffix("Nothing visible changed."), !spot { if let l = d.look { unmoved = l } else { doubt = true } }
    }
    /// Only to open, find or go somewhere. Anything that has to be seen to have worked is left out.
    static func goes(_ request: String) -> Bool {
        let w = Set(Match.plain(request).split(separator: " ").map(String.init))
        guard !w.isDisjoint(with: ["open", "go", "search", "find", "show", "google", "look", "visit", "take", "bring", "pull", "youtube"]) else { return false }
        return w.isDisjoint(with: writes) && !deeds.contains { !w.isDisjoint(with: $0.ask) } && w.isDisjoint(with: ["buy", "pay", "order", "book", "submit", "sign", "log", "login", "register", "apply", "vote", "rate", "check", "read", "count", "what", "why", "how", "who", "when", "which", "turn", "change", "make", "create", "first", "click"])
    }
    /// The last step has shown nothing so far, though it should have.
    var still: Bool {
        if left { return false }
        guard ["click", "key", "open_url", "menu"].contains(kind), let l = end else { return false }
        return unmoved != nil || l.loading && l.title == before?.title && l.items.map(\.label) == before?.items.map(\.label)
    }
    /// The last step changed nothing, and the screen is as it was before the job: nothing of the job shows.
    var nowhere: Bool { guard let u = unmoved else { return false }; return u.pid == start.pid && u.gist == start.gist }
    /// It did after all, a little later.
    mutating func moved(_ l: Look) { unmoved = nil; end = l }

    private(set) var why = ""        // for the log: what stood in the way
    mutating func holds(_ said: [String], request: String = "") -> Bool { why = against(said) ?? (left || Native.kinds.contains(kind) ? nil : end).flatMap { Proof.undone(request, said, $0) }.map { "not pressed: " + $0 } ?? ""; return why.isEmpty }
    private func against(_ said: [String]) -> String? {
        if doubt { return "a step may have missed" }; if unmoved != nil { return "nothing changed" }
        if left { return there ? nil : "not in front" }
        if Native.kinds.contains(kind) { return nil }        // the Mac itself said that it is done
        guard there, let l = end, l.problem == nil, !l.dialog, !l.loading || l.usable && fresh(l), !l.busy else { return "the screen isn't at rest" }
        if l.sparse, kind != "open_app" { return "a picture" }        // only Claude can tell
        // "Nothing visible changed" has been settled by now: what the next step was for came up after all, or it would have been doubted above.
        if Proof.hit(Proof.unsure, Brain.own(said.map { $0.replacingOccurrences(of: " Nothing visible changed.", with: "").replacingOccurrences(of: " It was pressed; such buttons often show nothing.", with: "") }.joined(separator: "\n"))) { return "a step said so" }
        func texts(_ l: Look?) -> Set<String> { Set((l?.items ?? []).flatMap { [$0.label, $0.value] } + [l?.title ?? ""]) }
        if kind == "scroll" { return nil }        // whatever has come into view was there all along
        // A whole new page or app always says "sign in" or "error" somewhere. There it only counts if the page itself is the trouble.
        let new = texts(l).subtracting(texts(start)), rich = fresh(l)
        if rich {
            if Proof.hit(Proof.gate, l.title) || l.items.contains(where: { $0.role == "AXSecureTextField" }) { return "trouble: sign in" }
            if let t = new.first(where: { $0.count < 160 && Proof.hit(Proof.broken, $0) }) { return "trouble: " + t }
        } else if let t = new.first(where: { Proof.hit(Proof.trouble, $0) }) { return "trouble: " + t }
        // A button that carries on, new since the last step, means there is more to it: rules to accept, a form to send.
        if ["click", "key", "menu"].contains(kind) {
            let old = Set((before?.items ?? []).map(\.label))
            if let i = l.items.first(where: { !old.contains($0.label) && $0.active && (rich ? $0.role == "AXButton" && Proof.hit(Proof.onward, $0.label) : Proof.hit(Proof.more, $0.label)) }) { return "more to do: " + i.label }
        }
        return nil
    }
    /// A page or app that wasn't there before the job, and has plenty on it.
    private func fresh(_ l: Look) -> Bool {
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_OLDRULE"] != nil { return false }        // to time the two against each other
        #endif
        guard l.items.count >= 40 else { return false }
        if l.pid != start.pid, kind == "open_app" { return true }
        if Safety.isBrowser(l.bundle), l.pid != start.pid || Look.still(l.title) != Look.still(start.title), before == nil || before!.pid != l.pid || Look.still(l.title) != Look.still(before!.title) { return true }
        // Many apps and sites change the whole screen and keep the title.
        let b = before ?? start; guard b.pid == l.pid, !b.items.isEmpty else { return false }
        let old = Set((b.items + start.items).map(\.label)), named = l.items.filter { !$0.label.isEmpty }
        return named.filter { !old.contains($0.label) }.count * 10 >= named.count * 7
    }
    /// The page isn't there, or didn't come.
    static let broken = rx(#"\b404\b|\bnot found\b|\b(?:can(?:no|[’']?)t|could(?: not|n[’']t)) (?:be (?:found|loaded|reached|displayed)|find|load|reach|connect|open)\b|\b(?:does|do)(?: not|n[’']t) (?:exist|have an article)\b|\bno longer (?:exists?|available)\b|\b(?:no|0) (?:results?|matches)\b|\bdid(?: not|n[’']t) match any\b|\bsomething went wrong\b|\b(?:access|permission) denied\b|^forbidden\b|\btry again\b|\b(?:isn[’']t|is not|not) available\b|\bcurrently unavailable\b|\bcaptcha\b|\bnot a robot\b|\bverify (?:you|that you|it[’']s)\b|\byou (?:must|need to|have to) (?:be )?(?:sign|log)|\b(?:sign|log) ?in to (?:continue|see|view|watch|confirm|join)\b|\bno internet\b|\byou[’']re offline\b|\b(?:error|sorry)\b.{0,3}$"#)
    private static let gate = rx(#"^(?:sign|log) ?in\b|\b(?:sign|log) ?in\b.{0,24}$|\berror\b"#)
    /// Buttons that stand between the user and what they asked for, also on a full page.
    private static let onward = rx(#"^(?:submit|continue|confirm|proceed|(?:i )?(?:agree|accept|understand)|allow|verify|place order|check ?out|pay\b.*)$"#)
    /// The real names of what was clicked.
    static func pressed(_ said: [String]) -> [String] { said.flatMap { $0.components(separatedBy: "\n") }.compactMap { s in s.range(of: "Clicked \"").flatMap { r in s[r.upperBound...].range(of: "\"").map { String(s[r.upperBound..<$0.lowerBound]) } } } }
    /// What people ask for, and what the button for it is called.
    private static let deeds: [(ask: Set<String>, button: NSRegularExpression)] = [
        (["play", "launch", "start", "resume", "watch", "listen"], rx(#"^(?:play|launch|start|resume|listen)\b"#)),
        (["bin", "trash", "delete", "remove", "erase", "clear"], rx(#"\b(?:bin|trash|delete|remove|erase|clear)\b"#)),
        (["add", "put"], rx(#"^add\b|\badd to\b"#)), (["save", "keep"], rx(#"^save\b"#)), (["join"], rx(#"^(?:join|accept invite)\b"#)), (["follow"], rx(#"^follow$"#)), (["subscribe"], rx(#"^subscribe$"#)), (["like"], rx(#"^like\b"#)),
        (["download"], rx(#"^download\b"#)), (["install", "get"], rx(#"^(?:install|get)$"#)), (["favourite", "favorite", "star"], rx(#"^(?:favou?rite|star|add to favou?rites)\b"#)), (["share"], rx(#"^share\b"#)), (["export"], rx(#"^export\b"#)), (["print"], rx(#"^print\b"#)), (["pin"], rx(#"^pin\b"#)), (["archive"], rx(#"^archive\b"#)), (["mute"], rx(#"^mute\b"#)), (["call", "ring"], rx(#"^(?:call|start call|audio call|voice call)\b"#)), (["reply"], rx(#"^reply$"#))]
    private static let writes: Set<String> = ["send", "tell", "text", "message", "reply", "email", "mail", "post", "comment", "ask", "write", "let", "say"], sends = rx(#"^(?:send|post|reply|comment|tweet)\b"#)
    /// The very button that was asked for is there and hasn't been pressed: opening the page was not the job. Nil if nothing speaks against it.
    static func undone(_ request: String, _ said: [String], _ l: Look) -> String? {
        let w = Set(Match.plain(request).split(separator: " ").map(String.init)), done = pressed(said), live = l.items.filter { $0.active && $0.enabled && !Safety.textual.contains($0.role) && $0.on == nil }
        for d in deeds where !w.isDisjoint(with: d.ask) && !done.contains(where: { hit(d.button, $0) }) {
            if d.ask.contains("play"), l.items.contains(where: { Match.plain($0.label).hasPrefix("pause") }) { continue }        // it is playing
            if let i = live.first(where: { hit(d.button, $0.label) }) { return i.label }
        }
        // Words still in the box, and the button to send them not pressed.
        if !w.isDisjoint(with: writes), l.items.contains(where: { Safety.textual.contains($0.role) && !$0.value.isEmpty && $0.focused }), let i = live.first(where: { hit(sends, $0.label) }), !done.contains(i.label) { return i.label }
        return nil
    }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// In Eve's own words about a step.
    private static let unsure = rx(#"n[’']t\b|\bnot\b|\bnothing\b|\bstill\b|\bmay be\b|\bstopped\b|\bcut\b"#)
    /// On the screen: something went wrong, or the user is needed.
    static let trouble = rx(#"\b(?:error|errors|failed|failure|unable|invalid|incorrect|wrong|problem|denied|refused|forbidden|expired|unavailable|offline|required|declined|rejected|blocked|banned|unsuccessful|sorry|oops|captcha|robot|verify|verification)\b|\b(?:can|could|did|does|do|is|are|was|has|have|must|should)(?:n[’']t|not| not)\b|\b(?:can|won)[’']t\b|\bnot (?:found|sent|delivered|saved|available|allowed|connected|supported|enough|added|valid)\b|\bno (?:results?|connection|internet|matches|longer)\b|\btry again\b|\bplease (?:enter|select|choose|fill|check|sign|log|wait|confirm)\b|\b(?:sign|log) ?in\b|\balready (?:in use|taken|exists?|used)\b|\btoo (?:many|long|short|large|big)\b|\b(?:is|are) full\b|\b404\b|\bpending\b|\bwaiting for\b"#)
    private static let more = rx(#"^(?:submit|continue|next|confirm|proceed|finish|(?:i )?(?:agree|accept|understand)|accept\b.*|agree\b.*|allow|verify|join\b.*|apply|yes\b.*|ok|okay|try again|retry|save|done|create|send|post|publish|replace|overwrite|complete\b.*|get started|place order|check ?out|pay\b.*)$"#)
}
