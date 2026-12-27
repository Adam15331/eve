import AppKit
import SQLite3

/// Pages the user has already been to, so "open my homework planner" goes straight there.
/// Off until they turn it on. Only read, only kept in memory, never written to a log or sent to Claude.
final class Been: @unchecked Sendable {
    static let shared = Been()
    struct Page: Equatable { let url: String, title: String, visits: Int }

    private let lock = NSLock()
    private var pages: [Page] = [], index: [String: Set<Int>] = [:], opened: Set<String> = [], read = Date.distantPast, round = 0
    #if TESTING
    nonisolated(unsafe) static var on = false        // tests never look at the real setting or the real history
    #else
    static var on: Bool { UserDefaults.standard.bool(forKey: "usesBrowserHistory") }
    #endif
    func turn(_ on: Bool) {
        #if TESTING
        Been.on = on
        #else
        UserDefaults.standard.set(on, forKey: "usesBrowserHistory")
        #endif
        lock.withLock { round += 1; pages = []; index = [:]; opened = []; read = .distantPast }
        refresh()
    }
    func refresh() {
        guard Been.on else { return }
        let r: Int? = lock.withLock { guard read.timeIntervalSinceNow < -60 else { return nil }; read = Date(); return round }
        guard let r else { return }
        DispatchQueue.global(qos: .utility).async { self.fill(Been.history(), round: r) }
    }
    func fill(_ all: [Page], round r: Int? = nil) {
        let good = all.filter { $0.visits > 1 && Been.harmless($0.url) }
        var x: [String: Set<Int>] = [:]
        for (i, p) in good.enumerated() { for w in Been.words(p.title + " " + Been.spoken(p.url)) { x[w, default: []].insert(i) } }
        lock.withLock { if r == nil || r == round { pages = good; index = x } }
    }

    // MARK: Finding one
    private static let ask = try! NSRegularExpression(pattern: #"^(?:open|go to|go on|take me to|bring up|pull up|show me|visit|load)(?: up)? (.+)$"#, options: .caseInsensitive)
    private static let small: Set<String> = ["a", "an", "the", "my", "our", "of", "for", "to", "on", "in", "at", "page", "site", "website", "tab"]
    /// Too general to mean one page.
    private static let general: Set<String> = ["home", "setting", "profile", "history", "library", "menu", "shop", "store", "chat", "message", "inbox", "account", "video", "game", "map", "search", "result", "new", "login", "dashboard", "online", "free", "file", "folder", "window", "door", "chest", "inventory"]
    /// Words that point at something on the screen, or want a choice made.
    private static let pointing: Set<String> = ["it", "this", "that", "these", "those", "one", "first", "second", "third", "last", "next", "previous", "latest", "newest", "another", "other", "random", "some", "something", "any", "anything", "and", "then", "or", "with"]
    func page(_ said: String) -> String? {
        guard Been.on else { return nil }
        let s = Direct.trim(said)
        guard let m = Been.ask.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return nil }
        let w = Been.words(String(s[r])).subtracting(Been.small)
        guard (1...6).contains(w.count), w.isDisjoint(with: Been.pointing), !w.isSubset(of: Been.general) else { return nil }
        return lock.withLock {
            // Every word said has to be on the page.
            var left: Set<Int>?
            for k in w { let h = index[k] ?? []; left = left?.intersection(h) ?? h; if left!.isEmpty { return nil } }
            // The page that is about those words and little else, and is used most.
            let ranked = left!.map { i -> (Page, Double) in
                let p = pages[i], t = Been.words(p.title).subtracting(Been.small)
                return (p, Double(p.visits) * Double(w.intersection(t).count + 1) / Double(t.count + 1))
            }.sorted { $0.1 > $1.1 }
            guard let best = ranked.first, ranked.count == 1 || best.1 >= ranked[1].1 * 2 else { return nil }        // two could be meant: Claude decides
            opened.insert(best.0.url); return best.0.url
        }
    }
    /// Only a page that was found here may be opened this way.
    func found(_ u: String) -> Bool { Been.on && lock.withLock { opened.contains(u) } }

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 })
    }
    private static func spoken(_ u: String) -> String {
        guard let c = URLComponents(string: u) else { return "" }
        return (c.host ?? "").split(separator: ".").dropLast().filter { $0 != "www" }.joined(separator: " ") + " " + c.path
    }
    /// Opening it must do nothing by itself.
    static func harmless(_ u: String) -> Bool {
        guard let c = URLComponents(string: u), c.scheme == "https" || c.scheme == "http", c.host?.isEmpty == false, c.query == nil, c.user == nil else { return false }
        let flat = (c.path + "/" + (c.fragment ?? "")).lowercased().filter { $0.isLetter || $0 == "/" }
        return !["logout", "signout", "logoff", "login", "signin", "oauth", "/auth", "delete", "remove", "unsubscribe", "cancel", "confirm", "verify", "reset", "purchase", "checkout", "/pay", "accept", "approve", "/join", "invite", "token"].contains { flat.contains($0) }
    }

    // MARK: Reading the browsers' own lists
    static func history(_ base: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")) -> [Page] {
        let chrome = "SELECT url, title, visit_count FROM urls WHERE hidden = 0 AND visit_count > 1 ORDER BY visit_count DESC LIMIT 5000"
        let fox = "SELECT url, title, visit_count FROM moz_places WHERE hidden = 0 AND visit_count > 1 ORDER BY visit_count DESC LIMIT 5000"
        var total: [String: Page] = [:]
        for (folder, file, q) in [("Google/Chrome", "History", chrome), ("BraveSoftware/Brave-Browser", "History", chrome), ("Microsoft Edge", "History", chrome), ("Firefox/Profiles", "places.sqlite", fox)] {
            let d = base.appendingPathComponent(folder)
            for profile in (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? [] {
                let f = d.appendingPathComponent(profile).appendingPathComponent(file)
                guard FileManager.default.fileExists(atPath: f.path) else { continue }
                for p in rows(f, q) { let o = total[p.url]; total[p.url] = Page(url: p.url, title: p.title.isEmpty ? o?.title ?? "" : p.title, visits: p.visits + (o?.visits ?? 0)) }
            }
        }
        return Array(total.values)
    }
    private static func rows(_ f: URL, _ q: String) -> [Page] {
        var db: OpaquePointer?, s: OpaquePointer?, o: [Page] = []
        defer { sqlite3_finalize(s); sqlite3_close(db) }
        // Read-only, and without waiting for the browser that has it open.
        guard sqlite3_open_v2(f.absoluteString + "?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK else { return [] }
        func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        while sqlite3_step(s) == SQLITE_ROW { o.append(Page(url: text(0), title: text(1), visits: Int(sqlite3_column_int(s, 2)))) }
        return o
    }
}
