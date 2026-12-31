import SwiftUI

/// Eve's pet: a small ball with eyes that shows what Eve is up to. A click on it opens Eve's menu, and it can be dragged to another corner. While Eve works it lets clicks through and gets out of the mouse's way. It sleeps when nothing happens.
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
    @Published var talks = false               // its words are in the bubble beside it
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
        .environment(\.petGaze, s.gaze).environment(\.petTalks, s.talks).animation(.easeOut(duration: 0.2), value: s.gaze)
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
    static let places: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    /// Whether one of these windows fills the screen, but for the strip beside the camera.
    static func fills(_ w: [CGRect], _ s: CGRect) -> Bool { w.contains { $0.width >= s.width - 1 && $0.height >= s.height - 40 } }
    /// A full-screen game is in front, where a pet would only be in the way.
    private static func gaming(_ s: NSScreen) -> Bool {
        guard let a = NSWorkspace.shared.frontmostApplication, MainActor.assumeIsolated({ Keys.plays(a) }) else { return false }
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return fills(l.filter { $0[kCGWindowOwnerPID as String] as? pid_t == a.processIdentifier }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }, s.frame)
    }
    private var away = false, lookedAt = Date.distantPast
    private let m: Model, state = PetState(), panel: NSPanel; private var timer: Timer?, was = false, done = Date.distantPast, stir = Date(), target: (at: CGPoint, when: Date)?, speaking = false, quietAt = Date.distantPast, mouthOff = Date.distantPast, moved = Date.distantPast, corner = 0
    init(_ m: Model) {
        self.m = m
        panel = NSPanel(contentRect: .init(x: 0, y: 0, width: PetHost.size, height: PetHost.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .floating; panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        // Over full-screen apps too, like eve's bar. Full-screen games are left alone: see `live`.
        panel.collectionBehavior = PetHost.places; let art = NSHostingView(rootView: PetView(s: state)), box = NSView(frame: .init(x: 0, y: 0, width: PetHost.size, height: PetHost.size)), touch = PetTouch(frame: box.bounds)
        art.frame = box.bounds; box.addSubview(art); box.addSubview(touch); panel.contentView = box
        touch.click = { [weak self] in self?.menu() }
        touch.moved = { [weak self] d in guard let s = self else { return }; s.held = true; s.stir = Date(); let o = s.panel.frame.origin; s.panel.setFrameOrigin(.init(x: o.x + d.x, y: o.y + d.y)) }
        touch.dropped = { [weak self] in self?.drop() }
    }
    /// Shown while Eve is open.
    func show(_ up: Bool) {
        guard up, PetHost.on else { timer?.invalidate(); timer = nil; speaking = false; state.talks = false; panel.orderOut(nil); return }
        if state.kind != PetHost.kind { state.kind = PetHost.kind; done = Date() }        // a new pet says hello
        guard timer == nil else { return }; speaking = false; state.talks = false; stir = Date(); corner = 0; away = false; lookedAt = .distantPast; if let s = screen { panel.setFrameOrigin(PetHost.spots(s.visibleFrame)[0]) }; panel.orderFrontRegardless()
        let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.live() }; t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common); timer = t
    }
    /// Whether a click lands on the pet. Not while Eve works: she may be about to click what is behind it. Only its body counts, not the empty corners of its window.
    static func takes(_ mouse: CGPoint, _ f: CGRect, busy: Bool) -> Bool { !busy && hypot(mouse.x - f.midX, mouse.y - (f.midY - 4)) < 46 }
    private var held = false
    private func menu() { stir = Date(); done = Date(); MainActor.assumeIsolated { EveMenu.open(m) } }        // it hops when it's clicked
    /// Let go after a drag: it settles in the nearest of its places.
    private func drop() {
        held = false; guard let s = screen else { return }; let spots = PetHost.spots(s.visibleFrame), o = panel.frame.origin
        corner = spots.indices.min { hypot(spots[$0].x - o.x, spots[$0].y - o.y) < hypot(spots[$1].x - o.x, spots[$1].y - o.y) } ?? 0; fly(spots[corner], 0.3)
    }
    /// Eve is about to click here: the pet looks at it.
    func look(at p: CGPoint) { target = (p, Date()) }
    /// Eve has something to say: the pet flies to the top left, and the words come out of a bubble beside it. True if it's there to do that.
    func speak(_ words: String?) -> Bool {
        guard let w = words else { if speaking { speaking = false; quietAt = Date(); state.talks = false }; return false }
        guard timer != nil, panel.isVisible, panel.isOnActiveSpace, let s = screen else { speaking = false; state.talks = false; return false }
        mouthOff = Date().addingTimeInterval(PetHost.mouth(w)); if !state.talks { state.talks = true }; stir = Date()
        if !speaking { speaking = true; fly(PetHost.perch(s.visibleFrame), 0.32) }; return true
    }
    /// How long its mouth moves for so many words.
    static func mouth(_ s: String) -> Double { min(6, 0.8 + Double(s.split(separator: " ").count) * 0.16) }
    /// Where it sits while it talks.
    static func perch(_ v: CGRect) -> CGPoint { .init(x: v.minX + 6, y: v.maxY - 163) }
    private func fly(_ p: CGPoint, _ secs: Double) {
        moved = Date(); if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.setFrameOrigin(p); return }
        NSAnimationContext.runAnimationGroup { $0.duration = secs; $0.timingFunction = .init(name: .easeOut); panel.animator().setFrame(.init(origin: p, size: panel.frame.size), display: true) }
    }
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
        if Date().timeIntervalSince(lookedAt) > 1, let s = screen {
            lookedAt = Date(); let g = PetHost.gaming(s); if g != away { away = g; if g { panel.orderOut(nil) } else { panel.orderFrontRegardless() } }
        }
        if away { return }
        // Behind a full-screen game, or on a dark or locked screen, it costs nothing.
        let dark = m.locked || !panel.occlusionState.contains(.visible); if dark != state.still { state.still = dark }; if dark { return }
        guard let s = screen else { return }; let now = Date(), mouse = NSEvent.mouseLocation, spots = PetHost.spots(s.visibleFrame), busy = m.busy
        if was, !busy, m.question == nil { done = now }; was = busy; if busy || m.hearing || m.question != nil { stir = now }
        let hands = busy || m.tools.back != nil, off = !held && !PetHost.takes(mouse, panel.frame, busy: hands); if panel.ignoresMouseEvents != off { panel.ignoresMouseEvents = off }
        if !off { stir = now }; if held { return }
        let mood = Mood.now(busy: busy, acting: target.map { now.timeIntervalSince($0.when) < 1.5 } ?? false, hearing: m.hearing, question: m.question != nil, sinceDone: now.timeIntervalSince(done), sinceStir: now.timeIntervalSince(stir))
        if mood != state.mood { state.mood = mood }
        if state.talks, now > mouthOff { state.talks = false }
        if speaking { let p = PetHost.perch(s.visibleFrame); if now.timeIntervalSince(moved) > 0.7, hypot(panel.frame.minX - p.x, panel.frame.minY - p.y) > 2 { fly(p, 0.32) } }
        else if now.timeIntervalSince(moved) > 0.7, now.timeIntervalSince(quietAt) > 0.6 {
            if hands, let n = PetHost.dodge(corner, mouse: mouse, spots: spots) { corner = n; fly(spots[n], 0.45) }
            else if hypot(panel.frame.minX - spots[corner].x, panel.frame.minY - spots[corner].y) > 2 { fly(spots[corner], 0.45) }        // back from talking, or the Dock or the screen changed
        }
        guard mood != .asleep else { return }
        let f = panel.frame, to = target.flatMap { now.timeIntervalSince($0.when) < 1.5 ? CGPoint(x: $0.at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.at.y) : nil } ?? (state.talks ? CGPoint(x: f.maxX + 200, y: f.midY) : mouse), g = PetHost.gaze(from: .init(x: f.midX, y: f.midY), to: to)
        if g != state.gaze { state.gaze = g }
    }
}
