#if TESTING
import AppKit
import Carbon
import ScreenCaptureKit
import SwiftUI

/// The second round of fixes from the outside test of 30 December 2026: keys, stopping, cards and the bar. JARVIS_ONLY=fixes-control
enum FixesControl {
    static func run(_ t: (String, Bool) -> Void) { layouts(t); page(t); stop(t); hold(t); MainActor.assumeIsolated { own(t); card(t); look(t) }; timers(t); boxes(t); forget(t) }
    /// Off the main thread, as eve's own work is, with the main one free to answer.
    private static func away<T>(_ f: @escaping () -> T) -> T { var r: T?; DispatchQueue.global().async { let x = f(); DispatchQueue.main.async { r = x } }; while r == nil { wait(0.005) }; return r! }
    private static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    /// 1. Layouts are read by name, never switched to.
    private static func layouts(_ t: (String, Bool) -> Void) {
        let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
        func l(_ n: String, spare: Bool = false) -> Layout? { func s(_ n: String) -> TISInputSource? { all.first { Layout.id($0) == "com.apple.keylayout." + n } }; return s(n).map { Layout($0, spare: spare ? s("ABC") : nil) } }
        func at(_ l: Layout, _ k: String, _ m: Set<String> = ["cmd"]) -> Int { l.stroke(k, m).map { $0.code + ($0.shift ? 1000 : 0) } ?? -1 }
        let now = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue(), was = Layout.id(now)
        // Where A, Q, W, Z, M and Y are, by the numbers macOS gives to places on an American keyboard.
        for (n, want) in [("US", [0, 12, 13, 6, 46, 16]), ("French", [12, 0, 6, 13, 41, 16]), ("German", [0, 12, 13, 16, 46, 6]), ("Dvorak", [0, 7, 43, 44, 46, 17]), ("Arabic", [0, 12, 13, 6, 46, 16]), ("Russian", [0, 12, 13, 6, 46, 16]), ("DVORAK-QWERTYCMD", [0, 12, 13, 6, 46, 16])] {
            guard let k = l(n, spare: n == "Arabic" || n == "Russian") else { print("  not on this Mac: \(n)"); continue }
            let got = ["a", "q", "w", "z", "m", "y"].map { at(k, $0) }; t("\(n) keys \(got)", got == want)
            t("\(n) special keys", ["return": 36, "escape": 53, "space": 49, "tab": 48, "delete": 51, "left": 123].allSatisfy { at(k, $0.key) == $0.value && at(k, $0.key, []) == $0.value })
        }
        if let f = l("French") {
            t("select all never quits on a French keyboard", at(f, "a") != at(f, "q") && at(f, "a") == 12)
            t("a French 1 is on the number pad, not Shift: \(at(f, "1"))", at(f, "1") == kVK_ANSI_Keypad1); t("a French full stop needs Shift", at(f, ".") == 1043)
            t("a key it hasn't got", at(f, "[") == -1 && f.names["["] == nil && Screen.missing("[").hasPrefix("This keyboard has no \"[\" key"))
            Layout.pretend = f; defer { Layout.pretend = nil }; t("eve asks the layout in use", Screen.stroke("a", ["cmd"])?.code == 12 && Screen.keys["a"] == 12 && Screen.keys["return"] == 36)
        }
        if let d = l("DVORAK-QWERTYCMD") { t("without Command it is another place", at(d, "q", []) == 7 && at(d, "q") == 12) }
        t("the keyboard was left alone", Layout.id(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()) == was)
        var off: Int?; DispatchQueue.global().async { off = Screen.stroke("a", ["cmd"])?.code }; let end = Date().addingTimeInterval(2); while off == nil, Date() < end { wait(0.01) }; t("asked from another thread", off != nil)
    }

    /// 2. A page made of plain views, read the way another app's page is.
    private final class Part: NSView {
        let role: String, sub: String, words: String
        init(_ role: String, _ sub: String = "", _ words: String = "", _ kids: [Part] = []) { self.role = role; self.sub = sub; self.words = words; super.init(frame: .init(x: 0, y: 0, width: 60, height: 40)); kids.forEach(addSubview) }
        required init?(coder: NSCoder) { nil }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .init(rawValue: role) }
        override func accessibilitySubrole() -> NSAccessibility.Subrole? { sub.isEmpty ? nil : .init(rawValue: sub) }
        override func accessibilityValue() -> Any? { role == "AXStaticText" ? words : nil }
        override func accessibilityLabel() -> String? { role == "AXStaticText" ? nil : words }
        override func accessibilityChildren() -> [Any]? { subviews }
        override func accessibilityParent() -> Any? { superview }
    }
    /// Puts it on screen for a moment, faint and small, and reads it from outside. Nil if macOS wouldn't say.
    private static func shown<T>(_ v: Part, _ f: @escaping (AXUIElement) -> T) -> T? {
        let was = Screen.practice; Screen.practice = false; defer { Screen.practice = was }
        let p = NSPanel(contentRect: .init(x: 200, y: 200, width: 60, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.level = .statusBar; p.alphaValue = 0.1; let name = UUID().uuidString, root = Part("AXGroup", "", name, [v]); p.contentView = root; p.orderFrontRegardless(); defer { p.orderOut(nil) }; NSApp.finishLaunching()
        let at = CGPoint(x: 230, y: (NSScreen.screens.first?.frame.maxY ?? 0) - 220)
        return away { let end = Date().addingTimeInterval(3); while Date() < end { if var e = (try? AX.at(at)).flatMap({ $0 }), AX.pid(e) == getpid() { while AX.str(e, kAXDescriptionAttribute) != name, let up = AX.el(e, kAXParentAttribute) { e = up }; if AX.str(e, kAXDescriptionAttribute) == name { return f(e) } }; usleep(50_000) }; return nil }        // the name: not the one before, on its way out
    }
    private static func page(_ t: (String, Bool) -> Void) {
        func w(_ kind: String, _ s: String..., buttons: Int = 2, writes: Bool = false, cut: Bool = false) -> String? { AX.warns(.init(kind: kind, words: s, buttons: buttons, writes: writes, cut: cut)) }
        let alert = "AXApplicationAlertDialog", box = "AXApplicationDialog"
        t("a charge is a warning", w(box, "Confirm", "Your card will be charged $50") != nil && w("AXDialog", "Delete this project? This can't be undone.") != nil && w(alert, "Leave without saving?") != nil)
        t("cookies aren't", w(box, "We use cookies", "Accept all") == nil && w(alert, "We value your privacy. Cookies help us.") == nil); t("cookies can't hide a charge", w(box, "Cookies are great. Your card will be charged $50") != nil)
        t("nor is a new email, or a help box", w(box, "New Message", "Payment for March", writes: true) == nil && w(box, "Keyboard help", "Press ? to see this") == nil); t("nor ordinary words", w("", "Your card will be charged $50") == nil && w("AXLandmarkMain", "Order now, $50") == nil)
        func text(_ s: String) -> Part { Part("AXStaticText", "", s) }; var took = 0.0, hits = 0
        func ask(_ kids: [Part], focus: Bool = false) -> (text: String, within: Bool)?? {
            shown(Part("AXGroup", "", "", [Part("AXWebArea", "", "page", kids)])) { w in
                func find(_ e: AXUIElement, _ d: Int = 0) -> AXUIElement? { if AX.str(e, kAXDescriptionAttribute) == "focus" { return e }; return d > 8 ? nil : AX.kids(e).lazy.compactMap { find($0, d + 1) }.first }
                let f = focus ? find(w) : nil, from = Date(), b = AX.box(in: w, focus: f, web: true); took = Date().timeIntervalSince(from); hits += AX.kids(w).count; return b
            }
        }
        defer { print("  read \(hits)") }; let words = text("Your card will be charged $50"), pay = Part("AXButton", "", "focus")
        guard let one = ask([text("Shop"), Part("AXGroup", box, "Confirm", [words, pay])]) else { return t("a page could be read here", false) }
        t("found in a page: \(one?.text ?? "-")", one?.text.contains("charged $50") == true && one?.within == false)
        t("with the keyboard in it", (ask([Part("AXGroup", box, "Confirm", [text("Your card will be charged $50"), pay])], focus: true) ?? nil)?.within == true)
        t("the same words without a box", (ask([text("Your card will be charged $50")]) ?? nil) == nil); t("a cookie banner in a page", (ask([Part("AXGroup", box, "Cookies", [text("We use cookies to improve your visit")])]) ?? nil) == nil)
        let big = (0..<900).map { _ in Part("AXGroup", "", "", [text("line")]) }, none = ask(big); print("  a page of 1800 parts: \(Int(took * 1000)) ms"); t("a big page is given up on in time", (none ?? nil) == nil && took < 0.3)
    }

    /// 3 and 4.
    private static func stop(_ t: (String, Bool) -> Void) {
        func h(_ s: String, _ o: String = "", _ going: Bool) -> Model.Halt { Model.halt(s, o, busy: going, going: going, answering: false) }
        for s in ["Shop", "Talk.", "Job", "Step", "Stuff", "Top"] { t("\(s) with nothing going", h(s, "", false) == .no) }
        for s in ["Shop", "Talk.", "Job", "Step", "Stuff"] { t("\(s) during a job", h(s, "", true) == .no) }
        t("top during a job stops it, softly", h("Top.", "", true) == .soft && h("Hop", "top", true) == .soft); t("stop always", h("Stop", "", false) == .clear && h("please stop", "", true) == .clear && h("Shop", "stop", false) == .soft); t("answering a question", Model.halt("Top", "", busy: true, going: true, answering: true) == .no)
        t("cancel isn't a way to turn it off", h("cancel", "", true) == .soft && h("never mind", "", false) == .soft)
        let m = Model(); wait(0.3); var off = 0; m.off = { off += 1 }; m.needSignIn = false
        m.busy = true; m.halted(clear: false); t("a misheard stop stops the job", !m.busy); wait(0.05); m.halted(clear: false); m.halted(clear: false); t("and never turns eve off", off == 0)
        let n = Model(); wait(0.3); n.off = { off += 1 }; n.halted(); n.halted(); t("stop twice still does", off == 1)
        let d = AppDelegate(); d.m.tools.begin(); d.m.busy = true
        d.escLook(false, mine: false); d.escLook(true, mine: false); d.escLook(false, mine: false); t("one Esc, seen from outside", d.m.busy); d.escLook(true, mine: false); d.escLook(true, mine: false); t("Esc twice, seen from outside", !d.m.busy)
        d.m.busy = true; d.lastEsc = .distantPast; for _ in 0..<2 { d.escLook(false, mine: true); d.escLook(true, mine: true) }; t("not counted again in eve's own window", d.m.busy); d.escLook(true, mine: false); d.escLook(true, mine: false); t("held down isn't twice", d.m.busy); d.m.busy = false
        t("only looks when it must", AppDelegate.looksForEsc(working: true, trusted: false) && !AppDelegate.looksForEsc(working: false, trusted: false) && !AppDelegate.looksForEsc(working: true, trusted: true))
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!, practice = Screen.practice; Screen.practice = true; defer { Screen.practice = practice }
        d.m.needSignIn = false; d.lastEsc = .distantPast; d.m.teach.begin(nil); let on = d.m.teach.watching; d.esc(e); let one = d.m.teach.watching; d.esc(e); t("Esc twice ends watch me, once doesn't", on && one && !d.m.teach.watching)
        for x in [m, n, d.m] { x.brain.reset() }
    }

    /// 5.
    private static func hold(_ t: (String, Bool) -> Void) {
        func h(_ x: [(Double, Bool, Double, Double, CGFloat)], lets: Bool = true) -> Int { KeysTests.hold(x, lets: lets) }
        t("a pause, then a click", h([(1.1, true, 9, 9, 0), (0.5, true, 9, 0, 0)]) == 0); t("a pause, then going to the file", h([(1.1, true, 9, 9, 0), (0.5, true, 9, 9, 60)]) == 0)
        t("held and let go", h([(0.8, true, 9, 9, 0)]) == 1); t("still held, it comes by itself", h([(1.5, true, 9, 9, 0)], lets: false) == 1); t("then letting go adds nothing", h([(1.5, true, 9, 9, 0), (0.5, false, 9, 9, 0)]) == 1)
        t("another key joins in", h([(0.9, true, 9, 9, 0), (0.5, false, 9, 9, 0)], lets: false) == 0)
    }

    /// 6 and 7. macOS is never asked: these stand in for it.
    @MainActor private static func own(_ t: (String, Bool) -> Void) {
        var full: Set<Int> = [], held: [Int] = [], n = 1; defer { Keys.grabs = nil; Keys.drops = nil; for k in ["turnKey", "turnOwn"] { Permissions.store.removeObject(forKey: k) } }
        var codes: [EventHotKeyRef: Int] = [:]
        Keys.grabs = { c, _ in if full.contains(c) { return nil }; n += 1; let r = EventHotKeyRef(bitPattern: n * 8)!; codes[r] = c; held.append(c); return r }; Keys.drops = { r in held.removeAll { $0 == codes[r] } }
        func press(_ c: Int, _ l: String) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0, windowNumber: 0, context: nil, characters: l, charactersIgnoringModifiers: l, isARepeat: false, keyCode: UInt16(c))! }
        let old = Keys.Own(code: kVK_ANSI_K, mods: controlKey | optionKey, name: "Control + Option + K"), k = Keys(own: old, way: .custom); t("own keys on", held.sorted() == [kVK_ANSI_J, kVK_ANSI_K].sorted())
        full = [kVK_ANSI_L]; k.choose(); _ = k.take(press(kVK_ANSI_L, "l")); t("another app has them: the old ones stay", k.own == old && k.way == .custom && held.contains(kVK_ANSI_K) && k.choosing)
        _ = k.take(press(kVK_ANSI_M, "m")); t("then others can be picked", k.own?.code == kVK_ANSI_M && held.contains(kVK_ANSI_M) && !held.contains(kVK_ANSI_K) && !k.choosing)
        k.way = .shift; full = [kVK_ANSI_M]; k.way = .custom; t("picked from the menu after another app took them", k.way == .shift && held == [kVK_ANSI_J])
        k.way = .none; t("no keys means none", held.isEmpty && !k.isOn.usual && !k.isOn.own); k.way = .control; t("and back", held == [kVK_ANSI_J]); k.way = .none
    }

    /// 8 and 9.
    private static func timers(_ t: (String, Bool) -> Void) {
        let now = Date(); func three() -> Timers { let k = Timers(); for s in ["timer:300:", "timer:600:pasta", "timer:600:"] { _ = k.act(s, now: now) }; return k }
        for (s, want) in [("cancel the pasta timer", "timer-:pasta"), ("Cancel the 10 minute timer", "timer-:10 minute"), ("stop the timer for the pasta", "timer-:pasta"), ("cancel all timers", "timer-all"), ("cancel both timers", "timer-all"), ("cancel the timer", "timer-")] { let g = Timers.key(s, running: true); t("\(s): \(g ?? "nil")", g == want) }
        t("a name when none runs is somebody else's", Timers.key("cancel the sleep timer", running: false) == nil)
        var k = three(); t("the pasta one: \(k.act("timer-:pasta", now: now))", k.all.map(\.name) == ["5 minute timer", "10 minute timer"])
        k = three(); t("by its length", k.act("timer-:5 minute", now: now) == "5 minute timer cancelled." && k.all.count == 2)
        k = three(); let q = k.act("timer-:", now: now); t("which one? \(q)", q.hasPrefix("Which one: ") && q.contains("pasta") && k.all.count == 3)
        k = three(); let r = k.act("timer-:rice", now: now); t("no such timer: \(r)", r.hasPrefix("There's no rice timer.") && k.all.count == 3); t("all", k.act("timer-all") == "All 3 timers cancelled." && !k.on)
        k = Timers(); _ = k.act("timer:300:", now: now); t("only one", k.act("timer-:", now: now) == "Timer cancelled." && !k.on)
        // Asked which, and answered.
        let s = Timers.shared; _ = s.act("timer-"); _ = s.act("timer:300:"); _ = s.act("timer:600:pasta"); t("several, no name", Timers.key("cancel the timer") == "timer-:"); _ = s.act("timer-:")
        t("the answer", Timers.key("the pasta one") == "timer-:pasta" && Timers.key("both of them") == "timer-all" && Timers.key("open notes") == nil && Model.quick("the pasta one") == .answer("timer-:pasta")); _ = s.act("timer-:pasta"); t("the question is over", s.all.count == 1 && Timers.key("the 5 minute one") == nil); _ = s.act("timer-")
        // Asleep.
        var rang: [String] = []; k = three(); k.ring = { rang.append($0) }; k.check(now: now.addingTimeInterval(299)); t("not yet", rang.isEmpty); k.check(now: now.addingTimeInterval(301)); t("on time: \(rang)", rang == ["Time's up: your 5 minute timer is done."])
        k.check(now: now.addingTimeInterval(1500)); t("while asleep: \(rang.last ?? "")", rang.count == 2 && rang[1].contains("10 minute pasta timer finished 15 minutes ago, while your Mac was asleep") && !k.on)
        k = three(); rang = []; k.ring = { rang.append($0) }; k.check(now: now.addingTimeInterval(90_000)); t("a day late is still told", rang.count == 1 && rang[0].components(separatedBy: "\n").count == 3)
        let u = UserDefaults.standard, was = u.data(forKey: "timers"); defer { u.set(was, forKey: "timers") }; u.set(try? JSONEncoder().encode([Timers.One(end: Date().addingTimeInterval(-4000), name: "tea timer")]), forKey: "timers")
        k = Timers(); rang = []; k.begin { rang.append($0) }; t("at start: \(rang)", rang.count == 1 && rang[0].hasPrefix("Your tea timer finished 1 hour ago"))
    }

    /// 10. Never put on screen, and nothing is really pressed: the events are made here and given to the buttons.
    @MainActor private static func card(_ t: (String, Bool) -> Void) {
        func click(_ k: CGEventType, _ mark: Int64 = 0, _ pid: Int64 = 0) -> NSEvent { let e = CGEvent(mouseEventSource: nil, mouseType: k, mouseCursorPosition: .zero, mouseButton: .left)!; e.setIntegerValueField(.eventSourceUserData, value: mark); e.setIntegerValueField(.eventSourceUnixProcessID, value: pid); return NSEvent(cgEvent: e)! }
        func key(_ c: Int, _ mark: Int64 = 0, _ pid: Int64 = 0) -> NSEvent { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(c), keyDown: true)!; e.flags = []; e.setIntegerValueField(.eventSourceUserData, value: mark); e.setIntegerValueField(.eventSourceUnixProcessID, value: pid); return NSEvent(cgEvent: e)! }
        var now = 100.0; let clock = CardKey.now, help = CardKey.assisted; CardKey.now = { now }; CardKey.assisted = { false }; defer { CardKey.now = clock; CardKey.assisted = help }
        let m = Model(); wait(0.3); m.needSignIn = false; defer { m.brain.reset() }
        func ask() -> (QuietPanel, CardKey, CardKey)? {
            m.question = "Delete 3 files?"; m.keyed = false; let p = QuietPanel(contentRect: .init(x: -3000, y: -3000, width: 500, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.contentView = NSHostingView(rootView: NoteView(m: m)); p.contentView!.layoutSubtreeIfNeeded(); wait(0.05)
            let b = CardKey.all(p); guard b.count == 2, let y = b.first(where: { $0.b.name == "Yes" }), let n = b.first(where: { $0.b.name == "No" }) else { return nil }; return (p, y, n)
        }
        guard var (p, y, n) = ask() else { return t("the card has its two buttons", false) }
        t("real buttons for VoiceOver", y.accessibilityRole() == .button && y.accessibilityLabel() == "Yes" && n.accessibilityLabel() == "No" && y.accessibilityHelp() == "Delete 3 files?" && y.isAccessibilityElement())
        t("said out loud", NotePanel.spoken("Delete 3 files?") == "Delete 3 files? Press Control, Command, Y to answer.")
        y.down(click(.leftMouseDown)); y.up(click(.leftMouseUp), inside: true); t("a click in the first moment", m.question != nil); now += 1
        y.down(click(.leftMouseDown, ourMark)); y.up(click(.leftMouseUp, ourMark), inside: true); t("eve's own click", m.question != nil); y.down(click(.leftMouseDown, 0, 501)); y.up(click(.leftMouseUp, 0, 501), inside: true); t("another program's click", m.question != nil)
        t("another program's press", !y.accessibilityPerformPress() && m.question != nil); y.keyDown(with: key(36)); t("Return without asking for the keyboard", m.question != nil && !y.acceptsFirstResponder && !p.canBecomeKey)
        y.down(click(.leftMouseDown)); y.up(click(.leftMouseUp), inside: false); t("let go outside", m.question != nil); y.down(click(.leftMouseDown)); y.up(click(.leftMouseUp), inside: true); t("the user's own click", m.question == nil)

        guard let a = ask() else { return t("asked again", false) }; (p, y, n) = a; now += 1; p.keyed = true; m.keyed = true; CardKey.start(p); t("the keyboard starts on No", p.canBecomeKey && p.firstResponder === n)
        n.keyDown(with: key(36)); t("a Return on its way", m.question != nil); now += 1
        n.keyDown(with: key(48, ourMark)); t("eve's own Tab", p.firstResponder === n); n.keyDown(with: key(48)); t("Tab goes to Yes", p.firstResponder === y && y.isAccessibilityFocused())
        y.keyDown(with: key(36, ourMark)); y.keyDown(with: key(49, 0, 501)); t("made-up keys do nothing", m.question != nil); y.keyDown(with: key(16)); t("nor do letters", m.question != nil)
        picture(p.contentView!, "card-keyboard"); y.keyDown(with: key(49)); t("Space on Yes", m.question == nil && !m.keyed)
        guard let c = ask() else { return t("asked a third time", false) }; (p, y, n) = c; now += 1; p.keyed = true; m.keyed = true; CardKey.start(p); now += 1; n.keyDown(with: key(53)); t("Esc gives the keyboard back", m.question != nil && !m.keyed)
        CardKey.assisted = { true }; t("VoiceOver's press", y.accessibilityPerformPress() && m.question == nil)
        guard let e = ask() else { return t("asked a fourth time", false) }; t("but not in the first moment", !e.1.accessibilityPerformPress() && m.question != nil); t("No is always safe", e.2.accessibilityPerformPress() && m.question == nil)
        t("eve can't press her own buttons", shown(Part("AXButton", "", "mine")) { e in Screen().press(AX.kids(e).first ?? e) } == false)
    }

    // MARK: 11, 12, 13
    @discardableResult private static func picture(_ v: NSView, _ name: String) -> NSBitmapImageRep? {
        guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }; v.cacheDisplay(in: v.bounds, to: r)
        if let d = ProcessInfo.processInfo.environment["TMPDIR"] { try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d).appendingPathComponent(name + ".png")) }; return r
    }
    /// Eve's own window as macOS puts it together, glass and all. A plain drawing of the view leaves the glass out. Reading one's own windows needs no permission.
    private static func photo(_ p: NSPanel, _ name: String) -> NSBitmapImageRep? {
        var out: NSBitmapImageRep?, over = false; let id = CGWindowID(p.windowNumber), size = p.frame.size
        SCShareableContent.getCurrentProcessShareableContent { c, e in
            guard let w = c?.windows.first(where: { $0.windowID == id }) else { print("  no picture:", e.map { "\($0)" } ?? "the window isn't listed"); DispatchQueue.main.async { over = true }; return }
            let g = SCStreamConfiguration(); g.width = Int(size.width * 2); g.height = Int(size.height * 2); g.showsCursor = false
            SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: g) { i, e in DispatchQueue.main.async { if let e { print("  no picture:", e) }; out = i.map(NSBitmapImageRep.init(cgImage:)); over = true } }
        }
        let end = Date().addingTimeInterval(5); while !over, Date() < end { wait(0.02) }
        if let d = ProcessInfo.processInfo.environment["TMPDIR"], let out { try? out.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d).appendingPathComponent(name + ".png")) }; return out
    }
    static func light(_ c: NSColor) -> Double { let s = c.usingColorSpace(.sRGB)!; func f(_ x: CGFloat) -> Double { let x = Double(x); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }; return 0.2126 * f(s.redComponent) + 0.7152 * f(s.greenComponent) + 0.0722 * f(s.blueComponent) }
    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
    @MainActor private static func look(_ t: (String, Bool) -> Void) {
        let a = Orb.pose(10, level: 0.5, calm: true), b = Orb.pose(11.3, level: 0.9, calm: true), c = Orb.pose(10, level: 0.5, calm: false), d = Orb.pose(11.3, level: 0.9, calm: false)
        t("the ball keeps still", a.size == 1 && a == b); t("and moves otherwise", c.size != d.size && c.t != d.t); t("so does the red light", WatchSign.blink(true) == nil && WatchSign.blink(false) != nil)
        // Whatever the glass lets through, it is no lighter than white, and the dark sheet is over it.
        t("dark enough over pure white: \(contrast(1, light(NSColor(white: 1 - Glass.dark, alpha: 1))))", contrast(1, light(NSColor(white: 1 - Glass.dark, alpha: 1))) >= 4.5)
        let m = Model(); wait(0.3); m.needSignIn = false; defer { m.brain.reset() }
        for (name, back, busy) in [("bar-on-white", Color.white, false), ("bar-on-black", .black, false), ("bar-busy-on-white", .white, true)] { for dark in [false, true] {
            m.busy = busy; m.step = "Working"
            let v = NSHostingView(rootView: Bar(m: m) {}.background(back)); v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); v.frame = .init(origin: .zero, size: v.fittingSize)
            let p = NSPanel(contentRect: .init(x: 300, y: 300, width: v.frame.width, height: v.frame.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.level = .init(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1); p.ignoresMouseEvents = true; p.contentView = v; p.orderFrontRegardless(); defer { p.orderOut(nil) }; v.layoutSubtreeIfNeeded(); wait(0.3)        // under all of the user's windows
            let file = name + (dark ? "-dark" : ""); guard let r = photo(p, file) else { continue }
            // The plain part of the bar beside its white words. The lightest spot there counts.
            let k = Double(r.pixelsWide) / v.bounds.width, ink = light(.white); var most = 0.0
            for y in stride(from: 10.0 + 5, to: 10 + 32, by: 1) { if let q = r.colorAt(x: Int((busy ? 200 : 245) * k), y: Int(y * k)) { most = max(most, light(q)) } }
            let ratio = contrast(ink, most); print("  \(file): \(String(format: "%.1f", ratio)) to 1, size \(v.bounds.size)"); t("\(file) reads well", ratio >= 4.5 && most > 0.0001)
        } }
        m.busy = false
    }

    /// 14.
    private static func boxes(_ t: (String, Bool) -> Void) {
        let z = CGSize(width: 380, height: 88)
        for s in [CGRect(x: 0, y: 0, width: 1280, height: 775), CGRect(x: 0, y: 0, width: 1440, height: 875), CGRect(x: 0, y: 0, width: 1024, height: 740), CGRect(x: 1440, y: 200, width: 1920, height: 1055)] { for beside in [false, true] {
            let box = CGRect(x: s.midX - 130, y: s.midY - 20, width: 260, height: 250), f = NotePanel.spot(z, s, beside: beside, clear: [box]), g = NotePanel.spot(z, s, beside: beside, clear: [])
            t("clear of the box, \(Int(s.width)) wide\(beside ? ", with the pet" : ""): \(Int(f.minX)),\(Int(f.minY))", !f.insetBy(dx: 22, dy: 22).intersects(box) && !g.insetBy(dx: 22, dy: 22).intersects(box) && s.contains(f))
            t("otherwise where it always is", NotePanel.spot(z, s, beside: beside, clear: nil) == NotePanel.spot(z, s, beside: beside))
        } }
        let s = CGRect(x: 0, y: 0, width: 1440, height: 875), odd = CGRect(x: 0, y: 600, width: 420, height: 275); t("a box in the corner", !NotePanel.spot(z, s, beside: false, clear: [odd]).insetBy(dx: 22, dy: 22).intersects(odd))
    }

    /// 15. A folder that can't be written to.
    private static func forget(_ t: (String, Bool) -> Void) {
        let fm = FileManager.default, d = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-stuck-\(getpid())"), f = d.appendingPathComponent("taught.json"); try? fm.createDirectory(at: d, withIntermediateDirectories: true); defer { chmod(d.path, 0o700); try? fm.removeItem(at: d) }
        let k = Taught(f); k.keep(.init(name: "homework", steps: [])); chmod(d.path, 0o500)
        t("forget says if it failed", !k.forget("homework")); k.wipe(); t("wiped only if it's gone", Model.wiped([f]) == "I couldn't delete everything I'd learned. Try again.")
        chmod(d.path, 0o700); k.wipe(); t("gone", Model.wiped([f]) == "Cleared what I'd learned.")
        // A folder where the new file would be written stops every save.
        let m = Model(); wait(0.3); m.needSignIn = false; defer { m.brain.reset(); Taught.shared.wipe() }; Taught.shared.keep(.init(name: "homework", steps: []))
        let block = NSTemporaryDirectory() + "eve-taught-\(getpid()).json.new"; mkdir(block, 0o700); defer { rmdir(block) }
        _ = m.teach.take("forget homework", spoken: false); let said = m.note ?? ""; rmdir(block)
        t("eve says so: \(said)", said.hasPrefix("I couldn't forget") && Taught.shared.names == ["homework"]); _ = m.teach.take("forget homework", spoken: false); t("and forgets when it can: \(m.note ?? "")", m.note?.hasPrefix("Forgot") == true && Taught.shared.names.isEmpty)
    }
}
#endif
