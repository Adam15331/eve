import AppKit
import Carbon

/// Holding one key by itself turns eve on, and off again. Typing, clicking or moving the pointer meanwhile means the key was for something else.
struct Hold {
    /// Let go after this long, it was a hold. Kept down, it only counts at `most`: people hold Shift, look for the file, and then click it.
    static let long = 0.7, most = 1.3
    /// Turning eve on is easier than turning it off: sooner, and a hand resting on the trackpad doesn't spoil it.
    static let soon = 0.8, near = 12.0, far = 40.0
    private var since: Double?, from = CGPoint.zero, spoiled = false
    /// `alone`: that key is down and no other of its kind. `up`: none of them is down any more. `typed` and `clicked` are seconds since the last one. True once per hold.
    mutating func see(alone: Bool, up: Bool = false, on: Bool = true, now: Double, typed: Double, clicked: Double, at p: CGPoint) -> Bool {
        guard alone || up && since != nil else { since = nil; return false }
        guard let s = since else { since = now; from = p; spoiled = typed < 0.4; return false }
        // The first look comes a moment after the key went down.
        if typed < now - s + 0.05 || clicked < now - s + 0.05 || hypot(p.x - from.x, p.y - from.y) > (on ? Hold.near : Hold.far) { spoiled = true }
        if !alone { since = nil }
        guard !spoiled, now - s >= (alone ? on ? Hold.most : Hold.soon : Hold.long) else { return false }
        spoiled = true; return true
    }
}

/// How eve is turned on and off from the keyboard. Everyone can pick their own in eve's menu.
@MainActor final class Keys: ObservableObject {
    enum Way: String, CaseIterable { case shift, control, option, custom, none }
    struct Own: Codable, Equatable { var code: Int, mods: Int, name: String }
    static let shared = Keys()
    private static var store: UserDefaults { Permissions.store }
    @Published var way = Way(rawValue: store.string(forKey: "turnKey") ?? "") ?? .shift { didSet {
        set(); if begun, way == .custom, mine == nil, oldValue != .custom { way = oldValue; set(); say("Another app uses those keys now. Choose others.") }        // what worked goes on working
        Self.store.set(way.rawValue, forKey: "turnKey")
    } }
    @Published private(set) var own = store.data(forKey: "turnOwn").flatMap { try? JSONDecoder().decode(Own.self, from: $0) }
    private(set) var choosing = false
    /// Whether eve is on now.
    var on = false
    private var hold = Hold(), clock: DispatchSourceTimer?, awake: NSObjectProtocol?, mine: EventHotKeyRef?, usual: EventHotKeyRef?, held = false, act: () -> Void = {}, say: (String) -> Void = { _ in }, game = false, begun = false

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
        if way != .custom { drop(&mine) } else if mine == nil, let o = own { mine = Self.grab(o.code, o.mods, 2) }
        // Control-Option-J works beside every other way. "No keys" means none.
        if !Self.usually(way) { drop(&usual) } else if usual == nil { usual = Self.grab(kVK_ANSI_J, controlKey | optionKey, 1) }
        let holds = [.shift, .control, .option].contains(way)
        if holds, clock == nil {
            // Out of sight, eve would be slowed down so far that it missed the key. The Mac can still go to sleep.
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Holding a key opens eve")
            let c = DispatchSource.makeTimerSource(queue: .main); c.schedule(deadline: .now(), repeating: 0.08, leeway: .milliseconds(20)); c.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look() } }; c.resume(); clock = c
        } else if !holds { clock?.cancel(); clock = nil; if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil } }
    }
    static func usually(_ w: Way) -> Bool { w != .none }
    /// Asks macOS for a combination. Own keys (id 2) are first asked for exclusively, and given back: only then does macOS say no to keys that another app holds for itself. Keys that apps merely share, it lets all of them have.
    private static func grab(_ code: Int, _ mods: Int, _ id: UInt32) -> EventHotKeyRef? {
        #if TESTING
        if let grabs { return grabs(code, mods) }
        #endif
        func ask(_ o: Int) -> EventHotKeyRef? { var r: EventHotKeyRef?; return RegisterEventHotKey(UInt32(code), UInt32(mods), EventHotKeyID(signature: 0x4A525653, id: id), GetApplicationEventTarget(), OptionBits(o), &r) == noErr ? r : nil }
        if id == 2 { guard let r = ask(kEventHotKeyExclusive) else { return nil }; UnregisterEventHotKey(r) }
        return ask(0)
    }
    private func drop(_ r: inout EventHotKeyRef?) {
        guard let x = r else { return }; r = nil
        #if TESTING
        if let drops = Self.drops { return drops(x) }
        #endif
        UnregisterEventHotKey(x)
    }
    #if TESTING
    /// Stand in for macOS, so that no test takes a key from the Mac.
    static var grabs: ((Int, Int) -> EventHotKeyRef?)?, drops: ((EventHotKeyRef) -> Void)?
    var isOn: (own: Bool, usual: Bool) { (mine != nil, usual != nil) }
    init(own: Own?, way: Way) { self.own = own; self.way = way; begun = true; set() }
    #endif
    private init() {}
    /// Only whether that one key is down is looked at, never what is typed, so this needs no permission.
    private func look() {
        let all: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn], want: CGEventFlags = way == .shift ? .maskShift : way == .control ? .maskControl : .maskAlternate
        let free = !game && !choosing, down = CGEventSource.flagsState(.combinedSessionState).intersection(all), alone = free && down == want, up = free && down.isEmpty && held; held = alone
        func ago(_ t: CGEventType) -> Double { alone || up ? CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: t) : 99 }
        if hold.see(alone: alone, up: up, on: on, now: ProcessInfo.processInfo.systemUptime, typed: ago(.keyDown), clicked: min(ago(.leftMouseDown), ago(.rightMouseDown), ago(.scrollWheel)), at: alone || up ? NSEvent.mouseLocation : .zero) { act() }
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
        case .success(let o):             // The new keys are asked for first. If another app has them, the old way goes on working, and eve goes on listening for others.
            if o != own || mine == nil { guard let r = Self.grab(o.code, o.mods, 2) else { say("Another app uses those keys. Try others, or press Esc to keep what you had."); return true }; drop(&mine); mine = r }
            choosing = false; own = o; Self.store.set(try? JSONEncoder().encode(o), forKey: "turnOwn"); way = .custom; say("Done. \(o.name) turns me on and off.")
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
