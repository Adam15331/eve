import AppKit
import AVFoundation
import Speech

/// The first few minutes with eve: which permission to ask for next, and in what words. It only decides. It is told how the switches stand and never touches one, so it can be tested with pretend ones.
struct Guide {
    enum Step: Int, CaseIterable { case mic, control, sight }
    /// `ask`: macOS has never asked. `dead`: the switch is on but does nothing.
    enum Switch { case on, ask, off, dead }
    struct Grants: Equatable {
        var mic = Switch.on, control = Switch.on, sight = Switch.on
        subscript(_ s: Step) -> Switch { get { s == .mic ? mic : s == .control ? control : sight } set { switch s { case .mic: mic = newValue; case .control: control = newValue; case .sight: sight = newValue } } }
    }
    enum Action: Equatable { case ask(Step), fix(Step), reopen }
    struct Card: Hashable { var text = "", detail: String?, button: String?, progress = "" }
    /// Shown to everybody, so each of these has to stay true. Hiding the bar stops the microphone, Esc twice stops a job, and pictures of the screen are never written to disk.
    static let hears = "I only listen while I'm open.", stops = "Press Esc twice to stop me any time.", sees = "Your Mac calls this recording. Only your AI sees it, and I don't save any."
    static let find = "Find eve in the list and switch it on.", back = "Switch on eve and I'll carry on by myself."
    /// What is remembered between launches.
    struct Kept: Codable, Equatable { var had: Set<Int> = [], skipped: Set<Int> = [], seen = 0, plan: [Int] = [], asked: Int?, at: Date? }

    var kept = Kept()
    private(set) var step: Step?, pressed = false, stuck = false, popup = false, since = Date.distantPast
    private var first = true
    /// Shown this many times without anything being switched on, it stops coming back by itself.
    static let most = 1, patience = 40.0, recent = 3600.0

    func due(_ g: Grants) -> [Step] { Step.allCases.filter { g[$0] != .on && !kept.skipped.contains($0.rawValue) } }
    /// Only talking is needed to begin. Clicking and seeing are asked for once each, by the first job that can't be done without them, so opening an app or a folder never asks for anything.
    private func wanted(_ g: Grants) -> [Step] { due(g).filter { kept.plan.contains($0.rawValue) } }
    /// One that worked before and has gone is worth asking about again, even if the user once said "Not now".
    private mutating func learn(_ g: Grants) {
        for s in Step.allCases {
            let n = s.rawValue
            if g[s] == .on { if kept.had.insert(n).inserted { kept.seen = 0 }; kept.skipped.remove(n) }
            else if kept.had.remove(n) != nil { kept.skipped.remove(n); kept.seen = 0 }
        }
    }
    enum End { case nothing, going, ready }
    /// eve was opened. Carries on where it was if macOS, or the Continue button, restarted it on the way.
    mutating func open(_ g: Grants, _ now: Date, all: Bool = false) -> End {
        if step != nil { return .going }
        learn(g); let lately = kept.at.map { now.timeIntervalSince($0) < Guide.recent } ?? false; if !lately { kept.plan = []; kept.asked = nil }
        let back = first && !kept.plan.isEmpty, asked = kept.asked, left = due(g).filter { all || $0 == .mic || kept.plan.contains($0.rawValue) }; first = false
        guard let next = left.first else { return back ? finish(g) : .nothing }
        if !back { if kept.seen >= Guide.most { return .nothing }; kept.seen += 1 }
        kept.plan = Set(kept.plan + left.map(\.rawValue)).sorted(); move(next, now)
        // It has restarted since the switch was meant to go on, and still can't see.
        if back, next == .sight, asked == next.rawValue { stuck = true }
        return .going
    }
    private mutating func move(_ s: Step, _ now: Date) { step = s; pressed = false; stuck = false; popup = false; kept.asked = nil; kept.at = now }
    private mutating func finish(_ g: Grants) -> End {
        let any = kept.plan.contains { Step(rawValue: $0).map { g[$0] == .on } ?? false }
        step = nil; kept.plan = []; kept.asked = nil; kept.at = nil; return any ? .ready : .nothing
    }
    private mutating func next(_ g: Grants, _ now: Date) -> End { if let s = wanted(g).first { move(s, now); return .going }; return finish(g) }
    /// Once a second: has it been switched on?
    mutating func tick(_ g: Grants, _ now: Date) -> End {
        guard let s = step else { return .nothing }; learn(g)
        if g[s] == .on { return next(g, now) }
        if popup, g[s] == .off { return skip(g, now) }        // "Don't Allow" is an answer
        if g[s] == .dead || (pressed && !popup && s != .sight && now.timeIntervalSince(since) > Guide.patience) { stuck = true }
        return .going
    }
    mutating func skip(_ g: Grants, _ now: Date) -> End { guard let s = step else { return .nothing }; kept.skipped.insert(s.rawValue); return next(g, now) }
    mutating func press(_ g: Grants, _ now: Date) -> Action? {
        guard let s = step else { return nil }; kept.at = now
        if stuck { stuck = false; since = now; pressed = s != .sight; popup = s == .mic; kept.asked = nil; return .fix(s) }
        if s == .sight, pressed { return .reopen }
        if !pressed { since = now }
        pressed = true; popup = s == .mic && g.mic == .ask; kept.asked = s.rawValue; return .ask(s)
    }
    /// The bar was closed. Nothing is given up.
    mutating func close() { step = nil }

    func card(_ g: Grants) -> Card? {
        guard let s = step else { return nil }
        let n = kept.plan.count, at = n > 1 ? "\((kept.plan.firstIndex(of: s.rawValue) ?? 0) + 1) of \(n)" : ""
        if stuck { return Card(text: "This switch needs a quick reset.", detail: g[s] == .dead ? nil : "Not on yet? Just switch it on.", button: "Reset it", progress: at) }
        // "Next" and "Last one" only when something came before.
        let later = kept.plan.first != s.rawValue
        switch s {
        case .mic:
            if popup { return Card(text: "Press Allow and we're good to go.", progress: at) }
            return pressed ? Card(text: Guide.find, button: "Open Settings", progress: at) : Card(text: "Hi, I'm eve! Turn on the microphone so we can talk.", detail: Guide.hears, button: g.mic == .ask ? "Turn on" : "Open Settings", progress: at)
        case .control: return pressed ? Card(text: Guide.find, detail: Guide.stops, button: "Open Settings", progress: at) : Card(text: (later ? "Next, clicking" : "Switch on clicking") + " and typing, so I can do jobs for you.", detail: Guide.stops, button: "Open Settings", progress: at)
        case .sight: return pressed ? Card(text: Guide.back, detail: Guide.sees, button: "Continue", progress: at) : Card(text: (later ? "Last one: screen" : "Switch on screen") + " access, so I can find the right buttons.", detail: Guide.sees, button: "Open Settings", progress: at)
        }
    }
}

/// Shows the guide in the usual black note, on top of any other note. Whatever is underneath, such as signing in, appears when it is done.
final class Setup {
    private unowned let m: Model; private var guide = Guide(), timer: Timer?, aside = false, waiting: [() -> Void] = [], done: () -> Void = {}
    private let born = Date()
    init(_ m: Model) { self.m = m; guide.kept = Setup.saved }

    /// True while a step is up, or about to be.
    var active: Bool { guide.step != nil || m.card != nil }
    /// Runs this now, or once the permission steps are over.
    func after(_ go: @escaping () -> Void) { active ? waiting.append(go) : go() }
    /// The microphone goes on by itself only once it is allowed, and not in the middle of the steps.
    var mayListen: Bool { off || (!active && !m.touring && Setup.now().mic == .on) }

    /// eve is on screen. `ready` is false for the first moment, while switches left by an older version are cleared.
    func open(_ ready: Bool, done: @escaping () -> Void) {
        guard !off else { return }; self.done = done
        let g = Setup.now()
        if !ready { if g.mic != .on && !guide.kept.skipped.contains(0) || !guide.kept.plan.isEmpty, guide.kept.seen < Guide.most || !guide.kept.plan.isEmpty { m.card = .init() }; return }
        if guide.step != nil { return }; aside = m.busy
        settle(guide.open(g, Date()), g, tell: false)
        if guide.step != nil { Log.add("set-up shown") } else if g.mic != .on, !aside { m.say("Microphone is off") }
    }
    /// The walk is over and its last button was "Turn on microphone": that is the answer to the first card, so macOS asks straight away.
    func ask() { if guide.step == .mic, !guide.pressed { press() } }
    /// eve has been opened on this Mac before.
    static var used: Bool {
        #if TESTING
        return ProcessInfo.processInfo.environment["JARVIS_TOUR"] == nil
        #else
        return Permissions.store.data(forKey: "setup") != nil
        #endif
    }
    /// From the menu: everything that is missing, even what was skipped.
    func again() { guide.close(); guide.kept.skipped = []; guide.kept.seen = 0; let g = Setup.now(); if guide.due(g).isEmpty { m.say("All set") } else { settle(guide.open(g, Date(), all: true), g) } }
    /// The bar was hidden.
    func close() { timer?.invalidate(); timer = nil; aside = false; guide.close(); keep(); if m.card != nil { m.card = nil } }
    /// The user asked for something. That comes first, and the steps come back after it.
    func stepAside() { guard guide.step != nil else { return }; aside = true; m.card = nil }
    func skip() { let g = Setup.now(); Log.add("set-up step skipped"); settle(guide.skip(g, Date()), g) }
    func press() { let g = Setup.now(); guard let a = guide.press(g, Date()) else { return }; settle(.going, g); act(a) }

    private func tick() {
        let g = Setup.now(), was = guide.step, end = guide.tick(g, Date())
        if m.teach.watching { stepAside() }
        if aside, !m.busy, m.question == nil, m.note == nil, !m.teach.watching { aside = false }
        if was == .mic, g.mic == .on { Setup.fetchVoice() }
        if was == .control, g.control == .on { m.allowed() }
        if was == .sight, guide.pressed, g.sight != .on { Permissions.look { [weak self] in guard let self, self.guide.step == .sight, Permissions.mayReopen else { return }; self.act(.reopen) } }
        settle(end, g)
    }
    private func settle(_ e: Guide.End, _ g: Guide.Grants, tell: Bool = true) {
        keep(); let c = e == .going && !aside ? guide.card(g) : nil; if c != m.card { m.card = c }
        if e == .going { if timer == nil { timer = Timer.scheduledTimer(withTimeInterval: Setup.beat, repeats: true) { [weak self] _ in self?.tick() } }; return }
        let ran = timer != nil; timer?.invalidate(); timer = nil; aside = false
        let w = waiting; waiting = []; w.forEach { $0() }
        if e == .ready { Log.add("set-up finished"); finished() } else if ran || tell { done() }
    }
    /// Just after a restart, whether an AI is signed in isn't known yet. "All set" waits for that, and isn't said if something else is still needed.
    private func finished() {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 3 - Date().timeIntervalSince(born))) { [weak self] in
            guard let self, !self.active else { return }
            if !self.m.needSignIn, self.m.note == nil, self.m.question == nil, !self.m.busy { self.m.tell("All set! Try \(Setup.now().mic == .on ? "saying" : "typing"): open my downloads", detail: "\(MainActor.assumeIsolated { Keys.shared.words }) to turn me on or off. Click my pet for everything else.") }
            self.done()
        }
    }
    /// The Mac's own voice files, fetched while the other steps are done, so they aren't in the way at the end.
    private static func fetchVoice() {
        #if !TESTING
        Task {
            guard SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return }
            let t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            if let r = try? await AssetInventory.assetInstallationRequest(supporting: [t]) { try? await r.downloadAndInstall() }
        }
        #endif
    }

    #if TESTING
    /// Test builds only ever pretend. JARVIS_SETUP="ask,off,off" is the microphone, control and sight.
    static var pretend: Guide.Grants? = ProcessInfo.processInfo.environment["JARVIS_SETUP"].map(read), beat = 0.1, saved = Guide.Kept(plan: ProcessInfo.processInfo.environment["JARVIS_SETUPPIC"] == nil ? [] : [0, 1, 2], at: Date())
    static func read(_ s: String) -> Guide.Grants {
        let w = s.split(separator: ",").map { ["ask": Guide.Switch.ask, "off": .off, "dead": .dead][String($0)] ?? .on }; return .init(mic: w.first ?? .on, control: w.count > 1 ? w[1] : .on, sight: w.count > 2 ? w[2] : .on)
    }
    private var off: Bool { Setup.pretend == nil }
    static func now() -> Guide.Grants { pretend ?? .init() }
    private func keep() { Setup.saved = guide.kept }
    var did: [Guide.Action] = []
    private func act(_ a: Guide.Action) { did.append(a); print("set-up would:", a) }
    #else
    static let beat = 1.0
    private var off: Bool { false }
    static func now() -> Guide.Grants {
        let a = AVCaptureDevice.authorizationStatus(for: .audio)
        return .init(mic: a == .authorized ? .on : a == .notDetermined ? .ask : .off, control: !AXIsProcessTrusted() ? .off : refused() ? .dead : .on, sight: CGPreflightScreenCaptureAccess() ? .on : .off)
    }
    /// macOS says eve may click, yet turns away a harmless question about the Dock.
    private static func refused() -> Bool {
        guard let d = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        let e = AXUIElementCreateApplication(d.processIdentifier); var v: CFTypeRef?; AXUIElementSetMessagingTimeout(e, 0.3)
        return AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &v) == .apiDisabled
    }
    private static var saved: Guide.Kept { UserDefaults.standard.data(forKey: "setup").flatMap { try? JSONDecoder().decode(Guide.Kept.self, from: $0) } ?? .init() }
    private var last: Guide.Kept?
    private func keep() { guard guide.kept != last else { return }; last = guide.kept; if let d = try? JSONEncoder().encode(guide.kept) { UserDefaults.standard.set(d, forKey: "setup") } }
    /// The real thing. It asks and opens the page; the switch itself is only ever turned by the user.
    private func act(_ a: Guide.Action) {
        switch a {
        case .ask(.mic) where Setup.now().mic == .ask: AVCaptureDevice.requestAccess(for: .audio) { _ in }
        case .ask(.mic): Permissions.openPane("Microphone")
        case .ask(.control): Permissions.askedNow(.control); _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary); Permissions.openPane("Accessibility")
        case .ask(.sight): Permissions.askedNow(.sight); _ = CGRequestScreenCaptureAccess(); Permissions.openPane("ScreenCapture")
        case .reopen: UserDefaults.standard.synchronize(); Permissions.reopen()
        case .fix(let s):
            Log.add("set-up fix")
            DispatchQueue.global().async { Permissions.clear(s == .mic ? "Microphone" : s == .control ? "Accessibility" : "ScreenCapture"); DispatchQueue.main.async { self.act(s == .sight ? .reopen : .ask(s)) } }
        }
    }
    #endif
}
