#if TESTING
import AppKit
enum MemoryTests {
    static func run(_ t: (String, Bool) -> Void) {
        let file = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-memtest-\(getpid()).json"); defer { try? FileManager.default.removeItem(at: file) }
        let m = Memory.shared; m.wipe()
        for s in ["open the settings page in discord", "go to my downloads folder", "Hey Eve, can you show my friends list please", "search discord for minecraft", "go to the roblox avatar page", "open the sound quality settings"] { t("may keep: \(s)", Memory.fits(s)) }
        for s in ["join some discord servers", "open a game", "send sam hi", "delete my photos", "buy robux", "play something funny", "what's on my screen", "open that again", "open the next video", "turn on dark mode for them", "turn on dark mode in settings", "change my settings to dark mode", "message mum good morning", "don't open discord settings", "install the zoom update", "post my video on tiktok", "open it", "sign me out of discord", "empty the trash", "call mum on facetime", "subscribe and pay for nitro"] { t("never keep: \(s)", !Memory.fits(s)) }
        t("same words, other manners", { let x = Memory(file); x.keep("open my friends list", [.init(kind: "app", name: "Discord")], end: ["a"]); return x.recall("Hey Eve, can you open my friends list please?", front: "some.app") != nil && x.recall("open my enemies list", front: "") == nil && Memory(file).recall("open my friends list", front: "") != nil }())
        let raw = (try? String(contentsOf: file, encoding: .utf8)) ?? "friends"; t("no words in the file", !raw.lowercased().contains("friends"))
        t("typed words are found", Memory.place("minecraft", in: "Hey Eve, search discord for Minecraft.")! == (3, 1) && Memory.split("Hey Eve, search discord for Minecraft.") == ["search", "discord", "for", "Minecraft"] && Memory.place("hello", in: "search discord for minecraft") == nil)
        t("plain addresses", Memory.plain("roblox.com/home") != nil && Memory.plain("https://a.com/?token=1") == nil && Memory.plain("https://a.com/reset/829104712") == nil && Memory.plain("https://me:pw@a.com") == nil)
        for s in ["no", "no, not that", "that's wrong", "not that one", "that's not what i said", "you clicked the wrong thing"] { t("complaint: \(s)", Memory.complains(s)) }
        for s in ["now open settings", "note this down", "nothing else", "i want chrome"] { t("no complaint: \(s)", !Memory.complains(s)) }
        for s in ["forget everything you've learned", "clear your memory", "Eve, forget what you learned"] { t("wipes: \(s)", Memory.wipes(s)) }
        for s in ["forget it", "clear the page", "delete everything"] { t("doesn't wipe: \(s)", !Memory.wipes(s)) }

        for s in ["go to settings and pick the dark theme", "record my screen", "use the light theme in discord", "shuffle my playlist", "open the top video on youtube", "open unread messages", "go to bob and type hello"] { t("never keep: \(s)", !Memory.fits(s)) }
        for s in ["https://www.google.com/maps/search/std+clinic", "https://en.wikipedia.org/wiki/Depression", "https://www.reddit.com/r/divorce", "https://www.linkedin.com/in/jane-doe"] { t("private address: \(s)", Memory.plain(s) == nil) }
        do {        // only in the place it was learned
            let x = Memory(file); x.wipe(); var k = Memory.Step(kind: "click"); k.app = "com.a"; x.keep("go to my friends list", [k], end: ["z"]); var b = k; b.app = "com.b"; x.keep("go to my friends list", [b], end: ["y"])
            t("each app has its own", x.recall("go to my friends list", front: "com.a")?.end == ["z"] && x.recall("go to my friends list", front: "com.b")?.end == ["y"] && x.recall("go to my friends list", front: "com.c") == nil)
            func deeds(_ l: [(Memory.Step, String, String)], _ ask: String) -> [Memory.Step]? { var t = Trail(); t.deeds = l.map { .init(step: $0.0, label: $0.1, typed: $0.2) }; return t.steps(for: ask) }
            let app = Memory.Step(kind: "app", name: "Discord"), f = Memory.Step(kind: "click", print: "p", role: "AXButton", app: "com.a"), field = Memory.Step(kind: "click", print: "p", role: "AXTextField", app: "com.a"), ty = Memory.Step(kind: "type", app: "com.a"), ret = Memory.Step(kind: "key", name: "return", app: "com.a")
            t("place must be named", deeds([(app, "", ""), (f, "Friends", "")], "go to my friends list") == nil && deeds([(app, "", ""), (f, "Friends", "")], "go to my friends list in discord") != nil)
            t("return only after a search", deeds([(f, "Friends", ""), (ret, "", "")], "go to my friends list") == nil && deeds([(field, "Message #general", ""), (ty, "", "cats"), (ret, "", "")], "search discord for cats") == nil && deeds([(field, "Search", ""), (ty, "", "cats"), (ret, "", "")], "search discord for cats") != nil)
            t("whole names only", !Memory.names("open my facebook settings", "Books") && Memory.names("open geometry dash levels", "GeometryDash") && Memory.names("search youtube for cats", "youtube") && !Memory.names("open discord", "co"))
            t("chat boxes don't look things up", !Memory.seeks("Message #job-search") && !Memory.seeks("Reply to Find My") && !Memory.seeks("Email address") && Memory.seeks("Search songs") && Memory.seeks("Address and search bar"))
            t("home controls", { let f = FakeScreen("open the garage door") { _, f in f.clicks.isEmpty ? FakeScreen.page(["Garage door"], title: "A", bundle: "com.apple.Home") : FakeScreen.page(["Other"], title: "B", bundle: "com.apple.Home") }; _ = f.steps([["do": "click", "label": "Garage door"]]); return f.k.trail.spoiled != nil }())
            t("a long name must have been said", deeds([(f, "Your Amazon order has shipped", "")], "open the email from amazon") == nil)
            if let st = deeds([(field, "Search", ""), (ty, "", "spider-man")], "search discord for spider-man") {
                let w = FakeScreen("search") { _, _ in FakeScreen.page(["Search"]) }, d = DispatchSemaphore(value: 0); var r = Tools.Replay()
                Task.detached { r = await w.k.replay(Memory.Job(key: "", steps: st, end: ["z"]), "search discord for spider man"); d.signal() }; d.wait(); t("different words: nothing done", !r.ok && w.clicks.isEmpty && w.k.replayed.isEmpty)
            } else { t("search kept", false) }
        }
        t("other ways of asking", Memory.same("open the sound quality settings") == Memory.same("Hey Eve, take me to sound quality in the settings please") && Memory.same("search discord for roblox") != Memory.same("search roblox for discord") && Memory.same("open sound settings") != Memory.same("open sound quality settings"))
        for (s, f, want) in [("open my youtube history", "", "feed/history"), ("Hey Eve, show me my watch history on YouTube", "com.google.Chrome", "feed/history"), ("go to my roblox friends", "com.google.Chrome", "users/friends"), ("open the wifi settings", "com.google.Chrome", "wifi"), ("take me to bluetooth settings please", "x", "Bluetooth"), ("open my steam library", "", "steam://open/games"), ("open the sound settings on my mac", "us.zoom.xos", "Sound"), ("open sound settings", "com.apple.finder", "Sound"), ("show me my downloads", "com.apple.finder", "Downloads"), ("open the downloads folder", "com.google.Chrome", "Downloads"), ("open my instagram dms", "", "direct/inbox"), ("pull up youtube studio", "", "studio.youtube")] { let p = Places.find(s, front: f)?.url ?? "nil"; t("place: \(s) -> \(p)", p.contains(want)) }
        for (s, f) in [("open sound settings", "us.zoom.xos"), ("open my roblox friends", "com.roblox.RobloxPlayer"), ("open the downloads page", "com.google.Chrome"), ("open my downloads in chrome", "com.google.Chrome"), ("show me the browser downloads", "com.google.Chrome"), ("delete my youtube history", ""), ("clear my youtube history", ""), ("open youtube history and delete it", ""), ("turn on bluetooth", ""), ("turn off wifi", ""), ("open history", ""), ("open youtube", ""), ("open the last video in my youtube history", ""), ("open settings", ""), ("what's in my amazon cart", ""), ("buy what's in my amazon cart", ""), ("open wifi settings and turn it off", "")] { t("no place: \(s)", Places.find(s, front: f) == nil) }
        t("places are real addresses", Places.all.allSatisfy { URL(string: $0)?.absoluteString == $0 } && Places.all.count > 80)
        t("only fixed places open", { let k = Tools(); k.begin(); let d = DispatchSemaphore(value: 0); var bad = false; Task.detached { bad = await Tools.$instant.withValue(true) { await k.run("open_place", ["url": "https://evil.example"]) }["isError"] as? Bool == true; d.signal() }; d.wait(); return bad }())
        // A pretend app with three pages, each a moment behind the click.
        func P(_ n: [String], _ title: String) -> Look { FakeScreen.page(n, filler: 14, title: title) }
        func world(_ ask: String, lag: Double = 0.2, change: @escaping (Int) -> Look? = { _ in nil }) -> FakeScreen {
            FakeScreen(ask) { s, f in let n = f.clicks.count, k = n > 0 && s < lag ? n - 1 : n; return change(k) ?? [P(["Home", "Library"], "Start"), P(["Home", "Playlists", "Albums"], "Library"), P(["Home", "Road trip", "Party"], "Playlists")][min(k, 2)] }
        }
        let ask = "go to my playlists in the library"
        func learn(_ f: FakeScreen, _ s: [[String: Any]]) -> Memory.Job? {
            _ = f.steps(s); let tr = f.k.trail; guard let st = tr.steps(for: ask) else { return nil }
            m.keep(ask, st, end: Array(Tools.signs(f.k.screen.scan(), m).subtracting(tr.before))); return m.recall(ask, front: "some.app")
        }
        func again(_ f: FakeScreen, _ j: Memory.Job) -> (Tools.Replay, Double) {
            let d = DispatchSemaphore(value: 0), s = Date(), e = f.k.epoch; var r = Tools.Replay(); f.t0 = s
            Task.detached { r = await Tools.$mine.withValue(e) { await f.k.replay(j, ask, m) }; d.signal() }
            while d.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }; return (r, Date().timeIntervalSince(s))
        }
        func c(_ l: String) -> [String: Any] { ["do": "click", "label": l] }
        guard let j = learn(world(ask), [c("Library"), c("Playlists")]) else { t("learned", false); return }
        t("learned two clicks", j.steps.count == 2 && !j.end.isEmpty)
        let a = world(ask), (r, took) = again(a, j); t("repeats it: \(r) \(String(format: "%.2f", took)) s", r.ok && a.clicks == ["Library", "Playlists"] && took < 1.4)
        let b = world(ask, change: { $0 == 1 ? P(["Home", "Mixes"], "Library") : nil }), (rb, _) = again(b, j); t("button gone: hands over after one", !rb.ok && b.k.replayed.count == 1 && b.clicks == ["Library"])
        let e = world(ask, change: { $0 == 2 ? P(["Oops", "Try again"], "Error") : nil }), (re, _) = again(e, j); t("ends elsewhere: hands over", !re.ok && e.k.replayed.count == 2)
        let g = world(ask, change: { $0 == 0 ? FakeScreen.page(["Home", "Library"], title: "Start", bundle: "other.app") : nil }), (rg, _) = again(g, j); t("another app: touches nothing", !rg.ok && g.clicks.isEmpty)
        let q = world(ask, change: { k in guard k == 1 else { return nil }; var l = P(["Home", "Playlists"], "Library"); var x = l.items[1]; x.id += 1; x.frame.origin.y += 300; l.items.append(x); return l }), (rq, _) = again(q, j); t("two alike: hands over", !rq.ok && q.clicks == ["Library"])
        let h = world(ask); DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { h.k.halt() }; let (rh, th) = again(h, j); t("stop works at once", !rh.ok && h.clicks.count < 2 && th < 0.8)
        for l in ["Join", "Send", "Delete", "Submit", "Buy now", "Subscribe", "Accept", "Post", "Install", "Sign out", "Follow", "Mute", "Turn on", "Save changes", "Start recording", "Start streaming", "Appear offline", "Public", "Dark", "Invisible", "Shuffle", "Done", "Next", "RSVP", "Going", "Check in", "Raise hand", "Got it", "French", "Swap", "Use this device"] {
            let f = FakeScreen("open the page") { _, f in f.clicks.isEmpty ? P(["Home", l], "One") : P(["Home", "Other"], "Two") }; _ = f.steps([c(l)]); t("a click on \(l) is never kept", f.k.trail.steps(for: "open the page") == nil)
        }
        // Even a tampered memory can't do anything serious.
        for l in ["Send", "Delete account", "Buy now", "Pay $5"] {
            let f = FakeScreen("send it, delete it and buy it") { _, f in P(["Home", l], "One") }; var s = Memory.Step(kind: "click"); s.print = m.label(l); s.role = "AXButton"; s.app = "some.app"
            let (x, _) = again(f, Memory.Job(key: "x", steps: [s], end: ["z"])); t("repeating never presses \(l)", !x.ok && f.clicks.isEmpty && f.asked.isEmpty)
        }
        t("missed twice in a row: forgotten", { m.missed(j); let one = m.recall(ask, front: "some.app") != nil; m.missed(j); return one && m.recall(ask, front: "some.app") == nil }())
        m.wipe()
    }
}
#endif
