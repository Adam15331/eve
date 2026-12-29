import Foundation

/// Small misses that can be put right on the Mac, without asking Claude. Only decides; every click it leads to goes through the usual checks.
/// Each rule gives nothing as soon as there is a doubt, and then the plan stops as before.
enum Mend {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func words(_ s: String) -> [String] { Match.plain(s).split(separator: " ").map(String.init) }
    private static let switches: Set<String> = ["AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider", "AXImage", "AXIncrementor"]
    private static func text(_ i: Item) -> Bool { Safety.textual.contains(i.role) }
    /// The job is only to look, open or set something up: nobody is written to, and nothing is removed, bought or joined.
    static func light(_ i: Intent) -> Bool { !i.pays && !i.plans && i.wanted.isDisjoint(with: Tools.exact.subtracting([.settings])) }

    // MARK: Typing with no box selected

    private static let secret = rx(#"\b(?:pass(?:word|code|phrase|key)?s?|pin|cvv|cvc|card|iban|expiry|expires|account number|routing|ssn|social security|one.?time|otp|2fa|code|token|secret|api key|confirm|to (?:delete|erase|remove|continue)|amount|price|bid|offer|tip|coupon)\b"#)
    private static let finds = rx(#"\b(?:search|find|look up|filter|address|url|jump to|go to)\b"#)
    private static let writes = rx(#"\b(?:message|messages|imessage|sms|reply|comment|post|tweet|chat|caption|status|mail|email|subject|to|on your mind|happening)\b"#)
    private static let plainly: Set<String> = Set("message messages imessage sms text type write a an the reply comment comments post tweet chat caption status mail email subject to in on your my here new add something say send group channel for whats mind happening public start with this and or".split(separator: " ").map(String.init))
    /// The one box the text can only be meant for. `was` is the screen before the step ahead, `clicked` what that step clicked.
    static func box(_ l: Look, was: Look?, clicked: Item?, intent: Intent) -> Item? {
        let all = l.items.filter { text($0) && !$0.frill }
        // Anywhere a password, a card or a code is asked for, the boxes are left alone.
        guard l.problem == nil, !all.isEmpty, !all.contains(where: { hit(secret, $0.label) || $0.el.map(AX.isSecure) ?? false }) else { return nil }
        func open(_ i: Item) -> Bool { i.enabled && i.value.isEmpty }
        let from = clicked.map { Set(words($0.label)) }
        func meant(_ i: Item) -> Bool {
            guard hit(writes, i.label) || i.label.isEmpty || Safety.messaging.contains(l.bundle) && !hit(finds, i.label) else { return true }
            // Where people are written to, only right after opening someone, and never a box that names someone else.
            guard let from, !from.isEmpty else { return false }
            let who = Set(words(i.label)).subtracting(plainly); return who.isEmpty || !who.isDisjoint(with: from)
        }
        if let was, was.pid == l.pid {
            let new = all.filter { i in !was.items.contains { $0.role == i.role && $0.label == i.label } }
            if !new.isEmpty { return new.count == 1 && open(new[0]) && meant(new[0]) ? new[0] : nil }
        }
        guard all.count == 1, let i = all.first, open(i), !i.label.isEmpty else { return nil }
        // It was there all along, so it has to be what the step before was about: that may still be on its way.
        if let from, let clicked { return !Set(words(i.label)).subtracting(plainly).isDisjoint(with: from) || hit(finds, i.label) && hit(finds, clicked.label) ? i : nil }
        return i.role != "AXTextArea" && !hit(writes, i.label) && (!hit(finds, i.label) || hit(finds, intent.words)) ? i : nil
    }
    /// A dialog that a click brought up, and that only wants a name or the like.
    static func form(_ l: Look, was: Look?, clicked: Item?, intent: Intent) -> Bool {
        guard l.dialog, let clicked, !clicked.label.isEmpty, l.items.filter(text).count == 1 else { return false }
        guard l.items.allSatisfy({ !$0.active || text($0) || Safety.acts($0.label, role: $0.role, bundle: l.bundle).isEmpty }), !warns(l) else { return false }
        var m = l; for n in m.items.indices where m.items[n].focused { m.items[n].value = "" }        // a name that is already selected is typed over
        return box(m, was: was, clicked: clicked, intent: intent) != nil
    }
    private static let warning = rx(#"\b(?:replace|overwrit\w+|already exists?|delet\w*|eras\w*|remov\w*|permanent\w*|undone|unsaved|sav(?:e|ing) changes|lose|lost|purchas\w*|pay|buy|terms|agree)\b"#)
    private static func warns(_ l: Look) -> Bool { l.items.contains { !$0.active && hit(warning, $0.label) } || hit(warning, l.title) }

    // MARK: Labels that are nearly right

    private static let same = ["preferences": "settings", "alerts": "notifications", "explore": "discover", "browse": "discover", "find": "search", "homepage": "home", "my": "your"]
    private static let empty: Set<String> = ["the", "a", "an", "button", "tab", "link", "icon", "page", "screen", "section", "panel", "field", "box", "bar", "menu"]
    /// The words with everyday synonyms made equal: "Preferences…" is "Settings", "Create a new playlist" is "New playlist".
    static func canon(_ s: String) -> [String] {
        var w = words(s).filter { !empty.contains($0) }.map { same[$0] ?? $0 }
        if w == ["go", "back"] { return ["back"] }
        if w.count > 1, ["new", "create", "make"].contains(w[0]) { w.removeFirst(); if w.count > 1, w[0] == "new" { w.removeFirst() }; w.insert("create", at: 0) }
        return w
    }
    /// A button that says the same in other words. Its whole label has to agree, and there has to be only one.
    static func twin(_ want: String, _ l: Look, intent: Intent) -> Item? {
        let c = canon(want); guard !c.isEmpty, light(intent), !Safety.messaging.contains(l.bundle), harmless(want, "", l.bundle, creates: c[0] == "create" || c == ["back"]) else { return nil }
        let h = l.items.filter { $0.active && !$0.frill && !switches.contains($0.role) && canon($0.label) == c && harmless($0.label, $0.role, l.bundle, creates: c[0] == "create" || c == ["back"]) }
        return h.count == 1 && h[0].enabled ? h[0] : nil
    }
    private static let sizes = ["xs": "xs", "extra small": "xs", "s": "s", "small": "s", "m": "m", "medium": "m", "l": "l", "large": "l", "xl": "xl", "extra large": "xl", "x large": "xl", "xxl": "xxl", "2xl": "xxl"]
    /// "M" is "Medium", and the other way round. The same size exactly, so it holds for any job.
    static func size(_ want: String, _ l: Look) -> Item? {
        func n(_ s: String) -> String? { let p = Match.plain(s); return sizes[p.hasPrefix("size ") ? String(p.dropFirst(5)) : p] }
        guard let w = n(want) else { return nil }
        let h = l.items.filter { $0.active && !$0.frill && !text($0) && n($0.label) == w }; return h.count == 1 && h[0].enabled ? h[0] : nil
    }
    private static func harmless(_ s: String, _ role: String, _ b: String, creates: Bool = false) -> Bool { Safety.acts(s, role: role, bundle: b).isEmpty && (creates || !Tools.commits(s)) }

    private static let ends: Set<String> = ["done", "save", "ok", "okay", "create", "rename", "apply"], leaves: Set<String> = ["cancel", "close", "back", "go back", "x", "not now"]
    /// The button that finishes a small form just filled in: "Done" where the plan said "Save". Only when the one other way is out.
    static func finish(_ want: String, _ l: Look, intent: Intent) -> Item? {
        func n(_ s: String) -> String { words(s).filter { !empty.contains($0) }.joined(separator: " ") }
        guard l.dialog, ends.contains(n(want)), light(intent), !warns(l), l.items.filter(text).count == 1, let t = l.items.first(where: text), !t.value.isEmpty, !hit(secret, t.label) else { return nil }
        let b = l.items.filter { $0.active && !$0.frill && !text($0) && !leaves.contains(n($0.label)) }
        return b.count == 1 && b[0].enabled && b[0].role == "AXButton" && ends.contains(n(b[0].label)) && Safety.acts(b[0].label, role: b[0].role, bundle: l.bundle).isEmpty ? b[0] : nil
    }

    // MARK: Several of the same

    /// The one that is clearly meant out of several with the same name: the one the last click brought up, or the one in the row it chose.
    static func pick(_ hits: [Item], _ want: String, _ l: Look, was: Look?, clicked: Item?, intent: Intent) -> Item? {
        guard let was, let clicked, was.pid == l.pid, light(intent), !Safety.messaging.contains(l.bundle) else { return nil }
        guard hits.allSatisfy({ $0.enabled && !switches.contains($0.role) && Match.plain($0.label) == Match.plain(want) && harmless($0.label, $0.role, l.bundle) }) else { return nil }
        let old = Set(was.items.map(\.id)), new = hits.filter { !old.contains($0.id) }
        if new.count == 1 { return new[0] }
        guard new.isEmpty, let c = l.items.first(where: { $0.id == clicked.id && $0.label == clicked.label }), !hits.contains(where: { $0.id == c.id }) else { return nil }
        let row = hits.filter { abs($0.center.y - c.center.y) < min($0.frame.height, c.frame.height) / 2 }
        return row.count == 1 ? row[0] : nil
    }

    // MARK: Something in the way

    private static let refuse = rx(#"^(?:not now|maybe later|no,? thanks|no,? thank you|remind me later|skip (?:the )?(?:tour|intro|tutorial)|dismiss|(?:reject|decline)(?: all)? cookies|(?:reject|decline) all|close (?:the )?(?:pop-?up|banner|ad|tour|tip|cookie banner))$"#)
    private static let gotIt = rx(#"^got it$"#), consent = rx(#"\b(?:cookies?|privacy|terms|consent|agree\w*|policy)\b"#)
    /// The button that turns down a pop-up nobody asked for. Never one that accepts anything, and never where the pop-up may be about the job itself.
    static func inTheWay(_ l: Look, want: String, clicked: Item?, intent: Intent) -> Item? {
        guard l.problem == nil, light(intent), !intent.wants(.settings), !warns(l) else { return nil }
        let h = l.items.filter { ["AXButton", "AXLink"].contains($0.role) && !$0.frill && (hit(refuse, $0.label) || hit(gotIt, $0.label) && !l.items.contains { hit(consent, $0.label) }) }
        guard h.count == 1, let i = h.first, i.enabled, Safety.acts(i.label, role: i.role, bundle: l.bundle).isEmpty, !intent.speaks(of: i.label) else { return nil }
        // Its words, as far as they can be told from the rest of the page.
        let near = l.items.filter { $0.id != i.id && !text($0) && (l.dialog || hypot($0.center.x - i.center.x, $0.center.y - i.center.y) < 200) }.map(\.label) + (l.dialog ? [l.title] : [])
        let job = Set(words(intent.words + " " + want + " " + (clicked?.label ?? ""))).filter { $0.count > 3 && !["open", "show", "find", "please", "page", "with", "this", "that", "from", "play", "your"].contains($0) }
        return Set(near.flatMap(words)).isDisjoint(with: job) ? i : nil
    }

    // MARK: Writing in a document

    private static let papers: Set<String> = ["com.apple.Notes", "com.apple.TextEdit", "com.microsoft.Word", "com.microsoft.onenote.mac", "com.apple.iWork.Pages"]
    /// Where a line break in the text is only a new line, and can never send or press anything.
    static func paper(_ bundle: String, role: String) -> Bool { papers.contains(bundle) && role == "AXTextArea" }

    /// A table is typed in one go: a tab goes to the next cell, and a new line to the next row. Neither can send or press anything there.
    static func sheet(_ bundle: String, dialog: Bool) -> Bool { !dialog && ["com.microsoft.Excel", "com.apple.iWork.Numbers"].contains(bundle) }
    /// Words and the keys between them, in order: "a\tb\n" is a, tab, b, return.
    static func cells(_ s: String) -> [(text: String, key: String)] {
        var out: [(text: String, key: String)] = [], now = ""
        for c in s.replacingOccurrences(of: "\r\n", with: "\n") { if c == "\t" || c == "\n" { out.append((now, c == "\t" ? "tab" : "return")); now = "" } else { now.append(c) } }
        if !now.isEmpty { out.append((now, "")) }; return out
    }

    /// A step in a few words, for what is still to be done.
    static func brief(_ s: [String: Any]) -> String {
        let k = s["do"] as? String ?? "", w = ["label", "text", "keys", "name", "url", "what"].lazy.compactMap { s[$0] as? String }.first { !$0.isEmpty }
        return k + (w.map { " \"\(Safety.hasCardNumber($0) ? "…" : Safety.short($0, 40))\"" } ?? "")
    }
}
