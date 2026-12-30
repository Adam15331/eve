import AppKit

/// A song that isn't in their own library, without asking the AI: Apple's public song list says what it is really called and where it is,
/// then its row is found on the screen and pressed. Works for Music, Spotify and SoundCloud. If anything is unclear, the AI does it as before.
struct SongWant { var app: String, title: String, by: String, url: String, exact: Bool, spoken: String, album = "" }

extension Songs {
    /// Each thread has its own: a song beside Claude's job and one of Claude's own can be looked for at the same time. Read right after `run` has failed.
    static var want: SongWant? { get { Thread.current.threadDictionary["songWant"] as? SongWant } set { Thread.current.threadDictionary["songWant"] = newValue } }
    static let homes = ["Music": "com.apple.Music", "Spotify": "com.spotify.client"]
    #if TESTING
    static var fakeStore: ((String) -> [StoreSong])?
    #endif
    struct StoreSong { var name: String, by: String, url: String, album = "" }

    static func coded(_ s: String) -> String {
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-_.~"); return s.replacingOccurrences(of: " by ", with: " ").addingPercentEncoding(withAllowedCharacters: ok) ?? ""
    }
    /// Starts looking at once, and is asked for later. Never holds anything up for more than a second and a half.
    final class Store: @unchecked Sendable {
        /// Keeps nothing: what was asked for is never written to the disk.
        private static let net = URLSession(configuration: .ephemeral)
        private let done = DispatchSemaphore(value: 0), lock = NSLock(); private var got: [StoreSong] = []; private var task: URLSessionDataTask?
        init(_ words: String) {
            #if TESTING
            got = Songs.fakeStore?(words) ?? []; done.signal()
            #else
            let land = Locale.current.region?.identifier ?? "US"
            guard let u = URL(string: "https://itunes.apple.com/search?media=music&entity=song&limit=12&country=\(land)&term=" + Songs.coded(words)) else { done.signal(); return }
            var q = URLRequest(url: u); q.timeoutInterval = 1.5
            task = Store.net.dataTask(with: q) { [self] d, _, _ in let r = Songs.stored(d ?? Data()); lock.lock(); got = r; lock.unlock(); done.signal() }; task?.resume()
            #endif
        }
        func songs() -> [StoreSong] { if done.wait(timeout: .now() + 1.5) == .timedOut { task?.cancel() }; done.signal(); lock.lock(); defer { lock.unlock() }; return got }
    }
    static func stored(_ d: Data) -> [StoreSong] {
        let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], all = o?["results"] as? [[String: Any]] ?? []
        return all.compactMap { r in guard let n = r["trackName"] as? String, let b = r["artistName"] as? String, let u = r["trackViewUrl"] as? String, u.hasPrefix("https://music.apple.com/") else { return nil }; return StoreSong(name: n, by: b, url: u, album: r["collectionName"] as? String ?? "") }
    }
    /// What to open and what to look for there.
    static func wanted(_ text: String, _ app: String, _ all: [StoreSong], spotify: Bool = true) -> SongWant {
        let hits = all.map { Hit(id: $0.url, name: $0.name, by: $0.by, list: false) }, h = best(text, hits, list: false)
        var name = text, by = ""; if let r = text.range(of: " by ", options: [.caseInsensitive, .backwards]) { name = String(text[..<r.lowerBound]); by = String(text[r.upperBound...]) }
        if let h { name = h.name; by = h.by }
        let q = coded(h == nil ? text : bare(name) + " " + by), url: String
        switch app {
        case "Spotify": url = spotify ? "spotify:search:" + q : "https://open.spotify.com/search/" + q + "/tracks"
        case "SoundCloud": url = "https://soundcloud.com/search/sounds?q=" + q
        default: url = h.map { "music" + $0.id.dropFirst(5) } ?? "music://music.apple.com/search?term=" + q
        }
        return SongWant(app: app, title: name, by: by, url: url, exact: h != nil, spoken: text, album: h.flatMap { x in all.first { $0.url == x.id }?.album } ?? "")
    }
    /// A title without what is in brackets: "Hello (Live)" and "Hello".
    static func bare(_ s: String) -> String { let t = s.replacingOccurrences(of: #"\s*[(\[][^)\]]*[)\]]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces); return t.isEmpty ? s : t }

    /// What to press to hear it, and how often. Nil if it isn't plainly there.
    static func spot(_ w: SongWant, _ items: [Item]) -> (item: Item, count: Int)? {
        func same(_ l: String) -> Bool { l.count < 200 && fit(bare(w.title), bare(l)) == 1 }
        let on = items.filter { $0.enabled && !Safety.textual.contains($0.role) }, rows = on.filter { same($0.label) }
        if w.app != "Music" {
            // "Play Hello by Adele"
            let named = on.filter { $0.role == "AXButton" && $0.label.lowercased().hasPrefix("play ") && { l in
                guard let r = l.range(of: " by ", options: [.caseInsensitive, .backwards]) else { return same(l) }
                return same(String(l[..<r.lowerBound])) && (w.by.isEmpty || fit(w.by, String(l[r.upperBound...])) >= 0.68 || fit(String(l[r.upperBound...]), w.by) >= 0.68)
            }(String($0.label.dropFirst(5))) }
            if let b = named.first { return (b, 1) }
        }
        guard w.exact || !w.by.isEmpty || !rows.isEmpty else { return nil }
        // The row that also has the singer beside or under it.
        func singer(_ i: Item) -> Bool { w.by.isEmpty || items.contains { $0.id != i.id && abs($0.center.y - i.center.y) < 45 && fit(w.by, $0.label) >= 0.68 } }
        if w.app == "SoundCloud" {
            for r in rows where singer(r) { if let b = on.filter({ $0.role == "AXButton" && $0.label.lowercased() == "play" && abs($0.center.y - r.center.y) < 45 }).min(by: { abs($0.center.y - r.center.y) < abs($1.center.y - r.center.y) }) { return (b, 1) } }
            return nil
        }
        if w.app == "Music", w.exact { return row(w, items, rows).map { ($0, 2) } }
        return rows.first(where: singer).map { ($0, 2) }
    }

    // MARK: The right row in Music
    /// The song's own line on Music's page. The same words can also be the album's name above it, a playlist of theirs at the side, a record further down, or what the player shows.
    private static func row(_ w: SongWant, _ items: [Item], _ all: [Item]) -> Item? {
        let bars = players(items); var free = all.filter { r in !bars.contains { abs($0 - r.center.y) < 40 } }
        // A page scrolls and the player's bar doesn't. Only counts if it tells some of them from the others.
        if free.count > 1 { let page = free.filter { $0.el.map(scrolls) ?? true }; if !page.isEmpty { free = page } }
        let whole = free.filter { fit(w.title, $0.label) == 1 }, rows = whole.isEmpty ? free : whole        // "Hello" rather than "Hello (Live)"
        if let r = rows.first(where: { beside(w, $0, items) }) { return r }
        let timed = rows.filter { long($0, items) }, edge = timed.map(\.frame.minX).max() ?? 0
        return (timed.isEmpty ? rows : timed.filter { $0.frame.minX > edge - 8 }).max { $0.center.y < $1.center.y }        // under the album's name
    }
    /// How high up the player's own bar is. Pressing the song it shows does nothing.
    private static func players(_ items: [Item]) -> [CGFloat] {
        func at(_ n: [String]) -> [CGPoint] { items.filter { i in i.role == "AXButton" && n.contains { i.label.lowercased().hasPrefix($0) } }.map(\.center) }
        let back = at(["previous", "rewind"]), near = at(["next", "fast forward"]).filter { n in back.contains { abs($0.y - n.y) < 6 && abs($0.x - n.x) < 160 } }
        return near.map(\.y) + items.filter { $0.role == "AXSlider" }.map(\.center.y)        // how far the song is, and how loud
    }
    private static func scrolls(_ e: AXUIElement) -> Bool {
        var x = e; for _ in 0..<12 { guard let up = AX.el(x, kAXParentAttribute) else { return false }; if AX.str(up, kAXRoleAttribute) == "AXScrollArea" { return true }; x = up }; return false
    }
    private static func sung(_ w: SongWant, _ l: String) -> Bool { l.count < 200 && !w.by.isEmpty && (fit(w.by, l) >= 0.68 || fit(l, w.by) >= 0.68) }
    /// A length such as 3:20 on the same line, to the right: a song in a list.
    private static func long(_ r: Item, _ items: [Item]) -> Bool { items.contains { abs($0.center.y - r.center.y) < 10 && $0.frame.minX > r.frame.minX && $0.label.range(of: #"^\d{1,2}:\d\d$"#, options: .regularExpression) != nil } }
    /// The singer on the same line, or right under the title. The line below belongs to another song.
    private static func beside(_ w: SongWant, _ r: Item, _ items: [Item]) -> Bool {
        items.contains { let d = $0.center.y - r.center.y; return $0.id != r.id && (abs(d) < 10 && $0.frame.minX > r.frame.minX || d >= 10 && d < 24 && abs($0.frame.minX - r.frame.minX) < 6) && sung(w, $0.label) }
    }
    private static func record(_ s: String) -> String { bare(s.replacingOccurrences(of: #" - (?:single|ep)$"#, with: "", options: [.regularExpression, .caseInsensitive])) }
    /// No doubt that this is the song: its singer is beside it, or it is in the list under the right album and singer.
    static func sure(_ w: SongWant, _ r: Item, _ items: [Item]) -> Bool {
        guard w.app == "Music", !w.by.isEmpty, fit(w.title, r.label) == 1 else { return false }; if beside(w, r, items) { return true }
        guard w.exact, !w.album.isEmpty, long(r, items) else { return false }; let above = items.filter { $0.id != r.id && $0.center.y < r.center.y - 20 }, name = record(w.album)
        return above.contains { $0.label.count < 200 && fit(name, record($0.label)) == 1 } && above.contains { sung(w, $0.label) }
    }

    /// Looks at Music's window again and again, and says when to press, or that it won't come to anything.
    struct Hunt {
        enum Step { case wait, press(Item, Int), hopeless }
        let w: SongWant, ahead: Bool; init(_ w: SongWant, ahead: Bool = false) { self.w = w; self.ahead = ahead }
        /// Something lies over these, and since when. A page sliding in is over them in a moment; the wrong thing stays covered.
        var covered: [Int: Double] = [:]
        private var first: (at: Double, gist: String, ids: Set<Int>)?, last = "", since = 0.0, gist = "", still = 0.0, asking: Double?
        /// The page that was asked for is there, or at least another one than at first.
        var arrived: Bool { ahead && first != nil || first.map { $0.gist != gist } ?? false }
        /// `at`: seconds since the page was asked for.
        mutating func step(_ l: Look, _ at: Double) -> Step {
            if l.dialog { let a = asking ?? at; asking = a; return at - a > 1 ? .hopeless : .wait }; asking = nil        // Music is asking the user something
            guard l.problem == nil, l.window else { return .wait }
            let g = l.gist; if first == nil { first = (at, g, Set(l.items.map(\.id))) }; if g != gist { gist = g; still = at }
            guard let f = first else { return .wait }
            var pick = Songs.spot(w, l.items)
            if let p = pick, let c = covered[p.item.id], let o = Songs.spot(w, l.items.filter { covered[$0.id] == nil }), at - c > 0.6 || Songs.sure(w, o.item, l.items) { pick = o }
            guard let s = pick else {
                last = ""; guard !l.loading, !l.busy else { return .wait }
                // A list of songs has come and this one isn't in it. Or nothing comes at all.
                let list = l.items.filter { $0.label.range(of: #"^\d{1,2}:\d\d$"#, options: .regularExpression) != nil }.count >= 3
                return at - f.at > 1.2 && at - still > (list && g != f.gist ? 1.2 : 2.5) ? .hopeless : .wait
            }
            let here = "\(s.item.id) \(Int(s.item.center.x)) \(Int(s.item.center.y))"; if here != last { last = here; since = at }
            // It was there from the start: perhaps still the page before this one.
            let old = !ahead && f.ids.contains(s.item.id), again = since < at
            if Songs.sure(w, s.item, l.items) { return !old || again && at > 0.35 ? .press(s.item, s.count) : .wait }        // the press itself reads its place once more
            guard again else { return .wait }; if w.spoken.range(of: " by ", options: .caseInsensitive) != nil, at < 1.5 { return .wait }        // they named the singer, so that one gets time to appear
            if !w.exact { return !old || at > 0.8 ? .press(s.item, s.count) : .wait }
            // Alone on the page, it may be the album's name, with the songs still to come.
            let alone = l.items.filter { fit(bare(w.title), bare($0.label)) == 1 }.count < 2
            return at > (old ? 1 : 0.35) && (!alone || at - since > 0.5) ? .press(s.item, s.count) : .wait
        }
    }

    /// What the players say has begun, with its name, so that another song's turn isn't taken for this one.
    enum Ear {
        private static let lock = NSLock(); private static var news: [(at: Date, app: String, name: String, by: String)] = []
        static let on: Void = {
            #if !TESTING
            DispatchQueue.main.async { for (app, n) in [("Music", "com.apple.Music.playerInfo"), ("Spotify", "com.spotify.client.PlaybackStateChanged")] {
                DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { let i = $0.userInfo; if i?["Player State"] as? String == "Playing" { hear(app, i?["Name"] as? String ?? "", i?["Artist"] as? String ?? "") } }
            } }
            #endif
        }()
        static func hear(_ app: String, _ name: String, _ by: String) { lock.withLock { news = news.suffix(19) + [(Date(), app, name, by)] } }
        static func began(_ w: SongWant, since: Date) -> Bool { lock.withLock { news.contains { $0.app == w.app && $0.at >= since && ($0.name.isEmpty || Songs.isIt(w, $0.name, $0.by)) } } }
    }
    static func isIt(_ w: SongWant, _ name: String, _ by: String) -> Bool {
        let a = bare(w.title), b = bare(name); return max(fit(a, b), fit(b, a)) >= 0.68 && (w.by.isEmpty || by.isEmpty || sung(w, by))
    }
    #if TESTING
    /// The app in front on a pretend screen. Without it `Tools.song` does nothing in the checks.
    static var stage: (() -> String)?
    #endif
    enum Now { case it, silent, unsure }
    #if TESTING
    static var says = Now.unsure
    #endif
    /// Asks Music itself. Some songs from the internet it can't name.
    static func hears(_ w: SongWant, stop: @escaping () -> Bool) async -> Now {
        #if TESTING
        return says
        #else
        let r = await Task.detached { try? Native.tell(["on run argv", "tell application \"Music\"", "if player state is not playing then return \"-\"", "try", "return (name of current track) & tab & (artist of current track)", "end try", "end tell", "return \"\"", "end run"], [], app: "Music", stop: stop) }.value
        let p = (r ?? "").trimmingCharacters(in: .newlines).components(separatedBy: "\t"); return p == ["-"] ? .silent : p.count == 2 && !p[0].isEmpty && isIt(w, p[0], p[1]) ? .it : .unsure
        #endif
    }

    // MARK: The page, before the sentence is over
    private static let early = NSLock(); private static var opened: (url: String, at: Date, ahead: Bool, shown: Bool)?
    /// Loads the song's page behind everything else while the request is still ending. Nothing plays, and Music isn't brought forward.
    /// `raw`: what their own library had for it. Only for a song that plainly isn't theirs and plainly is in Apple's list.
    static func ahead(_ text: String, _ raw: String?, _ store: Store, _ newest: () -> Bool = { true }) {
        guard let raw else { return }; let p = raw.components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }.filter { $0.count > 3 }
        guard best(text, p.filter { $0[0] != "C" }.map { Hit(id: $0[1], name: $0[2], by: $0[3], list: $0[0] == "L") }, list: false) == nil else { return }
        let w = wanted(text, "Music", store.songs()); guard w.exact, newest(), let u = URL(string: w.url) else { return }
        // Unless the request came first and the page is being opened already.
        guard early.withLock({ if let o = opened, o.url == w.url, Date().timeIntervalSince(o.at) < 8 { return false }; opened = (w.url, Date(), true, false); return true }) else { return }
        #if !TESTING
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: players["Music"]!) { let c = NSWorkspace.OpenConfiguration(); c.activates = false; c.addsToRecentItems = false; NSWorkspace.shared.open([u], withApplicationAt: app, configuration: c) { _, _ in } }
        #endif
    }
    static func isAhead(_ url: String) -> Bool { early.withLock { opened.map { $0.ahead && $0.url == url && Date().timeIntervalSince($0.at) < 8 } ?? false } }
    /// Shows the page: brings Music forward if it is loading there already, and opens it otherwise.
    static func show(_ u: URL) {
        let loading = early.withLock { () -> Bool in if let o = opened, o.ahead, !o.shown, o.url == u.absoluteString, Date().timeIntervalSince(o.at) < 8 { opened?.shown = true; return true }; opened = (u.absoluteString, Date(), false, true); return false }
        #if !TESTING
        if loading, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: players["Music"]!) { let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: app, configuration: c) { _, _ in } } else { NSWorkspace.shared.open(u) }
        #endif
    }
}

extension Tools {
    /// Opens it, finds it, plays it. Nil if that didn't surely work.
    func song(_ w: SongWant) async -> String? {
        #if TESTING
        guard Songs.stage != nil else { return nil }
        #endif
        guard Screen.trusted, back == nil, let u = URL(string: w.url) else { return nil }
        let title = "Playing \(Safety.short(Songs.bare(w.title), 50))" + (w.by.isEmpty ? "" : " by " + Safety.short(w.by, 40)) + "."
        if w.app == "Music" { return await musicSong(w) ? title : nil }
        let mine = epoch, t0 = Date(), was = Songs.state; func live() -> Bool { epoch == mine && !stopped }
        let home = Songs.homes[w.app].flatMap { w.url.hasPrefix("https:") ? nil : $0 } ?? NSWorkspace.shared.urlForApplication(toOpen: u).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? ""
        #if !TESTING
        NSWorkspace.shared.open(u)
        #endif
        var last = "", pressed = false, tries = 0, tried: Set<Int> = []
        while live(), Date().timeIntervalSince(t0) < 7 {
            try? await Task.sleep(nanoseconds: last.isEmpty ? 90_000_000 : 50_000_000)
            guard inFront == home else { continue }
            let l = screen.scan(); if l.problem != nil || l.dialog { continue }
            guard let s = Songs.spot(w, l.items.filter { !tried.contains($0.id) }) ?? Songs.spot(w, l.items) else { last = ""; continue }        // what was covered comes last
            // Twice in the same place: the page has stopped moving.
            let at = "\(s.item.id) \(Int(s.item.center.x)) \(Int(s.item.center.y))"; if at != last { last = at; continue }
            if tries == 0 { Log.add("song found", Date().timeIntervalSince(t0)) }; tries += 1
            do { _ = try await play(s.item, s.count) } catch { guard live(), tries < 6, again(error) else { return nil }; tried.insert(s.item.id); last = ""; continue }
            pressed = true; Log.add("song pressed", Date().timeIntervalSince(t0)); break
        }
        guard pressed else { Log.add("song not found", Date().timeIntervalSince(t0)); return nil }
        let end = Date().addingTimeInterval(4)
        while live(), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
            // The app itself says so, or the page now offers Pause.
            if Songs.homes[w.app] != nil, !w.url.hasPrefix("https:") { if Songs.state.on, Songs.state.app == w.app, Songs.changed > t0 || !was.on { Log.add("song direct", Date().timeIntervalSince(t0)); return title } }
            else if screen.scan().items.contains(where: { $0.role == "AXButton" && $0.label.lowercased().hasPrefix("pause") }) { Log.add("song direct", Date().timeIntervalSince(t0)); return title }
        }
        Log.add("song not sure", Date().timeIntervalSince(t0)); return nil
    }
    private var inFront: String {
        #if TESTING
        if let s = Songs.stage { return s() }
        #endif
        return Screen.frontApp?.bundleIdentifier ?? ""
    }
    private func play(_ i: Item, _ n: Int) async throws -> Done { try await Tools.$brisk.withValue(true) { try await one("click", ["id": i.id, "count": n, "what": "Play the song"]) } }

    /// Nothing was pressed. True if that is only because the page was still being built, so it is worth another look. A refusal, or a No from the user, stays one.
    private func again(_ e: Error) -> Bool {
        let f = e as? Fail, why = f?.m ?? ""
        if why.hasSuffix("is gone.") || why.hasPrefix("That can't be read") { Log.add("song row moved") } else if why.hasPrefix("The screen changed") { Log.add("song screen changed") } else if why.hasPrefix("Something is covering") { Log.add("song row covered") } else { Log.add("song press failed") }
        return f?.look == true
    }
    /// The row really is what the mouse would meet there. While Music slides a page in, the list already has the row but the old page still gets the click.
    /// The same test as the press itself makes, made first, so that nothing is lost by being early.
    private func ripe(_ i: Item) -> Bool {
        guard let e = i.el else { return true }; guard let hit = try? AX.at(i.center) else { return false }
        return AX.pid(hit) == getpid() || AX.related(hit, e) || AX.facts(hit)?.label == i.label
    }

    /// Brings the song into sight: straight to its line if the app already has one, otherwise a bit further down the page.
    private func reveal(_ w: SongWant, first: Bool) {
        #if !TESTING
        if first, let e = Songs.spot(w, screen.scan(all: true).items)?.item.el { Log.add("song brought into sight"); AX.hop(e, { AXUIElementPerformAction(e, "AXScrollToVisible" as CFString) }); return }
        Log.add("song further down"); screen.scroll(screen.middle(), dx: 0, dy: -320)
        #endif
    }

    /// The same in the Music app, which was already told to open the page.
    private func musicSong(_ w: SongWant) async -> Bool {
        _ = Songs.Ear.on; let mine = epoch, t0 = Date(), home = Songs.homes["Music"]!; func live() -> Bool { epoch == mine && !stopped }; func now() -> Double { Date().timeIntervalSince(t0) }
        // Music that is only just starting gets longer.
        let born = NSRunningApplication.runningApplications(withBundleIdentifier: home).first?.launchDate, most = born.map { t0.timeIntervalSince($0) < 10 } ?? true ? 9.0 : 5.0
        var hunt = Songs.Hunt(w, ahead: Songs.isAhead(w.url)), pressed: Date?, row = 0, second = false, away: Double?, seen = false, tries = 0, covered: Double?, calm = (row: "", since: 0.0), moves = 0, moved = 0.0, there: Double?
        look: while live(), now() < most {
            guard inFront == home else {        // still coming to the front, or the user has gone elsewhere
                if seen { let a = away ?? now(); away = a; if now() - a > 1.5 { break } }
                try? await Task.sleep(nanoseconds: 15_000_000); continue
            }
            seen = true; away = nil; let from = Date(), l = screen.scan()
            guard live() else { break }
            switch hunt.step(l, now()) {
            case .hopeless: break look
            case .press(let i, let n):
                if tries == 0, covered == nil, calm.row.isEmpty { Log.add("song found", now()) }
                // Live, a press in the first moment after the old page let go went nowhere. So the row must be free, and stay where it is, for a tenth of a second or two.
                if ripe(i) {
                    let row = "\(i.id) \(Int(i.center.x)) \(Int(i.center.y))"; if row != calm.row { calm = (row, now()) }
                    if now() - calm.since < (covered == nil ? 0.1 : 0.2) { try? await Task.sleep(nanoseconds: 15_000_000); continue }
                } else {
                    if covered == nil { Log.add("song row covered", now()) }; let c = covered ?? now(); covered = c; calm.row = ""; if hunt.covered[i.id] == nil { hunt.covered[i.id] = now() }
                    if now() - c < 1.5 { try? await Task.sleep(nanoseconds: 10_000_000); continue }
                }
                let at = Date()
                do { _ = try await play(i, n); pressed = at; row = i.id; Log.add("song pressed", now()); break look }
                // Not pressed: the page changed under it. A no from the user or from the rules is final.
                catch { tries += 1; if !again(error) || tries >= 6 { break look } }
            case .wait:
                // In a small window the songs are below the record's big picture, out of sight, and only what can be seen is pressed.
                if hunt.arrived, there == nil { there = now() }
                if w.exact, let c = there, now() - c > 0.5, l.problem == nil, !l.dialog, moves < 7, now() - moved > 0.22, Songs.spot(w, l.items) == nil { moves += 1; reveal(w, first: moves == 1); moved = now() }
            }
            // Music answers these questions itself, so a big window gets some peace to load in.
            try? await Task.sleep(nanoseconds: UInt64(min(0.12, max(0.025, Date().timeIntervalSince(from) * 0.4)) * 1e9))
        }
        guard let pressed else { Log.add("song not found", now()); return false }
        // Music says what it plays. If it says nothing, as when that song was on already, it is asked.
        var ask = Date().addingTimeInterval(1.2), end = Date().addingTimeInterval(3.5)
        while live(), Date() < end {
            if Songs.Ear.began(w, since: pressed) { Log.add("song direct", now()); return true }
            if Date() > ask {
                switch await Songs.hears(w, stop: { !live() }) {
                case .it where live(): Log.add("song direct", now()); return true
                // Music is silent, so what was pressed wasn't a song. Another line that surely is one gets its turn, once. The same one is never pressed twice.
                case .silent where !second && live() && inFront == home:
                    let l = screen.scan(); if l.problem == nil, !l.dialog, let o = Songs.spot(w, l.items.filter { $0.id != row }), Songs.sure(w, o.item, l.items), ripe(o.item), live() { second = true; Log.add("song other row", now()); _ = try? await play(o.item, o.count); end = Date().addingTimeInterval(2.5) }
                default: break
                }
                ask = Date().addingTimeInterval(0.8)
            }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
        Log.add("song not sure", now()); return false
    }
}
