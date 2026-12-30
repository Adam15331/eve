import AppKit

/// Notices if eve ever freezes, and opens it again. A frozen eve can't be opened, turned off or updated, so nobody could get out of it alone.
final class Awake: @unchecked Sendable {
    static let shared = Awake()
    /// Longer than anything eve waits for on purpose.
    static let most = 25.0, step = 5.0
    private let most: Double, step: Double
    init(most: Double = Awake.most, step: Double = Awake.step) { self.most = most; self.step = step }
    private let lock = NSLock(); private var beat = 0.0, shown = false, clock: DispatchSourceTimer?
    /// Doesn't count while the Mac is asleep.
    private static var now: Double { ProcessInfo.processInfo.systemUptime }
    static func frozen(_ now: Double, beat: Double, last: Double, most: Double = most, step: Double = step) -> Bool { now - beat > most && now - last < step * 3 }

    /// How long to wait after opening it again before the next time, when that has already happened `n` times lately: at once, half a minute, two minutes, eight, then every quarter of an hour. So one that keeps freezing is helped each time, without closing and opening all day.
    static func gap(_ n: Int) -> Double { n < 1 ? 0 : min(900, 30 * pow(4, Double(min(n, 9) - 1))) }
    /// The last two hours count. A time still to come means the clock was changed.
    static func lately(_ past: [Date], _ now: Date) -> [Date] { past.filter { (0..<7200).contains(now.timeIntervalSince($0)) } }
    static func may(_ past: [Date], _ now: Date) -> Bool { let l = lately(past, now); return l.max().map { now.timeIntervalSince($0) >= gap(l.count) } ?? true }
    /// Older versions kept only the last time.
    static func past(_ kept: Any?) -> [Date] { kept as? [Date] ?? (kept as? Date).map { [$0] } ?? [] }

    func begin(isOpen: @escaping () -> Bool, reopen: @escaping (Bool) -> Void = Awake.reopen) {
        beat = Self.now; var last = Self.now
        let look = { [self] in DispatchQueue.main.async { let o = isOpen(); self.lock.withLock { self.beat = Self.now; self.shown = o } } }; look()
        let c = DispatchSource.makeTimerSource(queue: .global(qos: .utility)); c.schedule(deadline: .now() + step, repeating: step, leeway: .milliseconds(Int(step * 200)))
        c.setEventHandler { [self] in
            let now = Self.now, (b, open) = lock.withLock { (beat, shown) }
            // If this clock was held up as well, the whole Mac was busy, not just eve. It keeps watching, since it may be too soon to open again. If eve comes back by itself, the look already waiting there says so.
            if Self.frozen(now, beat: b, last: last, most: most, step: step) { last = now; reopen(open); return }
            if now - last >= step * 3 { lock.withLock { beat = now } }
            last = now
            look()
        }
        c.resume(); clock = c
    }
    /// It can't close properly any more, so it stops at once and a fresh one opens the way it was.
    static func reopen(_ open: Bool) {
        #if !TESTING
        let d = UserDefaults.standard, now = Date(), past = Self.past(d.object(forKey: "unfrozen")); guard may(past, now) else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; open \"$0\" --args $1", Bundle.main.bundlePath, open ? "--again" : "--quiet"]
        guard (try? p.run()) != nil else { return }
        d.set(lately(past, now) + [now], forKey: "unfrozen"); d.synchronize(); Log.add("froze, opening again"); Log.flush(); Guard.tell(Guard.lineNow, "bye"); kill(getpid(), SIGKILL)
        #endif
    }
}
