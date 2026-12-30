import AppKit
import Carbon.HIToolbox

/// Turns what the user does into steps. It only hears of things through the functions here, so it can be checked without a screen.
/// Anything secret becomes a gap: "the user does this part".
final class Lesson {
    typealias Step = Taught.Step
    /// What was clicked, or has the keyboard.
    struct Spot {
        var label = "", role = "", bundle = "", app = "", title = "", value = "", secure = false, page = false
        var x = 0.0, y = 0.0, box = 0           // `box` is a new number for every text box
        var path: [String] = []                 // the way through the menu bar
        var text: Bool { Safety.textual.contains(role) }
        /// The browser's own address bar.
        var address: Bool { text && !page && Safety.isBrowser(bundle) }
    }
    private struct Draft { var spot: Spot, text = "", clean = true, clear = false, last = "", blank = true, late = false, blind = false, wiped = false }
    private(set) var steps: [Step] = [], tooLong = false
    private var draft: Draft?, here = "", pasted = -1
    /// Web pages. `nav`: where the steps began that only lead to another page, such as typing its address. The address itself takes their place.
    private var url: String?, anchored = false, nav: Int?
    /// Whether web addresses open in this browser. If not, the steps stay as they were done.
    var home: (String) -> Bool = { _ in true }

    /// Parts of the Mac that only lead to an app. The app that opens is what counts.
    private static let doors: Set<String> = ["com.apple.dock", "com.apple.Spotlight", "com.apple.loginwindow", "com.apple.launchpad.launcher", "com.apple.WindowManager", "com.apple.notificationcenterui"]
    private static func off(_ b: String) -> Bool { Safety.offLimits.contains(b) && b != "local.eve.app" }

    private func add(_ s: Step) { if steps.count >= 200 { tooLong = true } else { steps.append(s) } }
    private func gap(_ what: String) {
        nav = nil
        if let l = steps.last, l.kind == "gap" { if !l.name.contains(what) { steps[steps.count - 1].name += ", then " + what }; return }
        add(Step(kind: "gap", name: what))
    }
    /// The app a step belongs to, and the page it starts from.
    private func enter(_ s: Spot) {
        if s.bundle != here { here = s.bundle; anchored = false; nav = nil; if !s.app.isEmpty { add(Step(kind: "app", name: s.app, app: s.bundle)) } }
        if s.page, !anchored, Safety.isBrowser(s.bundle), home(s.bundle) { anchored = true; if let url { add(Step(kind: "url", name: url, app: s.bundle)) } }
    }
    func app(_ name: String, _ bundle: String) {
        guard !Lesson.doors.contains(bundle), bundle != "local.eve.app" else { return }
        flush(); if Lesson.off(bundle) { here = ""; gap("do the part in \(name.isEmpty ? "that app" : name)"); return }
        enter(Spot(bundle: bundle, app: name))
    }
    /// A password box took the keyboard.
    func secret() { draft = nil; gap("type your password") }
    /// The keyboard is private although this is an ordinary box, so what is typed can't be seen.
    func unseen(_ s: Spot) { draft = nil; if Lesson.off(s.bundle) { return }; enter(s); gap("type there") }

    func click(_ s: Spot, count: Int = 1, right: Bool = false, held: Bool = false) {
        flush(); guard !Lesson.doors.contains(s.bundle), s.bundle != "local.eve.app" else { return }
        if Lesson.off(s.bundle) { gap("do the part in \(s.app.isEmpty ? "that window" : s.app)"); return }
        if s.role == "AXMenuBarItem" { return }           // the choice in the menu is the step
        enter(s)
        if s.secure { gap("type your password"); return }
        let label = Secret.label(s.label)
        pasteLeft = false
        if Lesson.pastes(s.path.last ?? (["AXMenuItem", "AXButton"].contains(s.role) ? s.label : "")) { draft = nil; pasteLeft = true; gap("paste there"); return }
        if held { gap("click \(label.isEmpty ? "there" : "\"\(Safety.short(label, 40))\"") the way you showed me"); return }
        // Signing in belongs to the password before it.
        if steps.last?.kind == "gap", Safety.acts(label, role: s.role, bundle: s.bundle).contains(.signIn) { return }
        if !s.path.isEmpty { add(Step(kind: "menu", app: s.bundle, path: s.path)); return }
        if count > 1, let l = steps.last, l.kind == "click", l.app == s.bundle, l.label == label, l.role == s.role { steps[steps.count - 1].count = min(count, 3); return }
        if Safety.isBrowser(s.bundle) { if s.page { nav = nil } else if nav == nil { nav = steps.count } }
        add(Step(kind: "click", label: label, role: s.role, app: s.bundle, x: s.x, y: s.y, right: right))
    }
    /// Pasted from a menu: what was copied may be private, and is something else next time.
    static func pastes(_ s: String) -> Bool { Match.plain(s).split(separator: " ").first == "paste" }
    private var pasteLeft = false
    /// The mouse was dragged from the last click.
    func dragged() {
        guard let l = steps.last, l.kind == "click" else { return }
        steps.removeLast(); if Safety.textual.contains(l.role) || l.label.isEmpty { return }        // choosing words, or moving a window
        gap("drag \"\(Safety.short(l.label, 40))\"")
    }

    private static let moves: Set<String> = ["left", "right", "home", "end", "pageup", "pagedown", "forwarddelete"]
    private static let ignored: Set<String> = ["cmd+tab", "shift+cmd+tab", "cmd+space", "cmd+`", "ctrl+alt+j"]
    private static let going: Set<String> = Set(["cmd+t", "cmd+n", "cmd+l", "ctrl+tab", "ctrl+shift+tab", "shift+cmd+t"] + (1...9).map { "cmd+\($0)" })
    /// `text` is what the key writes. `hidden`: the Mac is keeping the keyboard private. `late`: too slow to be sure which box it was for.
    func key(_ k: String, _ mods: Set<String> = [], text: String = "", _ s: Spot, hidden: Bool = false, late: Bool = false) {
        let combo = (["ctrl", "alt", "shift", "cmd"].filter(mods.contains) + [k]).joined(separator: "+")
        guard !Lesson.doors.contains(s.bundle), s.bundle != "local.eve.app", !Lesson.ignored.contains(combo) else { return }
        if hidden || s.secure { draft = nil; gap("type your password"); return }
        if Lesson.off(s.bundle) { flush(); gap("do the part in \(s.app.isEmpty ? "that window" : s.app)"); return }
        if pasteLeft, s.text { pasted = s.box; pasteLeft = false }
        if let d = draft, d.spot.box != s.box || d.spot.bundle != s.bundle { flush() }
        let command = mods.contains("cmd") || mods.contains("ctrl")
        if !command, !text.isEmpty, text.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }) {
            if s.box == pasted, s.box != 0 { return }
            if draft == nil { draft = Draft(spot: s, blank: s.value.isEmpty || s.value == text, blind: !s.text) }
            draft!.text += text; if late { draft!.late = true }; return
        }
        if s.text, !command {
            if k == "delete" { if draft == nil { draft = Draft(spot: s, clean: false, blank: false) } else if draft!.text.isEmpty { if draft!.clear { draft!.wiped = true } else { draft!.clean = false } } else { draft!.text.removeLast() }; return }
            if draft != nil, Lesson.moves.contains(k) || ["up", "down"].contains(k) && s.role == "AXTextArea" { draft!.clean = false; return }
        }
        if s.text, command {
            if combo == "cmd+a" { draft = Draft(spot: s, clear: true, blank: false); return }
            if ["cmd+z", "cmd+x", "shift+cmd+z", "cmd+y"].contains(combo), draft != nil { draft!.clean = false; return }
        }
        if combo.hasSuffix("cmd+v") {
            // What was copied may be private, and is something else next time.
            if s.address { draft = nil; enter(s); if nav == nil { nav = steps.count }; return }
            draft = nil; pasted = s.box; enter(s); gap("paste into " + (Secret.label(s.label).isEmpty ? "the same place" : "\"\(Safety.short(Secret.label(s.label), 40))\"")); return
        }
        flush(); guard Screen.keys[k] != nil else { return }
        if ["return", "tab"].contains(combo), steps.last?.kind == "gap" { return }          // ends what the user typed themselves
        enter(s)
        if Safety.isBrowser(s.bundle) { if Lesson.going.contains(combo) { if nav == nil { nav = steps.count } } else if !s.address { nav = nil } }
        if let l = steps.last, l.kind == "key", l.name == combo, l.app == s.bundle { steps[steps.count - 1].count += 1; return }
        add(Step(kind: "key", name: combo, role: s.role, app: s.bundle))
    }
    /// What the box says now.
    func value(_ v: String, box: Int) { if draft?.spot.box == box, !v.isEmpty { draft!.last = v } }

    /// The page in front. If the user went there by its address, a tab or a bookmark, the address is the step.
    func page(_ raw: String, in b: String) {
        guard let u = Secret.address(raw), u != url else { return }; url = u
        guard b == here, home(b), let n = nav else { return }
        draft = nil; steps.removeSubrange(min(n, steps.count)...); add(Step(kind: "url", name: u, app: b)); anchored = true; nav = nil
    }

    private static func squeeze(_ s: String) -> String { s.filter { !$0.isWhitespace } }
    /// Ends the typing so far.
    private func flush() {
        guard let d = draft else { return }; draft = nil; let s = d.spot, name = Secret.label(s.label)
        if d.blind {        // no box to be seen: a key or two is a shortcut, more could be anything
            enter(s); if d.text.count > 2 || d.late { gap("type there"); return }
            for c in d.text { let k = c == " " ? "space" : String(c).lowercased(); if Screen.keys[k] != nil { add(Step(kind: "key", name: k, role: s.role, app: s.bundle)) } }; return
        }
        func yours(_ w: String) { enter(s); if steps.last.map({ $0.kind == "click" && Safety.textual.contains($0.role) && $0.app == s.bundle }) == true { steps.removeLast() }; gap(w) }
        let fill = "fill in " + (name.isEmpty ? "the text" : "\"\(Safety.short(name, 40))\"")
        if !d.last.isEmpty, d.last.allSatisfy({ "•●∙*⁎".contains($0) }) { yours("type your password"); return }
        var text = d.text, clear = d.clear
        if d.late { yours(fill); return }
        if !d.clean {
            // Only what was all typed here is kept. Words that were already in the box, or pasted, may be private.
            guard d.blank, s.role != "AXTextArea", !d.last.isEmpty, d.last.count <= 1000, !d.last.contains(where: \.isNewline) else { if d.text.isEmpty, d.last.isEmpty { return }; yours(fill); return }
            text = d.last; clear = true
        }
        if text.isEmpty { if clear { enter(s); for k in d.wiped ? ["cmd+a", "delete"] : ["cmd+a"] { add(Step(kind: "key", name: k, role: s.role, app: s.bundle)) } }; return }
        // A command line shows what is typed, unless it is asking for a password.
        if Shell.line(s.bundle, focus: s.label), !Lesson.squeeze(d.last).contains(Lesson.squeeze(text.count > 1 ? String(text.dropLast()) : text)) { yours("type that yourself"); return }
        if let w = Secret.why(text, label: s.label, title: s.title, bundle: s.bundle) { yours(w); return }
        enter(s); if s.page { nav = nil } else if s.address, nav == nil { nav = steps.count }
        // Typing finds its own box, so the click into it isn't needed.
        if !name.isEmpty, let l = steps.last, l.kind == "click", l.label == name, l.role == s.role, l.app == s.bundle { steps.removeLast(); if let n = nav, n > steps.count { nav = steps.count } }
        add(Step(kind: "type", label: name, role: s.role, app: s.bundle, text: text, x: s.x, y: s.y, clear: clear, blank: d.blank))
    }

    /// Everything that was shown, once more without what only looks harmless in pieces: a card number or a code spread over several boxes.
    func finish() -> [Step] {
        flush(); var hide: Set<Int> = [], out: [Step] = []
        let typed = steps.indices.filter { steps[$0].kind == "type" }
        func digits(_ i: Int) -> Bool { steps[i].text.contains(where: \.isNumber) }
        for (n, _) in typed.enumerated() { var all = ""; for m in stride(from: n, through: max(0, n - 18), by: -1) { all = steps[typed[m]].text + all; if Safety.hasCardNumber(all) { for x in typed[m...n] where digits(x) { hide.insert(x) } } } }
        var run: [Int] = []
        func close() { if run.reduce(0, { $0 + steps[$1].text.count }) >= 4, let a = run.first, let b = run.last { hide.formUnion(a...b) }; run = [] }
        for i in steps.indices {
            let s = steps[i]
            if s.kind == "type", s.text.count <= 2, s.text.allSatisfy(\.isNumber), !Safety.undoable.contains(s.app) { run.append(i) } else if !(s.kind == "click" && Safety.textual.contains(s.role) || s.kind == "key" && s.name == "tab") { close() }
        }
        close()
        for i in steps.indices {
            if hide.contains(i) { if out.last?.kind != "gap" { out.append(Step(kind: "gap", name: "type the numbers yourself")) }; continue }
            // A place with no name, clicked only to type in a box that has one.
            if steps[i].kind == "click", steps[i].label.isEmpty, i + 1 < steps.count, steps[i + 1].kind == "type", !steps[i + 1].label.isEmpty { continue }
            if steps[i].kind == "gap", out.last?.kind == "gap" { out[out.count - 1].name += ", then " + steps[i].name; continue }
            out.append(steps[i])
        }
        return out
    }
}

/// Looks at what the user does and tells the lesson. It exists only between "watch me" and "done".
final class Eyes {
    let lesson = Lesson()
    /// The last time the user did anything.
    private(set) var stirred = Date(), acted = false
    private let screen: Screen, q = DispatchQueue(label: "watching", qos: .userInitiated)
    private var monitors: [Any] = [], seer: NSObjectProtocol?, timer: Timer?
    private var box: AXUIElement?, spot = Lesson.Spot(), boxes = 0, down = CGPoint.zero, area: (el: AXUIElement, title: String, pid: pid_t)?
    init(_ s: Screen) { screen = s }

    func start() {
        #if TESTING
        if Screen.practice || CommandLine.arguments.contains("--test") { return }        // checks never look at what the user is really doing
        #endif
        let home = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.example.com")!).flatMap { Bundle(url: $0)?.bundleIdentifier }
        lesson.home = { $0 == home }; q.async { _ = self.screen.scan(); self.glance(false) }        // some apps only say what is on screen once they have been asked
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .keyDown]) { [weak self] e in self?.saw(e) }].compactMap { $0 }
        seer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let s = self, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a != .current else { return }
            s.q.async { s.lesson.app(Eyes.name(a), a.bundleIdentifier ?? ""); _ = s.screen.scan(); s.glance(false) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in guard let s = self else { return }; let hidden = IsSecureEventInputEnabled(); s.q.async { s.glance(hidden) } }
    }
    func stop(_ then: @escaping ([Lesson.Step]) -> Void) {
        monitors.forEach(NSEvent.removeMonitor); monitors = []; timer?.invalidate(); timer = nil
        if let s = seer { NSWorkspace.shared.notificationCenter.removeObserver(s); seer = nil }
        q.async { let s = self.lesson.finish(); DispatchQueue.main.async { then(s) } }
    }

    private static func name(_ a: NSRunningApplication) -> String { a.activationPolicy == .regular ? a.bundleURL?.deletingPathExtension().lastPathComponent ?? a.localizedName ?? "" : "" }
    private static var codes: [Int: String] { var o: [Int: String] = [76: "return"]; for (k, v) in Screen.keys where k != "enter" { o[v] = k }; return o }        // asked each time: the layout can change
    private func saw(_ e: NSEvent) {
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ourMark { return }
        let at = Date(), hidden = IsSecureEventInputEnabled(), f = e.modifierFlags; stirred = at; acted = true
        var mods: Set<String> = []; for (n, m) in [("cmd", NSEvent.ModifierFlags.command), ("alt", .option), ("ctrl", .control), ("shift", .shift)] where f.contains(m) { mods.insert(n) }
        if e.type == .keyDown {
            let k = Eyes.codes[Int(e.keyCode)] ?? "", t = e.characters ?? ""
            q.async { self.pressed(k, mods, t, hidden, at) }
        } else {
            guard let p = e.cgEvent?.location else { return }; let type = e.type, n = e.clickCount
            q.async {
                if type == .leftMouseUp { if hypot(p.x - self.down.x, p.y - self.down.y) > 14 { self.lesson.dragged() }; return }
                self.down = p; self.box = nil; guard let s = self.look(p) else { return }
                self.lesson.click(s, count: n, right: type == .rightMouseDown || mods == ["ctrl"], held: !mods.isEmpty && mods != ["ctrl"])
            }
        }
    }
    private func pressed(_ k: String, _ mods: Set<String>, _ t: String, _ hidden: Bool, _ at: Date) {
        let late = Date().timeIntervalSince(at) > 0.7
        guard let f = AX.focused() else { box = nil; let a = Screen.frontApp; lesson.key(k, mods, text: t, .init(bundle: a?.bundleIdentifier ?? "", app: a.map(Eyes.name) ?? ""), hidden: hidden, late: late); return }
        if box.map({ !CFEqual($0, f) }) ?? true { box = f; boxes += 1; spot = facts(f, AX.facts(f)); spot.box = boxes }
        if spot.secure { lesson.key(k, mods, text: "", spot, hidden: true); return }
        // Read before Return empties it. A long page of writing isn't read at every key.
        let long = spot.role == "AXTextArea" && (AX.get(f, kAXNumberOfCharactersAttribute) as? Int ?? .max) > 3000, shell = Shell.line(spot.bundle, focus: spot.label)
        if spot.text, !long || shell && k == "return" { let v = AX.str(f, kAXValueAttribute); lesson.value(shell ? String(v.suffix(6000)) : v, box: spot.box) }
        lesson.key(k, mods, text: t, spot, hidden: hidden, late: late)
    }
    /// Twice a second: a password box that took the keyboard by itself, and the page in front.
    private var kept = false, blind: (el: AXUIElement, told: Bool)?
    private func glance(_ hidden: Bool) {
        if hidden, !kept, let f = AX.focused(), AX.isSecure(f) { kept = true; lesson.secret() } else if !hidden { kept = false; blind = nil }
        // Another app can keep the keyboard private all the time. Seen twice in the same box, it isn't just the end of a password.
        if hidden, let f = AX.focused(), !AX.isSecure(f), Safety.textual.contains(AX.str(f, kAXRoleAttribute)), AX.pid(f) != getpid() {
            if let b = blind, CFEqual(b.el, f) { if !b.told { blind = (f, true); lesson.unseen(facts(f, AX.facts(f))) } } else { blind = (f, false) }
        }
        guard let a = Screen.frontApp, let b = a.bundleIdentifier, Safety.isBrowser(b) else { return }
        if let f = AX.focused(), let b = box, CFEqual(f, b), spot.text, !spot.secure, spot.role != "AXTextArea" { lesson.value(AX.str(f, kAXValueAttribute), box: spot.box) }
        if let u = page(a.processIdentifier) { lesson.page(u, in: b) }
    }
    /// The address of the page in the front window of a browser.
    private func page(_ pid: pid_t) -> String? {
        guard let w = AX.el(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute) else { return nil }; let title = AX.str(w, kAXTitleAttribute)
        func address(_ e: AXUIElement) -> String? { (AX.get(e, "AXURL") as? URL)?.absoluteString ?? AX.get(e, "AXURL") as? String }
        if let a = area, a.pid == pid, a.title == title, let u = address(a.el) { return u }
        var line = [w], i = 0; let end = Date().addingTimeInterval(0.25)
        while i < line.count, i < 400, Date() < end {
            let e = line[i]; i += 1
            if AX.str(e, kAXRoleAttribute) == "AXWebArea" { area = (e, title, pid); return address(e) }
            line += AX.kids(e, max: 40)
        }
        return nil
    }

    private static let things: Set<String> = Safety.pressable.union(Safety.textual).union(["AXTab", "AXSlider", "AXIncrementor", "AXMenuBarItem"])
    /// The button, box or text at a point, named the way Screen names it, so that it can be found again.
    private func look(_ p: CGPoint) -> Lesson.Spot? {
        guard let hit = try? AX.at(p) else { let a = Screen.frontApp; return .init(bundle: a?.bundleIdentifier ?? "", app: a.map(Eyes.name) ?? "") }
        var e = hit, best = hit, f = AX.facts(hit); let first = f
        for _ in 0..<6 {
            guard let g = AX.facts(e), !["AXWindow", "AXWebArea", "AXApplication", "AXScrollArea"].contains(g.role) else { break }
            if Eyes.things.contains(g.role), g.role != "AXImage" || !g.label.isEmpty { best = e; f = g; break }
            guard let up = g.parent else { break }; e = up
        }
        // A row or a group has no name of its own, but the words in it do.
        if !(f.map { Eyes.things.contains($0.role) } ?? false), let g = first, g.label.isEmpty, let k = AX.kids(hit, max: 6).first(where: { AX.facts($0).map { !$0.label.isEmpty } ?? false }) { best = k; f = AX.facts(k) }
        var s = facts(best, f)
        if let w = (AX.el(hit, kAXWindowAttribute) ?? AX.el(AXUIElementCreateApplication(AX.pid(hit)), kAXFocusedWindowAttribute)).flatMap(AX.frame), w.width > 0, w.height > 0 { s.x = (p.x - w.minX) / w.width; s.y = (p.y - w.minY) / w.height }
        return s
    }
    private func facts(_ e: AXUIElement, _ f: AX.Facts?) -> Lesson.Spot {
        var s = Lesson.Spot(); let a = NSRunningApplication(processIdentifier: AX.pid(e)); s.bundle = a?.bundleIdentifier ?? ""; s.app = a.map(Eyes.name) ?? ""
        guard let f else { return s }
        s.role = f.role; s.secure = f.secure; if s.secure { return s }
        let text = Safety.textual.contains(f.role); s.label = text ? f.name : f.label; s.value = text ? f.value : ""
        if s.label.isEmpty, Safety.pressable.contains(f.role) { s.label = Screen.inside(e).first ?? "" }
        s.page = AX.inPage(e); if let w = AX.el(e, kAXWindowAttribute) { s.title = AX.str(w, kAXTitleAttribute) }
        if f.role == "AXMenuItem" {
            var x: AXUIElement? = e, way: [String] = [], bar = false
            for _ in 0..<12 { guard let y = x else { break }; let r = AX.str(y, kAXRoleAttribute); if r == "AXMenuBar" { bar = true; break }; if r == "AXMenuItem" || r == "AXMenuBarItem" { way.insert(AX.str(y, kAXTitleAttribute), at: 0) }; x = AX.el(y, kAXParentAttribute) }
            if bar, !way.contains("") { s.path = way }
        }
        return s
    }
    /// Where a menu item is on screen, once the menus before it are open.
    static func menu(_ path: [String], _ pid: pid_t) -> CGPoint? {
        guard var at = AX.el(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return nil }
        for (n, t) in path.enumerated() {
            if n > 0 { guard let m = AX.kids(at, max: 3).first(where: { AX.str($0, kAXRoleAttribute) == "AXMenu" }) else { return nil }; at = m }
            guard let k = AX.kids(at).first(where: { AX.str($0, kAXTitleAttribute) == t }) else { return nil }; at = k
        }
        guard AX.get(at, kAXEnabledAttribute) as? Bool != false, let r = AX.frame(at), r.width > 2, r.height > 2 else { return nil }; return CGPoint(x: r.midX, y: r.midY)
    }
}
