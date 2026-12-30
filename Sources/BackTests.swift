#if TESTING
import AppKit

/// Background jobs, on a pretend app behind the user's own. Nothing real is read, clicked or typed.
enum BackTests {
    /// The app behind: what it shows, and everything that was asked of it.
    final class App {
        var names = ["New note", "Lists"], box = "", value = "", role = "AXTextArea", secure = false, picked = false, dialog: (text: String, buttons: [String], main: String)?, log: [String] = []
        var takes = true, keysWork = true, confirms = false, canvas = false, after: (String) -> Void = { _ in }, before: () -> Void = {}
        let me = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first ?? .current, bundle: String
        init(_ b: String = "com.apple.Notes") { bundle = b }
        var look: Look {
            var l = FakeScreen.page(names + (dialog?.buttons ?? []), title: dialog == nil ? "Notes" : "Message", bundle: bundle); l.app = "Notes"; l.pid = me.processIdentifier; l.page = false; l.dialog = dialog != nil
            for n in l.items.indices { l.items[n].page = false }
            if canvas { l.items = [] }
            if let d = dialog { l.items.append(FakeScreen.item(800_000_000, "StaticText", d.text, page: false)) }
            if !box.isEmpty { var i = FakeScreen.item(777, "TextArea", box, page: false); i.role = role; i.value = value; i.focused = picked; l.items.append(i) }
            return l
        }
        func fit(_ b: Back) {
            b.app = me; b.name = "Notes"
            b.hands.name = { [unowned self] i, _ in before(); return (look.items.first { $0.id == i.id || $0.frame == i.frame }?.label ?? i.label, bundle, i.role) }
            b.hands.ways = { [unowned self] i in i.role == "AXStaticText" ? [] : Safety.textual.contains(i.role) ? (confirms ? ["AXFocused", "AXConfirm"] : ["AXFocused"]) : i.label == "Painting" ? [] : ["AXPress", "AXShowMenu"] }
            b.hands.up = { _ in nil }; b.hands.at = { [unowned self] p in canvas ? Item(id: 5, role: "AXGroup", frame: CGRect(x: 0, y: 0, width: 800, height: 600)) : look.items.first { $0.frame.contains(p) } }
            b.hands.act = { [unowned self] i, a in log.append("\(a) \(i.label)"); if a == "AXFocused" { picked = true }; after(i.label); return true }
            b.hands.focus = { [unowned self] in picked ? look.items.first { $0.id == 777 } : nil }; b.hands.holds = { _ in true }
            b.hands.box = { [unowned self] i in i.id == 777 && !box.isEmpty ? .init(role: role, sub: "", label: box, hint: box.lowercased(), value: value, secure: secure) : .init(role: i.role, label: i.label) }
            b.hands.value = { [unowned self] _ in value }
            b.hands.insert = { [unowned self] _, s in guard takes else { return false }; log.append("insert"); value += s; return true }; b.hands.fill = { _, _ in false }
            b.hands.type = { [unowned self] s, stop in for c in s { if stop() { return }; if keysWork { value.append(c) }; usleep(2_000) }; log.append("keys") }
            b.hands.key = { [unowned self] k, _ in log.append("key \(k)"); if k == "return", keysWork { value = "" } }
            b.hands.menu = { k, m in k == "n" && m == ["cmd"] ? FakeScreen.item(6, "MenuItem", "New Note") : nil }; b.hands.selectAll = { _ in true }
            b.hands.alert = { [unowned self] in dialog.map { d in (d.text, d.main, look.items.first { $0.label == d.main }, look.items.first { $0.label == "Cancel" }) } }
            b.hands.scroll = { [unowned self] _, _, d, _, _ in log.append("scroll \(d)"); return true }
            b.hands.open = { [unowned self] _, _ in log.append("open"); return me }
        }
    }
    static func run(_ t: (String, Bool) -> Void) {
        let real = Back.real; defer { Back.real = real; Back.made = nil; Screen.practice = false; for n in 0..<40 { Back.bind(n, nil) } }
        words(t)
        Back.trapped = 0; let own = NSRunningApplication.current.processIdentifier; Back.real = { own }
        func S(_ d: String, _ k: String, _ v: Any) -> [String: Any] { ["do": d, k: v] }
        /// `yes`: what the user answers to a question.
        func job(_ ask: String, _ a: App, yes: Bool = false) -> (FakeScreen, Back) {
            let f = FakeScreen(ask) { _, _ in a.look }, b = Back(); a.fit(b); f.k.back = b; f.k.begin(); f.k.ask = { [unowned f] q in f.asked.append(q); return yes }
            f.k.highlight = { _ in a.log.append("POINTER") }; return (f, b)
        }
        func ok(_ n: String, _ f: FakeScreen, _ k: Bool, _ why: @autoclosure () -> String) { t("behind: \(n)" + (k ? "" : " [\(why())]"), k && f.clicks.isEmpty) }

        // The app of the job is seen by that job only.
        var a = App(), (f, b) = job("add milk", a); let n = f.k.epoch
        t("behind: only its own actions see it", Tools.$mine.withValue(n) { Screen.frontApp == a.me } && Screen.frontApp == .current && Tools.$mine.withValue(n + 1) { Screen.frontApp == .current })
        t("behind: the live view is left out", Tools.$mine.withValue(n) { f.k.screen.live.moved(1) == nil && f.k.screen.live.picture(1) == nil })
        // Whatever goes wrong, the real mouse and keyboard can't be reached.
        Tools.$mine.withValue(n) { f.k.screen.click(.zero, right: false, count: 1); f.k.screen.press("a", []); f.k.screen.type("a") { false }; f.k.screen.scroll(.zero, dx: 0, dy: 5); f.k.screen.drag(.zero, .zero) }
        t("behind: the gate holds", Back.trapped > 20); Back.trapped = 0

        a.box = "Note body"; Screen.lastUserInput = Date()
        var r = f.steps([S("click", "label", "New note"), S("click", "label", "Note body"), S("type", "text", "milk"), S("key", "keys", "return")])
        ok("a whole job while the user is busy \(r.took)", f, !r.bad && a.log == ["AXPress New note", "AXFocused Note body", "insert", "insert"] && a.value == "milk\n" && r.took < 6, r.text + "\(a.log)")
        _ = f.go("press_key", ["keys": "cmd+n"]); ok("a shortcut goes by the menu", f, a.log.last == "AXPress New Note", "\(a.log)")
        _ = f.go("scroll", ["direction": "down"]); ok("scrolling", f, a.log.last == "scroll down", "\(a.log)")
        r = f.go("press_key", ["keys": "cmd+c"]); ok("what they copied is left alone", f, r.bad && !a.log.contains("key c"), r.text)
        r = f.go("click", ["label": "Lists", "right": true]); ok("a right click", f, !r.bad && a.log.last == "AXShowMenu Lists", r.text)
        r = f.go("click", ["x": 110, "y": 30, "what": "Open it"]); ok("a click by place is a press too", f, !r.bad && a.log.last!.hasPrefix("AXPress"), r.text + "\(a.log)")
        r = f.go("open_app", ["name": "Notes"]); ok("opening", f, !r.bad && a.log.last == "open" && b.name == "Notes", r.text)

        (f, b) = job("add milk", a); b.app = nil; r = f.go("click", ["label": "Lists"]); ok("no app chosen yet", f, r.bad && r.text.contains("open_app") && !b.needed, r.text)

        // Another window of the same app is the user's, whatever is selected there.
        for (n, call, args) in [("typing", "type_text", ["text": "milk"]), ("Return", "press_key", ["keys": "return"]), ("a click by place", "click", ["x": 110, "y": 30, "what": "Open it"]), ("scrolling by place", "scroll", ["x": 110, "y": 30, "direction": "down"])] as [(String, String, [String: Any])] {
            a = App(); a.box = "Draft"; a.picked = true; a.confirms = true; (f, b) = job("add milk", a); b.hands.inside = { _ in false }; r = f.go(call, args)
            ok("their other window is left alone: \(n)", f, r.bad && a.log.isEmpty && a.value.isEmpty && b.needed, r.text + "\(a.log)")
        }

        // Boxes that don't take words by asking.
        a = App(); a.box = "Note body"; a.picked = true; a.takes = false; (f, b) = job("add milk", a); r = f.go("type_text", ["text": "milk"]); ok("keys for that app alone", f, !r.bad && a.value == "milk" && a.log.contains("keys"), r.text)
        a.value = ""; a.keysWork = false; r = f.go("type_text", ["text": "milk"]); ok("an app that ignores it: asks", f, r.bad && b.needed, r.text)
        a = App("some.app"); a.box = "Search"; a.role = "AXTextField"; a.picked = true; a.keysWork = false; (f, b) = job("search it", a); r = f.go("press_key", ["keys": "return"]); ok("Return ignored: asks", f, r.bad && b.needed, r.text)
        a.confirms = true; (f, b) = job("search it", a); r = f.go("press_key", ["keys": "return"]); ok("Return by asking the box", f, !r.bad && a.log.last == "AXConfirm Search", r.text)

        // Only the real mouse would do.
        for (tool, args) in [("click", ["label": "Painting"]), ("drag", ["x1": 1, "y1": 1, "x2": 9, "y2": 9, "what": "Move it"]), ("click", ["label": "Lists", "count": 2])] as [(String, [String: Any])] {
            a = App(); a.names.append("Painting"); (f, b) = job("do it", a); r = f.go(tool, args); let first = r.bad && b.needed && a.log.isEmpty
            r = f.go("click", ["label": "Lists"]); ok("handed over: \(tool)", f, first && r.bad && a.log.isEmpty, r.text) }
        a = App(); a.canvas = true; (f, b) = job("play", a); r = f.go("click", ["x": 200, "y": 200, "what": "Press play"]); ok("a game", f, r.bad && b.needed && a.log.isEmpty, r.text)

        // Safety is the same as in front.
        func front(_ ask: String, _ l: String, _ bundle: String) -> [String] { let f = FakeScreen(ask) { _, _ in FakeScreen.page([l], bundle: bundle) }; _ = f.go("click", ["label": l]); return f.asked + f.clicks }
        for (ask, l, app) in [("open it", "Buy now $5", "some.app"), ("open it", "Delete note", "com.apple.Notes"), ("delete the note", "Delete note", "com.apple.Notes"), ("open it", "Send", "com.hnc.Discord"), ("open it", "Lists", "com.apple.Notes"), ("open it", "Lists", "com.apple.keychainaccess")] {
            a = App(app); a.names = [l]; (f, b) = job(ask, a); _ = f.go("click", ["label": l]); let want = front(ask, l, app)
            t("behind: judged as in front: \(ask), \(l)", f.asked + a.log.map { $0.replacingOccurrences(of: "AXPress ", with: "") } == want && f.clicks.isEmpty) }
        a = App("some.app"); a.names = ["Buy now $5"]; (f, b) = job("open it", a); f.k.ask = { _ in a.names = ["Buy now $50"]; return true }; r = f.go("click", ["label": "Buy now $5"]); ok("changed while they decided", f, r.bad && a.log.isEmpty, r.text)
        // The page warns, while the keyboard is in a text box outside the warning.
        a = App(); (f, b) = job("add milk", a); b.hands.warning = { "Your card will be charged $50" }
        r = f.steps([S("click", "label", "New note")]); ok("a page's warning is seen with the keyboard elsewhere", f, f.asked.count == 1 && a.log.isEmpty, r.text + "\(f.asked) \(a.log)")
        a = App(); a.dialog = ("Delete this note for ever? This can’t be undone.", ["Cancel", "OK"], "OK"); (f, b) = job("add milk", a)
        r = f.go("click", ["label": "OK", "what": "Confirm"]); ok("a dialog behind is judged by its words", f, a.log.isEmpty && r.bad, r.text + "\(a.log)")
        r = f.go("press_key", ["keys": "return"]); ok("and so is Return in it", f, a.log.isEmpty && r.bad, r.text + "\(a.log)")
        r = f.go("press_key", ["keys": "escape"]); ok("Escape presses its Cancel", f, a.log == ["AXPress Cancel"], r.text + "\(a.log)")
        for (l, s) in [("Password", false), ("Name", true), ("Security code", false)] { a = App(); a.box = l; a.role = "AXTextField"; a.secure = s; (f, b) = job("add milk", a)
            r = f.go("click", ["label": l]); let one = r.bad && a.log.isEmpty; a.picked = true; r = f.go("type_text", ["text": "milk"]); let two = r.bad && a.value.isEmpty; r = f.go("press_key", ["keys": "return"]); ok("never a secret box: \(l)", f, one && two && r.bad && a.log.isEmpty, r.text) }
        a = App(); a.box = "Note body"; a.picked = true; (f, b) = job("add it", a); r = f.go("type_text", ["text": "4242 4242 4242 4242"]); ok("no card numbers", f, r.bad && a.value.isEmpty, r.text)
        a = App(); (f, b) = job("add milk", a); r = f.go("type_text", ["text": "milk"]); ok("no box: nothing is typed", f, r.bad && a.log.isEmpty, r.text)

        // The user goes into that app themselves.
        a = App(); (f, b) = job("add milk", a); var there = true; Back.real = { there ? a.me.processIdentifier : own }; Screen.lastUserInput = Date()
        var held = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { held = a.log.isEmpty && b.sign == "Waiting for Notes"; there = false }
        r = f.go("click", ["label": "Lists"]); ok("waits while they use that app", f, held && !r.bad && a.log == ["AXPress Lists"] && r.took > 0.8, r.text)
        a = App(); a.box = "Note body"; a.picked = true; a.takes = false; there = false; (f, b) = job("add milk", a); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { there = true; Screen.lastUserInput = Date() }
        r = f.go("type_text", ["text": String(repeating: "a", count: 2000)]); ok("typing ends when they come in", f, r.bad && a.value.count < 1900 && !b.needed, r.text); there = false
        a = App(); (f, b) = job("add milk", a); there = true; Screen.lastUserInput = Date(); let k = f.k; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { k.halt() }
        r = f.go("click", ["label": "Lists"]); ok("Stop while waiting", f, r.bad && r.took < 1 && a.log.isEmpty, r.text); there = false
        a = App(); (f, b) = job("add milk", a); let k2 = f.k; a.after = { _ in k2.halt() }; r = f.steps([S("click", "label", "New note"), S("click", "label", "Lists")]); ok("Stop between steps", f, a.log == ["AXPress New note"], "\(a.log)")

        // Ordinary requests don't know that any of this exists.
        let g = FakeScreen("open it") { _, _ in FakeScreen.page(["Lists"]) }; r = g.go("click", ["label": "Lists"]); t("behind: ordinary clicks as before", g.clicks == ["Lists"] && !r.bad)
        t("behind: never the real mouse or keyboard", Back.trapped == 0)
        model(t)
        t("behind: never, in whole requests either", Back.trapped == 0)
    }

    static func words(_ t: (String, Bool) -> Void) {
        for (s, want) in [("in the background, add milk to my shopping list", "add milk to my shopping list"), ("Hey Eve, in the background open Notes", "open Notes"), ("open Spotify in the background", "open Spotify"), ("Open Notes and write a list in the background please.", "Open Notes and write a list"),
                          ("while I play, message Sam that I'm late", "message Sam that I'm late"), ("while I play Roblox open notes and add eggs", "open notes and add eggs"), ("while I'm playing look up the weather", "look up the weather"), ("quietly open Notes", "open Notes"), ("can you quietly add eggs to my list?", "add eggs to my list?"),
                          ("make a new note while I play", "make a new note"), ("do it in the background", "do it"), ("play some music in the background", "play some music"), ("make a new note in the background", "make a new note"), ("in the background can you close the old tabs", "close the old tabs")] {
            t("words: \(s) -> \(Back.words(s) ?? "nil")", Back.words(s) == want) }
        for s in ["change my desktop background", "set this as my background", "make the background blue", "open background settings", "change the background to a beach", "add a tree in the background", "remove the person in the background", "blur the background", "what is that noise in the background", "who is in the background",
                  "there is music in the background", "open the background apps list", "put a sunset in the background of my video", "add a dog to the picture in the background", "play it quietly", "speak quietly", "search for a new background", "in the background of the photo add a tree", "what happens while I play", "turn on background sounds", "find a cool background for my mac", "write while I", "open Notes", "stop"] {
            t("ordinary words: \(s) -> \(Back.words(s) ?? "nil")", Back.words(s) == nil) }
        let b = Back(); b.name = "Notes"
        t("a new request leaves the background", Back.choose("open Steam", was: b, going: false, follows: false).back == nil); t("more for the same job stays", Back.choose("also add eggs", was: b, going: true, follows: false).back === b)
        t("a short answer stays", Back.choose("the second one", was: b, going: false, follows: true).back === b); t("go ahead means nothing special unless asked", Back.choose("go ahead", was: b, going: false, follows: true).back === b)
        b.needed = true; let c = Back.choose("Go ahead.", was: b, going: false, follows: true); t("go ahead: in front", c.back == nil && c.note.contains("open_app Notes"))
    }

    /// Whole requests, with the pretend Claude of the trip checks.
    static func model(_ t: (String, Bool) -> Void) {
        let f = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-back-\(getpid()).py"), log = f.path + ".log", was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"]
        try? TripTests.script.write(to: f, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path); setenv("JARVIS_CLAUDE", f.path, 1); Screen.practice = true
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(atPath: log) }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        func said() -> String { (try? String(contentsOfFile: log, encoding: .utf8)) ?? "" }
        var a = App(), clicks: [String] = []; let m = Model(); Back.made = { a.fit($0) }
        m.tools.screen.fake = { _ in let mine = Back.here == nil; return AX.hop { mine ? FakeScreen.page(["Door", "Lamp"], title: "Mine") : a.look } }; m.tools.screen.fakeClick = { _, i in AX.hop { clicks.append(i?.label ?? "?") } }; m.tools.screen.live.fakeMoved = { nil }; m.tools.screen.fakeDo = { _, _ in nil }
        func begin(_ n: [String]) { m.fresh(); wait(0.2); Memory.shared.wipe(); a = App("some.app"); a.names = n; clicks = []; try? FileManager.default.removeItem(atPath: log); m.brain.warm(); wait(0.4) }

        begin(["Door", "Lamp"]); a.after = { _ in a.names = ["Garden", "Lamp"] }; m.submit("in the background click the alpha door"); var sign = false; wait(8) { if m.step == "Working in Notes" { sign = true }; return !m.busy }
        t("whole: done behind", a.log == ["AXPress Door"] && clicks.isEmpty); t("whole: a sign, and a note at the end: \(m.note ?? "-")", sign && m.note == "Done in Notes."); t("whole: Claude gets the words", said().contains("asked in the background click the alpha door")); t("whole: safety gets them without the extra", m.tools.request == "click the alpha door"); wait(1.4)

        begin(["Painting", "Door"]); a.names = ["Lamp"]; m.submit("open the alpha door"); wait(8) { !m.busy }; t("whole: ordinary requests stay in front", clicks == ["Door"] && a.log.isEmpty && m.tools.back == nil); wait(1.4)

        // Only the mouse would do: a note, and on with it once they say so.
        begin(["Door"]); a.canvas = true; let real = Back.made; Back.made = { b in real?(b); b.hands.ways = { _ in [] }; a.canvas = false }; m.submit("in the background click the alpha door"); wait(8) { !m.busy }
        t("whole: asks for the screen: \(m.note ?? "-")", m.note == Back.ask && a.log.isEmpty && clicks.isEmpty && m.tools.back?.needed == true); Back.made = real
        m.submit("go ahead"); wait(0.3); t("whole: go ahead", m.tools.back == nil && m.tools.request.contains("alpha door")); wait(8) { !m.busy }; t("whole: then in front, told what to do", said().contains("asked go ahead|[The user lets you have the screen") && a.log.isEmpty); wait(1.4)

        begin(["Door"]); a.after = { _ in }; a.before = { usleep(400_000) }; m.submit("in the background click the alpha door"); wait(3) { m.brain.handed }; wait(0.1); m.stop(); wait(1.5); t("whole: stop", a.log.isEmpty && !m.busy && m.tools.back == nil)
        m.fresh()
    }
}
#endif
