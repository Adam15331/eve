import CoreAudio
import CoreGraphics
import Foundation

/// Hears two claps in a stream of sound. It keeps only loudness numbers, never the sound itself.
struct ClapEar {
    private let hop: Int, dt: Double, pole: Float
    private var n = 0, low: Float = 0, full: Float = 0, sharp: Float = 0, top: Float = 0
    private var past: [Float] = [], room: Float = -60, t = 0.0
    private struct Hit { var at: Double, peak: Float, level: Float, bright: Float, room: Float }
    private var hits: [Hit] = [], fresh: Hit?, lastNoise = -9.0
    /// Why the last sharp sound wasn't a pair of claps. Numbers only.
    private(set) var why = ""

    init(rate: Double) { hop = max(32, Int(rate * 0.004)); dt = Double(hop) / rate; pole = Float(exp(-2 * Double.pi * 1200 / rate)) }

    /// True once, a moment after the second clap, when it is clear no third one follows.
    mutating func hear(_ x: Float) -> Bool {
        low = pole * low + (1 - pole) * x; let h = x - low
        full += x * x; sharp += h * h; top = max(top, abs(x)); n += 1
        guard n >= hop else { return false }
        let db = { (e: Float) in 10 * log10(max(e, 1e-10)) }, e = db(sharp / Float(n)), f = db(full / Float(n)), p = top
        n = 0; full = 0; sharp = 0; top = 0; t += dt
        defer { past.append(e); if past.count > 60 { past.removeFirst(past.count - 60) } }
        return step(e, f, p)
    }

    private mutating func step(_ e: Float, _ f: Float, _ p: Float) -> Bool {
        if var h = fresh {
            let age = t - h.at
            if age < 0.016 { if e > h.level { h.level = e; h.bright = e - f }; h.peak = max(h.peak, p); fresh = h; return false }
            // Something much louder starts: that was only a small noise, look at this one instead.
            if age < 0.11 { if e > h.level + 8 { fresh = .init(at: t, peak: p, level: e, bright: e - f, room: h.room) }; return false }
            fresh = nil
            // A clap is over at once. A voice, a door or music goes on.
            let tail = past.suffix(5).reduce(0, +) / 5
            let ok = h.level - tail > min(13, max(8, h.level - h.room - 5)) && h.bright > -7 && h.peak > 0.04
            // A small sound beside a clap is neither a clap nor a reason to forget it.
            if let l = hits.last, h.level < l.level - 8 { return false }
            if ok { if let l = hits.last, h.level > l.level + 10 { hits = [] }; hits.append(h) } else { why = String(format: "not a clap: fell %.0f, bright %.0f, peak %.2f", h.level - tail, h.bright, h.peak); if h.level > -30 { lastNoise = t }; hits = [] }
            return false
        }
        let before = past.count >= 3 ? past[past.count - 3] : e
        if past.count > 20, e - before > 9, e > room + 11, e > -48 { fresh = .init(at: t, peak: p, level: e, bright: e - f, room: room); return false }
        if let l = hits.last {
            // Between and after the claps it has to be quiet.
            if t - l.at > 0.13, e > l.level - 6 { why = "noise around it"; hits = []; lastNoise = t; return false }
            if hits.count == 1, t - l.at > 0.8 { why = "only one"; hits = []; lastNoise = t; return false }
            if hits.count >= 2, t - l.at > 0.45 {
                let a = hits[0], b = hits[1], gap = b.at - a.at, n = hits.count; hits = []; let still = a.at - lastNoise; lastNoise = t
                why = String(format: "%d claps, gap %.2f, levels %.0f %.0f, quiet before %.1f", n, gap, a.level, b.level, still)
                return n == 2 && gap > 0.14 && gap < 0.75 && abs(a.level - b.level) < 10 && still > 0.3
            }
        } else { room += (e - room) * Float(e > room ? dt / 0.25 : dt / 0.12); if e > -30 { lastNoise = t } }
        return false
    }
}

/// "Open when I clap twice": the same program, started quietly by macOS with --ears, listening only while Eve isn't. With the bar already open, two claps turn its microphone on.
enum Clap {
    static let label = "local.eve.ears", home = NSHomeDirectory()
    static var agent: String { home + "/Library/LaunchAgents/\(label).plist" }
    static var busy: String { home + "/Library/Caches/eve.listening" }
    static var on: Bool { FileManager.default.fileExists(atPath: agent) }

    @discardableResult static func turn(_ yes: Bool) -> Bool {
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
        guard yes else { try? FileManager.default.removeItem(atPath: agent); return true }
        guard let exe = Bundle.main.executablePath else { return false }
        let d: [String: Any] = ["Label": label, "ProgramArguments": [exe, "--ears"], "RunAtLoad": true, "KeepAlive": true, "ProcessType": "Interactive", "LimitLoadToSessionType": "Aqua", "AssociatedBundleIdentifiers": ["local.eve.app"]]
        try? FileManager.default.createDirectory(atPath: home + "/Library/LaunchAgents", withIntermediateDirectories: true)
        guard let x = try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0), (try? x.write(to: URL(fileURLWithPath: agent))) != nil else { return false }
        for _ in 0..<10 { if launchctl(["bootstrap", "gui/\(getuid())", agent]) == 0 { return true }; usleep(200_000) }
        try? FileManager.default.removeItem(atPath: agent); return false
    }
    @discardableResult private static func launchctl(_ a: [String]) -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = a; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }; p.waitUntilExit(); return p.terminationStatus
    }

    // While Eve is listening it holds this lock, so the helper leaves the microphone alone. A crash lets go of it by itself.
    private static var held: Int32 = -1
    static func eveListens(_ yes: Bool) {
        if held < 0 { held = open(busy, O_CREAT | O_RDWR | O_CLOEXEC, 0o600) }
        if held >= 0 { _ = flock(held, yes ? LOCK_EX | LOCK_NB : LOCK_UN) }
    }
    static func taken(_ fd: Int32) -> Bool { if fd < 0 { return false }; if flock(fd, LOCK_SH | LOCK_NB) != 0 { return true }; _ = flock(fd, LOCK_UN); return false }

    /// The Mac's own microphone, so headphones never drop to call quality.
    static func mic() -> AudioDeviceID? {
        func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ v: T) -> T { var v = v, a = AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: 0), n = UInt32(MemoryLayout<T>.size); _ = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) }; return v }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n)
        var all = [AudioDeviceID](repeating: 0, count: Int(n) / 4); AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &all)
        let hears = all.filter { d in var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: 0), n: UInt32 = 0; AudioObjectGetPropertyDataSize(d, &s, 0, nil, &n); return n > 0 }
        return hears.first { get($0, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn }
    }
    static func rate(_ d: AudioDeviceID) -> Double { var r = 48000.0, n = UInt32(8), a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0); AudioObjectGetPropertyData(d, &a, 0, nil, &n, &r); return r > 8000 ? r : 48000 }
    static func log(_ s: String) {
        let u = URL(fileURLWithPath: home + "/Library/Logs/Eve claps.log"), f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old.suffix(20_000) + "\(f.string(from: Date())) \(s)\n").write(to: u, atomically: true, encoding: .utf8)
    }

    /// Never returns. The microphone is off while Eve listens, the screen is locked or the display is asleep, so the Mac can still sleep.
    static func ears() -> Never {
        let fd = open(busy, O_CREAT | O_RDWR | O_CLOEXEC, 0o600), q = DispatchQueue(label: "ears", qos: .userInitiated)
        var ear = ClapEar(rate: 48000), dev: AudioDeviceID = 0, proc: AudioDeviceIOProcID?, opened = Date.distantPast, said = "", loud: Float = 0, told = false
        func stop() { if let p = proc { AudioDeviceStop(dev, p); AudioDeviceDestroyIOProcID(dev, p); proc = nil } }
        func start() {
            guard let d = mic() else { if !told { told = true; log("no built-in microphone") }; return }
            dev = d; ear = ClapEar(rate: rate(d))
            AudioDeviceCreateIOProcIDWithBlock(&proc, d, q) { _, input, _, _, _ in
                let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)); guard let f = b.first, let m = f.mData else { return }
                let c = max(1, Int(f.mNumberChannels)), s = m.assumingMemoryBound(to: Float.self), n = Int(f.mDataByteSize) / 4 / c
                for i in 0..<n { let x = s[i * c]; loud = max(loud, abs(x)); if ear.hear(x) { heard() } }
                if ear.why != said { said = ear.why; if !said.isEmpty { log(said) } }
            }
            if let p = proc, AudioDeviceStart(d, p) == noErr { if !told { told = true; log("listening") } } else { stop() }
        }
        func heard() {
            // Keys and clicks sit right beside the microphone and can sound like claps.
            let hands = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 9
            guard hands > 1.6, Date().timeIntervalSince(opened) > 3 else { log("ignored: hands on the keyboard"); return }
            opened = Date(); log("opening Eve")
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = [Bundle.main.bundlePath]; try? p.run()
        }
        func away() -> Bool { taken(fd) || CGDisplayIsAsleep(CGMainDisplayID()) != 0 || (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true }
        var ticks = 0
        while true {
            q.sync { let a = away(); if a, proc != nil { stop() } else if !a, proc == nil { start() }; ticks += 1; if ticks == 20 { log(String(format: "loudest so far %.4f", loud)) } }
            usleep(700_000)
        }
    }
}
