#if TESTING
import AppKit

enum NativeTests {
    static func run(_ t: (String, Bool) -> Void) {
        typealias E = Native.Entry
        let m = [E(title: "New Window", path: ["File"]), E(title: "Export as PDF…", path: ["File"]), E(title: "Duplicate", path: ["File"]), E(title: "Close Tab", path: ["File"]), E(title: "Undo Typing", path: ["Edit"]), E(title: "Paste", path: ["Edit"], enabled: false),
                 E(title: "Bold", path: ["Format", "Font"]), E(title: "Bold", path: ["View", "Styles"]), E(title: "Move to Trash", path: ["File"]), E(title: "Send Message", path: ["Message"]), E(title: "Buy Now…", path: ["Store"])]
        func f(_ s: String) -> String { switch Native.find(Native.parts(s), m) { case .one(let e): return (e.path + [e.title]).joined(separator: ">"); case .many(let h): return "many \(h.count)"; case .none: return "none" } }
        t("menu: whole path", f("File > Export as PDF...") == "File>Export as PDF…"); t("menu: name only", f("duplicate") == "File>Duplicate"); t("menu: longer name", f("Edit > Undo") == "Edit>Undo Typing"); t("menu: two of them", f("Bold") == "many 2")
        t("menu: told apart", f("Format > Bold") == "Format>Font>Bold"); t("menu: wrong menu", f("View > Duplicate") == "none"); t("menu: part of a word", f("Dup") == "none"); t("menu: empty", f(" > ") == "none")

        // Whole steps, on a pretend app.
        func go(_ ask: String, _ label: String, bundle: String = "some.app", yes: Bool = false) -> (f: FakeScreen, r: (text: String, bad: Bool, took: Double), chose: [String]) {
            var c: [String] = []; let f = FakeScreen(ask) { _, _ in FakeScreen.page(["A", "B"] + (c.isEmpty ? [] : ["Copy of A"]), bundle: bundle) }
            f.k.screen.fakeMenus = m; f.k.screen.fakeChose = { c.append($0.title) }; f.k.ask = { [unowned f] q in f.asked.append(q); return yes }
            let r = f.go("steps", ["steps": [["do": "menu", "label": label]], "then": "done"]); return (f, r, c)
        }
        var g = go("duplicate this", "File > Duplicate"); t("menu step: \(g.r)", g.chose == ["Duplicate"] && !g.r.bad && g.f.asked.isEmpty && g.f.plain); print("a menu command takes", String(format: "%.2f s", g.r.took))
        g = go("paste it", "Edit > Paste"); t("menu step: greyed out", g.r.bad && g.chose.isEmpty && g.r.text.contains("greyed out"))
        g = go("make it bold", "Bold"); t("menu step: asks which", g.r.bad && g.chose.isEmpty && g.r.text.contains("Format > Font > Bold"))
        g = go("export it", "File > Export"); t("menu step: near miss", g.chose == ["Export as PDF…"])
        g = go("print it", "File > Print"); t("menu step: missing", g.r.bad && g.chose.isEmpty && g.r.text.contains("no such command"))
        g = go("tidy this window", "Store > Buy Now"); t("menu step: buying needs a yes: \(g.f.asked) \(g.r.text.prefix(80))", g.chose.isEmpty)
        g = go("show me the inbox", "Message > Send Message"); t("menu step: unasked sending: \(g.r.text.prefix(80))", g.chose.isEmpty)
        g = go("open it", "File > Duplicate", bundle: "com.apple.Passwords"); t("menu step: password manager", g.chose.isEmpty)

        // Straight to the Mac.
        var told: [String] = []; Native.fake = { told.append($0) }; let home = Native.home, tmp = NSTemporaryDirectory() + "eve-native-\(getpid())", fm = FileManager.default
        try? fm.createDirectory(atPath: tmp + "/Documents/Old", withIntermediateDirectories: true); try? fm.createDirectory(atPath: tmp + "/Library/Mail", withIntermediateDirectories: true); try? fm.createDirectory(atPath: tmp + "/.ssh", withIntermediateDirectories: true)
        Native.home = tmp; defer { Native.fake = nil; Native.home = home; try? fm.removeItem(atPath: tmp) }
        func one(_ ask: String, _ s: [String: Any], yes: Bool = false) -> (f: FakeScreen, r: (text: String, bad: Bool, took: Double)) {
            let f = FakeScreen(ask) { _, _ in FakeScreen.page(["A"]) }; f.k.ask = { [unowned f] q in f.asked.append(q); return yes }; return (f, f.go("steps", ["steps": [s], "then": "done"]))
        }
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd'T'HH:mm"; let soon = d.string(from: Date().addingTimeInterval(7200)), past = d.string(from: Date().addingTimeInterval(-7200))
        var o = one("remind me to buy milk at five", ["do": "remind", "text": "Buy milk", "when": soon]); t("remind: \(told) \(o.r.text.prefix(80))", told.count == 1 && told[0].hasPrefix("remind Buy milk") && !o.r.bad && o.f.plain && o.f.asked.isEmpty); print("a reminder takes", String(format: "%.2f s", o.r.took))
        t("remind: shows what it kept: \(o.f.k.receipt ?? "-")", o.f.k.receipt?.hasPrefix("Reminder: Buy milk, ") == true); o.f.k.begin(); t("remind: only for that job", o.f.k.receipt == nil)
        t("dates: \(Brain.now(d.date(from: "2026-12-27T13:50")!))", { let s = Brain.now(d.date(from: "2026-12-27T13:50")!); return s.hasPrefix("Sunday 2026-12-27 13:50") && s.contains("Fri 2027-01-01") && s.hasSuffix("Sun 2027-01-03") }())
        o = one("remind me", ["do": "remind", "text": "x", "when": past]); t("remind: in the past", o.r.bad && told.count == 1); o = one("remind me", ["do": "remind", "text": "x", "when": "tomorrow"]); t("remind: no such time", o.r.bad && told.count == 1)
        o = one("dentist on friday", ["do": "event", "text": "Dentist", "when": soon, "until": past]); t("event: backwards", o.r.bad && told.count == 1); o = one("dentist", ["do": "event", "text": "Dentist", "when": soon]); t("event", !o.r.bad && told.count == 2)
        o = one("dark mode", ["do": "appearance", "to": "dark"]); t("dark", !o.r.bad && told.last == "tell System Events dark"); o = one("dark mode", ["do": "appearance", "to": "\" & (do shell script"]); t("dark: nothing else", o.r.bad && told.count == 3)
        o = one("note this", ["do": "note", "text": "List\n<b>eggs & milk"]); t("note: \(told.last ?? "")", told.last == "tell Notes <div><b>List</b></div><div>&lt;b&gt;eggs &amp; milk</div>"); o = one("note my card", ["do": "note", "text": "4111 1111 1111 1111"]); t("note: no cards", o.r.bad && told.count == 4)
        t("time: day", Native.time("2026-12-28")?.day == true && Native.time("2026-13-40") == nil)

        func has(_ p: String) -> Bool { fm.fileExists(atPath: tmp + "/" + p) }
        func put(_ p: String, _ s: String) { fm.createFile(atPath: tmp + "/" + p, contents: Data(s.utf8)) }
        func file(_ op: String, _ p: String, _ to: String = "", _ ask: String = "rename and move my files") -> Bool { !one(ask, ["do": "file", "op": op, "path": p, "to": to]).r.bad }
        put("Documents/a.txt", "a"); put("Documents/b.txt", "b"); put(".ssh/key", "k"); put("Library/Mail/x.txt", "x")
        t("file: rename keeps its kind", file("rename", "~/Documents/a.txt", "homework") && has("Documents/homework.txt") && !has("Documents/a.txt"))
        t("file: never replaces", !file("rename", "~/Documents/homework.txt", "b.txt") && !file("copy", "~/Documents/homework.txt", "~/Documents/b.txt") && (try? String(contentsOfFile: tmp + "/Documents/b.txt", encoding: .utf8)) == "b")
        t("file: moves into a folder", file("move", "~/Documents/homework.txt", "~/Documents/Old") && has("Documents/Old/homework.txt")); t("file: a new folder", file("new_folder", "~/Documents/School/Maths") && has("Documents/School/Maths")); t("file: only once", !file("new_folder", "~/Documents/School/Maths"))
        t("file: copies", file("copy", "~/Documents/b.txt", "~/Documents/Old") && has("Documents/b.txt") && has("Documents/Old/b.txt")); t("file: capitals", file("rename", "~/Documents/b.txt", "B.txt"))
        t("file: no way out by name", !file("rename", "~/Documents/b.txt", "../../x") && !file("rename", "~/Documents/b.txt", ".hidden")); t("file: hidden and private places", !file("move", "~/.ssh/key", "~/Documents") && !file("copy", "~/Library/Mail/x.txt", "~/Documents") && !file("move", "~/Documents/b.txt", "~/.ssh"))
        t("file: outside", !file("copy", "/etc/hosts", "~/Documents") && !file("copy", "~/Documents/../../../../../../etc/hosts", "~/Documents")); t("file: main folders stay", !file("move", "~/Documents", "~/Elsewhere") && !file("rename", "~/Documents", "Docs"))
        try? fm.createSymbolicLink(atPath: tmp + "/Documents/way", withDestinationPath: tmp + "/.ssh"); t("file: no way round by a link", !file("copy", "~/Documents/way/key", "~/Documents/Old") && !file("move", "~/Documents/b.txt", "~/Documents/way") && !has(".ssh/b.txt") && !has(".ssh/B.txt"))
        put("Documents/c.txt", "c"); let q = one("what's the weather", ["do": "file", "op": "move", "path": "~/Documents/c.txt", "to": "~/Documents/Old"]); t("file: unasked needs a yes: \(q.f.asked)", q.f.asked.count == 1 && q.r.bad && has("Documents/c.txt"))
        // Saying a command's own name, without Claude.
        let bar: [Native.Entry] = [("File", "Duplicate"), ("File", "Export as PDF…"), ("File", "Print…"), ("File", "Move to Trash"), ("File", "Close Window"), ("Edit", "Find…"), ("Edit", "Paste"), ("View", "Zoom In"), ("View", "Show Sidebar"), ("View", "Left"), ("Format", "Bold"), ("Insert", "Table"), ("Insert", "Page Break"), ("A", "Twin"), ("B", "Twin"), ("History", "Funny Cats")].map { .init(title: $0.1, path: [$0.0]) } + [.init(title: "Undo Crop", path: ["Edit"], enabled: false), .init(title: "Essay One", path: ["File", "Open Recent"])]
        for (q, want) in [("duplicate", "Duplicate"), ("Duplicate this document.", "Duplicate"), ("hey eve can you duplicate it please", "Duplicate"), ("zoom in", "Zoom In"), ("show the sidebar", "Show Sidebar"), ("make it bold", "Bold"), ("find", "Find…"), ("click page break", "Page Break"), ("choose table from the insert menu", "Table"),
                          ("export as a pdf", nil), ("print this", nil), ("move to trash", nil), ("close window", nil), ("paste", nil), ("left", nil), ("twin", nil), ("undo crop", nil), ("funny cats", nil), ("essay one", nil), ("duplicate this and move it to my desktop", nil), ("what does duplicate do", nil), ("don't duplicate it", nil), ("bold the title", nil), ("a table of my grades", nil), ("", nil)] as [(String, String?)] {
            let g = MenuBook.match(q, bar)?.title; t("menu name: \(q) -> \(g ?? "nil")", g == want)
        }
        MenuBook.shared.set("x.app", bar)
        var label = ""; if case .act("menu", let a, _, _, true)? = Model.quick("duplicate this", in: ["steam": "Steam"], front: "x.app") { label = a["label"] ?? "" }
        t("menu name: instant", label == "File > Duplicate")
        do { var chose: [String] = []; let f = FakeScreen("duplicate this") { _, _ in FakeScreen.page(["A"]) }; f.k.screen.fakeMenus = bar; f.k.screen.fakeChose = { chose.append($0.title) }; var at = 0.0; let t0 = Date(); f.k.screen.fakeChose = { chose.append($0.title); at = Date().timeIntervalSince(t0) }
            let r = Tools.$instant.withValue(true) { f.go("menu", ["label": label, "what": "Choose Duplicate"]) }
            t("menu name: runs \(r.text.prefix(80))", chose == ["Duplicate"] && !r.bad); print("chosen after", String(format: "%.3f s", at)) }
        t("menu name: another app", Model.quick("duplicate this", in: ["steam": "Steam"], front: "y.app") == nil); MenuBook.shared.set("", [])
    }
}
#endif
