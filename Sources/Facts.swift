import AppKit
import CoreWLAN
import IOKit.ps

/// Things about this Mac that people ask, read from the Mac itself at once: the battery, Wi-Fi, free space, the version.
enum Facts {
    static func answer(_ want: String) -> String? {
        let t = Instant.plain(want).replacing(#/wi-fi|wi fi/#, with: "wifi"); guard t.count < 80 else { return nil }
        switch topic(t) { case "battery": return battery(level()); case "wifi": return wifi(CWWiFiClient.shared().interface()?.powerOn() ?? false, online: !Net.offline)
        case "space": return space(); case "version": let v = ProcessInfo.processInfo.operatingSystemVersion; return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)." : "."); default: return nil }
    }
    static func topic(_ t: String) -> String? {
        if t.wholeMatch(of: #/(?:how much|how many percent|what|what percent|what percentage) (?:of )?(?:my |the )?(?:battery|charge|power)(?: percentage| level| percent| life)?(?: do i have| have i got| is there| is left| left| am i on| is my (?:mac|laptop|computer|macbook) (?:at|on))*(?: on (?:my|this) (?:mac|laptop|computer|macbook))?/#) != nil
            || t.wholeMatch(of: #/(?:what's|how's|check|show me|tell me) (?:my |the )?(?:mac's |laptop's |macbook's )?battery(?: at| on| level| percentage| percent| life| doing| looking| left)*(?: right now| now)?/#) != nil
            || t.wholeMatch(of: #/(?:my |the )?battery (?:level|percentage|percent|life|left)/#) != nil || t.wholeMatch(of: #/what (?:percent|percentage) (?:is )?(?:my |the )?(?:battery|laptop|mac|computer|macbook)(?: is)?(?: at| on)?/#) != nil
            || t.wholeMatch(of: #/(?:is|am) (?:my |the |this |i )?(?:battery |mac |laptop |computer |macbook |it )?(?:charging|plugged in|fully charged)/#) != nil || t.wholeMatch(of: #/how long (?:will|does) (?:my |the )?battery last|how long (?:is|have i got|do i have) (?:left )?(?:on )?(?:my |the )?battery/#) != nil { return "battery" }
        if t.wholeMatch(of: #/is (?:my |the )?(?:wifi|internet|connection)(?: connection)? (?:on|working|connected|off|down|ok|up)/#) != nil || t.wholeMatch(of: #/(?:am i|are we) (?:connected(?: to (?:the |my )?(?:wifi|internet))?|online|offline|on (?:the )?(?:wifi|internet))/#) != nil || t.wholeMatch(of: #/do i have (?:wifi|internet|a connection)|check (?:my |the )?(?:wifi|internet)(?: connection)?/#) != nil { return "wifi" }
        if t.wholeMatch(of: #/how much (?:free |disk |hard drive )?(?:storage|space|disk space|room)(?: space)?(?: do i have| have i got| is there| is left| is free| left| free| on (?:my|this) (?:mac|laptop|computer|macbook|disk|hard drive))*/#) != nil || t.wholeMatch(of: #/(?:what's|check|show me) (?:my |the )?(?:free |disk )?(?:storage|space|disk space)(?: left)?|is my (?:mac|laptop|computer|macbook|disk|storage) full/#) != nil { return "space" }
        if t.wholeMatch(of: #/(?:what|which) (?:version of (?:mac ?os|the software|software)|mac ?os(?: version)?)(?: do i have| am i (?:on|using|running)| is this| is (?:my|this) mac (?:on|running))*/#) != nil { return "version" }
        return nil
    }
    static func level() -> (percent: Int, plugged: Bool, charging: Bool, left: Int)? {
        guard let b = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let l = IOPSCopyPowerSourcesList(b)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in l { guard let d = IOPSGetPowerSourceDescription(b, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let n = d[kIOPSCurrentCapacityKey] as? Int, let m = d[kIOPSMaxCapacityKey] as? Int, m > 0 else { continue }
            return (Int((Double(n) / Double(m) * 100).rounded()), d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, d[kIOPSIsChargingKey] as? Bool ?? false, d[kIOPSTimeToEmptyKey] as? Int ?? -1) }
        return nil
    }
    static func battery(_ b: (percent: Int, plugged: Bool, charging: Bool, left: Int)?) -> String {
        guard let b else { return "This Mac doesn't have a battery." }
        if b.charging { return "\(b.percent)%, and charging." }; if b.plugged { return b.percent > 98 ? "Fully charged." : "\(b.percent)%, plugged in." }
        guard b.left > 0 else { return "\(b.percent)%, not charging." }; let h = b.left / 60, m = b.left % 60 / 5 * 5
        return "\(b.percent)%, about " + (h > 0 ? "\(h) hour\(h == 1 ? "" : "s")" + (h < 3 && m > 0 ? " \(m) minutes" : "") : "\(max(5, m)) minutes") + " left."
    }
    static func wifi(_ on: Bool, online: Bool) -> String { on ? online ? "Wi-Fi is on, and you're online." : "Wi-Fi is on, but there's no internet." : online ? "Wi-Fi is off, but you're online another way." : "Wi-Fi is off." }
    static func space() -> String? {
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]), let f = v.volumeAvailableCapacityForImportantUsage, let t = v.volumeTotalCapacity else { return nil }
        return "\(f / 1_000_000_000) GB free of \(t / 1_000_000_000) GB."
    }
}

/// Timers kept by eve itself, so that none opens a web page. They go on while the bar is hidden, and outlive an update.
final class Timers {
    static let shared = Timers()
    struct One: Codable, Equatable { var end: Date, name: String }
    private(set) var all: [One] = []; private var clock: Timer?, asked: Date?; var ring: (String) -> Void = { _ in }
    var on: Bool { !all.isEmpty }
    func begin(_ ring: @escaping (String) -> Void) {
        self.ring = ring; if let d = UserDefaults.standard.data(forKey: "timers"), let a = try? JSONDecoder().decode([One].self, from: d) { all = a }; check()
    }
    private func keep() {
        #if !TESTING
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "timers")
        #endif
        clock?.invalidate(); clock = nil; guard let n = all.map(\.end).min() else { return }
        let t = Timer(fire: n, interval: 0, repeats: false) { [weak self] _ in self?.check() }; t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); clock = t
    }
    /// Rings what is due. The Mac's own clock for this stands still while it sleeps, so it is also called when the Mac wakes, and when eve starts: a timer that ran out meanwhile is told, never dropped.
    func check(now: Date = Date()) { let up = all.filter { $0.end <= now.addingTimeInterval(0.2) }.sorted { $0.end < $1.end }; all.removeAll { up.contains($0) }; keep(); if !up.isEmpty { ring(Timers.told(up, now: now)) } }
    /// One line for all of them, since a second note would cover the first. `late`: how long ago it ran out while nobody was there to ring.
    static func told(_ up: [One], now: Date) -> String {
        up.map { o in let late = Int(now.timeIntervalSince(o.end)); return late < 20 ? "Time's up: your \(o.name) is done." : "Your \(o.name) finished \(ago(late)) ago, while your Mac was asleep or I was off." }.joined(separator: "\n")
    }
    private static func ago(_ n: Int) -> String { n < 60 ? "\(n) seconds" : n < 3600 ? said(n / 60 * 60) : n < 86_400 ? said(n / 3600 * 3600) : n < 172_800 ? "a day" : "\(n / 86_400) days" }
    /// What was asked, as a short key, or nil if it isn't about a timer.
    static func key(_ want: String, running: Bool = shared.on) -> String? {
        let t = Instant.plain(want).replacing(#/^(?:i need|i want|give me|can i have|can i get) /#, with: ""); guard t.count < 90 else { return nil }
        // "The pasta one", right after being asked which.
        if let a = shared.asked, Date().timeIntervalSince(a) < 60, shared.on {
            if t.wholeMatch(of: #/(?:all|both|all of them|both of them|every one|all timers)/#) != nil { return "timer-all" }
            let w = t.replacing(#/^the | (?:one|timer|timer one)$/#, with: ""); if !pick(w, shared.all, now: Date()).isEmpty { return "timer-:" + w }
        }
        if let m = t.wholeMatch(of: #/(?:cancel|stop|turn off|delete|end|clear|remove) (?:(?:the|my|that|this|a|all|all the|all my|all of the|all of my|both|both the|both my|every) )?(?:(.+?) )?(timers?)(?: for (?:my |the )?([a-z ]+))?/#) {
            let which = [m.1, m.3].compactMap { $0.map(String.init) }.joined(separator: " "), many = m.2 == "timers" || t.contains(#/ (?:all|both|every) /#)
            // "Cancel the timer" with several going doesn't say which.
            if which.isEmpty { return many ? "timer-all" : shared.all.count > 1 ? "timer-:" : "timer-" }
            return running || length(which) != nil ? "timer-:" + which : nil
        }
        if running, t.wholeMatch(of: #/(?:how long|how much time|how much longer|how much)(?: is| do i have| have i got)?(?: left| to go| remaining)?(?: on (?:the |my )?timer| is left| left)*|(?:check|what's|show me|how's) (?:on )?(?:the |my )?timer(?: at| on)?/#) != nil { return "timer?" }
        let set = #/(?:(?:set|start|put|make|create|begin|run)(?: me)?(?: on)? )?(?:a |an |another |the |my )?(?:new )?/#
        guard t.contains("timer"), let s = t.prefixMatch(of: set) else { return nil }
        let r = String(t[s.range.upperBound...])
        if let m = r.wholeMatch(of: #/timer (?:for |of |to |at )?(.+?)(?: for (?:my |the )?([a-z ]+))?/#), let n = length(String(m.1)) { return "timer:\(n):\(m.2.map(String.init) ?? "")" }
        if let m = r.wholeMatch(of: #/(.+?) timer(?: for (?:my |the )?([a-z ]+))?/#), let n = length(String(m.1)) { return "timer:\(n):\(m.2.map(String.init) ?? "")" }
        // "A pasta timer for 20 minutes."
        if let m = r.wholeMatch(of: #/(?:(?:a|an|another|the|my) )?([a-z]+(?: [a-z]+)?) timer (?:for |of |to |at )?(.+)/#), length(String(m.1)) == nil, let n = length(String(m.2)) { return "timer:\(n):\(m.1)" }
        return nil
    }
    /// "Set a timer for 10 minutes and open my essay": the timer, and what else was asked.
    static func split(_ want: String) -> (key: String, rest: String)? {
        for m in want.matches(of: #/(?i),? (?:and then|and|then) /#) {
            let a = String(want[..<m.range.lowerBound]), b = String(want[m.range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if let k = key(a, running: false), k.hasPrefix("timer:"), b.contains(" "), length(Instant.plain(b)) == nil, b.prefixMatch(of: #/(?i)(?:a |half|another |one |two |three |\d)/#) == nil { return (k, b) }
        }
        return nil
    }
    /// "an hour and a half", "90 seconds", "1 hour 20 minutes", in seconds.
    static func length(_ s: String) -> Int? {
        let t = Instant.digits(s.replacing("-", with: " ").replacing(#/\bhalf an hour\b|\bhalf hour\b/#, with: "30 minutes").replacing(#/\b(?:a )?quarter of an hour\b/#, with: "15 minutes").replacing(#/\bhalf a minute\b/#, with: "30 seconds").replacing(#/\ban? (hour|minute|min|second)\b/#, with: { "1 \($0.1)" }))
        var sum = 0.0, rest = t[...], last = 0.0
        while !rest.isEmpty {
            if let m = rest.prefixMatch(of: #/(?:and )?a half ?/#), last > 1 { sum += last / 2; rest = rest[m.range.upperBound...]; continue }
            guard let m = rest.prefixMatch(of: #/(?:and )?(\d+(?:\.\d+)?) ?(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\b,? ?/#), let n = Double(m.1) else { return nil }
            last = m.2.hasPrefix("h") ? 3600 : m.2.hasPrefix("m") ? 60 : 1; sum += n * last; rest = rest[m.range.upperBound...]
        }
        return (1...86_400).contains(sum) ? Int(sum) : nil
    }
    static func said(_ n: Int, one: Bool = false) -> String {
        let p = [(n / 3600, "hour"), (n % 3600 / 60, "minute"), (n % 60, "second")].filter { $0.0 > 0 }; return p.map { "\($0.0) \($0.1)" + (one || $0.0 == 1 ? "" : "s") }.joined(separator: " ")
    }
    /// The timers meant by "pasta", "10 minute" or "10 minute pasta". All of them for no words at all.
    static func pick(_ want: String, _ all: [One], now: Date) -> [One] {
        func words(_ s: String) -> [String] { Instant.digits(s.lowercased().replacingOccurrences(of: "-", with: " ")).split(separator: " ").map { let w = String($0); return ["mins": "minute", "min": "minute", "minutes": "minute", "hours": "hour", "hr": "hour", "hrs": "hour", "seconds": "second", "sec": "second", "secs": "second"][w] ?? w }.filter { !["the", "my", "a", "an", "timer", "for", "one"].contains($0) } }
        let secs = length(want).map { said($0, one: true) }, w = words(secs ?? want)
        if w.isEmpty { return want.isEmpty ? all : [] }; if w.count == 1, ["last", "newest", "latest", "first", "oldest"].contains(w[0]) { return ["first", "oldest"].contains(w[0]) ? Array(all.prefix(1)) : Array(all.suffix(1)) }
        return all.filter { let n = words($0.name); return secs == nil ? w.allSatisfy(n.contains) : n.starts(with: w) && !(n.count > w.count + 1 && ["minute", "second"].contains(n[w.count + 1])) }
    }
    func act(_ k: String, now: Date = Date()) -> String {
        asked = nil
        if k == "timer-" || k == "timer-all" { let n = all.count; all = []; keep(); return n == 0 ? "There's no timer running." : n == 1 || k == "timer-" ? "Timer cancelled." : n == 2 ? "Both timers cancelled." : "All \(n) timers cancelled." }
        if k.hasPrefix("timer-:") {
            let want = String(k.dropFirst(7)), hit = Timers.pick(want, all, now: now)
            if all.isEmpty { return "There's no timer running." }
            func list(_ a: [One]) -> String { a.sorted { $0.end < $1.end }.map { "the \($0.name)" }.joined(separator: a.count == 2 ? " or " : ", ") }
            if hit.isEmpty { return "There's no \(want) timer. You have \(list(all).replacingOccurrences(of: " or ", with: " and "))." }
            // Two called the same can't be told apart by asking, so the newest goes.
            guard hit.count == 1 || Set(hit.map(\.name)).count == 1 else { asked = Date(); return "Which one: \(list(hit))?" }
            all.remove(at: all.lastIndex(of: hit.last!)!); keep(); return all.isEmpty ? "Timer cancelled." : hit.last!.name.prefix(1).uppercased() + hit.last!.name.dropFirst() + " cancelled."
        }
        if k == "timer?" { return all.isEmpty ? "There's no timer running." : all.sorted { $0.end < $1.end }.map { (all.count > 1 ? $0.name.prefix(1).uppercased() + $0.name.dropFirst() + ": " : "") + Timers.said(max(1, Int($0.end.timeIntervalSince(now).rounded()))) + " left." }.joined(separator: "\n") }
        let p = k.split(separator: ":", omittingEmptySubsequences: false).map(String.init); guard p.count == 3, let n = Int(p[1]) else { return "" }
        let name = Timers.said(n, one: true) + (p[2].isEmpty ? "" : " " + p[2]) + " timer"; all.append(.init(end: now.addingTimeInterval(Double(n)), name: name)); keep(); return name.prefix(1).uppercased() + name.dropFirst() + " started."
    }
}

/// The brightness of the Mac's own screen, from 0 to 1. Nil on a Mac that doesn't let it be set, such as one with only an outside screen.
enum Glow {
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static var own: CGDirectDisplayID? { var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0; CGGetOnlineDisplayList(8, &ids, &n); return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } }
    static var level: Float? {
        guard let id = own, let f = dlsym(lib, "DisplayServicesGetBrightness") else { return nil }
        var v: Float = -1; let r = unsafeBitCast(f, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)(id, &v); return r == 0 && (0...1).contains(v) ? v : nil
    }
    static func set(_ v: Float) -> Bool {
        guard let id = own, let f = dlsym(lib, "DisplayServicesSetBrightness") else { return false }
        return unsafeBitCast(f, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)(id, min(1, max(0.05, v))) == 0
    }
    /// What was asked: a step up or down, or a level. The screen never goes fully dark.
    static func want(_ t: String, now: Float) -> Float? {
        if let m = t.firstMatch(of: #/^(?:set|turn|put|change) (?:my |the )?(?:screen )?brightness (?:to|at) (\d{1,3}) ?(?:%|percent)?$/#), let n = Float(m.1), n <= 100 { return max(0.05, n / 100) }
        if t.wholeMatch(of: #/(?:make|turn|set) (?:my |the )?(?:screen|display|mac|laptop) (?:a bit |a little )?brighter|(?:turn|put) (?:my |the )?(?:screen )?brightness up(?: a bit| a little)?|(?:turn|put) up (?:my |the )?(?:screen )?brightness|(?:increase|raise) (?:my |the )?(?:screen )?brightness|brighter(?: screen)?|(?:my |the )?screen(?:'s| is) too (?:dark|dim)/#) != nil { return min(1, now + 0.2) }
        if t.wholeMatch(of: #/(?:make|turn|set) (?:my |the )?(?:screen|display|mac|laptop) (?:a bit |a little )?(?:dimmer|darker|less bright)|dim (?:my |the )?(?:screen|display)|(?:turn|put) (?:my |the )?(?:screen )?brightness down(?: a bit| a little)?|(?:turn|put) down (?:my |the )?(?:screen )?brightness|(?:decrease|lower|reduce) (?:my |the )?(?:screen )?brightness|dimmer|(?:my |the )?screen(?:'s| is) too bright/#) != nil { return max(0.05, now - 0.2) }
        return nil
    }
}
