#if TESTING
import AppKit

/// Songs that aren't theirs, in the Music app: the right row, when to press, when to give up. On a pretend Music window.
enum ZergApplemusicTests {
    static func run(_ t: (String, Bool) -> Void) {
        defer { Screen.practice = false; Songs.stage = nil }
        let w = SongWant(app: "Music", title: "Hello", by: "Adele", url: "music://music.apple.com/us/album/hello/1?i=2", exact: true, spoken: "hello", album: "Hello - Single")
        func at(_ id: Int, _ l: String, _ x: CGFloat, _ y: CGFloat, _ role: String = "StaticText") -> Item { var i = FakeScreen.item(id, role, l); i.frame = CGRect(x: x, y: y - 10, width: 60, height: 20); return i }
        let head = [at(1, "Hello - Single", 400, 100), at(2, "Adele", 400, 130)], song = [at(3, "Hello", 300, 300), at(4, "4:55", 800, 300)]
        func pick(_ i: [Item], _ w: SongWant) -> Int { Songs.spot(w, i)?.item.id ?? 0 }
        func sure(_ i: [Item], _ w: SongWant) -> Bool { Songs.spot(w, i).map { Songs.sure(w, $0.item, i) } ?? false }
        t("am row", pick(head + song, w) == 3 && sure(head + song, w))
        t("am not the album's name", pick([at(1, "Hello", 400, 100), at(2, "Adele", 400, 130)] + song, w) == 3)
        t("am a heading alone isn't sure", !sure([at(1, "Hello", 400, 100)], w))
        t("am not a playlist at the side", pick([at(9, "Hello", 20, 600)] + head + song, w) == 3)
        t("am not a record further down", pick(head + song + [at(8, "Hello", 300, 700)], w) == 3)
        t("am not the live one", pick(head + song + [at(6, "Hello (Live)", 300, 340), at(7, "5:10", 800, 340)], w) == 3)
        let bar = [at(20, "Previous", 500, 800, "Button"), at(21, "Next", 580, 800, "Button"), at(22, "Hello", 650, 790), at(23, "Adele", 650, 806)]
        t("am not what the player shows", pick(head + song + bar, w) == 3 && pick(head + bar, w) == 0)
        t("am the player by its slider", pick(head + song + [at(24, "Hello", 650, 790), at(25, "Adele", 650, 806), at(26, "volume", 900, 800, "Slider")], w) == 3)
        var c = Songs.Hunt(w); c.covered = [40: 0]; let twin = [at(40, "Hello", 650, 790), at(41, "Adele", 650, 806)]
        if case .press(let i, _) = c.step({ var l = Look(); l.window = true; l.items = twin + head + song; return l }(), 0.4) { t("am the covered one is passed over \(i.id)", i.id != 40) } else if case .press(let i, _) = c.step({ var l = Look(); l.window = true; l.items = twin + head + song; return l }(), 0.45) { t("am the covered one is passed over, then \(i.id)", i.id == 3) } else { t("am the covered one is passed over", false) }
        let list = [at(10, "Hello", 300, 300), at(11, "Lionel Richie", 500, 300), at(12, "4:07", 800, 300), at(13, "Someone Like You", 300, 324), at(14, "Adele", 500, 324), at(15, "4:45", 800, 324)]
        t("am someone else's isn't sure", !sure(list, w)); t("am singer beside", pick(list + [at(16, "Hello", 300, 348), at(17, "Adele", 500, 348)], w) == 16 && sure(list + [at(16, "Hello", 300, 348), at(17, "Adele", 500, 348)], w))
        t("am heard", Songs.isIt(w, "Hello", "Adele") && !Songs.isIt(w, "Hello", "Lionel Richie") && !Songs.isIt(w, "Skyfall", "Adele"))

        func look(_ i: [Item], dialog: Bool = false) -> Look { var l = Look(); l.app = "Music"; l.bundle = "com.apple.Music"; l.pid = NSRunningApplication.current.processIdentifier; l.window = true; l.title = "Music"; l.items = i; l.dialog = dialog; return l }
        /// When it presses what, or gives up (-1), stepping 50 ms at a time.
        func hunt(_ w: SongWant, _ f: (Double) -> Look) -> (id: Int, at: Double) {
            var h = Songs.Hunt(w), n = 0.0; while n < 9 { switch h.step(f(n), n) { case .press(let i, _): return (i.id, n); case .hopeless: return (-1, n); case .wait: n += 0.05 } }; return (0, n)
        }
        let old = [at(50, "Home", 300, 100), at(51, "Top Picks", 300, 200)]
        var r = hunt(w) { look($0 < 0.3 ? old : head + song) }; t("am at first sight \(r)", r.id == 3 && r.at < 0.36)
        r = hunt(w) { look($0 < 0.3 ? list : head + song) }; t("am the page before is left alone \(r)", r.id == 3)
        r = hunt(w) { _ in look(head + song) }; t("am page open already \(r)", r.id == 3 && r.at < 0.5)
        r = hunt(w) { look($0 < 0.3 ? old : $0 < 0.6 ? [at(1, "Hello", 400, 100)] : [at(1, "Hello", 400, 100)] + song) }; t("am waits for the songs under the name \(r)", r.id == 3)
        r = hunt(w) { look($0 < 0.3 ? old : [at(30, "Other", 300, 300), at(31, "3:01", 800, 300), at(32, "3:02", 800, 330), at(33, "3:03", 800, 360)]) }; t("am not in the list \(r)", r.id == -1 && r.at < 2)
        r = hunt(w) { _ in look(old) }; t("am nothing comes \(r)", r.id == -1 && r.at < 3); r = hunt(w) { _ in look(old, dialog: true) }; t("am a question from Music \(r)", r.id == -1 && r.at < 1.3)

        // The whole of it, with a window that takes 35 ms to read.
        Songs.stage = { "com.apple.Music" }
        func play(_ world: @escaping (Double, FakeScreen) -> [Item], then: @escaping () -> Void, stop: Double? = nil, _ job: @escaping (Tools) async -> String?) -> (said: String?, took: Double, clicks: Int) {
            let f = FakeScreen("play hello") { n, f in usleep(35_000); return look(world(n, f)) }; let s = Date(); f.t0 = s
            f.k.screen.fakeClick = { _, i in f.clicks.append("\(i?.id ?? 0)"); DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { then() } }
            if let stop { DispatchQueue.global().asyncAfter(deadline: .now() + stop) { f.k.halt() } }
            let d = DispatchSemaphore(value: 0), e = f.k.epoch; var out: String?
            Task.detached { out = await Tools.$mine.withValue(e) { await job(f.k) }; d.signal() }
            while d.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }; return (out, Date().timeIntervalSince(s), f.clicks.filter { $0 == "3" }.count == f.clicks.count ? f.clicks.count : -1)
        }
        let page: (Double, FakeScreen) -> [Item] = { n, _ in n < 0.4 ? old : head + song }, on = { Songs.heard("Playing", "Music"); Songs.Ear.hear("Music", "Hello", "Adele") }
        var a = play(page, then: on) { await $0.song(w) }; t("am plays \(a)", a.said == "Playing Hello by Adele." && a.clicks == 1); let new = a.took
        a = play(page, then: on) { await before($0, w) }; print("applemusic: page after 0.40 s, playing 0.30 s after the press:", String(format: "new %.2f s, before %.2f s", new, a.took)); t("am not slower than before: \(String(format: "%.2f s, was %.2f s", new, a.took))", a.said != nil && new < a.took + 0.05)
        // The row is rebuilt under a new number for a while: looked for again, pressed once.
        var n = 100; a = play({ t, _ in n += 1; return t < 0.4 ? old : t < 0.8 ? head + [at(n, "Hello", 300, 300), song[1]] : head + song }, then: on) { await $0.song(w) }; t("am rebuilt rows \(a)", a.said != nil && a.clicks == 1)
        a = play(page, then: { Songs.Ear.hear("Music", "Skyfall", "Adele") }) { await $0.song(w) }; t("am another song isn't this one \(a)", a.said == nil && a.clicks == 1)
        // Nothing plays: another sure line is tried, never the same one again.
        Songs.says = .silent; a = play(page, then: {}) { await $0.song(w) }; t("am the same row isn't pressed twice \(a)", a.said == nil && a.clicks == 1); Songs.says = .unsure
        let shop = [Songs.StoreSong(name: "Hello", by: "Adele", url: "https://music.apple.com/us/album/hello/1?i=2", album: "Hello - Single")]; Songs.fakeStore = { _ in shop }
        Songs.ahead("hello", "S\t1\tHello\tAdele\n", Songs.Store("hello")); t("am theirs isn't opened early", !Songs.isAhead(w.url))
        Songs.ahead("hello", nil, Songs.Store("hello")); t("am not opened early if unknown", !Songs.isAhead(w.url))
        let st = Songs.Store("hello"); _ = st.songs(); let s0 = Date(); t("am the list can be asked twice", st.songs().count == 1 && Date().timeIntervalSince(s0) < 0.2)
        Songs.ahead("hello", "S\t1\tGoodbye\tSomeone\n", st); t("am opened early", Songs.isAhead(w.url) && !Songs.isAhead("music://x"))
        Songs.show(URL(string: w.url)!); t("am still early once shown", Songs.isAhead(w.url)); Songs.show(URL(string: w.url)!); Songs.ahead("hello", "", st); t("am opened anew the second time", !Songs.isAhead(w.url))
        Songs.ahead("hello", "", st); t("am not opened twice", !Songs.isAhead(w.url)); Songs.fakeStore = nil
        a = play({ _, _ in head + song }, then: on) { await $0.song(w) }; print("applemusic: page opened early:", String(format: "%.2f s", a.took)); t("am early page \(a)", a.said != nil && a.clicks == 1)
        a = play(page, then: on, stop: 0.2) { await $0.song(w) }; t("am stopped \(a)", a.said == nil && a.clicks == 0 && a.took < 0.6)
        Songs.stage = { "com.apple.finder" }; a = play(page, then: on, stop: 0.5) { await $0.song(w) }; t("am not in front \(a)", a.said == nil && a.clicks == 0); Songs.heard("Stopped", "Music")
    }
    /// How it was on 30 December, to compare with.
    private static func before(_ k: Tools, _ w: SongWant) async -> String? {
        let t0 = Date(); var last = ""
        while Date().timeIntervalSince(t0) < 7 {
            try? await Task.sleep(nanoseconds: last.isEmpty ? 90_000_000 : 50_000_000); let l = k.screen.scan(); guard let s = Songs.spot(w, l.items) else { last = ""; continue }
            let at = "\(s.item.id)"; if at != last { last = at; continue }
            guard (try? await Tools.$brisk.withValue(true, operation: { try await k.one("click", ["id": s.item.id, "count": s.count, "what": "Play the song"]) })) != nil else { return nil }
            while Date().timeIntervalSince(t0) < 11 { try? await Task.sleep(nanoseconds: 50_000_000); if Songs.state.on, Songs.changed > t0 { return "ok" } }
        }
        return nil
    }
}
#endif
