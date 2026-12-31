import AppKit
import CryptoKit

/// eve keeps itself up to date: it looks at GitHub, builds the new version on this Mac, and changes over when nobody is using it.
/// A release only counts if it carries the maker's signature, so nobody else can send one, even through GitHub.
enum Update {
    static let key = "0+Blk82LCJXuKDbSIb3w+hp+3uz/jgj3w3JUoD/bT6k="
    static let page = "https://raw.githubusercontent.com/Adam15331/eve/main/RELEASE", files = "https://codeload.github.com/Adam15331/eve/tar.gz/refs/heads/main"
    /// A few hundred bytes that name the newest change, never an old copy of it. Small enough to ask for every minute.
    static let head = "https://github.com/Adam15331/eve.git/info/refs?service=git-upload-pack"
    /// The newest change on the main branch, or nil if the answer is anything else.
    static func change(_ d: Data) -> String? {
        guard d.count < 200_000 else { return nil }
        for l in String(decoding: d, as: UTF8.self).split(separator: "\n") where l.hasSuffix(" refs/heads/main") {
            let s = String(l.dropLast(16).suffix(40)); if s.count == 40, s.allSatisfy({ $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }) { return s }
        }
        return nil
    }
    static func latest() async throws -> String { guard let c = change(try await fetch(head, most: 200_000)) else { throw Fail("no answer") }; return c }
    /// Both named by that one change, so the list and the files always belong together.
    static func page(_ c: String) -> String { "https://raw.githubusercontent.com/Adam15331/eve/\(c)/RELEASE" }
    static func files(_ c: String) -> String { "https://codeload.github.com/Adam15331/eve/tar.gz/\(c)" }
    struct Release: Equatable { let number: Int, files: [String: String] }
    /// `bad` is the release that doesn't work on this Mac. It comes from the build itself: by the time that has failed, a newer one may be out, and that one may be the cure.
    struct Fail: Error { let why: String, number: Int?; var bad: Bool { number != nil }; init(_ w: String, bad: Int? = nil) { why = w; number = bad } }

    /// Written by build.sh only when every file is exactly as released. A changed copy is someone's own, and is never replaced.
    static var number: Int { Int(Bundle.main.object(forInfoDictionaryKey: "EveRelease") as? String ?? "") ?? 0 }
    static var able: Bool { Bundle.main.bundleIdentifier == "local.eve.app" && number > 0 }
    static var on: Bool { get { !UserDefaults.standard.bool(forKey: "updateOff") } set { UserDefaults.standard.set(!newValue, forKey: "updateOff") } }

    // MARK: what may be installed

    private static let name = try! NSRegularExpression(pattern: #"^(?:build\.sh|Eve\.icns|Ball\.png|Sources/[A-Za-z0-9]+\.swift)$"#), hex = try! NSRegularExpression(pattern: "^[0-9a-f]{64}$")
    /// "eve 7 signature", then a line for each file. Nil unless the signature covers all of it.
    static func read(_ d: Data, key: String = key) -> Release? {
        guard d.count < 100_000, let s = String(data: d, encoding: .utf8), let end = s.firstIndex(of: "\n") else { return nil }
        let top = s[..<end].split(separator: " "), body = s[s.index(after: end)...]
        guard top.count == 3, top[0] == "eve", let n = Int(top[1]), n > 0, String(n) == top[1], let sig = Data(base64Encoded: String(top[2])), let raw = Data(base64Encoded: key), let k = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              k.isValidSignature(sig, for: Data("eve \(n)\n\(body)".utf8)) else { return nil }
        var f: [String: String] = [:]
        for l in body.split(separator: "\n") {
            let p = l.components(separatedBy: "  "); guard p.count == 2, fits(hex, p[0]), fits(name, p[1]), f[p[1]] == nil else { return nil }
            f[p[1]] = p[0]
        }
        return f["build.sh"] != nil && f.count > 3 ? Release(number: n, files: f) : nil
    }
    private static func fits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.range.length == (s as NSString).length }
    /// Copies only the files the release names, and only if each is exactly what was signed.
    static func take(_ r: Release, from: URL, to: URL) throws {
        let fm = FileManager.default; try fm.createDirectory(at: to.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        for (f, want) in r.files {
            let u = from.appendingPathComponent(f)
            guard (try? fm.attributesOfItem(atPath: u.path)[.type] as? FileAttributeType) == .typeRegular, let d = try? Data(contentsOf: u) else { throw Fail("missing file") }
            guard SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() == want else { throw Fail("file differs") }
            try d.write(to: to.appendingPathComponent(f))
        }
    }
    /// macOS must see the new build as this same app, or every permission would be asked for again.
    static func same(_ new: URL, as old: URL) -> Bool {
        var a: SecStaticCode?, b: SecStaticCode?, r: SecRequirement?
        guard SecStaticCodeCreateWithPath(old as CFURL, [], &a) == errSecSuccess, let a, SecCodeCopyDesignatedRequirement(a, [], &r) == errSecSuccess, let r,
              SecStaticCodeCreateWithPath(new as CFURL, [], &b) == errSecSuccess, let b else { return false }
        return SecStaticCodeCheckValidity(b, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), r) == errSecSuccess
    }

    // MARK: getting it ready

    static let room = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/eve-update")
    private static func fetch(_ s: String, most: Int) async throws -> Data {
        guard let u = URL(string: s) else { throw Fail("address") }
        var q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60); q.setValue("eve", forHTTPHeaderField: "User-Agent")
        guard let (d, r) = try? await URLSession.shared.data(for: q), (r as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? u.isFileURL, d.count <= most else { throw Fail("no answer") }
        return d
    }
    @discardableResult static func run(_ tool: String, _ args: [String], in dir: URL, env: [String: String] = [:], limit: TimeInterval) async -> (ok: Bool, said: String) {
        await withCheckedContinuation { k in DispatchQueue.global(qos: .utility).async {
            let p = Process(), log = dir.appendingPathComponent("said-\(UUID().uuidString).txt"); FileManager.default.createFile(atPath: log.path, contents: nil)
            guard let h = try? FileHandle(forWritingTo: log) else { k.resume(returning: (false, "")); return }
            defer { try? FileManager.default.removeItem(at: log) }
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.currentDirectoryURL = dir; p.standardOutput = h; p.standardError = h; p.standardInput = FileHandle.nullDevice
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8"].merging(env) { $1 }
            guard (try? p.run()) != nil else { k.resume(returning: (false, "")); return }
            let end = Date().addingTimeInterval(limit); while p.isRunning, Date() < end { usleep(100_000) }
            let late = p.isRunning; if late { p.terminate(); usleep(500_000); if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
            p.waitUntilExit(); try? h.close(); k.resume(returning: (!late && p.terminationStatus == 0, (try? String(contentsOf: log, encoding: .utf8)) ?? ""))
        } }
    }
    static func newest(_ page: String = page, key: String = key) async throws -> Release { guard let r = read(try await fetch(page, most: 100_000), key: key) else { throw Fail("not signed") }; return r }
    /// Downloads, checks, builds and signs. What comes back has already started once by itself.
    static func build(_ r: Release, files: String = files, app: URL, room: URL = room, env: [String: String] = [:]) async throws -> URL {
        let fm = FileManager.default, pack = room.appendingPathComponent("pack"), code = room.appendingPathComponent("code"), tgz = room.appendingPathComponent("eve.tgz")
        for u in [pack, code, tgz] { try? fm.removeItem(at: u) }
        try fm.createDirectory(at: pack, withIntermediateDirectories: true); defer { try? fm.removeItem(at: pack); try? fm.removeItem(at: tgz) }
        try await fetch(files, most: 80_000_000).write(to: tgz)
        guard await run("/usr/bin/tar", ["-xzf", tgz.path, "-C", pack.path, "--strip-components", "1"], in: room, limit: 120).ok else { throw Fail("unpacking") }
        try take(r, from: pack, to: code)
        let b = await run("/usr/sbin/taskpolicy", ["-c", "utility", "/bin/zsh", "build.sh"], in: code, env: ["EVE_STAGE": "1", "EVE_NUMBER": "\(r.number)"].merging(env) { $1 }, limit: 2400)
        let new = code.appendingPathComponent("build/eve.app")
        guard b.ok else { throw Fail("build: " + String(b.said.suffix(200)), bad: r.number) }
        guard same(new, as: app) else { throw Fail("identity", bad: r.number) }
        let hi = await run(new.appendingPathComponent("Contents/MacOS/Eve").path, ["--hello"], in: room, limit: 20)
        guard hi.ok, hi.said.contains("eve \(r.number)\n") else { throw Fail("doesn't start", bad: r.number) }
        return new
    }

    // MARK: changing over

    /// The two apps trade insides in one step, so there is never half an eve, even if the power goes.
    static func swap(_ new: URL, _ app: URL) -> Bool { renamex_np(new.appendingPathComponent("Contents").path, app.appendingPathComponent("Contents").path, UInt32(RENAME_SWAP)) == 0 }
    /// Left behind by an eve that was closed the normal way, with its number in it. Someone closing eve is not a crash, and without this the two look the same from outside.
    static func mark(_ room: URL) -> URL { room.appendingPathComponent("closed") }
    /// Called once eve has started properly. Until then nothing counts as a normal close, so a new eve that ends during its start is still taken back.
    static func started(number: Int, room: URL = room, center: NotificationCenter = .default) {
        try? FileManager.default.removeItem(at: mark(room))
        center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in try? Data("\(number)".utf8).write(to: mark(room)) }        // no folder, no update: then there is nobody to tell
    }
    /// Waits for this eve to close, opens the new one, and puts the old one back if the new one doesn't stay open, unless it was closed by hand.
    static let after = """
    n=0; while kill -0 "$1" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done
    up() { ps -xwwo comm= | grep -qxF "$2/Contents/MacOS/Eve"; }
    rm -f "$7"; "$4" "$2" --args $5; sleep 12; up "$@" && exit 0
    [ "$(cat "$7" 2>/dev/null)" = "$6" ] && exit 0
    mv "$2/Contents" "$3/Contents.bad" && mv "$3/Contents" "$2/Contents"; defaults write local.eve.app updateBad -int "$6"; "$4" "$2" --args --quiet
    """
    static func handOver(_ new: URL, _ app: URL, number: Int, quiet: Bool, opener: String = "/usr/bin/open", pid: Int32 = getpid(), room: URL = room) -> Bool {
        guard same(new, as: app), swap(new, app) else { return false }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", after, "eve", "\(pid)", app.path, new.path, opener, quiet ? "--quiet" : "--updated", "\(number)", mark(room).path]
        guard (try? p.run()) != nil else { _ = swap(new, app); return false }
        return true
    }
}

/// When to look, and when to change over. An open bar doesn't hold it up, since some people never close it.
@MainActor final class Updater {
    static let shared = Updater()
    private var clock: Timer?, working = false, ready: (URL, Int)?, next = Date.distantPast, seen: String?, heard = Date.distantPast, byHand = false
    private weak var m: Model?; private var open: () -> Bool = { true }
    func begin(_ m: Model, isOpen: @escaping () -> Bool) {
        guard Update.able else { return }
        Update.started(number: Update.number)
        self.m = m; open = isOpen; clock = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in Task { @MainActor in Updater.shared.beat() } }; clock?.tolerance = 3
    }
    /// Seconds since the keyboard, mouse or trackpad was last touched.
    private var still: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
    /// Every minute, or ten minutes after one that failed. Building waits for a game to end.
    static func due(next: Date, now: Date, busy: Bool, saving: Bool, game: Bool) -> Bool { now >= next && !busy && !saving && !game }
    /// Out of sight it changes over at once. With the bar open it waits for a short pause, so nobody is cut off while typing or talking.
    static func calm(open: Bool, busy: Bool, still: Double, quiet: Double) -> Bool { !busy && (!open || still > 20 && quiet > 20) }
    /// A built one waits for a game to end as well: closing and reopening would pull the player out of it. One asked for by hand only waits for a job.
    static func may(byHand: Bool, on: Bool, open: Bool, busy: Bool, game: Bool, still: Double, quiet: Double) -> Bool { byHand ? !busy : on && !game && calm(open: open, busy: busy, still: still, quiet: quiet) }
    private var game: Bool { Keys.plays(NSWorkspace.shared.frontmostApplication) }
    private var busy: Bool { guard let m else { return true }; return m.busy || Timers.shared.on || m.question != nil || m.tools.back != nil || m.teach.watching || m.login != nil }
    private func beat() {
        if let m, m.hearing || !m.text.isEmpty { heard = Date() }
        if ready != nil { change(); return }
        let p = ProcessInfo.processInfo
        if Update.on, !Stage.on, !working, Self.due(next: next, now: Date(), busy: busy, saving: p.isLowPowerModeEnabled || p.thermalState.rawValue > 1, game: game) { look(byHand: false) }
    }
    func look(byHand: Bool) {
        if byHand { self.byHand = true; if ready != nil { change(); return } }
        guard !working else { if byHand { m?.tell("I'm updating now. I'll close and reopen by myself.") }; return }
        working = true; next = Date().addingTimeInterval(55)
        Task { @MainActor in
            defer { working = false }
            do {
                let c = try await Update.latest(); if c == seen, !self.byHand { return }
                let r = try await Update.newest(Update.page(c)); if r.number <= Update.number { seen = c }
                guard r.number > Update.number else { if self.byHand { m?.tell("You have the newest eve.") }; self.byHand = false; return }
                if r.number == UserDefaults.standard.integer(forKey: "updateBad"), !self.byHand { seen = c; return }        // it didn't work here; the next one may
                if self.byHand { m?.tell("Getting the new eve. It takes a few minutes, then I'll close and reopen by myself.") }
                Log.add("update found"); ready = (try await Update.build(r, files: Update.files(c), app: Bundle.main.bundleURL), r.number); Log.add("update ready"); change()
            } catch {
                next = Date().addingTimeInterval(600); if !((error as? Update.Fail)?.why == "no answer") { Log.add("update failed") }; let n = (error as? Update.Fail)?.number, bad = n != nil
                if let n { UserDefaults.standard.set(n, forKey: "updateBad") }
                if self.byHand { m?.tell(bad ? "The new eve didn't build on this Mac, so I kept this one." : "I couldn't get the new eve. Check your internet and try again.") }; self.byHand = false
            }
        }
    }
    private func change() {
        guard let (new, n) = ready, Self.may(byHand: byHand, on: Update.on && !Stage.on, open: open(), busy: busy, game: game, still: still, quiet: Date().timeIntervalSince(heard)) else { return }
        // It comes back the way it was: with its bar open, or out of sight.
        let hand = byHand; ready = nil; byHand = false
        if Update.handOver(new, Bundle.main.bundleURL, number: n, quiet: !hand && !open()) { Log.add("update installed"); NSApp.terminate(nil) } else { Log.add("update failed"); UserDefaults.standard.set(n, forKey: "updateBad") }
    }
}
