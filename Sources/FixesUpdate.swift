#if TESTING
import AppKit
import CryptoKit

/// The second round of fixes from the outside test of 30 December 2026: updates and freezes. JARVIS_ONLY=fixes-update
enum FixesUpdate {
    static func run(_ t: (String, Bool) -> Void) {
        let fm = FileManager.default, d = fm.temporaryDirectory.appendingPathComponent("eve-fixes-update-\(getpid())"); try? fm.createDirectory(at: d, withIntermediateDirectories: true); defer { try? fm.removeItem(at: d) }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        func script(_ name: String, _ s: String) -> String { let u = d.appendingPathComponent(name); try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? s.write(to: u, atomically: true, encoding: .utf8); try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: u.path); return u.path }
        closing(t, d, script); blame(t, d, script); game(t); pen(t, d, script, wait); stuck(t, d, script, wait); awake(t, wait)
    }

    /// The real change-over script, with a pretend app, opener, ps, defaults and a quicker clock, so nothing outside the folder is touched.
    static func closing(_ t: (String, Bool) -> Void, _ d: URL, _ script: (String, String) -> String) {
        let fm = FileManager.default
        /// What happens to the new eve within the twelve seconds; `mark` is what it leaves behind.
        func change(_ name: String, opens: Bool = true, dies: Bool, mark: String?, before: String? = nil) -> (version: String, opened: Int, bad: String) {
            let r = d.appendingPathComponent(name), app = r.appendingPathComponent("eve.app"), new = r.appendingPathComponent("new.app"), room = r.appendingPathComponent("room")
            for (u, v) in [(app, "new"), (new, "old")] { try? fm.createDirectory(at: u.appendingPathComponent("Contents"), withIntermediateDirectories: true); try? v.write(to: u.appendingPathComponent("Contents/version"), atomically: true, encoding: .utf8) }        // already swapped
            try? fm.createDirectory(at: room, withIntermediateDirectories: true); if let before { try? before.write(to: Update.mark(room), atomically: true, encoding: .utf8) }
            let up = r.path + "/up", open = script("\(name)/open", "#!/bin/sh\necho x >> '\(r.path)/opened'\n\(opens ? "touch '\(up)'" : "")\n\(dies ? "rm -f '\(up)'" : "")\n\(mark.map { "printf '\($0)' > '\(Update.mark(room).path)'" } ?? "")\n")
            _ = script("\(name)/bin/ps", "#!/bin/sh\n[ -f '\(up)' ] && echo '\(app.path)/Contents/MacOS/Eve'; exit 0\n"); _ = script("\(name)/bin/defaults", "#!/bin/sh\necho \"$@\" >> '\(r.path)/bad'\n"); _ = script("\(name)/bin/sleep", "#!/bin/sh\nexit 0\n")
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", Update.after, "eve", "999999", app.path, new.path, open, "--quiet", "9", Update.mark(room).path]; p.environment = ["PATH": r.path + "/bin:/usr/bin:/bin"]
            guard (try? p.run()) != nil else { return ("-", 0, "-") }; p.waitUntilExit()
            func text(_ u: String) -> String { (try? String(contentsOfFile: u, encoding: .utf8)) ?? "" }
            return (text(app.path + "/Contents/version"), text(r.path + "/opened").split(separator: "\n").count, text(r.path + "/bad"))
        }
        let shut = change("shut", dies: true, mark: "9"); t("closed by hand after an update: the new one stays, and stays closed \(shut)", shut == ("new", 1, ""))
        let fine = change("fine", dies: false, mark: nil); t("an update that stays open \(fine)", fine == ("new", 1, ""))
        let crash = change("crash", dies: true, mark: nil); t("an update that crashes is taken back \(crash)", crash.version == "old" && crash.opened == 2 && crash.bad.contains("updateBad -int 9"))
        let never = change("never", opens: false, dies: false, mark: nil); t("an update that never opens is taken back \(never)", never.version == "old" && never.opened == 2 && never.bad.contains("updateBad -int 9"))
        let old = change("old", dies: true, mark: nil, before: "9"), other = change("other", dies: true, mark: "8"); t("the mark of an earlier close, or of another eve, excuses nothing", old.version == "old" && other.version == "old")
        // What the app itself leaves behind.
        let room = d.appendingPathComponent("room"), c = NotificationCenter(); try? fm.createDirectory(at: room, withIntermediateDirectories: true); try? "7".write(to: Update.mark(room), atomically: true, encoding: .utf8)
        Update.started(number: 9, room: room, center: c); t("the old mark goes at the start", !fm.fileExists(atPath: Update.mark(room).path))
        c.post(name: NSApplication.willTerminateNotification, object: nil); t("a normal close leaves its number", (try? String(contentsOf: Update.mark(room), encoding: .utf8)) == "9")
    }

    /// A build that fails, while a newer release is already out.
    static func blame(_ t: (String, Bool) -> Void, _ d: URL, _ script: (String, String) -> String) {
        let files = ["build.sh", "Eve.icns", "Ball.png", "Sources/App.swift"]; var sums: [String: String] = [:]
        for f in files { let s = f == "build.sh" ? "echo no; exit 1\n" : "x\n"; _ = script("pack/eve/\(f)", s); sums[f] = SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
        let p = Process(), tgz = d.appendingPathComponent("eve.tgz"); p.executableURL = URL(fileURLWithPath: "/usr/bin/tar"); p.arguments = ["-czf", tgz.path, "-C", d.path + "/pack", "eve"]; try? p.run(); p.waitUntilExit()
        func fails(_ files: [String: String], _ from: String) -> Update.Fail? {
            var got: Update.Fail?; let done = DispatchSemaphore(value: 0)
            Task.detached { do { _ = try await Update.build(.init(number: 7, files: files), files: from, app: d.appendingPathComponent("none.app"), room: d.appendingPathComponent("made")) } catch { got = error as? Update.Fail }; done.signal() }
            _ = done.wait(timeout: .now() + 30); return got
        }
        let b = fails(sums, tgz.absoluteString); t("a failed build blames the release it was building: \(b.map { "\($0.number ?? 0) \($0.why)" } ?? "-")", b?.number == 7 && b?.why.hasPrefix("build") == true)
        sums["Ball.png"] = String(repeating: "0", count: 64)
        let x = fails(sums, tgz.absoluteString), gone = fails(sums, "file:///nothing-here"); t("a bad download blames no release", x != nil && x?.number == nil && gone != nil && gone?.number == nil)
    }

    static func game(_ t: (String, Bool) -> Void) {
        func may(hand: Bool = false, on: Bool = true, open: Bool = false, busy: Bool = false, game: Bool = false, still: Double = 99) -> Bool { MainActor.assumeIsolated { Updater.may(byHand: hand, on: on, open: open, busy: busy, game: game, still: still, quiet: 99) } }
        t("a built update waits for a game to end", !may(game: true) && !may(open: true, game: true) && may()); t("asked for by hand it goes ahead, but not in a job", may(hand: true, game: true) && may(hand: true, on: false) && !may(hand: true, busy: true))
        t("turned off, it doesn't change over", !may(on: false)); t("with the bar open it still waits for a pause", !may(open: true, still: 5) && may(open: true))
    }

    static func pen(_ t: (String, Bool) -> Void, _ d: URL, _ script: (String, String) -> String, _ wait: (Double, () -> Bool) -> Void) {
        func start(_ s: String) -> (Process, Pen, Int32) { let p = Process(), i = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", s]; p.standardInput = i; try? p.run(); return (p, Pen(i.fileHandleForWriting), i.fileHandleForWriting.fileDescriptor) }
        // One that never reads.
        let big = Data(repeating: 97, count: 1_000_000), (deaf, a, fd) = start("exec /bin/sleep 20"); var t0 = Date()
        a.write(big); a.write(big); let took = Date().timeIntervalSince(t0); wait(1) { false }; let c0 = clock(); wait(1) { false }; let used = Double(clock() - c0) / Double(CLOCKS_PER_SEC)
        t("writing to a stuck AI doesn't wait: \(took)", took < 0.1); t("it is seen to be stuck: \(a.stuck), at rest meanwhile: \(used)", a.stuck > 1 && used < 0.7)
        t0 = Date(); a.close(); let shut = Date().timeIntervalSince(t0); wait(2) { fcntl(fd, F_GETFD) < 0 }; t("closing doesn't wait either: \(shut)", shut < 0.05 && fcntl(fd, F_GETFD) < 0 && a.stuck == 0); deaf.terminate()
        // Slow, but it reads: everything arrives, in order, and nothing meant for the last one.
        let f = d.appendingPathComponent("got"), (slow, b, _) = start("sleep 0.5; exec cat > '\(f.path)'"); var want = Data()
        for n in 0..<300 { let l = Data("\(n) \(String(repeating: "x", count: n % 9 == 0 ? 90_000 : 40))\n".utf8); want.append(l); b.write(l); if n == 100 { a.write(big) } }
        wait(6) { (try? Data(contentsOf: f))?.count ?? 0 >= want.count }; t("all of it arrives in order", (try? Data(contentsOf: f)) == want); b.close(); wait(3) { !slow.isRunning }; t("closing ends its input", !slow.isRunning)
        // One that has ended.
        let (dead, c, _) = start("exit 0"); dead.waitUntilExit(); c.write(big); wait(0.3) { false }; t("one that has ended is no trouble", c.stuck == 0); c.close()
        t("when it counts as lost", Brain.gone(pending: 1, quiet: 0, stuck: 21) && Brain.gone(pending: 0, quiet: 21, stuck: 0) && !Brain.gone(pending: 1, quiet: 99, stuck: 0) && !Brain.gone(pending: 0, quiet: 5, stuck: 5))
    }

    /// The whole way: an AI that never reads gets a long request. Eve stays awake, and the next one gets the request instead.
    static func stuck(_ t: (String, Bool) -> Void, _ d: URL, _ script: (String, String) -> String, _ wait: (Double, () -> Bool) -> Void) {
        let ai = script("ai", "#!/bin/sh\n[ -f \"$0.again\" ] || { touch \"$0.again\"; exec /bin/sleep 8; }\nexec /usr/bin/perl -ne 'BEGIN { $| = 1 } if (/\"type\":\"user\"/) { print \"{\\\"type\\\":\\\"result\\\",\\\"is_error\\\":false,\\\"result\\\":\\\"got \" . (() = /word/g) . \"\\\"}\\n\" }'\n")
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], practice = Screen.practice, patience = Brain.patience; setenv("JARVIS_CLAUDE", ai, 1); Screen.practice = true; Brain.patience = 2
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; Screen.practice = practice; Brain.patience = patience }
        let m = Model(), b = Brain(m.tools); m.tools.screen.fake = { _ in AX.hop { var k = FakeScreen.page(["Door"], title: "Hall"); k.pid = NSRunningApplication.current.processIdentifier; return k } }
        var said = ""; b.on = { if case .final(let s) = $0 { said = s } else if case .failed(let s) = $0 { said = "failed: " + s } }
        var last = Date(), gap = 0.0; let beat = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in gap = max(gap, Date().timeIntervalSince(last)); last = Date() }
        b.send(String(repeating: "word ", count: 100_000)); wait(14) { !said.isEmpty }; beat.invalidate(); b.reset()
        t("a stuck AI doesn't freeze eve: longest wait \(String(format: "%.2f", gap))", gap < 1.5); t("the request goes to a new one, whole: \(said)", said == "got 100000")
    }

    static func awake(_ t: (String, Bool) -> Void, _ wait: (Double, () -> Bool) -> Void) {
        // For real, with a quicker clock: the first try to open again comes too soon, so nothing happens. It must go on trying, and stop once eve is back.
        let a = Awake(most: 0.5, step: 0.1), lock = NSLock(); var tries = 0; a.begin(isOpen: { true }) { o in lock.withLock { if o { tries += 1 } } }
        wait(0.5) { false }; let calm = lock.withLock { tries }; Thread.sleep(forTimeInterval: 1.5); let froze = lock.withLock { tries }; wait(0.3) { false }; let back = lock.withLock { tries }; wait(0.7) { false }
        t("a freeze is tried again until it is over: \(calm) \(froze) \(back) \(lock.withLock { tries })", calm == 0 && froze > 2 && lock.withLock { tries } == back)
        Thread.sleep(forTimeInterval: 1.2); t("a second freeze is seen too", lock.withLock { tries } > back)
        let now = Date(); func ago(_ s: Double...) -> [Date] { s.map { now.addingTimeInterval(-$0) } }
        t("a second freeze within five minutes is helped", Awake.may([], now) && Awake.may(ago(60), now) && Awake.may(ago(200, 150), now)); t("but not at once every time", !Awake.may(ago(20), now) && !Awake.may(ago(200, 100), now) && !Awake.may(ago(900, 700, 400), now))
        t("clock put back, and what older versions kept", Awake.may(ago(-500), now) && Awake.past(now) == [now] && Awake.past([now, now]).count == 2 && Awake.past(nil).isEmpty)
        // One that freezes every time, half a minute after it opens, for a day.
        var past: [Date] = [], at: [Double] = [], s = 0.0; while s < 86_400 { let n = now.addingTimeInterval(s); if Awake.may(past, n) { past = Awake.lately(past, n) + [n]; at.append(s); s += 30 } else { s += 5 } }
        let gaps = zip(at.dropFirst(), at).map { $0 - $1 }; t("never a tight loop, and never given up: \(at.count) in a day, \(gaps.prefix(6))", at.count < 110 && gaps.max()! <= 905 && gaps.dropFirst(4).min()! >= 900 && at.prefix(3).last! < 200)
    }
}
#endif
