#if TESTING
import AppKit

/// "Watch me", from the first word to the job done again, on pretend screens. Nothing here looks at what the user is really doing.
enum TeachTests {
    typealias Spot = Lesson.Spot
    static func run(_ t: (String, Bool) -> Void) {
        let practice = Screen.practice, front = Memory.pretend; Screen.practice = true; defer { Screen.practice = practice; Memory.pretend = front; Tools.pane = nil; Taught.shared.wipe() }
        let chrome = "com.google.Chrome", word = "com.microsoft.Word", app = "some.app"
        words(t); names(t)

        // Watching.
        func box(_ l: String, _ n: Int, _ b: String = app, page: Bool = false, role: String = "AXTextField", value: String = "", secure: Bool = false, title: String = "") -> Spot { Spot(label: l, role: role, bundle: b, app: b == app ? "Some" : b == word ? "Microsoft Word" : "Google Chrome", title: title, value: value, secure: secure, page: page, x: 0.5, y: 0.5, box: n) }
        func button(_ l: String, _ b: String = app, page: Bool = false, role: String = "AXButton") -> Spot { box(l, 0, b, page: page, role: role) }
        func type(_ l: Lesson, _ s: String, _ b: Spot, hidden: Bool = false) { for c in s { l.key(c == " " ? "space" : String(c).lowercased(), [], text: String(c), b, hidden: hidden) } }
        func show(_ f: (Lesson) -> Void) -> [String] { let l = Lesson(); f(l); return l.finish().map { $0.kind + ":" + ($0.kind == "type" ? $0.text : $0.kind == "click" ? $0.label : $0.kind == "menu" ? $0.path.joined(separator: ">") : $0.name) } }
        func check(_ n: String, _ want: [String], _ f: (Lesson) -> Void) { let g = show(f); t("teach \(n): \(g)", g == want) }
        let search = box("Search", 1)
        check("click, type, return", ["app:Some", "click:Library", "type:road trip", "key:return", "click:Play all"]) { l in l.click(button("Library")); l.click(search); type(l, "road trip", search); l.key("return", [], search); l.click(button("Play all")) }
        check("apps in a row", ["app:Word", "app:Spotify"]) { l in l.click(button("Word", "com.apple.dock")); l.app("Word", word); l.app("Spotify", "com.spotify.client") }
        check("letters taken back", ["app:Some", "type:cat", "key:tab"]) { l in type(l, "catt", search); l.key("delete", [], search); l.key("tab", [], search) }
        check("edited in the middle: what the box says", ["app:Some", "type:cart"]) { l in type(l, "cat", search); l.key("left", [], search); type(l, "r", search); l.value("cart", box: 1) }
        check("select all, then typed over", ["app:Some", "type:dogs"]) { l in l.key("a", ["cmd"], search); type(l, "dogs", search) }
        t("teach over what was there", { let l = Lesson(); l.key("a", ["cmd"], search); type(l, "dogs", search); return l.finish().last?.clear == true }())
        check("two clicks at once", ["app:Some", "click:essay"]) { l in l.click(button("essay")); l.click(button("essay"), count: 2) }
        check("shortcuts and repeats", ["app:Microsoft Word", "key:cmd+s", "key:down"]) { l in let w = box("", 3, word, role: "AXGroup"); l.key("s", ["cmd"], text: "s", w); for _ in 0..<3 { l.key("down", [], w) } }
        check("menu bar", ["app:Some", "menu:File>Export"]) { l in l.click(button("File", role: "AXMenuBarItem")); var i = button("Export", role: "AXMenuItem"); i.path = ["File", "Export"]; l.click(i) }
        check("dragging a file is theirs", ["app:Some", "gap:drag \"essay\""]) { l in l.click(button("essay")); l.dragged() }
        check("a window moved", ["app:Some"]) { l in l.click(button("", role: "AXWindow")); l.dragged() }
        check("Eve's own bar and the Mac's switcher", []) { l in l.click(button("Done", "local.eve.app")); l.key("tab", ["cmd"], search); l.app("Eve", "local.eve.app") }

        // Web pages.
        let bar = box("Address and search bar", 5, chrome), link = button("Inbox", chrome, page: true, role: "AXLink")
        check("an address typed becomes the page", ["app:Google Chrome", "url:https://docs.google.com/document/d/abc", "click:Inbox"]) { l in l.app("Google Chrome", chrome); l.page("https://old.com/", in: chrome); l.key("t", ["cmd"], text: "t", bar); type(l, "docs.google", bar); l.key("return", [], bar); l.page("https://docs.google.com/document/d/abc#top", in: chrome); l.click(link) }
        check("another tab becomes the page", ["app:Google Chrome", "url:https://b.com/x"]) { l in l.app("Google Chrome", chrome); l.page("https://a.com/", in: chrome); l.click(button("B - tab", chrome, role: "AXRadioButton")); l.page("https://b.com/x", in: chrome) }
        check("a link stays a click, from the page it was on", ["app:Google Chrome", "url:https://a.com/", "click:Inbox"]) { l in l.app("Google Chrome", chrome); l.page("https://a.com/", in: chrome); l.click(link); l.page("https://a.com/inbox", in: chrome) }
        check("another browser: as it was done", ["app:Google Chrome", "key:cmd+l", "type:a.com", "key:return"]) { l in l.home = { _ in false }; l.key("l", ["cmd"], text: "l", bar); type(l, "a.com", bar); l.key("return", [], bar); l.page("https://a.com/", in: chrome) }
        for (a, w) in [("https://a.com/p?id=5&token=abc123", "https://a.com/p?id=5"), ("https://www.google.com/search?q=cats&ei=xyz&ved=1", "https://www.google.com/search?q=cats"), ("https://a.com/reset/9f8e7d6c", "https://a.com/"), ("https://me:pw@a.com/", nil), ("chrome://newtab/", nil), ("file:///Users/me/a.html", nil), ("https://a.com/cb?code=99&state=1#x", "https://a.com/cb")] as [(String, String?)] { t("teach address \(a) -> \(Secret.address(a) ?? "nil")", Secret.address(a) == w) }

        // Secrets.
        func hidden(_ n: String, _ secret: String, _ f: (Lesson) -> Void) {
            let l = Lesson(); f(l); let s = l.finish(), file = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-teachtest-\(getpid()).json"); let k = Taught(file); k.keep(.init(name: "x", steps: s)); defer { k.wipe() }
            let raw = (try? String(contentsOf: file, encoding: .utf8)) ?? secret; t("teach never keeps \(n): \(s.map { $0.kind + " " + $0.name + $0.text })", !raw.contains(secret) && s.contains { $0.kind == "gap" })
        }
        let user = box("Email", 7, chrome, page: true), pass = box("password field", 8, chrome, page: true, secure: true)
        check("a sign-in", ["app:Google Chrome", "type:me@a.com", "key:tab", "gap:type your password", "click:Home"]) { l in type(l, "me@a.com", user); l.key("tab", [], user); l.click(pass); type(l, "hunter2", pass, hidden: true); l.key("return", [], pass, hidden: true); l.click(button("Sign in", chrome, page: true)); l.click(button("Home", chrome, page: true)) }
        hidden("a password", "hunter2") { l in type(l, "hunter2", pass) }
        hidden("a password while the keyboard is private", "hunter2") { l in type(l, "hunter2", box("Name", 1), hidden: true) }
        hidden("a password that is shown", "hunter2") { l in type(l, "hunter2", box("Password", 1)) }
        hidden("a password as dots", "hunter2") { l in let b = box("Unlock", 1); type(l, "hunter2", b); l.value("•••••••", box: 1) }
        hidden("a password in a box that can't be seen", "hunter2") { l in type(l, "hunter2", Spot(bundle: app, app: "Some")) }
        hidden("a password in a terminal", "hunter2") { l in let b = box("shell", 1, "com.apple.Terminal", role: "AXTextArea"); type(l, "hunter2", b); l.value("me@mac ~ % sudo ls\nPassword:", box: 1); l.key("return", [], b) }
        hidden("a password written down", "hunter2") { l in type(l, "my wifi password is hunter2", box("", 1, "com.apple.Notes", role: "AXTextArea")) }
        hidden("a password manager", "hunter2") { l in l.app("Passwords", "com.apple.Passwords"); let b = box("hunter2", 1, "com.apple.Passwords"); type(l, "hunter2", b); l.click(b) }
        hidden("a slow app's typing", "hunter2") { l in for c in "hunter2" { l.key(String(c), [], text: String(c), box("Name", 1), late: true) } }
        t("teach says so when typing can't be seen", { let l = Lesson(); l.unseen(box("Name", 1)); return l.finish().map(\.kind) == ["app", "gap"] }())
        hidden("something pasted", "sekret") { l in let b = box("Notes", 1); l.key("v", ["cmd"], text: "v", b); l.value("sekret", box: 1); type(l, "sekret", b) }
        hidden("something pasted, then trimmed", "sekret") { l in let b = box("Notes", 1); l.key("v", ["cmd"], text: "v", b); l.value("sekretz", box: 1); l.key("delete", [], Spot(label: "Notes", role: "AXTextField", bundle: app, app: "Some", value: "sekretz", box: 1)); l.value("sekret", box: 1); l.key("return", [], b) }
        hidden("something pasted, clicked again, then trimmed", "sekret") { l in let b = box("Notes", 1); l.key("v", ["cmd"], text: "v", b); var c = box("Notes", 2); c.value = "sekretz"; l.click(c); l.key("delete", [], c); l.value("sekret", box: 2); l.key("return", [], c) }
        hidden("what a box already said", "sekret") { l in var b = box("Notes", 1); b.value = "sekretz"; l.key("delete", [], b); l.value("sekret", box: 1); l.key("return", [], b) }
        t("teach leaves menu paste to the user", { for s in [Spot(role: "AXMenuItem", bundle: app, app: "Some", path: ["Edit", "Paste"]), Spot(label: "Paste and Match Style", role: "AXMenuItem", bundle: app, app: "Some")] { let l = Lesson(); l.click(s); if l.finish().contains(where: { $0.kind == "click" || $0.kind == "menu" }) || !l.finish().contains(where: { $0.kind == "gap" }) { return false } }; return true }())
        for s in ["no", "No thanks.", "wait", "nothing", "never mind", "stop", "yes", "hold on"] { t("teach no name: \(s)", Teach.tidy(s) == nil) }
        for s in ["watch me", "Watch me do my homework", "Eve, watch this", "Hey Eve, let me show you how to pay the bills"] { t("teach meant: \(s)", Teach.meant(s)) }
        for s in ["watch this", "learn this", "I'll show you", "let me show you how to cook rice", "watch me jump over this"] { t("teach not meant aloud: \(s)", !Teach.meant(s)) }
        hidden("a card number", "4242") { l in type(l, "4242 4242 4242 4242", box("Number", 1)) }
        hidden("a card number in four boxes", "4242") { l in for n in 1...4 { type(l, "4242", box("Digits", n)) } }
        hidden("a card number in a spreadsheet", "42424") { l in for (n, p) in ["424242", "424242", "4242"].enumerated() { type(l, p, box("Cell", n + 1, "com.microsoft.Excel")); l.key("tab", [], box("Cell", n + 1, "com.microsoft.Excel")) } }
        hidden("a code", "481516") { l in type(l, "481516", box("Verification code", 1)) }
        hidden("a code with no name", "481516") { l in type(l, "481516", box("", 1, chrome, page: true)) }
        hidden("a code with letters", "G-4815") { l in type(l, "G-4815", box("", 1, chrome, page: true, title: "Enter your verification code")) }
        t("teach never keeps a code in six boxes", { let l = Lesson(); for (n, c) in "481516".enumerated() { type(l, String(c), box("Digit", n + 1, chrome, page: true)) }; let s = l.finish(); return !s.contains { $0.kind == "type" } && s.contains { $0.kind == "gap" } }())
        hidden("a key", "sk-abc") { l in type(l, "sk-abc123def456ghi789jkl0", box("Name", 1)) }
        hidden("a card number on a button", "4242") { l in l.click(button("Card 4242 4242 4242 4242")); l.click(pass) }
        t("teach keeps ordinary numbers", { let l = Lesson(); type(l, "2026", box("", 1, word, role: "AXTextArea")); type(l, "level 12", box("Name", 2)); return l.finish().filter { $0.kind == "type" }.count == 2 }())

        // The file: readable, only for this user, and gone when asked.
        do {
            let f = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-taughtfile-\(getpid()).json"), k = Taught(f); k.keep(.init(name: "homework setup", steps: [.init(kind: "app", name: "Word", app: word)]))
            let mode = (try? FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int) ?? 0
            t("teach file is private", mode == 0o600 && Taught(f).names == ["homework setup"] && Taught(f).exact("homework setup")?.steps == k.exact("homework setup")?.steps); k.keep(.init(name: "Home Work set-up", steps: [])); t("teach same name replaces", k.names == ["Home Work set-up"])
            k.wipe(); t("teach file wiped", !FileManager.default.fileExists(atPath: f.path) && k.names.isEmpty)
            Taught.shared.keep(.init(name: "a job", steps: [])); Memory.shared.wipe(); t("teach memory wipe takes it too", Taught.shared.names.isEmpty)
        }
        rules(t); replay(t); whole(t)
    }

    private static func words(_ t: (String, Bool) -> Void) {
        for (s, n) in [("watch me", nil), ("Hey Eve, watch me", nil), ("learn this", nil), ("watch this", nil), ("let me show you something", nil), ("let me show you how to set up my homework", "set up my homework"), ("watch me do my homework setup", "homework setup"), ("I'll show you how to do the morning tabs", "morning tabs"), ("I want to teach you how to post a video", "post a video"), ("watch me and call it homework setup", "homework setup"), ("watch me do this", nil), ("show you how I open my class", "open my class")] as [(String, String?)] { let g = Teach.start(s); t("teach starts: \(s) -> \(g?.name ?? "-")", g != nil && g?.name == n) }
        for s in ["watch this video", "learn this song", "show me how to cook rice", "watch the news", "don't watch me", "how do I teach you", "play watch me", "open Word", "let me see", "let me show you something funny"] { t("teach doesn't start: \(s)", Teach.start(s) == nil) }
        for (s, o, n) in [("done", true, nil), ("Okay, I'm done.", true, nil), ("that's it", true, nil), ("stop", true, nil), ("call it homework setup", false, "homework setup"), ("done, call it homework setup", true, "homework setup"), ("that's it, and name it Morning Tabs", true, "Morning Tabs"), ("it's called my homework", false, "homework")] as [(String, Bool, String?)] { let e = Teach.end(s); t("teach ends: \(s)", e?.over == o && e?.name == n) }
        for s in ["it", "I done my homework", "open Word", "all", "what do I call it", "call it that", "call it done", "I told him to call it a day"] { t("teach goes on: \(s)", Teach.end(s) == nil) }
    }
    private static func names(_ t: (String, Bool) -> Void) {
        let k = Taught(URL(fileURLWithPath: NSTemporaryDirectory() + "eve-names-\(getpid()).json")); defer { k.wipe() }
        for n in ["homework setup", "open wood", "level 1 start", "level 2 start", "open Discord", "gym"] { k.keep(.init(name: n, steps: [])) }
        func hit(_ s: String, built: Bool = false) -> String? { k.asked(s) { built }?.name }
        for (s, w) in [("do homework setup", "homework setup"), ("homework setup", "homework setup"), ("Run my home work set up please", "homework setup"), ("Hey Eve, can you do the homework setup", "homework setup"), ("do homework step", "homework setup"), ("homework sit up", "homework setup"), ("start homework setup", "homework setup"), ("do homework setup again", "homework setup"), ("do level 2 start", "level 2 start"), ("gym", "gym"), ("open wood", "open wood")] { t("teach name: \(s) -> \(hit(s) ?? "-")", hit(s) == w) }
        for s in ["open Word", "do my homework", "don't do homework setup", "do level 3 start", "delete homework setup", "what is homework setup", "do gem", "do homework setup and then open YouTube", "write about my homework setup", "do it"] { t("teach not a name: \(s) -> \(hit(s) ?? "-")", hit(s) == nil) }
        t("teach built-in wins, unless they say do", hit("open Discord", built: true) == nil && hit("do open Discord", built: true) == "open Discord" && hit("run open Discard", built: true) == nil)
    }
    /// What showing a job allows, and what it never does.
    private static func rules(_ t: (String, Bool) -> Void) {
        let i = Tools.shown; t("teach allows only ordinary things: \(i.wanted.map(\.rawValue).sorted())", i.checks && i.refused.isEmpty && i.wanted.isDisjoint(with: [.send, .share, .call, .money, .erase, .trash, .uninstall, .install, .secure, .discard, .allow, .signIn, .signOut, .power]) && !i.pays && !i.plans)
        func v(_ l: String, _ b: String = "some.app", alert: String? = nil, role: String = "AXButton") -> Verdict { Safety.click(bundle: b, label: l, described: "Click \(l)", role: role, alert: alert, intent: i) }
        func asks(_ v: Verdict) -> Bool { if case .ask = v { return true }; return false }
        for l in ["Library", "Play", "Follow", "Next", "Bold", "Save", "Dark mode", "Close", "New document"] { t("teach ordinary: \(l)", v(l) == .allow) }
        for l in ["Send", "Post", "Publish", "Submit", "Buy now", "Pay $5", "Place order", "Delete", "Delete forever", "Empty Trash", "Uninstall", "Install", "Share", "Call", "Reply all and send", "Add Friend"] { t("teach asks first: \(l) \(v(l))", asks(v(l))) }
        t("teach asks about losing work", asks(v("Don't Save", alert: "Do you want to save the changes?")) && asks(v("OK", alert: "Delete 3 photos? This can't be undone.")))
        t("teach security isn't ordinary", [v("Turn off Firewall", "com.apple.systempreferences", role: "AXCheckBox"), v("Screen Sharing", "com.apple.systempreferences", role: "AXCheckBox"), v("Unlock", "com.apple.Passwords")].allSatisfy { $0 != .allow })
        for (b, f, r) in [("net.whatsapp.WhatsApp", "Message", "AXTextArea"), ("com.hnc.Discord", "Message #general", "AXTextArea"), ("com.google.Chrome", "Write a comment", "AXTextArea")] { t("teach Return that sends is asked: \(b)", asks(Safety.key("return", mods: [], bundle: b, focusIsSearch: false, focusIsText: true, draft: "hi", role: r, focus: f, intent: i))) }
        t("teach Return that looks up isn't", Safety.key("return", mods: [], bundle: "com.google.Chrome", focusIsSearch: true, focusIsText: true, draft: "cats", role: "AXTextField", focus: "search", intent: i) == .allow)
    }

    private static func P(_ n: [String], _ title: String = "Home", app: String = "some.app", boxes: [String] = [], on: String = "", value: String = "", dialog: Bool = false) -> Look {
        var l = FakeScreen.page(n, title: title, bundle: app); l.dialog = dialog
        for (k, b) in boxes.enumerated() { var i = FakeScreen.item(7_000 + k, "TextField", b, y: 500 + Double(k) * 30); i.focused = b == on; i.value = i.focused ? value : ""; l.items.append(i) }; return l
    }
    private static func C(_ l: String, x: Double = 0, y: Double = 0) -> Taught.Step { .init(kind: "click", label: l, role: "AXButton", app: "some.app", x: x, y: y) }
    private static func replay(_ t: (String, Bool) -> Void) {
        Memory.pretend = "some.app"
        func go(_ f: FakeScreen, _ s: [Taught.Step], from n: Int = 0, yes: Bool = false) -> (r: Tools.Followed, took: Double) {
            let d = DispatchSemaphore(value: 0), began = Date(), e = f.k.epoch; var r = Tools.Followed.off; f.t0 = began; f.k.ask = { q in f.asked.append(q); return yes }
            Task.detached { r = await Tools.$mine.withValue(e) { await f.k.follow(.init(name: "x", steps: s), from: n) }; d.signal() }
            while d.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }; return (r, Date().timeIntervalSince(began))
        }
        /// Three pages, each a moment behind the click.
        func world(_ lag: Double = 0.25) -> FakeScreen { FakeScreen("do x") { s, f in let n = f.clicks.count, k = n > 0 && s < lag ? n - 1 : n; return [P(["Home", "Library"], "Start"), P(["Home", "Playlists"], "Library"), P(["Home", "Party"], "Playlists")][min(k, 2)] } }
        var f = world(), a = go(f, [C("Library"), C("Playlists")]); t("teach repeats: \(a.r) \(String(format: "%.2f", a.took)) s", a.r == .done && f.clicks == ["Library", "Playlists"] && a.took < 1.2 && f.asked.isEmpty)
        f = world(1.5); a = go(f, [C("Library"), C("Playlists")]); t("teach waits for a slow page \(String(format: "%.2f", a.took))", a.r == .done && f.clicks.count == 2 && a.took > 1.4)
        f = world(); a = go(f, [C("Library"), C("Nowhere"), C("Party")]); t("teach lost: \(a.r)", { if case .lost(1, _) = a.r { return f.clicks == ["Library"] }; return false }())
        // A send asks every time, and a no ends the job.
        let send = [C("Library"), C("Send"), C("Send"), C("Party")]
        f = FakeScreen("do send the news") { _, f in P(["Library", "Send", "Party", "n\(f.clicks.count)"], "Page " + String(repeating: "x", count: f.clicks.count)) }; a = go(f, send, yes: true); t("teach asks before every send: \(f.asked)", a.r == .done && f.asked.count == 2 && f.clicks == ["Library", "Send", "Send", "Party"])
        f = FakeScreen("do send the news") { _, f in P(["Library", "Send", "Party"], "Page " + String(repeating: "x", count: f.clicks.count)) }; a = go(f, send); t("teach a no ends it", a.r == .no && f.asked.count == 1 && f.clicks == ["Library"])
        for l in ["Buy now", "Pay $5", "Delete account", "Post"] { f = FakeScreen("buy it, delete it, post it") { _, _ in P(["Home", l]) }; a = go(f, [C(l)]); t("teach \(l) needs a yes", a.r == .no && f.clicks.isEmpty && f.asked.count == 1) }
        // A part that is the user's.
        let gap = [C("Library"), .init(kind: "gap", name: "type your password"), C("Playlists")]
        f = world(); a = go(f, gap); let held = a.r == .yours(1) && f.clicks == ["Library"]; a = go(f, gap, from: 2); t("teach stops at the user's part, then goes on", held && a.r == .done && f.clicks == ["Library", "Playlists"])
        // Alike buttons, and a counter that has moved on.
        let two = { () -> Look in var l = P(["Home"]); for n in 0..<2 { l.items.append(FakeScreen.item(60 + n, "Button", "Open", y: 100 + Double(n) * 200)) }; return l }(); Tools.pane = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        t("teach the one that was shown", Tools.pick(C("Open", x: 0.14, y: 0.31), two, window: Tools.pane)?.id == 61 && Tools.pick(C("Open", x: 0.14, y: 0.21), two, window: Tools.pane) == nil && Tools.pick(C("Open"), two, window: nil) == nil)
        t("teach counters", Tools.pick(C("Inbox (3)"), P(["Inbox (12)"]), window: nil) != nil && Tools.pick(C("Level 1"), P(["Level 2"]), window: nil) == nil && Tools.pick(C("Send"), P(["Don't send"]), window: nil) == nil)
        // Boxes, keys and pages, written down by the pretend screen.
        var did: [String] = []; let type = Taught.Step(kind: "type", label: "Search", role: "AXTextField", app: "some.app", text: "road trip", blank: true), ret = Taught.Step(kind: "key", name: "return", role: "AXTextField", app: "some.app")
        func typing(_ old: String) -> FakeScreen { did = []; let f = FakeScreen("do x") { _, f in P(["Home"], boxes: ["Search", "Name"], on: f.clicks.last ?? "", value: old) }; f.k.screen.fakeDo = { n, a in guard n != "click" else { return nil }; did.append(n + " " + ((a["text"] ?? a["keys"] ?? a["url"] ?? a["name"]) as? String ?? "")); return "Did it." }; return f }
        f = typing(""); a = go(f, [.init(kind: "app", name: "Some", app: "some.app"), .init(kind: "url", name: "https://a.com/", app: "some.app"), type, ret]); t("teach finds the box, types and presses: \(did) \(a.r) \(f.clicks)", a.r == .done && f.clicks == ["Search"] && did == ["open_app Some", "open_url https://a.com/", "type_text road trip", "press_key return"])
        f = typing("old words"); a = go(f, [type]); t("teach replaces old words: \(did)", a.r == .done && did == ["press_key cmd+a", "type_text road trip"])
        f = FakeScreen("do x") { _, _ in P(["Home"], app: "other.app") }; f.k.screen.fakeDo = { n, _ in did.append(n); return "Did it." }; did = []; a = go(f, [ret]); t("teach presses nothing in another app", did.isEmpty && a.r != .done)
        // Stop.
        f = world(1); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [k = f.k] in k.halt() }; a = go(f, [C("Library"), C("Playlists")]); t("teach Stop works at once", a.r != .done && f.clicks == ["Library"] && a.took < 0.9)
        t("teach a place with no name isn't clicked on a web page", { var s = C("", x: 0.5, y: 0.5); s.app = "com.google.Chrome"; let f = FakeScreen("do x") { _, _ in P(["Home"], app: "com.google.Chrome") }; Memory.pretend = s.app; defer { Memory.pretend = "some.app" }; return go(f, [s]).r != .done && f.clicks.isEmpty }())
        let told = Taught.told(.init(name: "x", steps: gap), from: 1, why: "it isn't there"); t("teach tells Claude what is left", told.contains("1. THE USER DOES THIS PART: type your password") && told.contains("2. Click \"Playlists\"") && !told.contains("Library"))
    }

    /// The whole way through the app's own state, with a pretend Claude that only writes down what it is sent.
    private static func whole(_ t: (String, Bool) -> Void) {
        let f = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-teach-\(getpid()).py"), log = f.path + ".log"
        try? TripTests.script.write(to: f, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"]; setenv("JARVIS_CLAUDE", f.path, 1)
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(atPath: log) }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        func sent() -> String { (try? String(contentsOfFile: log, encoding: .utf8)) ?? "" }
        let m = Model(); var clicks: [String] = [], page = ["Library", "Playlists"]
        m.tools.screen.fake = { _ in AX.hop { P(page, "Page " + String(repeating: "x", count: clicks.count)) } }; m.tools.screen.fakeClick = { _, i in AX.hop { clicks.append(i?.label ?? "?") } }; m.tools.screen.live.fakeMoved = { nil }; m.tools.screen.fakeDo = { _, _ in nil }
        Memory.pretend = "some.app"; Taught.shared.wipe(); m.brain.warm(); wait(0.5)
        func say(_ s: String) { m.voice.heard(s, ""); wait(0.05) }
        let lib = Spot(label: "Library", role: "AXButton", bundle: "some.app"), lists = Spot(label: "Playlists", role: "AXButton", bundle: "some.app"), secret = Spot(role: "AXTextField", bundle: "some.app", secure: true, box: 4)

        say("watch me"); t("teach watching", m.teach.watching); m.voice.soon("tell me a story", ""); say("tell me a story about cats"); m.submit("open the garden"); say("clear"); wait(0.4)
        t("teach other talk goes nowhere", m.teach.watching && !m.busy && sent().isEmpty)
        m.teach.eyes?.lesson.click(lib); m.teach.eyes?.lesson.click(lists); say("done"); wait(1) { m.note != nil }; t("teach asks for a name", !m.teach.watching && (m.note ?? "").contains("call it") && Taught.shared.names.isEmpty)
        say("homework setup"); t("teach learned: \(m.note ?? "-")", Taught.shared.names == ["homework setup"] && (m.note ?? "").contains("do homework setup"))
        say("call it morning setup"); let renamed = Taught.shared.names == ["morning setup"]; say("call it homework setup"); t("teach misheard name put right", renamed && Taught.shared.names == ["homework setup"])
        clicks = []; say("do home work set up"); t("teach busy", m.busy); wait(5) { !m.busy }; t("teach done again, without Claude: \(clicks)", clicks == ["Library", "Playlists"] && m.hint == "Done" && sent().isEmpty)
        clicks = []; m.submit("homework setup"); wait(5) { !m.busy }; t("teach by typing too", clicks == ["Library", "Playlists"] && sent().isEmpty)
        m.tools.request = ""; say("watch me"); m.teach.eyes?.lesson.click(lib); say("that's all"); wait(1) { m.note != nil }; say("open my class"); t("teach a name that sounds like an order", Taught.shared.names.contains("open my class")); say("forget open my class")
        for (w, gone) in [("no", true), ("text mom I'm late", false)] {
            m.tools.request = ""; say("watch me"); m.teach.eyes?.lesson.click(lib); say("done"); wait(1) { (m.note ?? "").contains("call it") }; say(w); wait(0.3); t("teach isn't named: \(w)", Taught.shared.names == ["homework setup"] && (!gone || !m.busy)); m.stop(); m.fresh(); wait(0.3); say("never mind"); m.stop(); wait(0.3)
        }
        try? FileManager.default.removeItem(atPath: log); m.brain.warm(); wait(0.5)
        say("watch this"); wait(0.2); t("teach isn't started by a video", !m.teach.watching); m.stop(); m.fresh(); wait(0.3); try? FileManager.default.removeItem(atPath: log); m.brain.warm(); wait(0.5)
        say("what have you learned?"); t("teach list", m.note == "I can do: homework setup.")

        say("watch me do the door job"); m.teach.eyes?.lesson.click(lib); say("cancel"); wait(0.2); t("teach cancel", !m.teach.watching && Taught.shared.names == ["homework setup"] && !m.busy); say("call it door"); wait(0.1); t("teach cancelled is gone", !Taught.shared.names.contains("door")); m.stop(); wait(0.5)
        say("watch me"); m.teach.eyes?.lesson.click(lib); m.hideForTest(); t("teach closing the bar ends it", !m.teach.watching); wait(0.2)
        say("watch me"); say("done"); wait(0.3); t("teach nothing done, nothing kept", (m.note ?? "").contains("nothing") && Taught.shared.names.count == 1)

        // The user's part, said and clicked.
        try? FileManager.default.removeItem(atPath: log)
        say("eve, let me show you how to sign in to school"); m.teach.eyes?.lesson.click(lib); m.teach.eyes?.lesson.click(secret); m.teach.eyes?.lesson.click(lists); say("that's it"); wait(1) { Taught.shared.names.count == 2 }; t("teach named at the start: \(Taught.shared.names)", Taught.shared.names.last == "sign in to school" && (m.note ?? "").contains("One part"))
        clicks = []; say("do sign in to school"); wait(5) { !m.busy }; t("teach their turn: \(m.note ?? "-")", clicks == ["Library"] && (m.note ?? "").contains("Your turn: type your password") && m.noteButton?.name == "Done")
        say("done"); wait(5) { !m.busy }; t("teach carries on", clicks == ["Library", "Playlists"] && m.hint == "Done" && m.note == nil)
        clicks = []; say("do sign in to school"); wait(5) { !m.busy }; say("cancel"); say("done"); t("teach given up", clicks == ["Library"]); m.stop(); wait(1); try? FileManager.default.removeItem(atPath: log)

        // Something is gone: Claude gets what is left.
        m.fresh(); m.brain.warm(); wait(0.5); page = ["Library", "Door"]; clicks = []; say("do homework setup"); wait(9) { sent().contains("asked") }; let s = sent()
        t("teach hands over: \(s.prefix(300))", clicks.first == "Library" && s.contains("do homework setup") && s.contains("1. Click \"Playlists\"") && s.contains("Already done")); wait(8) { !m.busy }; m.fresh(); wait(0.3)
        // A no is a no: Claude doesn't try after it.
        Taught.shared.keep(.init(name: "send the news", steps: [.init(kind: "click", label: "Send", role: "AXButton", app: "some.app")])); try? FileManager.default.removeItem(atPath: log); page = ["Send"]; clicks = []
        say("do send the news"); wait(5) { m.question != nil }; t("teach card: \(m.question ?? "-")", m.question != nil && clicks.isEmpty); m.decide(false); wait(3) { !m.busy }; wait(0.3); t("teach a no isn't passed on", clicks.isEmpty && sent().isEmpty && !m.busy)
        say("do send the news"); wait(5) { m.question != nil }; m.decide(true); wait(5) { !m.busy }; t("teach a yes sends once", clicks == ["Send"])

        say("forget send the news"); t("teach forgets one", !Taught.shared.names.contains("send the news") && Taught.shared.names.count == 2)
        say("forget everything you've learned"); t("teach forgets all", Taught.shared.names.isEmpty)
        m.fresh(); wait(0.2)
    }
}
extension Model { func hideForTest() { stop() } }
#endif
