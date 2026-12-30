import AppKit
import CryptoKit

/// Jobs Eve has done before, so it can do them again without asking Claude.
/// What was said and what was on the screen are kept only as scrambled fingerprints. App names, plain web addresses and keys are kept as they are.
final class Memory {
    struct Step: Codable, Equatable {
        var kind: String                    // app, url, click, key, type, scroll
        var name = ""                       // an app, a web address, keys, or a direction
        var print = "", role = "", app = "" // what was clicked, and in which app
        var from = 0, count = 0             // typed: which words of the request. scrolled: how far
    }
    struct Job: Codable, Equatable { var key: String, steps: [Step], end: [String], used = Date(), misses = 0 }
    private struct File: Codable { var salt: String, jobs: [Job] }

    #if TESTING
    static let shared = Memory(URL(fileURLWithPath: ProcessInfo.processInfo.environment["JARVIS_MEMORY"] ?? NSTemporaryDirectory() + "eve-memory-\(getpid()).json"))
    #else
    static let shared = Memory(Brain.home.appendingPathComponent("memory.json"))
    #endif
    private let url: URL, lock = NSLock(); private var file: File
    init(_ u: URL) {
        // Without its salt the fingerprints mean nothing, so then it starts again.
        func rest(_ d: Data) -> File? { let t = String(decoding: d, as: UTF8.self); guard let m = t.firstMatch(of: #/"salt"\s*:\s*"([0-9A-Fa-f-]{36})"/#) else { return nil }; return File(salt: String(m.1), jobs: Saved.each(Job.self, in: d)) }
        url = u; let (f, mended) = Saved.load(u, whole: { try? JSONDecoder().decode(File.self, from: $0) }, rest: rest)
        file = f ?? File(salt: UUID().uuidString, jobs: []); if mended, f != nil { save() }
    }
    private func save() { if let d = try? JSONEncoder().encode(file) { Saved.write(d, url) } }
    func mark(_ s: String) -> String { let salt = lock.withLock { file.salt }; return SHA256.hash(data: Data((salt + s).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
    /// One form for a label. Numbers are left out where they only count something.
    func label(_ s: String) -> String { mark("l:" + Match.plain(s)) }
    func sign(_ s: String) -> String { mark("s:" + Match.plain(Look.still(s))) }
    static func words(_ s: String) -> [String] { Model.core(s) }
    /// The same place asked for in another way has the same key: "open the sound quality settings", "go to sound quality in settings".
    /// For a search the order stays, since "search Discord for Roblox" and "search Roblox for Discord" differ.
    static func same(_ s: String) -> String { let w = words(s); return going.contains(w.first ?? "") && !w.contains("search") && !w.contains("find") ? "go " + Places.gist(Array(w.dropFirst())) : w.joined(separator: " ") }
    private func key(_ s: String) -> String { mark("k:" + Memory.same(s)) }

    static var front: String {
        #if TESTING
        if let pretend { return pretend }
        #endif
        return Screen.frontApp?.bundleIdentifier ?? ""
    }
    #if TESTING
    static var pretend: String?
    #endif
    /// `front`: the app in use. A job that starts inside an app only counts there; the same words elsewhere mean something else.
    func recall(_ s: String, front: String) -> Job? {
        guard Memory.fits(s) else { return nil }; let k = key(s)
        return lock.withLock { file.jobs.first { $0.key == k && ($0.steps.first?.app ?? "") == front } ?? file.jobs.first { $0.key == k && $0.steps.first?.app.isEmpty == true } }
    }
    func keep(_ s: String, _ steps: [Step], end: [String]) {
        let k = key(s); lock.withLock { file.jobs.removeAll { $0.key == k && $0.steps.first?.app == steps.first?.app }; let now = Date()
            // A clock that was wrong once leaves dates in the future. Those would push out everything new.
            for n in file.jobs.indices where file.jobs[n].used > now { file.jobs[n].used = now.addingTimeInterval(-1) }
            file.jobs = Array(file.jobs.sorted { $0.used < $1.used }.suffix(299)) + [Job(key: k, steps: steps, end: end)]; save() }
    }
    func worked(_ j: Job) { lock.withLock { if let n = file.jobs.firstIndex(where: { $0.key == j.key && $0.steps == j.steps }) { file.jobs[n].used = Date(); file.jobs[n].misses = 0; save() } } }
    /// A slow page can make it miss once. After a second time in a row it is learned again from the start.
    func missed(_ j: Job) { lock.withLock { if let n = file.jobs.firstIndex(where: { $0.key == j.key && $0.steps == j.steps }) { file.jobs[n].misses += 1; if file.jobs[n].misses > 1 { file.jobs.remove(at: n) }; save() } } }
    func forget(_ j: Job) { lock.withLock { file.jobs.removeAll { $0.key == j.key && $0.steps == j.steps }; save() } }
    #if TESTING
    func later(_ s: Double) { lock.withLock { for n in file.jobs.indices { file.jobs[n].used += s } } }
    func forgetJobs() { lock.withLock { file = File(salt: UUID().uuidString, jobs: []) } }
    #endif
    func wipe() { Taught.shared.wipe(); Atlas.shared.wipe(); lock.withLock { file = File(salt: UUID().uuidString, jobs: []); Saved.wipe(url) } }
    var count: Int { lock.withLock { file.jobs.count } }

    /// Words that leave a choice, point at something, or mean another thing each time.
    private static let loose = Set("a an some something someone any anything anyone random whatever another other others next previous last latest newest new recent more few couple several first second third this that these those it its here there he him his she her they them their again same instead also too one ones both all every everything each today tomorrow yesterday tonight current best good great funny fun cool nice interesting if when until unless while times twice dont not never without except back top bottom unread trending popular hot recommended suggested oldest pick choose select set use make change turn switch record start stop shuffle type write say tell put add enable disable toggle dark light mode sidebar captions subtitles panel fullscreen voice".split(separator: " ").map(String.init))
    static let calm: Set<Act> = [.pages, .open, .run]
    /// Going to a settings page is harmless; changing a setting is not.
    private static let going: Set<String> = ["open", "show", "go", "take", "bring", "pull", "visit"], looking: Set<String> = ["search", "find", "look"]
    /// Buttons that change something without sounding like it.
    private static let turns = Set("dark light auto automatic invisible visible public private online offline away busy idle appear shuffle repeat loop record recording stream streaming live start stop pause resume play begin next continue done finish save apply set reset default on off enable disable show hide pin mark follow like vote ready accept allow ok yes confirm".split(separator: " ").map(String.init))
    static let ways: Set<String> = ["home", "menu", "search", "settings", "preferences", "options", "general", "library", "browse", "explore", "discover", "overview"]
    /// Whether the request says this name, as whole words: "facebook" doesn't name Books. "Geometry Dash" and "geometrydash" are the same.
    static func names(_ ask: String, _ name: String) -> Bool {
        let w = words(ask), n = Model.plain(name); guard !n.isEmpty else { return false }
        return w.indices.contains { a in var t = ""; for x in w[a...] { t += x; if t == n { return true }; if t.count >= n.count { return false } }; return false }
    }
    static func changes(_ label: String) -> Bool { let w = Match.plain(label).split(separator: " ").map(String.init); return w.count <= 4 && !Set(w).isDisjoint(with: turns) }
    /// Whether the same words always mean the same harmless job.
    static func fits(_ s: String) -> Bool {
        let w = words(s); guard (2...14).contains(w.count) else { return false }; let i = Intent(s)        // reading a long pasted list for what it asks takes seconds
        return Set(w).isDisjoint(with: loose) && !Terse.question(s) && !Intent.refuses(s) && !Direct.corrected(s) && (going.contains(w[0]) && i.wanted.isSubset(of: calm.union([.settings])) || looking.contains(w[0]) && i.wanted.isSubset(of: calm)) && !i.pays && !Safety.hasCardNumber(s)
    }
    private static let wiping = try! NSRegularExpression(pattern: #"^(?:forget|clear|delete|erase|wipe) (?:everything (?:you(?:'ve| have)? )(?:learned|learnt|remember(?:ed)?|saved)|what you(?:'ve| have)? (?:learned|learnt|remember(?:ed)?)|(?:all )?your memory|the (?:jobs|steps) you(?:'ve| have)? (?:learned|learnt|remember(?:ed)?|saved))$"#, options: .caseInsensitive)
    static func wipes(_ s: String) -> Bool { let t = Direct.trim(s); return wiping.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    private static let wrong = try! NSRegularExpression(pattern: #"^(?:(?:no|nope|hey|eve|oh)[, ]+)*(?:no$|nope$|no[, ]|wrong|not (?:that|this|what)|that(?:'?s| is| was)? ?(?:not|wrong|isn'?t|wasn'?t)|i (?:said|meant|didn'?t)|you (?:did|clicked|opened) the wrong)"#, options: .caseInsensitive)
    static func complains(_ s: String) -> Bool { let t = s.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespaces); return wrong.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }

    static let keys: Set<String> = ["return", "enter", "escape", "esc", "tab", "up", "down", "left", "right", "pageup", "pagedown", "home", "end", "cmd+f", "cmd+l", "cmd+t", "cmd+,", "cmd+a"]
    static let opensBox: Set<String> = ["cmd+f", "cmd+l", "cmd+t"]
    /// Boxes where Return looks something up. Anywhere else it could send what was typed.
    static func seeks(_ s: String) -> Bool { let w = Set(Match.plain(s).split(separator: " ").map(String.init)); return !w.isDisjoint(with: ["search", "find", "address", "url", "filter"]) && w.isDisjoint(with: ["message", "messages", "reply", "comment", "chat", "post", "email", "mail", "write", "send", "text", "dm", "say"]) }
    private static let pages: Set<String> = ["", "home", "feed", "explore", "settings", "library", "shorts", "charts", "discover", "games", "friends", "notifications"]
    /// Only a plain address: anything after a ? or # may hold something private, or go stale.
    static func plain(_ s: String) -> String? {
        let t = s.contains("://") ? s : "https://" + s; guard let u = URLComponents(string: t), u.scheme == "https" || u.scheme == "http", u.query == nil, u.fragment == nil, u.user == nil, u.port == nil, let h = u.host, pages.contains(u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()) else { return nil }; return "https://" + h + u.path
    }
    /// Where the typed words are in the request, counted in words, so that the words themselves need not be kept.
    static func place(_ typed: String, in s: String) -> (Int, Int)? {
        let t = typed.lowercased().trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init), all = split(s).map { $0.lowercased() }; guard !t.isEmpty, t.count <= 8, t.count <= all.count else { return nil }
        let hits = (0...(all.count - t.count)).filter { Array(all[$0..<($0 + t.count)]) == t }; return hits.count == 1 ? (hits[0], t.count) : nil
    }
    /// The request as words with their own spelling, without the "hey Eve, can you" in front.
    static func split(_ s: String) -> [String] {
        let ends = CharacterSet(charactersIn: ".,!?\"“”"), w = s.split(whereSeparator: \.isWhitespace).map { String($0).trimmingCharacters(in: ends) }.filter { !$0.isEmpty }, c = words(s)
        guard let f = c.first else { return w }
        let n = w.firstIndex { Model.core($0).first == f || $0.lowercased() == f } ?? 0; return Array(w[n...])
    }
}

/// What was done for the request in hand, as it happens. `spoiled` says why it can't be kept.
struct Trail {
    struct Deed { var step: Memory.Step, label = "", typed = "" }
    var deeds: [Deed] = [], spoiled: String?, last: Look?
    /// What was there before the last step. Worked out only when a job is kept, so that it never slows a step down.
    var before: Set<String> { last.map { Tools.signs($0, .shared) } ?? [] }
    mutating func spoil(_ why: String) { if spoiled == nil { spoiled = why } }

    /// The steps to keep, or nil if the job shouldn't be repeated without Claude.
    func steps(for ask: String) -> [Memory.Step]? {
        guard spoiled == nil, (1...12).contains(deeds.count) else { return nil }
        // Only opening something needs no memory.
        guard deeds.contains(where: { !["app", "url"].contains($0.step.kind) }) else { return nil }
        let said = Set(Memory.words(ask)); var out: [Memory.Step] = [], sited = false
        for (n, d) in deeds.enumerated() {
            var s = d.step
            switch s.kind {
            // The same words said somewhere else could mean another place, unless the request names this one.
            case "url":
                let h = (URLComponents(string: s.name)?.host ?? "").split(separator: ".").map(String.init), site = h.dropLast().last { !["co", "com", "org", "net", "gov", "ac", "edu"].contains($0) } ?? ""
                guard site.count > 1, Memory.names(ask, site) else { return nil }; sited = true
            case "app":
                var n = s.name; for p in ["Microsoft ", "Google ", "Adobe ", "Apple ", "System "] where n.hasPrefix(p) { n.removeFirst(p.count) }
                guard Memory.names(ask, n) else { return nil }; sited = false
            case "click":
                // The same button means different things on different websites.
                if Safety.isBrowser(s.app), !sited { return nil }
                let w = Match.plain(d.label).split(separator: " ").map(String.init)
                // Only what the user named, or a plain way around the app. Anything else was a choice.
                if !Safety.textual.contains(s.role), Set(w).isDisjoint(with: said.filter { $0.count > 2 && !["the", "and", "for", "page", "open", "show", "your"].contains($0) }.union(Memory.ways)) { return nil }
                // A long name the user never said was Claude's choice, and may be another one next time.
                if w.count > 3, !Safety.textual.contains(s.role), !Set(w.filter { $0.count > 2 && !["the", "and", "for", "your"].contains($0) }).isSubset(of: said) { return nil }
            case "type":
                guard let (a, c) = Memory.place(d.typed, in: ask), n > 0 else { return nil }; s.from = a; s.count = c; s.print = Memory.shared.mark("t:" + d.typed.lowercased().trimmingCharacters(in: .whitespaces))
                let p = out.last ?? s; guard p.kind == "click" && Safety.textual.contains(p.role) && Memory.seeks(deeds[..<n].last { $0.step.kind == "click" }?.label ?? "") || p.kind == "key" && Memory.opensBox.contains(p.name) else { return nil }
            case "key" where s.name == "cmd+a":
                // Only to replace what was in a box, which repeating does by itself.
                guard n + 1 < deeds.count, deeds[n + 1].step.kind == "type", let p = out.last, p.kind == "click", Safety.textual.contains(p.role) else { return nil }; continue
            case "key" where ["return", "enter"].contains(s.name): guard out.last?.kind == "type" else { return nil }
            default: break
            }
            out.append(s)
        }
        return out
    }
}

extension Tools {
    /// True while Eve repeats a job from memory. Nothing that needs a yes, or the user's own words, can happen then.
    @TaskLocal static var replaying = false
    struct Replay { var ok = false, why = "" }

    /// Repeats a job. It stops at the first thing that isn't exactly as it was, and Claude takes over.
    func replay(_ j: Memory.Job, _ ask: String, _ memory: Memory = .shared) async -> Replay {
        var r = Replay()
        await Tools.$replaying.withValue(true) {
            do {
                var was = "", opened = false, typing: AXUIElement?, clicked: Item?
                let w = Memory.split(ask)
                // The typed words must be the very same ones, or nothing is done at all.
                for s in j.steps where s.kind == "type" { guard s.from >= 0, s.count > 0, s.from + s.count <= w.count, memory.mark("t:" + w[s.from..<(s.from + s.count)].joined(separator: " ").lowercased()) == s.print else { throw Fail("the words are different") } }
                for s in j.steps {
                    guard !stopped else { throw Fail("stopped") }
                    switch s.kind {
                    case "app": try await fresh("open_app", ["name": s.name], "Opened \(s.name)."); opened = true
                    case "url": try await fresh("open_url", ["url": s.name], "Opened \(s.name)."); opened = true
                    case "click":
                        let i = try await seek(s, was: was, most: opened || !was.isEmpty ? 5 : 1.2, memory); was = screen.latest.gist
                        clicked = i; try await fresh("click", ["id": i.id, "what": "Click \(i.label)"], "Clicked \"\(Safety.short(i.label))\"."); opened = false
                    case "type":
                        let words = w[s.from..<(s.from + s.count)].joined(separator: " ")
                        typing = try await box(s.app, clicked); was = screen.latest.gist
                        try await fresh("type_text", ["text": words], "Typed \"\(words)\".")
                    case "key":
                        guard s.app == Screen.frontApp?.bundleIdentifier || screen.scan().bundle == s.app else { throw Fail("another app is in front") }
                        let l = await calm(was); was = l.gist
                        if ["return", "enter"].contains(s.name), screen.canFocus { guard let typing, let f = AX.focused(), CFEqual(f, typing), !l.dialog else { throw Fail("the box lost the keyboard") } }
                        try await fresh("press_key", ["keys": s.name], "Pressed \(s.name)."); clicked = nil
                    case "scroll": let l = await calm(was); was = l.gist; try await fresh("scroll", ["direction": s.name, "amount": s.count], "Scrolled \(s.name).")
                    default: throw Fail("unknown step")
                    }
                }
                // Done only if the screen shows what it showed last time.
                let need = max(1, Int((Double(j.end.count) * 0.4).rounded(.up))), end = Date().addingTimeInterval(4), want = Set(j.end); var last = "", since = Date()
                while true {
                    let l = screen.scan(), n = Tools.signs(l, memory).intersection(want).count
                    if n >= need, j.steps.last?.app.isEmpty != false || l.bundle == j.steps.last?.app { r.ok = true; return }
                    if l.gist != last { last = l.gist; since = Date() }
                    let still = l.gist != was && l.window && !l.loading && !l.busy && !l.blankPage && Date().timeIntervalSince(since) > (l.page ? 1.5 : 0.9)
                    if stopped || still || Date() > end { throw Fail("it ended somewhere else") }
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
            } catch { r.why = error.localizedDescription }
        }
        return r
    }
    static func signs(_ l: Look, _ m: Memory) -> Set<String> {
        Set(([l.title] + l.items.filter { !$0.frill && !Safety.textual.contains($0.role) }.map(\.label)).filter { Match.plain(Look.still($0)).count > 1 }.map(m.sign))
    }
    /// The one thing on screen that matches, once it has stopped moving.
    private func seek(_ s: Memory.Step, was: String, most: Double, _ memory: Memory) async throws -> Item {
        let began = Date(); var at: CGPoint?, last = "", since = began
        while true {
            if stopped { throw Fail("stopped") }
            let l = screen.scan(), took = Date().timeIntervalSince(began)
            // Still the page from before the last step: a button of the same name there could be the old one.
            let old = !was.isEmpty && l.gist == was && took < 0.8
            if l.problem == nil, l.bundle == s.app, !old {
                let h = l.items.filter { $0.role == s.role && !$0.frill && memory.label($0.label) == s.print }
                if h.count == 1 || h.count > 1 && Screen.sameLink(h) {
                    if h[0].enabled { if let at, abs(at.x - h[0].center.x) < 3, abs(at.y - h[0].center.y) < 3 { return h[0] }; at = h[0].center } else { at = nil }
                } else if h.count > 1, took > 0.5 { throw Fail("there is more than one") } else { at = nil }
            } else { at = nil }
            // The page has come up and stopped changing without it: no point in waiting on.
            if l.gist != last { last = l.gist; since = Date() }
            let still = !old && l.problem == nil && l.window && !l.loading && !l.busy && !l.blankPage && at == nil && Date().timeIntervalSince(since) > (l.page ? 1.5 : 0.9)
            if took > most || still && took > 1.2 { throw Fail("it isn't there") }
            try? await Task.sleep(nanoseconds: at == nil ? 60_000_000 : 35_000_000)
        }
    }
    /// Waits a moment for the last step to show.
    private func calm(_ was: String) async -> Look {
        let end = Date().addingTimeInterval(0.6); var l = screen.scan()
        while !was.isEmpty, l.gist == was, Date() < end, !stopped { try? await Task.sleep(nanoseconds: 50_000_000); l = screen.scan() }
        return l
    }
    /// Waits until a box is ready for typing.
    private func box(_ app: String, _ clicked: Item?) async throws -> AXUIElement? {
        guard screen.canFocus else { return nil }
        // The box that was clicked, or one that plainly looks things up. Never just whichever box has the keyboard.
        func right(_ f: AXUIElement) -> Bool {
            if let i = clicked, let e = i.el { if CFEqual(e, f) { return true }; if let r = AX.frame(f), r.insetBy(dx: -4, dy: -4).contains(i.center), r.height < i.frame.height + 30 { return true }; return false }
            return Memory.seeks([kAXDescriptionAttribute, kAXTitleAttribute, "AXPlaceholderValue", kAXHelpAttribute].map { AX.str(f, $0) }.joined(separator: " ")) || AX.str(f, kAXSubroleAttribute) == "AXSearchField"
        }
        let end = Date().addingTimeInterval(1.5)
        while !stopped { if let f = AX.focused(), let front = Screen.frontApp, front.bundleIdentifier == app, AX.pid(f) == front.processIdentifier, Safety.textual.contains(AX.str(f, kAXRoleAttribute)), right(f) {
            if AX.str(f, kAXValueAttribute).isEmpty { return f }
            // Old words in a search box are replaced. A page of writing is never touched.
            guard AX.str(f, kAXRoleAttribute) != "AXTextArea" else { throw Fail("there is writing in the box") }
            _ = try await one("press_key", ["keys": "cmd+a"]); try? await Task.sleep(nanoseconds: 60_000_000); return f
        }; if Date() > end { break }; try? await Task.sleep(nanoseconds: 40_000_000) }
        throw Fail("no box is ready for typing")
    }
}
