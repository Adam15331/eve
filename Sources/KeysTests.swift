#if TESTING
import AppKit
import Carbon
enum KeysTests {
    /// eve asks what is under the pointer while one of its own windows is there. It must be answered on the main thread, and never hold eve up.
    private static func own(_ t: (String, Bool) -> Void) {
        let p = NSPanel(contentRect: .init(x: 200, y: 200, width: 300, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.level = .statusBar
        final class Seen: NSView { var on = 0, off = 0; override func isAccessibilityElement() -> Bool { Thread.isMainThread ? (on += 1) : (off += 1); return true }; override func accessibilityRole() -> NSAccessibility.Role? { Thread.isMainThread ? (on += 1) : (off += 1); return .button }; override func accessibilityLabel() -> String? { Thread.isMainThread ? (on += 1) : (off += 1); return "Mine" } }
        let v = Seen(frame: .init(x: 0, y: 0, width: 300, height: 60)); p.contentView = v; p.orderFrontRegardless(); defer { p.orderOut(nil) }; NSApp.finishLaunching()
        let was = Screen.practice; Screen.practice = false; defer { Screen.practice = was }
        let at = CGPoint(x: 260, y: (NSScreen.screens.first?.frame.maxY ?? 0) - 230); var mine = 0, name = "", over = false
        DispatchQueue.global().async { let until = Date().addingTimeInterval(3); while Date() < until, (try? AX.at(at)).flatMap({ $0 }).map(AX.pid) != getpid() { usleep(50_000) }; for _ in 0..<40 { if let e = try? AX.at(at), AX.pid(e) == getpid() { mine += 1; name = AX.facts(e)?.label ?? ""; _ = AX.str(e, kAXRoleAttribute); _ = AX.kids(e) } }; over = true }
        let end = Date().addingTimeInterval(8); while !over, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        t("eve's own window under the pointer: \(mine) of 40, \(name), main \(v.on), background \(v.off)", over && mine == 40 && name == "Mine" && v.on > 0 && v.off == 0)
        do { func d(_ x: String) -> Bool { Safety.key("d", mods: ["cmd"], bundle: "com.microsoft.Word", focusIsSearch: false, focusIsText: true, draft: "", dialog: true, alert: x, intent: Intent("save it to my desktop")) == .allow }
            t("Command-D is the Desktop when saving", d("Save As:\nTags:\nWhere:")); t("and Don't Save when closing", !d("Do you want to save the changes you made to Essay?\nYour changes will be lost if you don't save them.") && !d("Do you want to keep this new document \u{201C}Untitled\u{201D}?\nSave As:\nWhere:") && !d("")) }
        do { func r(_ b: String, _ role: String, _ m: Set<String> = [], text: Bool = false, focus: String = "") -> Bool { Safety.key("return", mods: m, bundle: b, focusIsSearch: false, focusIsText: text, draft: "Dear Teacher,", role: role, focus: focus, intent: Intent("write an email to my teacher, dont send it")) == .allow }
            t("a new line in an email", r("com.apple.mail", "AXWebArea") && r("com.apple.mail", "AXTextArea", text: true) && r("com.microsoft.Outlook", "AXTextArea", text: true)); t("in a web page too", r("com.google.Chrome", "AXTextArea", text: true, focus: "message body  message body") && r("com.google.Chrome", "AXTextArea", text: true, focus: " message body") && !r("com.google.Chrome", "AXTextArea", text: true, focus: "message body of the group chat")); t("an email link", Safety.email("mailto:?subject=Hi") && !Safety.email("https://mailto.com")); t("but not sending it", !r("com.apple.mail", "AXWebArea", ["cmd"]) && !r("com.apple.mail", "AXButton", focus: "Send") && !r("com.apple.MobileSMS", "AXTextField", text: true) && !r("com.hnc.Discord", "AXTextArea", text: true)) }
        do { func w(_ x: String) -> Int? { Glow.want(x, now: 0.5).map { Int(($0 * 100).rounded()) } }
            t("brighter and dimmer", w("make my screen brighter") == 70 && w("dim the screen") == 30 && w("set brightness to 80%") == 80 && w("turn the brightness down") == 30 && w("set the brightness to 0") == 5); t("but only those", w("make the photo brighter") == nil && w("make my screen brighter in the video") == nil && w("set brightness to 300") == nil && w("make it darker") == nil) }
        do { let m = [Native.Entry(title: "5", path: ["View", "Decimal Places"]), Native.Entry(title: "Scientific", path: ["View"])]; t("press 5 is not a menu", MenuBook.match("press 5", m) == nil && MenuBook.match("5", m) == nil && MenuBook.match("scientific", m)?.title == "Scientific") }
        do { func k(_ x: String) -> String? { Timers.split(x).map { $0.key + "|" + $0.rest } }
            t("a timer and something else", k("set a timer for 10 minutes and open my essay") == "timer:600:|open my essay" && k("Set a 5 minute timer, then play some music") == "timer:300:|play some music"); t("one timer stays whole", k("set a timer for an hour and a half") == nil && k("set a timer for 1 minute and 30 seconds") == nil && k("open notes and calculator") == nil && k("set a timer for 5 minutes") == nil) }
        do { let d = FileManager.default.temporaryDirectory.appendingPathComponent("eve-walk-\(getpid())"); try? FileManager.default.createDirectory(at: d.appendingPathComponent("School/Old"), withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
            for n in ["climate essay.docx", "School/Old/Climate Essay 2.pdf", "School/essay.txt"] { try? Data().write(to: d.appendingPathComponent(n)) }
            t("found without the index", Set(Tools.walk("climate essay", [d.path]).map { ($0 as NSString).lastPathComponent }) == ["climate essay.docx", "Climate Essay 2.pdf"] && Tools.walk("", [d.path]).isEmpty) }
        do { let c = Mend.cells("Item\tCost\nRent\t1200\nTotal\t=SUM(B2:B2)"); t("a table in one go", c.map(\.text) == ["Item", "Cost", "Rent", "1200", "Total", "=SUM(B2:B2)"] && c.map(\.key) == ["tab", "return", "tab", "return", "tab", ""]); t("only in a spreadsheet", Mend.sheet("com.microsoft.Excel", dialog: false) && !Mend.sheet("com.microsoft.Excel", dialog: true) && !Mend.sheet("com.apple.MobileSMS", dialog: false) && !Mend.sheet("com.google.Chrome", dialog: false)) }
        do { let a = Date(), b = a.addingTimeInterval(1); t("the user went elsewhere", Tools.strayed(front: 5, work: 4, own: 1, user: b, eve: a)); t("the job itself opened another app", !Tools.strayed(front: 5, work: 4, own: 1, user: a, eve: b)); t("still there, or in eve's bar", !Tools.strayed(front: 4, work: 4, own: 1, user: b, eve: a) && !Tools.strayed(front: 1, work: 4, own: 1, user: b, eve: a) && !Tools.strayed(front: 5, work: 0, own: 1, user: b, eve: a)) }
        t("frozen", Awake.frozen(130, beat: 100, last: 125) && !Awake.frozen(120, beat: 100, last: 115)); t("the whole Mac was busy, or asleep", !Awake.frozen(200, beat: 100, last: 105))
    }
    /// Looks every 0.08 s, as eve does. Each part: how long, key alone or not, seconds since typing at its start, since clicking, pointer.
    /// The key is let go at the end, and wherever it isn't down, unless `lets` is false: then another key of its kind came down too.
    static func hold(_ x: [(Double, Bool, Double, Double, CGFloat)], lets: Bool = true) -> Int { var h = Hold(), now = 100.0, n = 0, last = (9.0, 9.0, CGFloat(0)); for (d, on, typed, clicked, x) in x { var t = 0.0; while t < d { if h.see(alone: on, up: !on && lets, now: now, typed: typed + t, clicked: clicked + t, at: .init(x: x, y: 0)) { n += 1 }; t += 0.08; now += 0.08 }; last = (typed + t, clicked + t, x) }; if h.see(alone: false, up: true, now: now, typed: last.0, clicked: last.1, at: .init(x: last.2, y: 0)) { n += 1 }; return n }
    static func run(_ t: (String, Bool) -> Void) {
        own(t)
        t("holding it", hold([(1, true, 9, 9, 0)]) == 1); t("held very long, still once", hold([(6, true, 9, 9, 0)]) == 1); t("let go early", hold([(0.6, true, 9, 9, 0), (1, false, 9, 9, 0)]) == 0)
        t("two holds, on and off", hold([(1, true, 9, 9, 0), (0.3, false, 9, 9, 0), (1, true, 9, 9, 0)]) == 2)
        t("quick taps", hold(Array(repeating: [(0.2, true, 9, 9, 0), (0.1, false, 9, 9, 0)], count: 8).flatMap { $0 }) == 0)
        t("a capital letter", hold([(0.3, true, 9, 9, 0), (1, true, 0, 9, 0)]) == 0); t("in the middle of typing", hold([(1.5, true, 0.1, 9, 0)]) == 0)
        t("shift and click", hold([(0.4, true, 9, 9, 0), (1, true, 9, 0, 0)]) == 0); t("moving to click", hold([(0.4, true, 9, 9, 0), (1, true, 9, 9, 80)]) == 0)
        t("a hand resting on the trackpad", hold([(0.4, true, 9, 9, 0), (0.6, true, 9, 9, 3)]) == 1); t("with another key of its kind", hold([(2, false, 9, 9, 0)]) == 0)
        func c(_ k: Int, _ f: NSEvent.ModifierFlags, _ l: String = "k", _ taken: Set<[Int]> = []) -> String { switch MainActor.assumeIsolated({ Keys.check(code: k, flags: f, letter: l, taken: taken) }) { case .success(let o): return o.name; case .failure(let w): return "no: " + w.why.prefix(12) } }
        t("your own keys", c(kVK_ANSI_K, [.control, .option]) == "Control + Option + K" && c(kVK_Space, [.control, .shift], " ") == "Control + Shift + Space" && c(kVK_F5, [.option, .command], "\u{F708}") == "Option + Command + F5")
        t("one helper key isn't enough", c(kVK_ANSI_C, .command, "c").hasPrefix("no: Use") && c(kVK_ANSI_K, []).hasPrefix("no: Use")); t("no such key", c(200, [.control, .option], "").hasPrefix("no: I can't"))
        MainActor.assumeIsolated { t("screenshots stay the Mac's", c(kVK_ANSI_Q, [.control, .command], "q", Keys.system()).hasPrefix("no: Your Mac")); t("free ones are free", !Keys.system().contains([kVK_ANSI_K, controlKey | optionKey])) }
    }
}
#endif
