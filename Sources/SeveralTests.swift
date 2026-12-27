#if TESTING
import AppKit
/// Several simple things at once, and pages the user has been to. The history here is made up.
enum SeveralTests {
    static func run() -> (Int, Int) {
        var n = 0, bad = 0
        func t(_ s: String, _ ok: Bool) { n += 1; if !ok { bad += 1; print("FAIL \(s)") } }
        let k = ["discord": "Discord", "word": "Microsoft Word", "chrome": "Google Chrome", "steam": "Steam", "roblox": "Roblox", "notes": "Notes", "excel": "Microsoft Excel"]
        func q(_ s: String, _ f: String = "") -> Model.Quick? { Model.quick(s, in: k, front: f) }
        func names(_ s: String) -> String { guard case .several(let a)? = q(s) else { return "no" }; return a.map { switch $0 { case .app(let x): return x; case .site(let x, _): return x; case .fresh(let x): return "new " + x; case .act(_, _, let x, _, _): return x; default: return "?" } }.joined(separator: "|") }
        for (s, w) in [("open discord and steam", "Discord|Steam"), ("Hey Eve, open Word and then go to YouTube please", "Microsoft Word|YouTube"), ("open discord, steam and roblox", "Discord|Steam|Roblox"), ("open steam then open notes", "Steam|Notes"), ("launch Chrome. Then open Reddit.", "Google Chrome|Reddit"), ("open discord and open discord", "no"), ("open roblox and pull up my youtube history", "Roblox|Opening YouTube history"), ("open steam and search youtube for cats", "Steam|Searching YouTube"), ("open notes and make a new word document", "Notes|new Microsoft Word")] { t("\(s) -> \(names(s))", names(s) == w) }
        for s in ["open word and write a story", "open discord and message sam", "open discord and close steam", "open steam and buy a game", "open youtube and play a song", "open notes and delete everything", "don't open discord and steam", "open roblox and join a game", "open discord and it", "open discord or steam", "open word and excel and make a chart", "close discord and steam", "open new word document and steam", "open discord and turn it up", "why does it open discord and steam"] { t("\(s) goes to Claude, not \(names(s))", names(s) == "no") }
        for s in ["open youtube and search for funny cats", "go to YouTube and search up funny cats", "open youtube, then look up funny cats"] { if case .act("open_url", let a, _, _, _)? = q(s) { t(s, a["url"] == "https://www.youtube.com/results?search_query=funny%20cats") } else { t(s, false) } }
        // Folders, settings and the look of the Mac need no thinking, whatever is in front.
        let ch = "com.google.Chrome", zoom = "us.zoom.xos", st = "com.valvesoftware.steam"
        func goes(_ s: String, _ f: String) -> String { switch q(s, f) { case .act("open_place", let a, _, _, _)?: return (a["url"] ?? "").removingPercentEncoding ?? ""; case .act(let k, let a, _, _, _)?: return k + " " + (a["to"] ?? a["mute"] ?? ""); case .app(let a)?: return a; case nil: return "no"; default: return "?" } }
        let home = FileManager.default.homeDirectoryForCurrentUser.absoluteString.removingPercentEncoding ?? ""
        for f in ["", ch, "com.apple.Safari", zoom, "com.microsoft.Word", "com.roblox.RobloxPlayer", "com.hnc.Discord"] {
            for (s, w) in [("open my downloads", "Downloads/"), ("Hey Eve, open downloads please", "Downloads/"), ("show me my downloads", "Downloads/"), ("go to the downloads folder", "Downloads/"), ("open my downloads in Finder", "Downloads/"), ("open my documents", "Documents/"), ("open documents", "Documents/"), ("open my desktop", "Desktop/"), ("open my pictures", "Pictures/"), ("open my movies", "Movies/"), ("open the music folder", "Music/"), ("open my home folder", ""), ("open icloud drive", "Library/Mobile Documents/com~apple~CloudDocs/")] { t("\(s) in \(f) -> \(goes(s, f))", goes(s, f) == home + w) }
            t("applications in \(f)", goes("open the applications folder", f) == "file:///Applications/"); t("screenshots in \(f) -> \(goes("open my screenshots", f))", goes("open my screenshots", f).hasPrefix("file:///"))
            t("dark in \(f)", goes("turn on dark mode", f) == "appearance dark" && goes("switch to light mode", f) == "appearance light" && goes("turn off dark mode", f) == "appearance light" && goes("turn dark mode on", f) == "appearance dark" && goes("make my mac explode", f) == "no")
            t("wifi in \(f)", goes("open wifi settings", f).contains("wifi")); t("volume in \(f)", goes("unmute my mac", f) == "volume no")
        }
        for (s, f, w) in [("open my downloads", st, "steam://open/downloads"), ("open my downloads folder", st, home + "Downloads/"), ("open the trash", zoom, home + ".Trash/"), ("open the bin", "", home + ".Trash/"), ("open the trash on my mac", "com.apple.mail", home + ".Trash/"), ("open sound settings", ch, "x-apple.systempreferences:com.apple.Sound-Settings.extension"), ("go to notes", "com.apple.finder", "Notes"), ("open the trash", "com.apple.mail", "no"), ("open the trash", ch, "no"), ("show me the desktop", ch, "no"), ("open my downloads page", ch, "no"), ("open movies", ch, "no"), ("go to documents", "com.hnc.Discord", "no"), ("open notification settings", ch, "no"), ("open sound settings", zoom, "no"), ("go to notes", ch, "no"), ("open my downloads and delete everything", ch, "no"), ("empty the trash", "", "no"), ("open the trash and empty it", "", "no"), ("open the last download", ch, "no"), ("turn on dark mode in discord", "com.hnc.Discord", "no"), ("don't open my downloads", ch, "no")] { t("\(s) in \(f) -> \(goes(s, f))", goes(s, f) == w) }
        // With no AI signed in, they are still done.
        do {
            Model.learnApps(); let ready = Date().addingTimeInterval(8); while Model.quick("open my downloads") == nil, Date() < ready { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            let m = Model(); RunLoop.main.run(until: Date().addingTimeInterval(0.6)); m.needSignIn = true; m.clearNote(); let end = Date().addingTimeInterval(4); m.submit("open my downloads"); while m.busy, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            t("signed out: \(m.brain.news) \(m.note ?? "-")", m.brain.news.contains("opened Downloads") && !m.busy && !m.brain.taken && m.note == nil)
        }
        t("search for it", q("open youtube and search for it") == nil); t("waits for the end", q("open discord and steam")?.whole == false)
        // Really carried out, with pretend openings.
        for (say, stopAt, want) in [("open steam and take me to my youtube history", 99.0, ["opened Steam, then opened YouTube history"]), ("open steam, minecraft and take me to my youtube history", 0.0, [])] as [(String, Double, [String])] {
            Model.learnApps(); let ready = Date().addingTimeInterval(8); while Model.quick(say) == nil, Date() < ready { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            guard case .several? = Model.quick(say) else { t("instant route ready: \(say)", false); continue }        // never reaches Claude or a real page
            let m = Model(), end = Date().addingTimeInterval(4); m.submit(say); let first = m.busy; if stopAt == 0 { m.stop() }
            while m.busy, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            t("did it: \(say) [\(m.brain.news)] busy \(first)/\(m.busy)", first && !m.busy && !m.brain.taken && (want.isEmpty ? !m.brain.news.contains("then opened") : want.allSatisfy { m.brain.news.contains($0) }))
        }
        // A made-up browser.
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("fall-\(UUID().uuidString)"), c = d.appendingPathComponent("Google/Chrome/Default"); try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
        let pages = [("https://school.example/portal/timetable", "Class Timetable", 40), ("https://school.example/portal/homework", "Homework Planner", 60), ("https://wiki.pets.example/adopt", "Adopt Me Pets Wiki", 9), ("https://bank.example/logout", "Bank Logout", 50), ("https://shop.example/delete/all", "Delete Orders", 50), ("https://a.example/settings", "Settings", 80), ("https://once.example/zebra", "Zebra Facts", 1), ("https://q.example/find?q=secret", "Secret Search", 30)]
        let sql = "create table urls(url text,title text,visit_count int,hidden int,last_visit_time int);" + pages.map { "insert into urls values('\($0.0)','\($0.1)',\($0.2),0,1);" }.joined()
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3"); p.arguments = [c.appendingPathComponent("History").path, sql]; try? p.run(); p.waitUntilExit()
        let h = Been.history(d), b = Been.shared; t("reads \(h.count)", h.count >= 6)
        t("off by itself", !Been.on && b.page("open my class timetable") == nil && !b.found(pages[0].0))
        Been.on = true; b.fill(h); func at(_ s: String) -> String { b.page(s) ?? "none" }
        for (s, w) in [("open my class timetable", "timetable"), ("Hey Eve, go to my homework planner please", "homework"), ("open the adopt me pets wiki", "wiki.pets"), ("pull up the homework planner page", "homework"), ("open my class timetables", "timetable")] { t("\(s) -> \(at(s))", at(s).contains(w)) }
        for s in ["open the bank logout", "open delete orders", "open settings", "open my settings", "open zebra facts", "open secret search", "open my homework planner and delete it", "delete my homework planner", "what is my class timetable", "open the last homework", "open my homework planner for biology", "open the chest", "open discord"] { t("\(s) -> \(at(s))", at(s) == "none") }
        t("goes there", { if case .act("open_place", let a, _, let did, _)? = q("open my class timetable") { return a["url"] == pages[0].0 && !did.contains("school") }; return false }())
        t("only what was found opens", b.found(pages[0].0) && !b.found(pages[4].0)); t("not inside a game", q("open my class timetable", "com.roblox.RobloxPlayer") == nil); t("apps come first", q("open discord") == .app("Discord"))
        b.fill([Been.Page(url: "https://a.example/maths", title: "Maths Club", visits: 9), Been.Page(url: "https://b.example/maths", title: "Maths Club", visits: 8)]); t("two that fit: Claude decides", b.page("open maths club") == nil)
        for u in ["https://x.example/log-out", "https://x.example/sign_out", "https://x.example/a?do=1", "file:///etc/hosts", "javascript:alert(1)", "https://x.example/#/delete/1"] { t("harmless \(u)", !Been.harmless(u)) }
        b.fill((0..<20000).map { Been.Page(url: "https://s\($0 % 900).example/p\($0)", title: "Thing \($0) about topic\($0 % 4000)", visits: 3) } + h)
        let t0 = Date(), hit = b.page("open my class timetable"), s = Date().timeIntervalSince(t0); print(String(format: "20,000 pages: %.4f s", s)); t("finds it in a big history", hit == pages[0].0); t("quick \(s)", s < 0.1)
        b.turn(false); t("off again forgets", b.page("open my class timetable") == nil && !b.found(pages[0].0))
        return (n, bad)
    }
}
#endif
