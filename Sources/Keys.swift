import AppKit
import Carbon

/// Holding one key by itself turns eve on, and off again. Typing, clicking or moving the pointer meanwhile means the key was for something else.
struct Hold {
    static let long = 0.8
    private var since: Double?, from = CGPoint.zero, spoiled = false
    /// `alone`: that key is down and no other of its kind. `typed` and `clicked` are seconds since the last one. True once per hold.
    mutating func see(alone: Bool, now: Double, typed: Double, clicked: Double, at p: CGPoint) -> Bool {
        guard alone else { since = nil; return false }
        guard let s = since else { since = now; from = p; spoiled = typed < 0.4; return false }
        // The first look comes a moment after the key went down.
        if typed < now - s + 0.05 || clicked < now - s + 0.05 || hypot(p.x - from.x, p.y - from.y) > 12 { spoiled = true }
        guard !spoiled, now - s >= Hold.long else { return false }
        spoiled = true; return true
    }
}

/// How eve is turned on and off from the keyboard. Everyone can pick their own in eve's menu.
@MainActor final class Keys: ObservableObject {
    enum Way: String, CaseIterable { case shift, control, option, custom, none }
    struct Own: Codable, Equatable { var code: Int, mods: Int, name: String }
    static let shared = Keys()
    private static var store: UserDefaults { Permissions.store }
    @Published var way = Way(rawValue: store.string(forKey: "turnKey") ?? "") ?? .shift { didSet { Self.store.set(way.rawValue, forKey: "turnKey"); set() } }
    @Published private(set) var own = store.data(forKey: "turnOwn").flatMap { try? JSONDecoder().decode(Own.self, from: $0) }
    private(set) var choosing = false
    private var hold = Hold(), clock: DispatchSourceTimer?, awake: NSObjectProtocol?, mine: EventHotKeyRef?, act: () -> Void = {}, say: (String) -> Void = { _ in }, game = false, begun = false

    /// The way it is told to people.
    var words: String { switch way { case .shift: "Hold Shift"; case .control: "Hold Control"; case .option: "Hold Option"; case .custom: "Press " + (own?.name ?? "your keys"); case .none: "Click me in the Dock" } }

    func begin(say: @escaping (String) -> Void, _ f: @escaping () -> Void) {
        act = f; self.say = say; begun = true
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication; MainActor.assumeIsolated { self?.game = Self.plays(a) } }
        game = Self.plays(NSWorkspace.shared.frontmostApplication); set()
    }
    /// Games use Shift and Control for running and sneaking.
    static func plays(_ a: NSRunningApplication?) -> Bool {
        guard let a else { return false }; let id = (a.bundleIdentifier ?? "").lowercased(), name = (a.localizedName ?? "").lowercased()
        if id.contains("robloxplayer") || id.contains("minecraft") || name.contains("minecraft") || name == "java" { return true }
        return a.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }?.contains("game") ?? false
    }
    private func set() {
        guard begun else { return }
        if let m = mine { UnregisterEventHotKey(m); mine = nil }
        if way == .custom, let o = own { RegisterEventHotKey(UInt32(o.code), UInt32(o.mods), EventHotKeyID(signature: 0x4A525653, id: 2), GetApplicationEventTarget(), 0, &mine) }
        let holds = [.shift, .control, .option].contains(way)
        if holds, clock == nil {
            // Out of sight, eve would be slowed down so far that it missed the key. The Mac can still go to sleep.
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Holding a key opens eve")
            let c = DispatchSource.makeTimerSource(queue: .main); c.schedule(deadline: .now(), repeating: 0.08, leeway: .milliseconds(20)); c.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look() } }; c.resume(); clock = c
        } else if !holds { clock?.cancel(); clock = nil; if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil } }
    }
    /// Only whether that one key is down is looked at, never what is typed, so this needs no permission.
    private func look() {
        let all: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn], want: CGEventFlags = way == .shift ? .maskShift : way == .control ? .maskControl : .maskAlternate
        let alone = !game && !choosing && CGEventSource.flagsState(.combinedSessionState).intersection(all) == want
        func ago(_ t: CGEventType) -> Double { alone ? CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: t) : 99 }
        if hold.see(alone: alone, now: ProcessInfo.processInfo.systemUptime, typed: ago(.keyDown), clicked: min(ago(.leftMouseDown), ago(.rightMouseDown), ago(.scrollWheel)), at: alone ? NSEvent.mouseLocation : .zero) { act() }
    }

    // MARK: choosing your own
    func choose() { choosing = true; say("Press the keys you want, like Control + Option + K. Esc cancels.") }
    func stopChoosing() { choosing = false }
    /// The next keys pressed while eve is choosing. True if they were for this.
    func take(_ e: NSEvent) -> Bool {
        guard choosing else { return false }
        if e.keyCode == UInt16(kVK_Escape) { choosing = false; say("Nothing changed."); return true }
        switch Self.check(code: Int(e.keyCode), flags: e.modifierFlags, letter: e.charactersIgnoringModifiers ?? "", taken: Self.system()) {
        case .failure(let w): say(w.why)
        case .success(let o): choosing = false; own = o; Self.store.set(try? JSONEncoder().encode(o), forKey: "turnOwn"); way = .custom; say(mine == nil ? "Another app uses those keys. Try others." : "Done. \(o.name) turns me on and off.")
        }
        return true
    }
    struct No: Error, Equatable { let why: String }
    static let named: [Int: String] = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_LeftArrow: "Left", kVK_RightArrow: "Right", kVK_UpArrow: "Up", kVK_DownArrow: "Down", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
    static func check(code: Int, flags f: NSEvent.ModifierFlags, letter: String, taken: Set<[Int]>) -> Result<Own, No> {
        let m = [(NSEvent.ModifierFlags.control, controlKey, "Control"), (.option, optionKey, "Option"), (.shift, shiftKey, "Shift"), (.command, cmdKey, "Command")].filter { f.contains($0.0) }
        // One helper key alone is what apps use for their own commands, such as Command + C.
        guard m.count >= 2 else { return .failure(No(why: "Use at least two of Control, Option, Shift and Command, plus another key.")) }
        let mods = m.reduce(0) { $0 | $1.1 }; let bare = letter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let k = named[code] ?? (bare.isEmpty || bare.unicodeScalars.contains { $0.value >= 0xF700 || $0.value < 33 } ? nil : bare.uppercased()) else { return .failure(No(why: "I can't use that key. Try a letter.")) }
        if taken.contains([code, mods]) { return .failure(No(why: "Your Mac already uses those. Try others.")) }
        return .success(Own(code: code, mods: mods, name: (m.map(\.2) + [k]).joined(separator: " + ")))
    }
    /// What macOS keeps for itself, such as screenshots, and a few it doesn't list.
    static func system() -> Set<[Int]> {
        var s: Set<[Int]> = [[kVK_ANSI_Q, controlKey | cmdKey], [kVK_ANSI_Q, shiftKey | cmdKey], [kVK_Escape, optionKey | cmdKey], [kVK_ANSI_F, controlKey | cmdKey], [kVK_ANSI_Z, shiftKey | cmdKey], [kVK_ANSI_T, shiftKey | cmdKey], [kVK_ANSI_N, shiftKey | cmdKey], [kVK_ANSI_V, optionKey | shiftKey | cmdKey]]
        var a: Unmanaged<CFArray>?; guard CopySymbolicHotKeys(&a) == noErr, let l = a?.takeRetainedValue() as? [[String: Any]] else { return s }
        for k in l where k[kHISymbolicHotKeyEnabled as String] as? Bool == true { if let c = k[kHISymbolicHotKeyCode as String] as? Int, let m = k[kHISymbolicHotKeyModifiers as String] as? Int { s.insert([c, m & (controlKey | optionKey | shiftKey | cmdKey)]) } }
        return s
    }
}
