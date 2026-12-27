import SwiftUI

/// Eve's pet: a small ball with eyes that shows what Eve is up to. It can't be clicked, gets out of the mouse's way, and sleeps when nothing happens.
enum Mood: String, CaseIterable { case awake, listening, thinking, working, asking, happy, asleep
    /// What it should look like, from what Eve is doing.
    static func now(busy: Bool, acting: Bool, hearing: Bool, question: Bool, sinceDone: Double, sinceStir: Double) -> Mood {
        if question { return .asking }; if hearing { return .listening }; if busy { return acting ? .working : .thinking }
        if sinceDone < 1.6 { return .happy }; return sinceStir > 25 ? .asleep : .awake
    }
}

final class PetState: ObservableObject {
    @Published var mood = Mood.asleep
    @Published var gaze = CGSize.zero          // where the eyes look, -1 to 1
    @Published var kind = PetHost.kind
    @Published var still = false               // nobody can see it
}

struct PetView: View {
    @ObservedObject var s: PetState
    @Environment(\.accessibilityReduceMotion) private var calm
    /// Pictures a second: lively while Eve is busy, slow when little moves, so that it costs next to nothing.
    static func rate(_ m: Mood) -> Double { switch m { case .asleep: return 3; case .awake: return 15; default: return 30 } }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / PetView.rate(s.mood), paused: calm || s.still)) { c in
            PetArt(kind: s.kind, mood: s.mood, t: calm ? 1.2 : c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
        }
        .environment(\.petGaze, s.gaze).animation(.easeOut(duration: 0.2), value: s.gaze)
        .frame(width: 128, height: 128).scaleEffect(PetHost.size / 128).frame(width: PetHost.size, height: PetHost.size).accessibilityHidden(true)
    }
}

/// The pet's window, and the little there is to its life.
final class PetHost {
    static let size: CGFloat = 118
    static let names = ["Galaxy", "Blaze", "Neon cat", "Space bot", "Phantom", "Baby dragon"]
    /// Which pet, or -1 for none.
    static var kind: Int { get { UserDefaults.standard.object(forKey: "petKind") as? Int ?? 5 } set { UserDefaults.standard.set(newValue, forKey: "petKind") } }
    static var on: Bool { names.indices.contains(kind) }
    private let m: Model, state = PetState(), panel: NSPanel; private var timer: Timer?, was = false, done = Date.distantPast, stir = Date(), target: (at: CGPoint, when: Date)?, moved = Date.distantPast, corner = 0
    init(_ m: Model) {
        self.m = m
        panel = NSPanel(contentRect: .init(x: 0, y: 0, width: PetHost.size, height: PetHost.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .floating; panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        // Not over full-screen apps and games.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone]; panel.contentView = NSHostingView(rootView: PetView(s: state))
    }
    /// Shown while Eve is open.
    func show(_ up: Bool) {
        guard up, PetHost.on else { timer?.invalidate(); timer = nil; panel.orderOut(nil); return }
        if state.kind != PetHost.kind { state.kind = PetHost.kind; done = Date() }        // a new pet says hello
        guard timer == nil else { return }; stir = Date(); corner = 0; if let s = screen { panel.setFrameOrigin(PetHost.spots(s.visibleFrame)[0]) }; panel.orderFrontRegardless()
        let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.live() }; t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common); timer = t
    }
    /// Eve is about to click here: the pet looks at it.
    func look(at p: CGPoint) { target = (p, Date()) }
    private var screen: NSScreen? { m.home() ?? NSScreen.main }
    /// Where it likes to sit: bottom right, then bottom left, then higher up on the right.
    static func spots(_ v: CGRect) -> [CGPoint] { [.init(x: v.maxX - size - 14, y: v.minY + 10), .init(x: v.minX + 14, y: v.minY + 10), .init(x: v.maxX - size - 14, y: v.midY)] }
    /// The nearest spot that the mouse isn't near, or nil to stay.
    static func dodge(_ now: Int, mouse: CGPoint, spots: [CGPoint]) -> Int? {
        func far(_ n: Int) -> CGFloat { hypot(spots[n].x + size / 2 - mouse.x, spots[n].y + size / 2 - mouse.y) }
        guard spots.indices.contains(now), far(now) < 85 else { return nil }
        return spots.indices.filter { $0 != now && far($0) > 200 }.min { hypot(spots[$0].x - spots[now].x, spots[$0].y - spots[now].y) < hypot(spots[$1].x - spots[now].x, spots[$1].y - spots[now].y) }
    }
    static func gaze(from c: CGPoint, to p: CGPoint) -> CGSize { let x = p.x - c.x, y = c.y - p.y, d = max(60, hypot(x, y)); func r(_ v: CGFloat) -> CGFloat { (v / d * 10).rounded() / 10 }; return .init(width: r(x), height: r(y)) }
    private func live() {
        // Behind a full-screen game, or on a dark or locked screen, it costs nothing.
        let dark = m.locked || !panel.occlusionState.contains(.visible); if dark != state.still { state.still = dark }; if dark { return }
        guard let s = screen else { return }; let now = Date(), mouse = NSEvent.mouseLocation, spots = PetHost.spots(s.visibleFrame), busy = m.busy
        if was, !busy, m.question == nil { done = now }; was = busy; if busy || m.hearing || m.question != nil { stir = now }
        let mood = Mood.now(busy: busy, acting: target.map { now.timeIntervalSince($0.when) < 1.5 } ?? false, hearing: m.hearing, question: m.question != nil, sinceDone: now.timeIntervalSince(done), sinceStir: now.timeIntervalSince(stir))
        if mood != state.mood { state.mood = mood }
        if now.timeIntervalSince(moved) > 0.7 {
            if let n = PetHost.dodge(corner, mouse: mouse, spots: spots) { corner = n; moved = now; NSAnimationContext.runAnimationGroup { $0.duration = 0.45; $0.timingFunction = .init(name: .easeInEaseOut); panel.animator().setFrameOrigin(spots[n]) } }
            else if hypot(panel.frame.minX - spots[corner].x, panel.frame.minY - spots[corner].y) > 2 { panel.setFrameOrigin(spots[corner]) }        // the Dock or the screen changed
        }
        guard mood != .asleep else { return }
        let f = panel.frame, to = target.flatMap { now.timeIntervalSince($0.when) < 1.5 ? CGPoint(x: $0.at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.at.y) : nil } ?? mouse, g = PetHost.gaze(from: .init(x: f.midX, y: f.midY), to: to)
        if g != state.gaze { state.gaze = g }
    }
}
