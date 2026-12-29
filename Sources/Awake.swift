import AppKit

/// Notices if eve ever freezes, and opens it again. A frozen eve can't be opened, turned off or updated, so nobody could get out of it alone.
final class Awake: @unchecked Sendable {
    static let shared = Awake()
    /// Longer than anything eve waits for on purpose.
    static let most = 25.0, step = 5.0
    private let lock = NSLock(); private var beat = 0.0, shown = false, clock: DispatchSourceTimer?
    /// Doesn't count while the Mac is asleep.
    private static var now: Double { ProcessInfo.processInfo.systemUptime }
    static func frozen(_ now: Double, beat: Double, last: Double) -> Bool { now - beat > most && now - last < step * 3 }

    func begin(isOpen: @escaping () -> Bool, reopen: @escaping (Bool) -> Void = Awake.reopen) {
        beat = Self.now; var last = Self.now
        let look = { [self] in DispatchQueue.main.async { let o = isOpen(); self.lock.withLock { self.beat = Self.now; self.shown = o } } }; look()
        let c = DispatchSource.makeTimerSource(queue: .global(qos: .utility)); c.schedule(deadline: .now() + Self.step, repeating: Self.step, leeway: .seconds(1))
        c.setEventHandler { [self] in
            let now = Self.now, (b, open) = lock.withLock { (beat, shown) }
            // If this clock was held up as well, the whole Mac was busy, not just eve.
            if Self.frozen(now, beat: b, last: last) { c.cancel(); reopen(open); return }
            if now - last >= Self.step * 3 { lock.withLock { beat = now } }
            last = now
            look()
        }
        c.resume(); clock = c
    }
    /// It can't close properly any more, so it stops at once and a fresh one opens the way it was.
    static func reopen(_ open: Bool) {
        #if !TESTING
        let d = UserDefaults.standard, last = d.object(forKey: "unfrozen") as? Date ?? .distantPast; guard Date().timeIntervalSince(last) > 300 else { return }
        d.set(Date(), forKey: "unfrozen"); d.synchronize(); Log.add("froze, opening again"); Log.flush()
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; open \"$0\" --args $1", Bundle.main.bundlePath, open ? "--again" : "--quiet"]
        guard (try? p.run()) != nil else { return }; kill(getpid(), SIGKILL)
        #endif
    }
}
