import AppKit

/// Finds an AI that works: every copy of Claude Code and Codex on this Mac, how new each is, and whether the user is signed in.
/// It only ever runs the programs' own `--version`, `auth status` / `login status` and, when the user presses Update, `claude update`. It never looks at where they keep sign-ins.
enum Connect {
    enum State: CaseIterable { case ready, signIn, old, broken, slow, missing }
    struct Copy: Equatable { let path: String, version: [Int], ready: Bool, stamp: String }

    /// Before this version, `--tools ""` could let some of Claude Code's own tools through (fixed in 2.1.186 and again in 2.1.295), so eve's might not be the only ones. `--permission-prompts none` came in 2.1.259. Nothing older is safe to use.
    static let oldest = [2, 1, 295]
    /// Seconds each program gets to answer. Generous: the first run on a new Mac is slow, and cutting a sign-in check short can sign people out.
    static var patience = 15.0

    // MARK: Where to look

    static func places(_ ai: AI, home h: String = NSHomeDirectory(), root: String = "") -> [String] {
        func inside(_ d: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { !$0.hasPrefix(".") }.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { d + "/" + $0 } }
        let n = ai.rawValue; var l: [String] = []
        if ai == .codex { for a in [root + "/Applications", h + "/Applications"] { l += [a + "/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", a + "/Codex.app/Contents/Resources/codex"] } }        // the ChatGPT app brings its own
        l += [root + "/opt/homebrew/bin/", root + "/usr/local/bin/", h + "/.local/bin/", h + "/.npm-global/bin/", h + "/.npm-packages/bin/", h + "/.volta/bin/", h + "/.bun/bin/", h + "/Library/pnpm/", h + "/.asdf/shims/", h + "/.local/share/mise/shims/", h + "/n/bin/", h + "/bin/", root + "/opt/local/bin/"].map { $0 + n }
        l += inside(h + "/.nvm/versions/node").map { $0 + "/bin/" + n }
        for d in [h + "/.local/share/fnm", h + "/Library/Application Support/fnm"] { l += inside(d + "/node-versions").map { $0 + "/installation/bin/" + n } }
        if ai == .claude {
            l += [h + "/.claude/local/claude", h + "/.claude/local/node_modules/.bin/claude"]
            // The Claude app keeps its own: <version>/<letters>/claude.app. It works by itself.
            for v in inside(h + desktop) { for d in [v] + inside(v) { l.append(d + "/claude.app/Contents/MacOS/claude") }; l.append(v + "/claude") }
        }
        return l.filter(there)
    }
    static let desktop = "/Library/Application Support/Claude/claude-code"
    private static func there(_ p: String) -> Bool { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: p, isDirectory: &d) && !d.boolValue && FileManager.default.isExecutableFile(atPath: p) }
    /// Changes whenever the program does.
    static func stamp(_ p: String) -> String? {
        var s = stat(); guard stat(p, &s) == 0 else { return nil }
        return "\(s.st_ino) \(s.st_size) \(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)"
    }

    // MARK: Asking them

    /// The usual surroundings, plus the program's own folder: one from npm needs the node beside it.
    static func env(_ path: String) -> [String: String] {
        var e = Brain.env; let d = (path as NSString).deletingLastPathComponent, p = e["PATH"] ?? ""
        if !p.components(separatedBy: ":").contains(d), !d.contains(":") { e["PATH"] = d + ":" + p }
        return e
    }
    private final class Box { var d = Data() }
    /// Not for the main thread. Nil if it took too long; -1 if it couldn't be opened at all.
    static func run(_ path: String, _ args: [String], limit: Double = patience, env e: [String: String]? = nil) -> (code: Int32, out: String)? {
        let p = Process(), o = Pipe(), box = Box(), ended = DispatchSemaphore(value: 0), read = DispatchSemaphore(value: 0)
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.environment = e ?? env(path); p.currentDirectoryURL = Brain.home
        p.standardInput = FileHandle.nullDevice; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.terminationHandler = { _ in ended.signal() }
        guard (try? p.run()) != nil else { return (-1, "") }
        Thread.detachNewThread { box.d = o.fileHandleForReading.readDataToEndOfFile(); read.signal() }
        if ended.wait(timeout: .now() + limit) == .timedOut { p.terminate(); if ended.wait(timeout: .now() + 2) == .timedOut { kill(p.processIdentifier, SIGKILL) }; return nil }
        return (p.terminationStatus, read.wait(timeout: .now() + 1) == .success ? String(decoding: box.d, as: UTF8.self) : "")
    }
    static func version(_ s: String) -> [Int]? {
        s.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression).map { s[$0].split(separator: ".").compactMap { Int($0) } }
    }
    static func newer(_ a: [Int], _ b: [Int]) -> Bool { b.lexicographicallyPrecedes(a) }

    private static var known: [String: Copy] = [:], refused: [String: String] = [:]        // guarded by `lock`
    /// The newest copy that is safe to use, or else the newest there is.
    static func best(_ ai: AI, in l: [String]) -> (copy: Copy?, state: State) {
        if l.isEmpty { return (nil, .missing) }
        var seen = Set<String>(), slow = false, all: [Copy] = []
        for p in l where seen.insert((p as NSString).resolvingSymlinksInPath).inserted {
            guard let s = stamp(p) else { continue }
            if let k = lock.withLock({ known[p] }), k.stamp == s, k.ready { all.append(k); continue }        // one that is no good is asked again each time: it may be a stand-in for a program that has changed
            guard let r = run(p, ["--version"]) else { slow = true; continue }
            if r.code == 0, let v = version(r.out) { all.append(Copy(path: p, version: v, ready: false, stamp: s)) }
        }
        for c in all.enumerated().sorted(by: { newer($0.element.version, $1.element.version) || $0.element.version == $1.element.version && $0.offset < $1.offset }).map(\.element) {
            if c.ready { return (c, .ready) }
            if lock.withLock({ refused[c.path] }) == c.stamp { continue }
            guard let ok = ai == .claude ? !newer(oldest, c.version) : shutsIn(c.path) else { slow = true; continue }
            if ok { let k = Copy(path: c.path, version: c.version, ready: true, stamp: c.stamp); lock.withLock { known[c.path] = k }; return (k, .ready) }
        }
        if slow { return (nil, .slow) }
        guard let top = all.reduce(nil as Copy?, { a, c in a.map { newer(c.version, $0.version) ? c : $0 } ?? c }) else { return (nil, .broken) }
        return (top, .old)
    }
    /// Whether this Codex can be kept from commands and files, and given eve's actions instead. It describes that itself, without going online. An older one would quietly ignore being told.
    private static func shutsIn(_ p: String) -> Bool? {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("eve-" + UUID().uuidString); defer { try? FileManager.default.removeItem(at: d) }
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        guard let r = run(p, ["app-server", "generate-json-schema", "--experimental", "--out", d.path]) else { return nil }
        guard r.code == 0, let f = try? Data(contentsOf: d.appendingPathComponent("v2/ThreadStartParams.json")), let o = (try? JSONSerialization.jsonObject(with: f)) as? [String: Any], let k = o["properties"] as? [String: Any] else { return false }
        return ["environments", "dynamicTools", "sandbox", "approvalPolicy"].allSatisfy { k[$0] != nil }
    }
    /// Nil if it didn't say in time.
    static func signedIn(_ ai: AI, _ path: String) -> Bool? {
        guard let r = run(path, ai == .codex ? ["login", "status"] : ["auth", "status"]) else { return nil }
        if ai == .codex { return r.code == 0 }
        return ((try? JSONSerialization.jsonObject(with: Data(r.out.utf8))) as? [String: Any])?["loggedIn"] as? Bool ?? false
    }

    // MARK: Which one to use

    private static let lock = NSLock(), work = DispatchQueue(label: "eve.connect", qos: .userInitiated)
    private static var found: [AI: Copy] = [:], liked: AI?        // guarded by `lock`
    /// The one that works, when the user never chose.
    static var auto: AI? { lock.withLock { liked } }
    #if TESTING
    /// A made-up Mac: where its programs are, and what the user chose.
    static var pretend: (places: [AI: [String]], picked: AI?)?
    static func reset() { lock.withLock { known = [:]; refused = [:]; found = [:]; liked = nil }; last = nil; rejected = [] }
    #endif
    /// The one the user chose. Eve never swaps that for another by itself.
    static var chosen: AI? {
        #if TESTING
        if let p = pretend { return p.picked }
        return ProcessInfo.processInfo.environment["JARVIS_AI"].flatMap(AI.init) ?? .claude
        #else
        return AI.picked
        #endif
    }
    private static func spots(_ ai: AI) -> [String] {
        #if TESTING
        if let p = pretend { return (p.places[ai] ?? []).filter(there) }
        #endif
        return places(ai)
    }
    /// Set only in tests, where the one program given is used as it is.
    private static func given(_ ai: AI) -> String? {
        #if TESTING
        if pretend == nil { return ProcessInfo.processInfo.environment[ai == .claude ? "JARVIS_CLAUDE" : "JARVIS_CODEX"] }
        #endif
        return nil
    }
    /// Quick enough for the main thread: the copy already settled on, or else any that is there.
    static func path(_ ai: AI) -> String? {
        if let g = given(ai) { return g }
        if let c = lock.withLock({ found[ai] }), there(c.path) { return c.path }
        return spots(ai).first
    }

    // The rest is for the main thread.
    private static var last: (ai: AI, state: State, at: Date)?, waiting: [(State) -> Void] = [], going = false
    /// Said it was signed in, then turned a request away.
    static var rejected: Set<AI> = []
    /// Whether the AI can be started now: found, safe, signed in, and not changed since.
    static var passes: Bool {
        let n = AI.now; if given(n) != nil { return true }
        guard let l = last, l.ai == n, l.state == .ready, let c = lock.withLock({ found[n] }) else { return false }
        return stamp(c.path) == c.stamp
    }
    static var checkedLately: Bool { last.map { Date().timeIntervalSince($0.at) < 10 } ?? false }
    /// Works out which AI to use and how it is, away from the main thread, then says so on it.
    static func settle(_ done: @escaping (State) -> Void) { waiting.append(done); if !going { going = true; go() } }
    private static func go() {
        let want = chosen, no = rejected
        work.async {
            let r = decide(want, no)
            DispatchQueue.main.async {
                if chosen != want || rejected != no { go(); return }
                lock.withLock { liked = want == nil ? r.ai : nil }; last = (r.ai, r.state, Date()); going = false
                let w = waiting; waiting = []; for f in w { f(r.state) }
            }
        }
    }
    private static func decide(_ want: AI?, _ no: Set<AI>) -> (ai: AI, state: State) {
        func look(_ ai: AI) -> State {
            var c: Copy?, s = State.ready
            if let g = given(ai) { c = Copy(path: g, version: [], ready: true, stamp: "") } else { (c, s) = best(ai, in: spots(ai)) }
            lock.withLock { found[ai] = c }
            guard s == .ready, let c else { return s }
            return no.contains(ai) || signedIn(ai, c.path) == false ? .signIn : .ready
        }
        func hope(_ s: State) -> Int { s == .missing ? 0 : s == .broken ? 1 : 2 }
        let a = want ?? .claude, b: AI = a == .claude ? .codex : .claude, x = look(a)
        if x == .ready || want != nil && x != .missing { return (a, x) }
        let y = look(b); return y == .ready || hope(y) > hope(x) ? (b, y) : (a, x)
    }
    /// It wouldn't start as asked, so this copy isn't used again until it changes.
    static func refuse(_ path: String) { lock.withLock { known[path] = nil; refused[path] = stamp(path) }; last = nil }

    // MARK: When it goes wrong

    enum Fault { case old, signedOut, other }
    /// Why it stopped, from its last words. They may hold private things, so only this one word is ever kept.
    static func fault(_ s: String) -> Fault {
        let l = s.lowercased(); func has(_ w: String...) -> Bool { w.contains { l.contains($0) } }
        if has("unknown option", "unknown command", "unexpected argument", "unrecognized subcommand", "unrecognized option", "needs an update") { return .old }
        if has("not logged in", "please run /login", "auth login", "codex login", "not signed in", "invalid api key", "authentication_error", "authentication_failed", "401 unauthorized") { return .signedOut }
        return .other
    }
    /// What Brain reports. The note for it is made in Model.
    static func words(_ s: State, _ ai: AI = AI.now) -> String {
        switch s {
        case .ready, .slow: return "\(ai.name) is taking a while to open. Want me to try again?"
        case .signIn: return "Sign in to \(ai.name)."
        case .old: return "Your \(ai.name) needs a quick update."
        case .broken: return "\(ai.name) won't open. Installing it again should fix it."
        case .missing: return "\(ai.name) isn't installed on this Mac."
        }
    }
    static func why(_ s: String) -> Why? {
        s == words(.old) ? .init(kind: "ai out of date", text: s, again: false) : s == words(.broken) ? .init(kind: "ai won't start", text: s, again: false) : s == words(.slow) ? .init(kind: "ai slow to open", text: s, again: true) : nil
    }
    private static var updates: [(Bool) -> Void] = []        // who is waiting for the one update
    /// Only when the user presses Update: that copy's own `claude update`. True if there is one to use afterwards.
    static func update(_ done: @escaping (Bool) -> Void) {
        updates.append(done); guard updates.count == 1 else { return }
        guard let c = lock.withLock({ found[.claude] }) else { updates = []; done(false); return }
        var e = env(c.path); e["DISABLE_AUTOUPDATER"] = nil
        DispatchQueue.global().async {
            _ = run(c.path, ["update"], limit: 600, env: e)
            DispatchQueue.main.async { 
                lock.withLock { refused[c.path] = nil }
                settle { s in let w = updates; updates = []; for f in w { f([.ready, .signIn].contains(s)) } }
            }
        }
    }
}

/// The last few lines a program wrote about itself, in memory only and gone once read.
final class Tail {
    private let lock = NSLock(), over = DispatchSemaphore(value: 0); private var d = Data()
    init(_ h: FileHandle) {
        h.readabilityHandler = { [self] h in
            let x = h.availableData; if x.isEmpty { h.readabilityHandler = nil; over.signal(); return }
            lock.withLock { d.append(x); if d.count > 4096 { d = Data(d.suffix(4096)) } }
        }
    }
    func take() -> String { _ = over.wait(timeout: .now() + 0.4); return lock.withLock { let s = String(decoding: d, as: UTF8.self); d = Data(); return s.components(separatedBy: "\n").suffix(8).joined(separator: "\n") } }
}
