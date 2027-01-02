import AppKit
import ScreenCaptureKit
import Carbon.HIToolbox

let ourMark: Int64 = 0x4A525653   // tags Eve's own mouse and key events

struct AX {
    /// How long any one question to an app may take. Set for the whole of Eve, so a hung app can't block it.
    static let patience: Float = 1
    #if TESTING
    static let drag = ProcessInfo.processInfo.environment["JARVIS_SLOWAX"].flatMap(UInt32.init)
    #endif
    static let setUp: Void = { _ = AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), patience) }()
    /// Every question goes through here. One about eve's own windows is answered inside eve, by whichever thread asked, and windows may only be touched
    /// on the main one: asked from the background it can lock eve up for good. A question to the whole Mac can land on eve too, so it is asked there as well.
    @discardableResult static func hop<T>(_ e: AXUIElement, _ f: () -> T) -> T {
        #if TESTING
        if oldWay, !Screen.practice { return f() }        // how it was until 30 December 2026, kept to show that the test catches it
        #endif
        let p = pid(e); return p > 0 && p != getpid() ? f() : hop(f)
    }
    #if TESTING
    static let oldWay = ProcessInfo.processInfo.environment["JARVIS_OLDWAY"] != nil
    #endif
    @discardableResult static func hop<T>(_ f: () -> T) -> T { Thread.isMainThread ? f() : DispatchQueue.main.sync(execute: f) }
    static func get(_ e: AXUIElement, _ a: String) -> AnyObject? {
        var v: CFTypeRef?
        return AX.hop(e, { AXUIElementCopyAttributeValue(e, a as CFString, &v) }) == .success ? v : nil
    }
    static func str(_ e: AXUIElement, _ a: String) -> String { (get(e, a) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    static func el(_ e: AXUIElement, _ a: String) -> AXUIElement? {
        guard let v = get(e, a), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    static func rect(_ p: AnyObject?, _ s: AnyObject?) -> CGRect? {
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }
    static func frame(_ e: AXUIElement) -> CGRect? { rect(get(e, kAXPositionAttribute), get(e, kAXSizeAttribute)) }
    static func isSecure(_ e: AXUIElement) -> Bool { str(e, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) }
    /// Everything worth knowing about one element, fetched in a single question.
    struct Facts {
        var role = "", sub = "", name = "", value = "", number: Int?, frame: CGRect?, enabled = true, focused = false, parent: AXUIElement?
        var secure: Bool { sub == (kAXSecureTextFieldSubrole as String) }
        var label: String { secure ? "password field" : name.isEmpty ? value : name }
    }
    private static let wanted = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue", kAXHelpAttribute, kAXValueAttribute,
                                 kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXParentAttribute] as [String]
    static func facts(_ e: AXUIElement) -> Facts? {
        #if TESTING
        if let s = AX.drag { usleep(s) }        // pretends to be a slow app
        #endif
        var out: CFArray?
        guard AX.hop(e, { AXUIElementCopyMultipleAttributeValues(e, wanted as CFArray, [], &out) }) == .success, let v = out as? [AnyObject], v.count == wanted.count else { return nil }
        func s(_ i: Int) -> String { (v[i] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        var f = Facts(); f.role = s(0); f.sub = s(1)
        f.name = [2, 3, 4, 5].lazy.map(s).first { !$0.isEmpty } ?? ""
        if !f.secure { f.value = s(6); f.number = (v[6] as? NSNumber)?.intValue }
        f.frame = rect(v[7], v[8]); f.enabled = v[9] as? Bool ?? true; f.focused = v[10] as? Bool ?? false
        if CFGetTypeID(v[11]) == AXUIElementGetTypeID() { f.parent = (v[11] as! AXUIElement) }
        return f
    }
    static func kids(_ e: AXUIElement, _ a: String = kAXChildrenAttribute, max: Int = 150) -> [AXUIElement] {
        var out: CFArray?
        return AX.hop(e, { AXUIElementCopyAttributeValues(e, a as CFString, 0, max, &out) }) == .success ? (out as? [AXUIElement] ?? []) : []
    }
    /// Runs one question, and fails clearly if the app is hung. A quick "no" is normal in games.
    static func ask(_ f: () -> AXError) throws -> Bool {
        let t = Date(), r = f()
        if r == .cannotComplete, Date().timeIntervalSince(t) > Double(patience) * 0.8 { throw Fail("The app isn't answering right now. Wait a moment, then try again.") }
        return r == .success
    }
    static func pid(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }
    static func bundle(_ e: AXUIElement) -> String {
        #if TESTING
        if Screen.practice { return "test.practice" }
        #endif
        return NSRunningApplication(processIdentifier: pid(e))?.bundleIdentifier ?? "" }
    static func at(_ p: CGPoint) throws -> AXUIElement? {
        var e: AXUIElement?
        return try ask { AX.hop(AXUIElementCreateSystemWide(), { AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) }) } ? e : nil
    }
    /// True if the two are the same thing, or one is inside the other.
    static func related(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
        for (from, to) in [(a, b), (b, a)] {
            var x = from; for _ in 0..<8 { if CFEqual(x, to) { return true }; guard let up = el(x, kAXParentAttribute) else { break }; x = up }
        }
        return false
    }
    /// True if this is part of a web page, rather than the browser's own address bar.
    static func inPage(_ e: AXUIElement) -> Bool {
        var x = e
        for _ in 0..<40 { if str(x, kAXRoleAttribute) == "AXWebArea" { return true }; guard let up = el(x, kAXParentAttribute) else { return false }; x = up }
        return true
    }
    /// True if a dialog or sheet is open in front, where Return presses its main button.
    static func dialog() -> Bool {
        guard let app = Screen.frontApp, let w = Back.window(app) else { return false }
        if ["AXDialog", "AXSystemDialog"].contains(str(w, kAXSubroleAttribute)) || str(w, kAXRoleAttribute) == "AXSheet" { return true }
        var k: CFTypeRef?; guard AX.hop(w, { AXUIElementCopyAttributeValue(w, kAXChildrenAttribute as CFString, &k) }) == .success, let kids = k as? [AXUIElement] else { return false }
        return kids.prefix(40).contains { str($0, kAXRoleAttribute) == "AXSheet" }
    }
    /// The dialog or sheet in front, or a warning that the page itself has put up: its words ("" if they can't be read), and what Return would press. Nil when there is none.
    static func alert() -> (text: String, main: String)? {
        guard dialog(), let app = Screen.frontApp, let w = Back.window(app) else {
            // In a text box outside the warning, Return belongs to that box. Clicks ask warning() instead.
            let f = focused(), x = f.flatMap(facts); guard let b = box(f), b.within || !Safety.textual.contains(x?.role ?? "") else { return nil }
            return (b.text, x.map { Safety.pressable.contains($0.role) ? $0.label : "" } ?? "")
        }
        let kids = get(w, kAXChildrenAttribute) as? [AXUIElement] ?? []
        let box = kids.first { str($0, kAXRoleAttribute) == "AXSheet" } ?? w
        var words: [String] = [], queue = [box], i = 0; let stop = Date().addingTimeInterval(0.3)
        while i < queue.count, i < 80, Date() < stop {
            let e = queue[i]; i += 1
            if str(e, kAXRoleAttribute) == "AXStaticText" { let v = str(e, kAXValueAttribute), l = v.isEmpty ? (facts(e)?.label ?? "") : v; if !l.isEmpty { words.append(l) } }
            queue += (get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(30)
        }
        return (String(words.joined(separator: "\n").prefix(600)), (el(box, kAXDefaultButtonAttribute) ?? el(w, kAXDefaultButtonAttribute)).flatMap { facts($0)?.label } ?? "")
    }
    /// The words of whatever warning is up, for judging a click: a dialog, a sheet, or a box of the page's own, wherever the keyboard is.
    static func warning() -> String? { dialog() ? alert()?.text : box(focused())?.text }

    // MARK: a web page's own boxes
    /// A box that a page has put over itself. macOS doesn't count it as a dialog, so "Your card will be charged $50" went unseen.
    struct Box { var kind = "", words: [String] = [], buttons = 0, writes = false, cut = false }
    static let boxes: Set<String> = ["AXApplicationAlertDialog", "AXApplicationDialog", "AXDialog"]
    private static let loss = try! NSRegularExpression(pattern: #"\b(?:charged|billed|debited|pay|payment|purchase|order|subscri\w+|renew\w*|refund\w*|undone|permanent\w*|lost|are you sure|for good|leave (?:the |this )?(?:site|page))\b|\p{Sc}\s?\d"#, options: .caseInsensitive)
    private static let sure = try! NSRegularExpression(pattern: #"\b(?:will be (?:\w+ )?(?:charged|billed|debited|deleted|erased|lost|removed)|undone|permanently|are you sure)\b"#, options: .caseInsensitive)
    private static let cookies = try! NSRegularExpression(pattern: #"\b(?:cookies?|gdpr|your privacy|privacy (?:choices|preferences|settings))\b"#, options: .caseInsensitive)
    /// Its words, if it warns of something. Cookie banners don't, nor does a box to write or shop in, such as a new email.
    static func warns(_ b: Box) -> String? {
        let t = String(b.words.joined(separator: "\n").prefix(600)); guard boxes.contains(b.kind) else { return nil }
        if t.isEmpty { return b.cut && b.kind == "AXApplicationAlertDialog" ? "" : nil }
        if cookies.hits(t), !sure.hits(t) { return nil }
        if b.kind == "AXApplicationAlertDialog" { return t }
        return !b.writes && b.buttons <= 8 && (loss.hits(t) || !Safety.acts(t.replacingOccurrences(of: "\n", with: ". "), role: "AXButton").isDisjoint(with: [.money, .erase, .trash, .uninstall])) ? t : nil
    }
    /// How long looking for one may take, and how many things of the page are looked at. Every click waits for this.
    static let glance = 0.15, most = 400
    /// A warning on the page in front, if there is one.
    private static func box(_ f: AXUIElement?) -> (text: String, within: Bool)? {
        guard let app = Screen.frontApp, let w = Back.window(app) else { return nil }
        return box(in: w, focus: f.flatMap { pid($0) == pid(w) || inPage($0) ? $0 : nil }, web: Safety.isBrowser(app.bundleIdentifier ?? "") || Screen.electron(app))
    }
    /// First the box that has the keyboard, then the others. Pages put their boxes last, so each level is read from its end. `web`: worth looking for a page even if the keyboard isn't in one.
    static func box(in w: AXUIElement, focus: AXUIElement?, web: Bool) -> (text: String, within: Bool)? {
        let end = Date().addingTimeInterval(glance); var x = focus, area: AXUIElement?, seen: [AXUIElement] = []
        for _ in 0..<40 {
            guard let e = x, area == nil, Date() < end, let p = part(e) else { break }
            if boxes.contains(p.sub) { seen.append(e); if let t = warns(read(e, p.sub, end)) { return (t, true) } }
            if p.role == "AXWebArea" { area = e }; x = el(e, kAXParentAttribute)
        }
        guard web || area != nil else { return nil }; let page = area.flatMap(frame)
        var line = [(area ?? w, area != nil)], i = 0
        while i < line.count, i < most, Date() < end {
            let (e, inside) = line[i]; i += 1; guard let p = part(e) else { continue }
            if inside, boxes.contains(p.sub), !seen.contains(where: { CFEqual($0, e) }), let r = p.frame, r.width > 40, r.height > 20, page.map({ $0.intersects(r) }) ?? true, let t = warns(read(e, p.sub, end)) { return (t, false) }
            if ["AXStaticText", "AXImage", "AXButton", "AXLink", "AXTextArea", "AXTextField", "AXMenuBar"].contains(p.role) { continue }
            let web = inside || p.role == "AXWebArea"; line += p.kids.suffix(60).reversed().map { ($0, web) }
        }
        return nil
    }
    private static func part(_ e: AXUIElement) -> (role: String, sub: String, words: String, frame: CGRect?, kids: [AXUIElement])? {
        var out: CFArray?; let a = [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute]
        guard hop(e, { AXUIElementCopyMultipleAttributeValues(e, a as CFArray, [], &out) }) == .success, let v = out as? [AnyObject], v.count == a.count else { return nil }
        return (v[0] as? String ?? "", v[1] as? String ?? "", [2, 3, 4].lazy.compactMap { v[$0] as? String }.first { !$0.isEmpty } ?? "", rect(v[5], v[6]), v[7] as? [AXUIElement] ?? [])
    }
    private static func read(_ e: AXUIElement, _ kind: String, _ end: Date) -> Box {
        var b = Box(kind: kind), line = [e], i = 0; let stop = max(end, Date().addingTimeInterval(0.05))
        while i < line.count {
            if i >= 120 || Date() > stop { b.cut = true; break }
            let p = part(line[i]); i += 1; guard let p else { continue }
            if i == 1 || p.role == "AXStaticText" || p.role == "AXHeading" && p.kids.isEmpty { let t = p.words.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty, b.words.last != t { b.words.append(t) } }
            if p.role == "AXTextArea" { b.writes = true }
            if Safety.pressable.contains(p.role), p.role != "AXImage" { b.buttons += 1; continue }        // what a button says is for the button
            line += p.kids.prefix(40)
        }
        return b
    }
    /// Whatever has the keyboard, in any app. In practice, only the practice window counts.
    private static var whole: AXUIElement {
        if let b = Back.here { return b.root }
        #if TESTING
        if Screen.practice { return AXUIElementCreateApplication(getpid()) }
        #endif
        return AXUIElementCreateSystemWide()
    }
    static func focused() -> AXUIElement? { el(whole, kAXFocusedUIElementAttribute) }
    /// The same, for safety checks: a hung app is an error, never "nothing is selected".
    static func focus() throws -> AXUIElement? {
        var v: CFTypeRef?
        guard try ask({ AX.hop(whole, { AXUIElementCopyAttributeValue(whole, kAXFocusedUIElementAttribute as CFString, &v) }) }), let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
}

/// One thing on screen.
struct Item {
    var id = 0, role = "", label = "", value = "", on: Bool?, enabled = true, focused = false
    var frame = CGRect.zero                      // the part that can be seen
    var frill = false, page = false              // a window's close and zoom buttons; part of a web page
    var path: [Int] = [], el: AXUIElement?
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    var active: Bool { role != "AXImage" && Safety.pressable.contains(role) || Safety.textual.contains(role) || ["AXSlider", "AXIncrementor", "AXTab"].contains(role) }
    /// What the model is shown, apart from the id and position.
    var body: String {
        func tidy(_ s: String, _ n: Int) -> String { Safety.hasCardNumber(s) ? "(card number)" : Safety.short(s, n) }
        return "\(role.dropFirst(2)) \"\(tidy(label, 80))\"" + (value.isEmpty || value == label ? "" : "=\"\(tidy(value, 60))\"") + (on.map { $0 ? " on" : " off" } ?? "") + (enabled ? "" : " greyed-out") + (focused ? " selected" : "")
    }
}

/// The front window at one moment.
struct Look {
    var app = "", bundle = "", pid: pid_t = 0, title = "", items: [Item] = [], problem: String?
    var cut = false, window = false, loading = false, dialog = false, page = false, blankPage = false
    var busy = false                    // a spinner, or a "Loading" sign
    private var real: [Item] { items.filter { !$0.frill } }
    /// Web pages and apps built like them sometimes list only a little of what they show. Then a picture is worth sending too.
    var thin: Bool {
        guard problem == nil, window, !dialog else { return false }; let a = real.filter(\.active)
        return page && real.count < 10 || a.count >= 4 && a.filter { $0.label.isEmpty }.count * 2 > a.count
    }
    /// Enough is there to work with, even if the page says it is still fetching something.
    var usable: Bool { real.count >= 20 }
    /// Nothing here can be read, as in a game, so a picture is needed.
    var sparse: Bool { problem == nil && (blankPage || !items.contains { $0.active && !$0.frill } && items.filter { !$0.frill }.count < 3) }
    /// Two looks with the same mark show the same thing. Clocks and counters are ignored.
    var mark: String {
        "\(pid)|\(Look.still(title))|\(problem ?? "")|" + items.map { "\($0.role)|\(Look.still($0.label))|\(Safety.textual.contains($0.role) ? $0.value : Look.still($0.value))|\($0.on == true)\($0.focused)\($0.enabled)|\(Int($0.frame.midX / 8)),\(Int($0.frame.midY / 8))" }.joined(separator: "\n")
    }
    static func still(_ s: String) -> String { s.filter { !$0.isNumber } }
    /// The same, but a button that only became selected doesn't count: that is not yet an effect of clicking it.
    var gist: String { var l = self; for n in l.items.indices where !Safety.textual.contains(l.items[n].role) { l.items[n].focused = false }; return l.mark }
    private static let signs = ["loading", "please wait", "just a moment", "connecting", "one moment", "getting ready", "starting up"]
    static func waits(_ s: String) -> Bool { s.count < 40 && signs.contains { s.lowercased().hasPrefix($0) } }

    static func changes(_ old: [Item], _ new: [Item]) -> (new: [Item], changed: [Item], gone: [Int], moved: Int) {
        let was = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), now = Set(new.map(\.id))
        var fresh: [Item] = [], changed: [Item] = [], moved = 0
        for i in new { guard let o = was[i.id] else { fresh.append(i); continue }
            if o.body != i.body { changed.append(i) } else if hypot(o.center.x - i.center.x, o.center.y - i.center.y) > 4 { moved += 1 } }
        return (fresh, changed, old.map(\.id).filter { !now.contains($0) }, moved)
    }
    /// The most useful lines that fit, in the order they appear in the window.
    static func pick(_ items: [Item], lines: Int) -> [Item] {
        guard items.count > lines else { return items }
        let keep = Set((items.filter(\.active) + items.filter { !$0.active }).prefix(lines).map(\.id))
        return items.filter { keep.contains($0.id) }
    }
}

/// Finds the thing the model named, by its visible label.
enum Match {
    enum Hit { case one(Item), many([Item]), none }
    static func plain(_ s: String) -> String {
        let f = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0 != "'" && $0 != "’" }
        return String(f.map { $0.isLetter || $0.isNumber ? $0 : " " }).split(separator: " ").joined(separator: " ")
    }
    private static let filler: Set<String> = ["the", "a", "button", "tab", "link", "icon", "field", "box", "checkbox", "menu", "option"]
    /// Words that turn a label into its opposite, so "Save" never matches "Don't Save".
    private static let flips: Set<String> = ["dont", "not", "never", "no", "cancel", "undo", "without", "stop"]
    private static func words(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }
    static func has(_ label: String, _ phrase: String) -> Bool { !phrase.isEmpty && " \(label) ".contains(" \(phrase) ") }

    static func find(_ want: String, _ items: [Item]) -> Hit {
        let raw = want.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "…"))), w = plain(raw), asked = words(w)
        guard !raw.isEmpty else { return .none }
        let bare = asked.filter { !filler.contains($0) }.joined(separator: " "), core = bare.isEmpty ? w : bare
        let all = items.filter { !$0.label.isEmpty }.map { (item: $0, name: plain($0.label)) }
        func sameSense(_ n: String) -> Bool { Set(words(n)).intersection(flips) == Set(asked).intersection(flips) }
        func digits(_ s: String) -> String { s.filter(\.isNumber) }
        let rounds: [() -> [Item]] = [
            { all.filter { $0.item.label.caseInsensitiveCompare(raw) == .orderedSame }.map(\.item) },
            { w.isEmpty ? [] : all.filter { $0.name == w }.map(\.item) },
            { core.isEmpty ? [] : all.filter { words($0.name).filter { !filler.contains($0) }.joined(separator: " ") == core }.map(\.item) },
            { core.count < 2 ? [] : all.filter { (has($0.name, w) || has($0.name, core)) && sameSense($0.name) }.map(\.item) },
            {   // a small spelling slip
                guard core.count >= 4 else { return [] }
                let near = all.map { ($0.item, $0.name, Tools.distance(core, $0.name)) }.filter { $0.2 <= max(1, core.count / 6) && digits($0.1) == digits(core) && sameSense($0.1) }
                let best = near.map(\.2).min(); return near.filter { $0.2 == best }.map(\.0)
            },
        ]
        for r in rounds { let hits = r(); if !hits.isEmpty { return narrow(hits, asked: Set(asked)) } }
        return .none
    }
    /// The closest label when none really matches: the same words in another order or with more between them, or the main word on its own ("Discover servers" for "Discover").
    /// Only for harmless buttons, and only when there is no doubt which. The click is still judged by the button's real label.
    static func near(_ want: String, _ items: [Item], bundle: String) -> Item? {
        guard Safety.acts(want, bundle: bundle).isEmpty, !Tools.commits(want) else { return nil }
        let asked = words(plain(want)).filter { !filler.contains($0) }; guard let lead = asked.first, asked.count > 1, asked.joined().count >= 5 else { return nil }
        let a = Set(asked); var all: [Item] = [], part: [Item] = []
        for i in items where i.active && i.enabled && !i.frill && !Safety.textual.contains(i.role) && !["AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider"].contains(i.role) && !Tools.commits(i.label) {
            let n = words(plain(i.label)).filter { !filler.contains($0) }, l = Set(n)
            guard !l.isEmpty, l.intersection(flips) == a.intersection(flips), n.filter({ Int($0) != nil }) == asked.filter({ Int($0) != nil }), Safety.acts(i.label, role: i.role, bundle: bundle).isEmpty else { continue }
            if a.isSubset(of: l), n.count <= asked.count + 5 { all.append(i) } else if l.isSubset(of: a), l.contains(lead), lead.count > 3 { part.append(i) }
        }
        for h in [all, part] where !h.isEmpty { if case .one(let i) = narrow(h, asked: []) { return i }; return nil }
        return nil
    }
    /// The same words side by side, but one or many of them: "volcano" for "How volcanoes work". Never "Sam Lee Smith" for "Sam Smith". Only for harmless buttons, and only if just one fits.
    static func many(_ want: String, _ items: [Item], bundle: String) -> Item? {
        guard Safety.acts(want, bundle: bundle).isEmpty, !Tools.commits(want) else { return nil }
        let asked = words(plain(want)).filter { !filler.contains($0) }; guard !asked.isEmpty, asked.contains(where: { $0.count >= 4 }) else { return nil }
        func root(_ w: String) -> String {
            guard w.count >= 5, !w.contains(where: \.isNumber), !w.hasSuffix("ss") else { return w }
            if w.hasSuffix("ies") { return w.dropLast(3) + "y" }; if w.hasSuffix("ie") { return w.dropLast(2) + "y" }; for e in ["oes", "ches", "shes", "sses", "xes"] where w.hasSuffix(e) { return String(w.dropLast(2)) }
            return w.hasSuffix("s") ? String(w.dropLast()) : w
        }
        let a = asked.map(root).joined(separator: " "), hits = items.filter { i in
            guard i.active, i.enabled, !i.frill, !Safety.textual.contains(i.role), !["AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider"].contains(i.role), !Tools.commits(i.label), Safety.acts(i.label, role: i.role, bundle: bundle).isEmpty else { return false }
            let n = words(plain(i.label)); return has(n.filter { !filler.contains($0) }.map(root).joined(separator: " "), a) && n.count <= asked.count + 10 && Set(n).intersection(flips) == Set(asked).intersection(flips)
        }
        return hits.count == 1 ? hits[0] : nil
    }
    /// Text that says the same as what was waited for, if not word for word.
    static func close(_ want: String, _ l: Look) -> String? {
        let w = plain(want), a = Set(words(w)).subtracting(filler); guard !a.isEmpty, w.count >= 4 else { return nil }
        func nums(_ s: Set<String>) -> Set<String> { s.filter { $0.contains(where: \.isNumber) } }
        return ([l.title] + l.items.map(\.label)).first { t in
            let n = plain(t), b = Set(words(n)); guard !b.isEmpty, a.intersection(flips) == b.intersection(flips), nums(a) == nums(b) else { return false }
            return a.isSubset(of: b) && b.count <= a.count + 6 || Tools.distance(w, n) <= max(1, w.count / 6)
        }
    }
    private static func narrow(_ hits: [Item], asked: Set<String>) -> Hit {
        var h = hits; if h.contains(where: \.active) { h = h.filter(\.active) }
        for (word, roles) in [("button", ["AXButton", "AXMenuButton", "AXPopUpButton"]), ("link", ["AXLink"]), ("tab", ["AXRadioButton", "AXTab"]), ("checkbox", ["AXCheckBox", "AXSwitch"]),
                              ("box", Array(Safety.textual)), ("field", Array(Safety.textual))] where asked.contains(word) {
            let k = h.filter { roles.contains($0.role) }; if !k.isEmpty { h = k }
        }
        if h.count > 1, h.contains(where: \.enabled) { h = h.filter(\.enabled) }
        // The same thing listed twice, one inside the other: the inner one.
        h = h.filter { x in !h.contains { y in y.id != x.id && x.frame.contains(y.frame) && (y.frame != x.frame || y.id < x.id) } }
        return h.count == 1 ? .one(h[0]) : .many(h)
    }
}

/// Sees the screen and moves the mouse and keyboard. Only used from the tool queue.
final class Screen {
    private(set) var origin = CGPoint.zero
    private(set) var scale: CGFloat = 1          // screen points per picture pixel
    /// Ids stay with their element for as long as it exists, and are never given to something else.
    private struct Key: Hashable { let e: AXUIElement; static func == (a: Key, b: Key) -> Bool { CFEqual(a.e, b.e) }; func hash(into h: inout Hasher) { h.combine(CFHash(e)) } }
    private var ids: [Key: Int] = [:], nextID = 1, woken: [pid_t: Date] = [:], enhanced: [pid_t: Date] = [:]
    private(set) var latest = Look()
    private let gate = NSRecursiveLock()         // an action that was just stopped may still be reading
    private var shown: Look?, told: [Int: String] = [:], kept: [Int: (role: String, title: String)] = [:], request = -1       // what the model last saw
    static var lastUserInput = Date.distantPast
    private let source = CGEventSource(stateID: .privateState)

    #if TESTING
    static var practice = false
    static var frontApp: NSRunningApplication? { if let b = Back.here { return b.app }; return practice ? .current : NSWorkspace.shared.frontmostApplication }
    static var pretend: (trusted: Bool, sight: Bool)?
    static var trusted: Bool { pretend?.trusted ?? (practice || AXIsProcessTrusted()) }
    static var sight: Bool { pretend?.sight ?? (practice || CGPreflightScreenCaptureAccess()) }
    #else
    static var frontApp: NSRunningApplication? { if let b = Back.here { return b.app }; return NSWorkspace.shared.frontmostApplication }
    static var trusted: Bool { AXIsProcessTrusted() }
    static var sight: Bool { CGPreflightScreenCaptureAccess() }
    #endif

    #if TESTING
    static var practising: Bool { practice }
    #else
    static let practising = false
    #endif
    init() { _ = AX.setUp }

    /// Positions given to the model, in lists and pictures alike, are on a screen this many units long.
    static let side: CGFloat = 1152
    @discardableResult private func aim(_ window: CGRect? = nil) -> CGDirectDisplayID {
        let id = Screen.home(window), b = CGDisplayBounds(id)
        origin = b.origin; scale = max(1, max(b.width, b.height) / Screen.side)
        if let f = Back.here.flatMap({ window ?? $0.frame }) { origin = f.origin; scale = Back.scale(f) }        // positions in that window
        return id
    }
    /// The display the front window is on.
    static func home(_ window: CGRect? = nil) -> CGDirectDisplayID {
        var id = CGMainDisplayID()
        if let f = window ?? Screen.frontApp.flatMap({ AX.el(AXUIElementCreateApplication($0.processIdentifier), kAXFocusedWindowAttribute) }).flatMap(AX.frame) {
            var n: UInt32 = 0; var d: CGDirectDisplayID = 0
            if CGGetDisplaysWithPoint(CGPoint(x: f.midX, y: f.midY), 1, &d, &n) == .success, n > 0 { id = d }
        }
        return id
    }

    let live = Live()
    private static func jpeg(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) }
    /// The screen from the live view, with no waiting. Nil if it isn't running.
    func glimpse() -> (Data, Int, Int)? {
        #if TESTING
        if fakePrint != nil { return (Data(), 1152, 720) }
        #endif
        let id = aim(); guard let i = live.picture(id), let d = Screen.jpeg(i) else { return nil }; return (d, i.width, i.height)
    }
    func screenshot() async throws -> (Data, Int, Int) {
        if let b = Back.here { aim(); return try await b.picture() }
        if let g = glimpse() { return g }
        let id = aim(); DispatchQueue.main.async { self.live.follow(id) }
        let v = try await Live.view(id), c = SCStreamConfiguration(); (c.width, c.height) = Live.size(v.display); c.showsCursor = true
        c.sourceRect = CGRect(x: 0, y: 0, width: v.display.width, height: v.display.height)       // always the whole screen, or clicks would land elsewhere
        guard let data = Screen.jpeg(try await SCScreenshotManager.captureImage(contentFilter: v.filter, configuration: c)) else { throw Fail("Couldn't take the picture.") }
        return (data, c.width, c.height)
    }

    /// A close-up for small print. It is never used for clicking.
    func closeUp(_ x: Double, _ y: Double) async throws -> (Data, CGRect) {
        if let b = Back.here { return try await b.closeUp(x, y) }
        let id = aim(), v = try await Live.view(id), c = SCStreamConfiguration(), all = CGRect(x: 0, y: 0, width: v.display.width, height: v.display.height)
        let w = min(288, all.width / scale), h = min(180, all.height / scale)
        let part = CGRect(x: min(max(0, x - w / 2), all.width / scale - w), y: min(max(0, y - h / 2), all.height / scale - h), width: w, height: h)
        c.sourceRect = CGRect(x: part.minX * scale, y: part.minY * scale, width: w * scale, height: h * scale); c.width = Int(w * 3); c.height = Int(h * 3); c.showsCursor = false
        guard let d = Screen.jpeg(try await SCScreenshotManager.captureImage(contentFilter: v.filter, configuration: c)) else { throw Fail("Couldn't take the picture.") }
        return (d, part)
    }

    /// A small grey copy of the screen, a quarter of the size of the pictures Claude gets, and where the pointer was.
    struct Print { var px: [UInt8], w: Int, h: Int, mouse: CGPoint }
    func imprint() -> Print? {
        #if TESTING
        if let fakePrint { return fakePrint() }
        #endif
        guard let i = live.picture(aim()) else { return nil }
        let w = i.width / 4, h = i.height / 4; var px = [UInt8](repeating: 0, count: w * h); guard w > 0, h > 0 else { return nil }
        let ok = px.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0).map { $0.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) } != nil }
        let m = CGEvent(source: nil)?.location ?? .zero
        return ok ? Print(px: px, w: w, h: h, mouse: CGPoint(x: (m.x - origin.x) / scale, y: (m.y - origin.y) / scale)) : nil
    }
    /// Whether the area around a point, in picture units, looks different. The pointer itself doesn't count.
    static func differs(_ a: Print, _ b: Print, at p: CGPoint) -> Bool {
        guard a.w == b.w, a.h == b.h, a.px.count == b.px.count else { return true }
        var n = 0, off = 0
        for y in 0..<a.h where abs(y - Int(p.y / 4)) <= 7 { for x in 0..<a.w where abs(x - Int(p.x / 4)) <= 11 {
            let c = CGPoint(x: CGFloat(x) * 4 + 2, y: CGFloat(y) * 4 + 2)
            if [a.mouse, b.mouse].contains(where: { c.x > $0.x - 8 && c.x < $0.x + 24 && c.y > $0.y - 8 && c.y < $0.y + 32 }) { continue }
            n += 1; if abs(Int(a.px[y * a.w + x]) - Int(b.px[y * a.w + x])) > 24 { off += 1 }
        } }
        return n >= 80 && off * 20 > n
    }
    /// Whether two are the same picture, apart from the pointer. A few specks don't count.
    static func same(_ a: Print, _ b: Print) -> Bool {
        guard a.w == b.w, a.px.count == b.px.count else { return false }; var off = 0
        for i in a.px.indices where abs(Int(a.px[i]) - Int(b.px[i])) > 24 {
            let x = CGFloat(i % a.w) * 4 + 2, y = CGFloat(i / a.w) * 4 + 2
            if [a.mouse, b.mouse].contains(where: { x > $0.x - 8 && x < $0.x + 24 && y > $0.y - 8 && y < $0.y + 32 }) { continue }
            off += 1; if off > 3 { return false }
        }
        return true
    }
    func toPicture(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }

    func toScreen(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: origin.x + x * scale, y: origin.y + y * scale) }

    /// A tiny grey picture, only for noticing whether the screen is still moving. It never leaves this function's caller.
    private func thumb(_ content: SCShareableContent) async -> [UInt8]? {
        guard let d = content.displays.first(where: { $0.displayID == aim() }) ?? content.displays.first else { return nil }
        let c = SCStreamConfiguration(); c.width = 64; c.height = 40; c.showsCursor = false
        guard let i = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, excludingApplications: content.applications.filter { $0.processID == getpid() }, exceptingWindows: []), configuration: c) else { return nil }
        var px = [UInt8](repeating: 0, count: 64 * 40)
        let ok = px.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0).map { $0.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 40)) } != nil }
        return ok ? px : nil
    }
    static func differ(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 255 }
        var sum = 0; for i in a.indices { sum += abs(Int(a[i]) - Int(b[i])) }
        return Double(sum) / Double(a.count)
    }
    /// For games and drawings: waits until the picture stops changing much, for a moment at most.
    func still(_ cap: Double = 0.6, stop: () -> Bool) async {
        if Back.here != nil { try? await Task.sleep(nanoseconds: 200_000_000); return }
        let end = Date().addingTimeInterval(cap), id = aim()
        if live.moved(id) != nil {
            try? await Task.sleep(nanoseconds: 120_000_000)
            while Date() < end, !stop(), let m = live.moved(id), Date().timeIntervalSince(m) < 0.12 { try? await Task.sleep(nanoseconds: 20_000_000) }
            return
        }
        #if TESTING
        if Screen.practice { try? await Task.sleep(nanoseconds: 200_000_000); return }
        #endif
        guard Screen.sight, let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), var a = await thumb(c) else { return }
        while Date() < end, !stop() {
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let b = await thumb(c) else { return }; if Screen.differ(a, b) < 1.5 { return }; a = b
        }
    }

    private static let quiet: Set<String> = ["AXGroup", "AXScrollArea", "AXSplitGroup", "AXWindow", "AXWebArea", "AXUnknown", "AXLayoutArea", "AXList", "AXOutline", "AXTable", "AXToolbar", "AXScrollBar", "AXSplitter", "AXColumn", "AXSheet", "AXMenu", "AXTabGroup"]
    private static let blanks: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXSwitch"]
    private static let frills: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"]
    private static let chromium: Set<String> = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser"]

    /// Reads the front window. Bounded in time, depth and number, and one hung answer ends it.
    /// `all` also lists what is scrolled out of sight, and leaves everything Eve remembers about the window alone.
    func scan(_ seconds: Double = 0.8, all: Bool = false) -> Look {
        gate.lock(); defer { gate.unlock() }
        #if TESTING
        if let fake { let l = fake(all); if !all { latest = l }; return l }
        #endif
        let kept = latest; defer { if all { latest = kept } }
        var l = Look()
        guard let app = Screen.frontApp else { l.problem = "No app is in front."; latest = l; return l }
        l.app = app.localizedName ?? "The app"; l.bundle = app.bundleIdentifier ?? ""; l.pid = app.processIdentifier
        if l.bundle == Native.asker { l.problem = "The Mac is asking the user something, and only they can answer it."; latest = l; return l }
        if app != .current, Safety.offLimits.contains(l.bundle) { l.problem = "\(l.app) is off limits to eve."; latest = l; return l }
        let root = AXUIElementCreateApplication(l.pid), began = Date(), end = began.addingTimeInterval(seconds)
        // Electron apps show their contents only when asked. Other apps ignore this.
        if woken[l.pid] == nil { woken[l.pid] = Date(); AX.hop(root, { AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) }) }
        var v: CFTypeRef?
        do { if try AX.ask({ AX.hop(root, { AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &v) }) }) {} } catch { l.problem = "\(l.app) isn't answering right now."; latest = l; return l }
        guard let win = Back.here.map({ $0.window() }) ?? (v.flatMap({ CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }) ?? AX.el(root, kAXMainWindowAttribute) ?? AX.kids(root, kAXWindowsAttribute, max: 1).first) else { aim(); latest = l; return l }
        l.window = true
        struct Spot { let e: AXUIElement, clip: CGRect, path: [Int], page: Bool }
        var queue = [Spot(e: win, clip: .infinite, path: [0], page: false)], i = 0, pageItems = 0
        // Open menus hang from the app, not from the window.
        for (n, k) in AX.kids(root, max: 40).enumerated() where AX.str(k, kAXRoleAttribute) == "AXMenu" { queue.append(Spot(e: k, clip: .infinite, path: [1, n], page: false)) }
        while i < queue.count {
            if i >= 2500 || l.items.count >= 400 || Date() > end { l.cut = true; break }
            let s = queue[i]; i += 1; let asked = Date()
            guard let f = AX.facts(s.e) else { if Date().timeIntervalSince(asked) > Double(AX.patience) * 0.8 { l.cut = true; break }; continue }
            var clip = s.clip, page = s.page
            if i == 1 { l.title = f.name; aim(f.frame); l.dialog = ["AXDialog", "AXSystemDialog"].contains(f.sub) || f.role == "AXSheet" }
            if f.role == "AXSheet" { l.dialog = true }
            if ["AXMenu", "AXPopover"].contains(f.role) { clip = .infinite }
            if f.role == "AXWebArea" { page = true; if !l.page { l.page = true; l.loading = AX.get(s.e, "AXLoaded") as? Bool == false } }
            let big = f.frame.map { $0.width > 2 && $0.height > 2 } ?? false, seen = f.frame.map { $0.intersection(clip) } ?? .null
            let away = big && (seen.isNull || seen.width < 2 || seen.height < 2)
            // Music gives the list of a record's songs the size and place of its first line. With that out of sight, all the others would seem to be too.
            let wrong = f.role == "AXList" && l.bundle == "com.apple.Music"
            if away, !all, !wrong { continue }          // scrolled out of sight, with everything in it
            // A spinner. One that shows how far along it is, like a song's progress bar, isn't a wait.
            if big, f.role == "AXBusyIndicator" || (f.role == "AXProgressIndicator" && f.number == nil && f.value.isEmpty) || f.role == "AXStaticText" && Look.waits(f.label) { l.busy = true }
            if big, !away, ["AXWindow", "AXScrollArea", "AXWebArea", "AXSheet"].contains(f.role) { clip = seen }
            var leaf = ["AXStaticText", "AXImage", "AXScrollBar"].contains(f.role)
            if big, !Screen.quiet.contains(f.role) {
                var name = Safety.textual.contains(f.role) && !f.secure ? f.name : f.label
                let press = Safety.pressable.contains(f.role)
                if name.isEmpty, press { name = Screen.inside(s.e).first ?? "" }
                if !name.isEmpty || Screen.blanks.contains(f.role) {
                    var t = Item(role: f.role, label: name, enabled: f.enabled, focused: f.focused, frame: away ? f.frame! : seen, frill: Screen.frills.contains(f.sub), page: page, path: s.path, el: s.e)
                    if Safety.textual.contains(f.role) || f.role == "AXPopUpButton" || f.role == "AXSlider" { t.value = f.value.isEmpty ? f.number.map(String.init) ?? "" : f.value }
                    if ["AXCheckBox", "AXRadioButton", "AXSwitch"].contains(f.role) { t.on = f.number == 1 }
                    if !t.frill, page { pageItems += 1 }
                    l.items.append(t)
                    if !name.isEmpty, press, !["AXPopUpButton", "AXMenuButton", "AXMenuItem"].contains(f.role) { leaf = true }      // its insides only repeat the label
                }
            }
            if leaf || s.path.count > 60 { continue }
            var kids = ["AXTable", "AXOutline"].contains(f.role) ? AX.kids(s.e, "AXVisibleRows") : []
            if kids.isEmpty { kids = AX.kids(s.e) }
            for (n, k) in kids.enumerated() { queue.append(Spot(e: k, clip: clip, path: s.path + [n], page: page)) }
        }
        l.items.sort { $0.path.lexicographicallyPrecedes($1.path) }
        // Text that only repeats the line before it.
        var last = ""; l.items = l.items.filter { let again = $0.role == "AXStaticText" && $0.label == last; last = $0.label; return !again }
        l.blankPage = pageItems == 0 && (l.page || Safety.isBrowser(l.bundle))
        // Chrome builds its page list only for helpers that ask this way. Asked once, only if the page is missing.
        if l.blankPage, Screen.chromium.contains(l.bundle) || l.bundle.hasPrefix("com.google.Chrome.app.") {
            if enhanced[l.pid] == nil { enhanced[l.pid] = Date(); AX.hop(root, { AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }) }
            if Date().timeIntervalSince(enhanced[l.pid]!) < 1.5 { l.loading = true }
        }
        // Electron apps take a moment to build their list the first time they are asked.
        if pageItems == 0, !l.loading, let w = woken[l.pid], Date().timeIntervalSince(w) < 1.5, Screen.electron(app) { l.loading = true }
        if all { return l }
        number(&l); latest = l; readAt = began; cost = Date().timeIntervalSince(began); whole = !l.cut || seconds >= 0.8; if cost > 0.4 { Log.add("slow window", cost) }; return l
    }
    static func electron(_ a: NSRunningApplication) -> Bool { a.bundleURL.map { FileManager.default.fileExists(atPath: $0.path + "/Contents/Frameworks/Electron Framework.framework") } ?? false }
    /// Brings something that is scrolled out of sight into view, by asking the app, and returns it as it then is. Nil unless exactly one thing has that label.
    func fetch(_ label: String, stop: () -> Bool) async -> Item? {
        guard case .one(let far) = Match.find(label, scan(1, all: true).items), !stop() else { return nil }
        #if TESTING
        if let fakeFetch { fakeFetch(far); if case .one(let i) = Match.find(label, scan().items) { return i }; return nil }
        #endif
        guard let e = far.el, AX.hop(e, { AXUIElementPerformAction(e, "AXScrollToVisible" as CFString) }) == .success else { return nil }
        touched = Date(); let end = Date().addingTimeInterval(0.6); var at: CGRect?
        while Date() < end, !stop() {        // until it is in view and has stopped sliding
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let i = scan().items.first(where: { $0.el.map { CFEqual($0, e) } ?? false }) else { continue }
            if i.frame == at { return i.label == far.label ? i : nil }; at = i.frame
        }
        return nil
    }
    #if TESTING
    var fakeDo: ((String, [String: Any]) throws -> String?)?
    var fakeMenus: [Native.Entry]?, fakeChose: ((Native.Entry) -> Void)?, fake: ((Bool) -> Look)?, fakeFetch: ((Item) -> Void)?, fakeClick: ((CGPoint, Item?) -> Void)?, fakePrint: (() -> Print?)?
    #endif
    /// The words inside a button that has no label of its own.
    static func inside(_ e: AXUIElement) -> [String] {
        var q = AX.kids(e, max: 6), i = 0, out: [String] = []
        while i < q.count, i < 12 { let k = q[i]; i += 1; if let f = AX.facts(k) { if !f.label.isEmpty { out.append(f.label) }; q += AX.kids(k, max: 6) } }
        return out
    }
    private func number(_ l: inout Look) {
        let present = Set(l.items.compactMap { $0.el.map(Key.init) })
        if ids.count > 6000 { ids = ids.filter { present.contains($0.key) } }
        let lost = latest.pid == l.pid ? latest.items.filter { $0.el.map { !present.contains(Key(e: $0)) } ?? false } : []
        let new = l.items.filter { $0.el.map { ids[Key(e: $0)] == nil } ?? false }
        for n in l.items.indices { guard let e = l.items[n].el else { continue }
            if let id = ids[Key(e: e)] { l.items[n].id = id; continue }
            let id = Screen.heir(l.items[n], lost: lost, new: new) ?? nextID
            if id == nextID { nextID += 1 }; ids[Key(e: e)] = id; l.items[n].id = id
        }
    }
    /// Pages often rebuild a button in place. It keeps its id only if there is no doubt it is the same one.
    static func heir(_ i: Item, lost: [Item], new: [Item]) -> Int? {
        func same(_ o: Item) -> Bool { !i.label.isEmpty && o.role == i.role && o.label == i.label }
        let was = lost.filter(same); guard was.count == 1, new.filter(same).count == 1, hypot(was[0].center.x - i.center.x, was[0].center.y - i.center.y) < 40 else { return nil }
        return was[0].id
    }

    /// How long the last full reading took, and when it was. Big apps such as Word can take most of a second.
    private(set) var cost = 0.0, readAt = Date.distantPast
    private(set) var touched = Date.distantPast
    /// False if the last reading ran out of time and may have missed things.
    private var whole = false
    private var slow: Bool { cost > 0.25 }
    /// The window as it is before an action. In slow apps the last reading is used again if nothing has moved or been pressed since.
    func before() -> Look {
        if slow, Date().timeIntervalSince(readAt) < 4, touched < readAt, Screen.lastUserInput < readAt, latest.problem == nil, whole, latest.pid == Screen.frontApp?.processIdentifier, let m = live.moved(Screen.home()), m < readAt { return latest }
        return scan()
    }
    /// What an action may be expected to do, which decides how patiently its effect is waited for.
    struct Pace {
        /// How long an action gets when nothing at all has been drawn since: long enough for a page from the internet, if it should lead to one.
        var idle = 0.7
        /// The next step waits for its own button anyway. Asked again each time, since that step may still be being written.
        var brisk: () -> Bool = { false }
        /// Where the thing waited for is, once it is there and ready to be used. Two looks in a row must agree.
        var spot: (Look) -> CGRect? = { _ in nil }
        /// How long the screen must have been the same, if more than usual.
        var need: (Look) -> Double = { _ in 0 }
        /// Nothing was moving before the action, so whatever moves now is its doing.
        var calm = false
        /// The job ends with opening a page, and that page is on its way. Nobody needs to watch it load.
        var leave: (Look) -> Bool = { _ in false }
    }
    /// Waits until the screen has stopped changing, and returns what it shows. `grace` is how long to give an action that hasn't shown any effect yet.
    /// A page or spinner that this action set going is given longer than `cap`.
    func settle(from before: Look?, grace: Double, cap: Double, pace: Pace = Pace(), until ok: (Look) -> Bool = { _ in true }, stop: () -> Bool) async -> Look {
        let began = Date(), start = before?.gist ?? "", known = Set(before?.items.map(\.label) ?? []); var last = "", since = began, spot: CGRect?
        try? await Task.sleep(nanoseconds: 30_000_000)
        // The old page, saying that a new one is on its way.
        func leaving(_ l: Look) -> Bool { l.loading && before?.loading == false && l.gist == start }
        // What had already been so before the action isn't its doing, as in a game on a web page.
        func working(_ l: Look) -> Bool { !pace.brisk() && (l.loading && before?.loading != true && !l.usable || leaving(l) || l.blankPage && before?.blankPage == false || l.busy && before?.busy != true) }
        // A page load may take a while. A spinner on its own gets less: some never stop.
        func limit(_ l: Look) -> Double { !working(l) ? cap : l.loading || l.blankPage ? max(cap, 4) : max(cap, 2) }
        // Some pages never say that they are done, or never keep still. One that has had new contents for a while is as good as done.
        func fresh(_ l: Look) -> Bool { before != nil && l.gist != start && !l.thin && !l.blankPage && l.items.lazy.filter { !$0.label.isEmpty && !known.contains($0.label) && !Look.waits($0.label) }.prefix(3).count == 3 }
        var freshAt: Date?
        func idle(_ took: Double) -> Bool { guard took >= pace.idle, let v = live.drawn(Screen.home()) else { return false }; return Date().timeIntervalSince(v) >= 0.25 }
        var turned = before == nil          // on a different page than before, which may still be filling in
        // In slow apps the live view tells when things are still, so the window is read once instead of over and over.
        if slow, latest.pid == Screen.frontApp?.processIdentifier {
            let id = Screen.home()
            while !stop(), let moved = live.moved(id) {
                let now = Date(), took = now.timeIntervalSince(began)
                if took > min(cap, 0.6), now.timeIntervalSince(moved) < 0.15 { break }        // something keeps moving, such as a video: compare the text instead
                if took < cap, now.timeIntervalSince(moved) < 0.15 || (moved < began && took < min(grace, 0.45)) { try? await Task.sleep(nanoseconds: 25_000_000); continue }
                let l = scan(); if took > limit(l) || stop() || l.problem == nil && !l.dialog && pace.leave(l) { return l }
                if l.gist == start, took < grace, !idle(took) { break }        // nothing yet, and it should lead somewhere
                if (ok(l) || (l.problem != nil && l.pid != 0)) && !l.loading && !working(l) { return l }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        while true {
            let l = scan(), m = l.gist, now = Date(), took = now.timeIntervalSince(began)
            if m != last { last = m; since = now }
            let quiet = now.timeIntervalSince(since), new = fresh(l), full = new && quiet >= (l.loading ? 0.9 : 0.6), more = working(l) && !full, brisk = pace.brisk()
            if stop() || took > limit(l) || l.problem == nil && !l.dialog && pace.leave(l) { return l }
            if !new { freshAt = nil } else if freshAt == nil { freshAt = now }
            if let f = freshAt, now.timeIntervalSince(f) >= 1, !l.loading, ok(l), quiet < 0.6 { return l }
            // What was waited for is there and stays where it is: the rest of the page doesn't matter.
            let s = l.problem == nil && ok(l) ? pace.spot(l) : nil
            if let s, let was = spot, abs(s.midX - was.midX) < 2, abs(s.midY - was.midY) < 2 { return l }; spot = s
            // Pages fill in bit by bit, so a new one gets a little longer, above all when nearly empty.
            if let b = before, l.loading || Look.still(l.title) != Look.still(b.title) || l.thin && !b.thin { turned = true }
            let drawn = live.drawn(Screen.home()).map { now.timeIntervalSince($0) } ?? 9
            let need = max(pace.need(l), !l.page || brisk || !turned ? 0.1 : l.thin ? (pace.calm && drawn < 0.25 ? 0.9 : 0.5) : 0.2)
            if ok(l) || (l.problem != nil && l.pid != 0), !l.loading || full || l.usable && quiet >= 0.5, !more, quiet >= need {
                // Something has begun to move since the action, and hasn't stopped: it is being worked on.
                if m != start || took >= (pace.calm && drawn < 0.25 && pace.idle > 0.7 ? grace + 0.6 : grace) { return l }
                // Nothing to read has changed, but the picture has, as when a video starts. A page is drawn a moment before it can be read.
                if took >= 0.45, let v = live.moved(Screen.home()), v > began, now.timeIntervalSince(v) >= 0.25 || took >= (pace.calm ? 0.85 : grace) { return l }
                // Not a dot has been drawn for a while, not even a spinner: nothing is on its way.
                if idle(took) { return l }
            }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
    }

    /// The next list is given in full, so that nothing has to be read again.
    func relist() { gate.lock(); shown = nil; gate.unlock() }
    /// Turns a look into text: only what changed if that is shorter, otherwise a list.
    func describe(_ l: Look, request r: Int, full: Bool = false, find: String = "") -> String {
        gate.lock(); defer { gate.unlock() }
        if r != request { request = r; shown = nil }
        if let p = l.problem { shown = nil; return p }
        let head = "Front: \(l.app)" + (l.title.isEmpty ? "" : ", \"\(Safety.short(l.title, 70))\"") + (l.dialog ? " (a dialog is open)" : "") + (l.loading ? " (still loading)" : "")
        if !l.window { return head + ". No window can be read." }
        func line(_ i: Item) -> String { told[i.id] = i.label; kept[i.id] = l.items.filter { $0.label == i.label }.count == 1 ? (i.role, Look.still(l.title)) : nil; return "\(i.id) \(i.body) \(Int((i.center.x - origin.x) / scale)),\(Int((i.center.y - origin.y) / scale))" }
        if !find.isEmpty {
            let w = Match.plain(find), h = l.items.filter { Match.plain($0.label + " " + $0.value).contains(w) }
            return head + (h.isEmpty ? "\nNothing here says \"\(find)\"." : "\n" + h.prefix(40).map(line).joined(separator: "\n"))
        }
        defer { shown = l }
        if !full, let o = shown, o.pid == l.pid {
            let c = Look.changes(o.items, l.items), n = c.new.count + c.changed.count
            if n + c.gone.count == 0, c.moved == 0 { return head + "\nSame as before." }
            if n <= 30, n + c.gone.count <= max(6, l.items.count / 2) {
                var out = [head]
                if !c.new.isEmpty { out.append("New:\n" + c.new.map(line).joined(separator: "\n")) }
                if !c.changed.isEmpty { out.append("Changed:\n" + c.changed.map(line).joined(separator: "\n")) }
                if !c.gone.isEmpty { out.append("Gone: " + c.gone.prefix(40).map(String.init).joined(separator: " ")) }
                out.append(c.moved > 0 ? "\(c.moved) others moved: use ids, not old x,y." : "Other ids still work."); return out.joined(separator: "\n")
            }
        }
        let some = full ? l.items : l.items.filter { !$0.frill }, picked = Look.pick(some, lines: full ? 180 : 70)
        var size = 0, lines: [String] = []; for i in picked { let t = line(i); size += t.count; if size > (full ? 9000 : 4000) { break }; lines.append(t) }
        return head + "\nid kind \"label\" x,y\n" + lines.joined(separator: "\n") + (lines.count < some.count || l.cut ? "\n(More not listed. read_screen lists more, or finds words.)" : "")
    }

    /// The thing an id stands for, as it is now. Fails clearly if it is gone or has turned into something else.
    /// Pretend screens in tests have no keyboard.
    var canFocus: Bool {
        #if TESTING
        return fake == nil
        #else
        return true
        #endif
    }
    func item(_ id: Int) throws -> Item {
        gate.lock(); defer { gate.unlock() }
        var l = scan()
        if !l.items.contains(where: { $0.id == id }), let e = ids.first(where: { $0.value == id })?.key.e, AX.frame(e) != nil {
            AX.hop(e, { AXUIElementPerformAction(e, "AXScrollToVisible" as CFString) }); usleep(80_000); l = scan()       // still there, but scrolled away
        }
        if let p = l.problem { throw Fail(p) }
        // Rebuilt in place: the same page, and the only thing there with that name, then and now.
        if let was = told[id], !was.isEmpty, let k = kept[id], k.title == Look.still(l.title), l.items.first(where: { $0.id == id })?.label != was, Safety.acts(was, role: k.role, bundle: l.bundle).isEmpty, !Tools.commits(was) {
            let h = l.items.filter { $0.label == was }; if h.count == 1, h[0].role == k.role, h[0].enabled { return h[0] }
        }
        guard let i = l.items.first(where: { $0.id == id }) else { throw Fail("Id \(id) is gone.", look: true) }
        if let was = told[id], was != i.label { throw Fail("Id \(id) was \"\(Safety.short(was))\" and now says \"\(Safety.short(i.label))\".", look: true) }
        return i
    }
    /// Links that go to the same place are the same thing, like a video's picture and its title.
    static func sameLink(_ h: [Item]) -> Bool {
        let u = h.map { $0.role == "AXLink" ? $0.el.flatMap { AX.get($0, "AXURL") as? URL }?.absoluteString : nil }
        return u[0] != nil && u.allSatisfy { $0 == u[0] }
    }

    /// The nearest useful label at a point, and the app that owns it.
    func under(_ p: CGPoint) throws -> (label: String, bundle: String, role: String) {
        guard let e = try AX.at(p) else { return ("", Screen.frontApp?.bundleIdentifier ?? "", "") }
        return try name(e)
    }
    /// The same for one element. `insides` adds the words inside it, as a click at a point would have found them.
    func name(_ start: AXUIElement, insides: Bool = false) throws -> (label: String, bundle: String, role: String) {
        var e = start, role = "", parts: [String] = []
        for n in 0..<4 {
            guard let f = AX.facts(e) else { if n == 0 { throw Fail("That can't be read any more.", look: true) }; break }
            if n == 0 { role = f.role; if insides, !Safety.textual.contains(role) { parts = Screen.inside(e).map { Safety.short($0) } } }
            if ["AXWindow", "AXWebArea", "AXApplication", "AXScrollArea"].contains(f.role) { break }
            if !f.label.isEmpty && f.role != "AXTextArea" { n == 0 ? parts.insert(Safety.short(f.label), at: 0) : parts.append(Safety.short(f.label)) }
            if ["AXButton", "AXLink", "AXMenuItem", "AXPopUpButton", "AXCheckBox"].contains(f.role) { break }
            guard let up = f.parent else { break }
            e = up
        }
        return (parts.first(where: Safety.riskyButton) ?? parts.first ?? "", AX.bundle(start), role)
    }

    /// True if the element can be pressed directly, with no mouse. Menus are left out: they hold up the answer until they close.
    static func pressable(_ i: Item) -> Bool {
        guard let e = i.el, i.enabled, ["AXButton", "AXCheckBox", "AXRadioButton", "AXSwitch", "AXLink", "AXMenuItem", "AXDisclosureTriangle"].contains(i.role) else { return false }
        var n: CFArray?; return AX.hop(e, { AXUIElementCopyActionNames(e, &n) }) == .success && (n as? [String])?.contains(kAXPressAction) == true
    }
    /// False only if the press certainly didn't happen. A slow answer usually means it opened something, so it is never repeated.
    /// Never one of eve's own buttons: a question is for the user to answer.
    func press(_ e: AXUIElement) -> Bool { if !Screen.practising, AX.pid(e) == getpid() { return false }; touched = Date(); let r = AX.hop(e, { AXUIElementPerformAction(e, kAXPressAction as CFString) }); return r == .success || r == .cannotComplete }

    /// The middle of the front window, for scrolling.
    func middle() -> CGPoint {
        let w = Screen.frontApp.flatMap { AX.el(AXUIElementCreateApplication($0.processIdentifier), kAXFocusedWindowAttribute) }.flatMap(AX.frame) ?? CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: w.midX, y: w.midY)
    }
    /// Hands control to the user while they use the mouse or keyboard.
    func waitForUser(_ cancelled: () -> Bool) async {
        while !cancelled(), Date().timeIntervalSince(Screen.lastUserInput) < 0.8 { try? await Task.sleep(nanoseconds: 40_000_000) }
    }

    private func post(_ e: CGEvent?) {
        if Back.bars() { return }
        touched = Date()
        #if TESTING
        if Screen.practice { if let e { PracticeRun.deliver(e) }; return }
        #endif
        e?.setIntegerValueField(.eventSourceUserData, value: ourMark); e?.post(tap: .cghidEventTap) }
    func move(to p: CGPoint) {
        let s = CGEvent(source: nil)?.location ?? p
        for i in 1...6 {
            let t = CGFloat(i) / 6, k = t * t * (3 - 2 * t)
            post(CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: s.x + (p.x - s.x) * k, y: s.y + (p.y - s.y) * k), mouseButton: .left))
            usleep(7_000)
        }
    }
    func click(_ p: CGPoint, right: Bool, count: Int) {
        for n in 1...max(1, min(count, 3)) {
            for t in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
                let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: right ? .right : .left)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n)); post(e)
                usleep(t == .leftMouseDown || t == .rightMouseDown ? 40_000 : 10_000)       // games miss a press shorter than a frame
            }
        }
    }
    func drag(_ a: CGPoint, _ b: CGPoint) {
        move(to: a)
        post(CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: a, mouseButton: .left))
        for i in 1...20 {
            let t = CGFloat(i) / 20
            post(CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), mouseButton: .left)); usleep(12_000)
        }
        post(CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: b, mouseButton: .left))
    }
    func scroll(_ p: CGPoint, dx: Int, dy: Int) {
        move(to: p)
        for _ in 0..<5 { post(CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(dy / 5), wheel2: Int32(dx / 5), wheel3: 0)); usleep(12_000) }
    }
    func type(_ s: String, stop: () -> Bool) {
        // Asking the app where the keyboard is takes time, so it is done every few letters.
        var asked = Date.distantPast
        for ch in s {
            if Date().timeIntervalSince(asked) > 0.02 { if stop() { return }; asked = Date() }
            var u = Array(String(ch).utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                e?.flags = []; e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u); post(e)
            }
            usleep(3_000)
        }
    }
    /// Every key that can be pressed as it is, on the keyboard layout in use, by its name.
    static var keys: [String: Int] { Layout.now.names }
    /// How to press a key for a shortcut, or nil if this keyboard hasn't got it.
    static func stroke(_ key: String, _ mods: Set<String>) -> Layout.Key? { Layout.now.stroke(key, mods) }
    /// Why a key can't be pressed, for whoever asked.
    static func missing(_ key: String) -> String { key.count == 1 ? "This keyboard has no \"\(key)\" key for that shortcut. Use a menu or a button instead." : "Unknown key." }
    func press(_ key: String, _ mods: Set<String>) {
        guard let k = Screen.stroke(key, mods) else { return }
        var f: CGEventFlags = []
        if mods.contains("cmd") { f.insert(.maskCommand) }; if mods.contains("shift") || k.shift { f.insert(.maskShift) }
        if mods.contains("alt") { f.insert(.maskAlternate) }; if mods.contains("ctrl") { f.insert(.maskControl) }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(k.code), keyDown: down); e?.flags = f; post(e); usleep(down ? 35_000 : 5_000) }
    }
}

/// Where each letter and sign is on the keyboard layout in use. The numbers macOS gives to keys are places on an American keyboard: the place of A there is Q on a French one, and Command-Q quits the app.
struct Layout {
    struct Key: Equatable { var code: Int, shift = false }
    /// The same place on every keyboard.
    static let fixed: [String: Int] = [
        "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "escape": kVK_Escape, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow, "home": kVK_Home, "end": kVK_End,
        "pageup": kVK_PageUp, "pagedown": kVK_PageDown]
    private static let american: [String: Int] = ["a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
        "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
        "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z, "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6,
        "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash]
    private static let pad = [kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9]

    let id: String
    /// What the keys give by themselves, and with Command held: a Russian or Arabic keyboard gives Latin letters then.
    private let plain: [String: Key], cmd: [String: Key]
    let names: [String: Int]

    /// `spare`: where to look for what this layout can't type at all.
    init(_ s: TISInputSource, spare: TISInputSource? = nil) {
        id = Layout.id(s); var p = Layout.read(s, 0), c = Layout.read(s, UInt32(cmdKey >> 8))
        if let spare { p.merge(Layout.read(spare, 0)) { a, _ in a }; c.merge(Layout.read(spare, UInt32(cmdKey >> 8))) { a, _ in a } }
        if p.isEmpty, c.isEmpty { p = Layout.american.mapValues { Key(code: $0) } }        // nothing can be read: as it always was
        plain = p; cmd = c; var n = Layout.fixed
        for k in Layout.american.keys { if let x = c[k] ?? p[k], !x.shift { n[k] = x.code } }
        names = n
    }
    private static func prop(_ s: TISInputSource, _ k: CFString) -> AnyObject? { TISGetInputSourceProperty(s, k).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() } }
    static func id(_ s: TISInputSource) -> String { prop(s, kTISPropertyInputSourceID) as? String ?? "" }
    private static func read(_ s: TISInputSource, _ held: UInt32) -> [String: Key] {
        guard let d = prop(s, kTISPropertyUnicodeKeyLayoutData) as? Data else { return [:] }; let kind = UInt32(LMGetKbdType())
        return d.withUnsafeBytes { b in
            guard let l = b.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return [:] }; var o: [String: Key] = [:]
            for shift in [false, true] { for k in 0..<128 where !(65...92).contains(k) {        // the number pad is only for numbers that are nowhere else
                var dead: UInt32 = 0, n = 0, u = [UniChar](repeating: 0, count: 4)
                guard UCKeyTranslate(l, UInt16(k), UInt16(kUCKeyActionDown), held | (shift ? UInt32(shiftKey >> 8) : 0), kind, OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &u) == noErr, n == 1 else { continue }
                let c = String(utf16CodeUnits: u, count: 1); guard american[c] != nil, o[c] == nil else { continue }
                // Shift with a number is another shortcut, and Command-Shift-3 takes a picture of the screen. The number pad has the bare number.
                if shift, let v = Int(c) { o[c] = Key(code: pad[v]) } else { o[c] = Key(code: k, shift: shift) }
            } }
            return o
        }
    }
    func stroke(_ k: String, _ mods: Set<String>) -> Key? {
        if let c = Layout.fixed[k] { return Key(code: c) }
        let on = mods.contains("cmd"); guard let x = on ? cmd[k] ?? plain[k] : plain[k] ?? cmd[k] else { return nil }
        return x.shift && on && [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].contains(x.code) ? nil : x
    }

    private static var kept: Layout?
    #if TESTING
    static var pretend: Layout?
    #endif
    /// Asked for at every key, since the user can change the layout at any time. The tables are only made again when it has. macOS answers this on the main thread only.
    static var now: Layout {
        #if TESTING
        if let pretend { return pretend }
        #endif
        return AX.hop {
            guard let s = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else { return Layout() }
            if let k = kept, k.id == id(s) { return k }
            let latin = prop(s, kTISPropertyInputSourceIsASCIICapable) as? Bool ?? true
            let l = Layout(s, spare: latin ? nil : TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()); kept = l; return l
        }
    }
    private init() { id = ""; plain = Layout.american.mapValues { Key(code: $0) }; cmd = plain; names = Layout.fixed.merging(Layout.american) { a, _ in a } }
}

/// `look` adds what is on screen now, so the model can carry on without asking.
/// `missing`: the thing simply isn't there, and nothing was done. `soft`: a wait that ended without what it waited for, which is news rather than a fault. `picture`: Claude needs a fresh picture. `did`: the plan was cut short on purpose, with nothing gone wrong.
struct Fail: LocalizedError { let m: String, look: Bool, missing: Bool, soft: Bool, picture: Bool, did: Bool; init(_ m: String, look: Bool = false, missing: Bool = false, soft: Bool = false, picture: Bool = false, did: Bool = false) { self.m = m; self.look = look; self.missing = missing; self.soft = soft; self.picture = picture; self.did = did }; var errorDescription: String? { m } }
