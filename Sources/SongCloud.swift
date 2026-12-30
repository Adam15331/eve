import AppKit

/// A named song on SoundCloud, quicker than the general way in SongFind.swift. SoundCloud has no way to be told a song's name without a
/// registered key, so its own search page is opened and Play is pressed there. What is faster: only the page is read, not the whole browser;
/// reading ends as soon as the song is found; the button itself is pressed, so nothing has to stand still first; and only that one button is
/// asked whether it now says Pause. A song that is already on the page needs no new page at all.
enum SongCloud {
    #if TESTING
    static var real = false
    #endif
    /// How things on the screen are asked, so that tests can use a pretend page.
    struct Eyes<E> { var facts: (E) -> AX.Facts?, kids: (E) -> [E], url: (E) -> String?, inside: (E) -> String }
    enum Seen<E> {
        case press(E)               // Play, beside the right song
        case playing                // the right song says Pause already: pressing would stop it
        case blocked                // a cookie or sign-in box is over it. Only the user can answer that, never eve
        case others                 // songs are here, but not this one
        case nothing                // no SoundCloud page yet, or an empty one
    }
    static func ours(_ s: String?) -> Bool { guard let s, let u = URL(string: s), u.scheme == "https", let h = u.host?.lowercased() else { return false }; return ["soundcloud.com", "www.soundcloud.com", "m.soundcloud.com"].contains(h) }

    // MARK: Which song
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    /// Not the song itself, though its name is the same once the brackets are gone.
    private static let versions = rx(#"\b(?:remix|rmx|slowed|reverb|sped|nightcore|cover|covered|karaoke|instrumental|acoustic|live|edit|flip|bootleg|mashup|mix|8d|loop|extended|snippet|teaser|preview|demo|piano|lofi|lo-fi|tribute|parody|type beat|bass boosted|chopped|screwed|acapella|a cappella)\b"#)
    private static func kinds(_ s: String) -> Set<String> { Set(versions.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { s[$0].lowercased() } }) }
    /// 2: this title. 1: "Singer - Title", as others upload it. 0: something else.
    static func rank(_ w: SongWant, _ label: String) -> Int {
        guard label.count < 200, kinds(label).isSubset(of: kinds(w.title + " " + w.spoken)) else { return 0 }
        let want = Songs.bare(w.title), l = Songs.bare(label); if Songs.fit(want, l) == 1 { return 2 }
        guard !w.by.isEmpty else { return 0 }
        for dash in [" - ", " – ", " — "] { let p = l.components(separatedBy: dash); guard p.count == 2 else { continue }
            if Songs.fit(w.by, p[0]) >= 0.68 && Songs.fit(want, p[1]) == 1 || Songs.fit(w.by, p[1]) >= 0.68 && Songs.fit(want, p[0]) == 1 { return 1 } }
        return 0
    }
    /// The button beside the right song, and whether it is on. The singer's own upload goes before anyone else's.
    static func pick(_ w: SongWant, _ items: [Item]) -> (id: Int, on: Bool)? {
        let buttons = items.filter { $0.role == "AXButton" && $0.enabled && ["play", "pause"].contains($0.label.lowercased()) }; guard !buttons.isEmpty else { return nil }
        func near(_ a: Item, _ b: Item) -> Bool { abs(a.center.y - b.center.y) < 45 }
        var found: [(rank: Int, title: Item, button: Item)] = []
        for i in items where i.role != "AXButton" && !Safety.textual.contains(i.role) {
            let r = rank(w, i.label); guard r > 0 else { continue }
            // Under its plain title, the singer has to be there too.
            if r == 2, !w.by.isEmpty, !items.contains(where: { $0.id != i.id && near($0, i) && Songs.fit(w.by, $0.label) >= 0.68 }) { continue }
            func far(_ b: Item) -> CGFloat { hypot(b.frame.midX - i.frame.minX, b.center.y - i.center.y) }
            if let b = buttons.filter({ near($0, i) }).min(by: { far($0) < far($1) }) { found.append((r, i, b)) }
        }
        return found.min { ($1.rank, $0.title.frame.minY) < ($0.rank, $1.title.frame.minY) }.map { ($0.button.id, $0.button.label.lowercased() == "pause") }
    }

    // MARK: Reading the page
    private static let bars: Set<String> = ["AXToolbar", "AXMenuBar", "AXButton", "AXRadioButton", "AXMenuButton", "AXPopUpButton", "AXTextField", "AXStaticText", "AXImage", "AXScrollBar", "AXLink"]
    private static let silent: Set<String> = ["AXGroup", "AXScrollArea", "AXWebArea", "AXUnknown", "AXList", "AXScrollBar"]
    private static let cookie = rx(#"\b(?:cookies?|gdpr|your privacy|privacy (?:choices|preferences|settings))\b"#), consent = rx(#"^(?:(?:accept|allow|reject|decline|agree to)(?: all)?(?: cookies)?|i accept|cookie (?:settings|preferences)|manage (?:cookies|preferences))$"#)
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { s.count < 600 && r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    /// Looks from the top of the page down, one layer at a time, and stops at the layer that has the song. Boxes over the page are in the first layers.
    static func look<E>(_ window: E, _ w: SongWant, _ x: Eyes<E>, until end: Date = .distantFuture) -> Seen<E> {
        // The page itself. A page of another site in front, while SoundCloud's is still coming, is left alone.
        var q = [window], i = 0, page: (e: E, frame: CGRect)?
        while i < q.count, i < 600, page == nil, Date() < end {
            let e = q[i]; i += 1; guard let f = x.facts(e) else { continue }
            if f.role == "AXWebArea" { if ours(x.url(e)) { page = (e, f.frame ?? .infinite) }; continue }
            if !bars.contains(f.role) { q += x.kids(e) }
        }
        guard let page else { return .nothing }
        var layer = x.kids(page.e).map { ($0, page.frame) }, items: [Item] = [], kept: [E] = [], boxes: [CGRect] = [], loose: [CGRect] = [], asked = 0, plays = 0
        while !layer.isEmpty, asked < 1500, Date() < end {
            var below: [(E, CGRect)] = []
            for (e, clip) in layer {
                asked += 1; if asked > 1500 || Date() > end { break }
                guard let f = x.facts(e) else { continue }
                let big = f.frame.map { $0.width > 2 && $0.height > 2 } ?? false, seen = f.frame?.intersection(clip) ?? .null
                if big, seen.isNull || seen.width < 2 || seen.height < 2 { continue }        // scrolled out of sight, with everything in it
                if big, AX.boxes.contains(f.sub) || f.role == "AXGroup" && hit(cookie, f.name) { boxes.append(seen) }
                var name = f.label; let press = ["AXButton", "AXLink"].contains(f.role); if name.isEmpty, press { name = x.inside(e) }
                if big, !name.isEmpty, !silent.contains(f.role) {
                    // Cookie buttons without a box around them: about as much above and below them belongs to it.
                    if f.role == "AXButton", hit(consent, name), !boxes.contains(where: { $0.intersects(seen) }) { loose.append(CGRect(x: page.frame.minX, y: seen.minY - 120, width: page.frame.width, height: seen.height + 240)) }
                    if f.role == "AXButton", ["play", "pause"].contains(name.lowercased()) { plays += 1 }
                    items.append(Item(id: kept.count, role: f.role, label: name, enabled: f.enabled, frame: seen, page: true)); kept.append(e)
                }
                if press && !name.isEmpty || ["AXStaticText", "AXImage", "AXScrollBar"].contains(f.role) { continue }
                below += x.kids(e).map { ($0, f.role == "AXScrollArea" && big ? seen : clip) }
            }
            // A box over a good part of the page is in the way whatever is under it.
            let area = page.frame.width * page.frame.height; if boxes.contains(where: { $0.width * $0.height > area * 0.3 }) { return .blocked }
            if plays > 0, let p = pick(w, items) {
                if p.on { return .playing }
                let at = items[p.id].center; return (boxes + loose).contains { $0.contains(at) } ? .blocked : .press(kept[p.id])
            }
            layer = below
        }
        return plays > 1 ? .others : .nothing
    }
    static let eyes = Eyes<AXUIElement>(facts: AX.facts, kids: { AX.kids($0) }, url: { (AX.get($0, "AXURL") as? URL)?.absoluteString ?? AX.get($0, "AXURL") as? String }, inside: { Screen.inside($0).first ?? "" })
    /// The front window, as it is now.
    static func front(_ w: SongWant) -> Seen<AXUIElement> {
        guard let a = Screen.frontApp else { return .nothing }; let root = AXUIElementCreateApplication(a.processIdentifier)
        guard let win = AX.el(root, kAXFocusedWindowAttribute) ?? AX.el(root, kAXMainWindowAttribute) else { return .nothing }
        return look(win, w, eyes, until: Date().addingTimeInterval(0.8))
    }
}

extension Tools {
    /// Plays it on SoundCloud. Nil if that didn't surely work; then the AI does it, and it also gets every box that asks the user something.
    func cloud(_ w: SongWant) async -> String? {
        #if TESTING
        guard SongCloud.real else { return nil }        // tests open no pages
        #endif
        guard Screen.trusted, back == nil, SongCloud.ours(w.url), let u = URL(string: w.url) else { return nil }
        let mine = epoch, t0 = Date(); func live() -> Bool { epoch == mine && !stopped }; func took() -> Double { Date().timeIntervalSince(t0) }
        let home = NSWorkspace.shared.urlForApplication(toOpen: u).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? ""
        let title = "Playing \(Safety.short(Songs.bare(w.title), 50))" + (w.by.isEmpty ? "" : " by " + Safety.short(w.by, 40)) + "."
        func here() -> Bool { Screen.frontApp?.bundleIdentifier == home }
        // It may be on the page they are looking at.
        var button: AXUIElement?
        if here() { switch SongCloud.front(w) { case .press(let e): button = e; Log.add("cloud was open", took()); case .playing: return title; default: break } }
        // False: the page had just swapped that button for a new one and nothing was pressed, so it is looked for again. Nil: a refusal, which stays one.
        var pressed = false, tries = 0
        if let b = button { Log.add("cloud found", took()); guard let ok = await pressCloud(b) else { Log.add("cloud not pressed", took()); return nil }; pressed = ok }
        if !pressed {
            guard live() else { return nil }; NSWorkspace.shared.open(u)
            var since: Date?, woke = Date.distantPast
            find: while live(), took() < 7 {
                try? await Task.sleep(nanoseconds: 40_000_000); guard here() else { continue }
                switch SongCloud.front(w) {
                case .press(let e):
                    if tries == 0 { Log.add("cloud found", took()) }; tries += 1
                    guard let ok = await pressCloud(e), ok || tries < 6 else { Log.add("cloud not pressed", took()); return nil }
                    if ok { button = e; pressed = true; break find }
                case .playing: Log.add("cloud on already", took()); return title
                case .blocked: Log.add("cloud blocked", took()); return nil
                // The list is there and has stopped growing: waiting longer won't bring it.
                case .others: if let since { if Date().timeIntervalSince(since) > 0.8 { Log.add("cloud has others", took()); return nil } } else { since = Date() }
                // Chrome lists its page only once it has been asked in the way that a full look does.
                case .nothing: since = nil; if Date().timeIntervalSince(woke) > 1.5 { woke = Date(); _ = screen.scan(0.2) }
                }
            }
        }
        guard pressed, let button else { Log.add("cloud not found", took()); return nil }
        Log.add("cloud pressed", took())
        // That very button turns into Pause. Another song's Pause, or the bar's below, proves nothing. If the page made a new one, its row is looked up again.
        let end = Date().addingTimeInterval(3)
        while live(), Date() < end {
            try? await Task.sleep(nanoseconds: 30_000_000); guard here() else { continue }
            if let f = AX.facts(button), !f.label.isEmpty { if f.label.lowercased().hasPrefix("pause") { Log.add("cloud direct", took()); return title } }
            else if case .playing = SongCloud.front(w) { Log.add("cloud direct", took()); return title }
        }
        Log.add("cloud not sure", took()); return nil
    }
    /// The same judgement as for every other click, on the button itself, and never while the user is talking or using the mouse.
    private func pressCloud(_ e: AXUIElement) async -> Bool? {
        do {
            let end = Date().addingTimeInterval(12); while userTalking || hold, !stopped, Date() < end { try? await Task.sleep(nanoseconds: 15_000_000) }
            if hold { return nil }; try await ready()
            let what = "Play the song"; guard let u = try? screen.name(e, insides: true), Match.plain(u.label) == "play" else { return false }
            try await passes(Safety.click(bundle: u.bundle, label: u.label, described: what, role: u.role, count: 1, alert: alert(u.bundle), intent: intent))
            guard let f = AX.facts(e), f.enabled, f.label.isEmpty || Match.plain(f.label) == "play", let r = f.frame else { return false }        // still the same after any question
            note(what); highlight(CGPoint(x: r.midX, y: r.midY)); try live(); return screen.press(e)
        } catch { return nil }
    }
}
