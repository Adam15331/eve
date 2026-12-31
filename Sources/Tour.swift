import SwiftUI
import AppKit

/// The walk through eve for somebody who has just installed it: eight screens, one idea each, with the pet showing what it means. It comes once, before the microphone is asked for, and is in the menu after that.
struct TourLook {
    static let size = CGSize(width: 760, height: 480), pink = Color(red: 0.93, green: 0.13, blue: 0.72), warm = Color(red: 0.97, green: 0.56, blue: 0.33), soft = Color.white.opacity(0.68)
}
struct TourChip: View { var s: String; var body: some View { Text("\u{201C}\(s)\u{201D}").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(.white.opacity(0.1)).overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))) } }
struct TourKey: View { var s: String, wide: CGFloat = 64, sign: String? = nil, down = false
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LinearGradient(colors: [.white.opacity(down ? 0.98 : 0.24), .white.opacity(down ? 0.84 : 0.13)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1)).shadow(color: down ? TourLook.pink.opacity(0.75) : .black.opacity(0.4), radius: down ? 22 : 5, y: down ? 0 : 3)
            VStack(alignment: .leading, spacing: 3) { if let sign { Text(sign).font(.system(size: 19, weight: .medium)) }; Text(s).font(.system(size: 14, weight: .semibold)) }.foregroundStyle(down ? .black : .white).padding(10)
        }.frame(width: wide, height: 62)
    }
}
/// eve's bar while it listens, as it looks at the top of the screen.
struct TourBar: View { var words = "Listening", ball: NSImage?
    var body: some View { VStack(spacing: -4) {
        ZStack { if let ball { Image(nsImage: ball).resizable().interpolation(.high) }; Circle().strokeBorder(.white.opacity(0.95), lineWidth: 2.5) }.clipShape(Circle()).frame(width: 46, height: 46).shadow(color: .cyan.opacity(0.9), radius: 10)
        HStack(spacing: 7) { Text(words).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white); ZStack { Circle().fill(.white); RoundedRectangle(cornerRadius: 1.5).fill(.black.opacity(0.75)).frame(width: 6.5, height: 6.5) }.frame(width: 16, height: 16) }.padding(.leading, 13).padding(.trailing, 7).frame(height: 29).background(Capsule().fill(.black.opacity(0.75)).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.7)))
    } }
}
struct TourBubble: View { var s: String
    var body: some View { Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 15).padding(.vertical, 11).background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.black).overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))) }
}
/// `t`: one moment, for a picture. Without it the pet moves, unless the Mac is set to show less motion.
struct TourPet: View { var kind: Int, mood: Mood, t: Double?, k: CGFloat = 1.35
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm || t != nil)) { c in
            PetArt(kind: kind, mood: mood, t: t ?? (calm ? 1.25 : c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)))
        }.scaleEffect(k).frame(width: 128 * k, height: 128 * k).accessibilityHidden(true)
    }
}
struct TourPress: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.contentShape(Rectangle()).opacity(c.isPressed ? 0.7 : 1).scaleEffect(c.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed) } }
struct TourLine: View { var sign: String, name: String, words: String
    var body: some View { HStack(alignment: .top, spacing: 13) {
        Image(systemName: sign).font(.system(size: 16, weight: .semibold)).foregroundStyle(TourLook.warm).frame(width: 24, height: 21)
        VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white); Text(words).font(.system(size: 14)).foregroundStyle(TourLook.soft).fixedSize(horizontal: false, vertical: true) }
    } }
}

struct TourView: View {
    static let pages = 8
    var page: Int, pet: Int, t: Double?, ball: NSImage?, hears = false, way = Keys.Way.shift, keys = "Hold Shift", pick: (Int) -> Void = { _ in }, go: () -> Void = {}, back: () -> Void = {}, skip: () -> Void = {}
    private var held: Bool { way == .shift || way == .control || way == .option }
    /// The way to turn eve on, in the middle of a sentence.
    private var small: String { keys.prefix(1).lowercased() + keys.dropFirst() }
    private var title: String { ["Hi, I'm eve.", "\(keys) to turn me on", "Just say it", "I use an AI for bigger jobs", "You're in charge", "Click me for the menu", "A few more things I can do", "Ready? Let's talk."][page] }
    private var words: String { [
        "Say what you want, and I do it on your Mac. Here's how I work. It takes a minute.",
        (held ? "Hold it for about a second, by itself. " : "") + "Do it again to turn me off. I only listen while my bar is showing.",
        "Use your own words. These quick ones happen on your Mac straight away:",
        "Claude or ChatGPT helps me with jobs that take a few steps. You need one of them, signed in with your own plan.",
        "",
        "My settings are in there. I sit in the corner of your screen, and you can drag me to another one. Choose who I am:",
        "",
        hears ? "Try saying:" : "Turn on the microphone, then try saying:"][page] }
    private var next: String { page == 0 ? "Show me" : page == TourView.pages - 1 ? (hears ? "Done" : "Turn on microphone") : "Next" }

    var body: some View {
        HStack(spacing: 0) {
            scene.id(page).transition(.opacity).frame(width: 288).frame(maxHeight: .infinity).background(stage)
            VStack(alignment: .leading, spacing: 0) {
                HStack { Spacer(); if page < TourView.pages - 1 { Button(action: skip) { Text("Skip").font(.system(size: 13, weight: .medium)).foregroundStyle(TourLook.soft) }.buttonStyle(TourPress()) } }.frame(height: 18)
                Spacer(minLength: 0)
                Text(title).font(.system(size: page == 0 ? 42 : 29, weight: .bold, design: .rounded)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                if !words.isEmpty { Text(words).font(.system(size: 16)).lineSpacing(3).foregroundStyle(TourLook.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 10) }
                more.padding(.top, words.isEmpty ? 20 : 18)
                Spacer(minLength: 0)
                foot
            }.padding(.horizontal, 34).padding(.vertical, 24)
        }
        .frame(width: TourLook.size.width, height: TourLook.size.height)
        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.05, blue: 0.08), Color(red: 0.12, green: 0.075, blue: 0.19)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
    }
    private var stage: some View { ZStack { Color.black.opacity(0.28); RadialGradient(colors: [TourLook.pink.opacity(0.42), Color(red: 0.4, green: 0.15, blue: 0.8).opacity(0.2), .clear], center: .init(x: 0.5, y: 0.56), startRadius: 6, endRadius: 200) } }
    private var foot: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) { ForEach(0..<TourView.pages, id: \.self) { n in Capsule().fill(.white.opacity(n == page ? 0.95 : 0.22)).frame(width: n == page ? 18 : 6, height: 6) } }.accessibilityLabel("Step \(page + 1) of \(TourView.pages)")
            Spacer()
            if page > 0 { Button(action: back) { Text("Back").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 34) }.buttonStyle(TourPress()) }
            Button(action: go) { Text(next).font(.system(size: 14, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 20).frame(height: 34).background(Capsule().fill(.white)) }.buttonStyle(TourPress())
        }
    }
    @ViewBuilder private var scene: some View {
        switch page {
        case 0: VStack(spacing: 2) { TourBubble(s: "Hello!"); TourPet(kind: pet, mood: .happy, t: t, k: 1.75) }
        case 1: VStack(spacing: 40) { TourBar(ball: ball); key }
        case 2: VStack(spacing: 14) { TourBar(words: "Open my downloads", ball: ball); TourPet(kind: pet, mood: .listening, t: t, k: 1.5) }
        case 3: VStack(spacing: 6) { TourBubble(s: "On it."); TourPet(kind: pet, mood: .working, t: t, k: 1.6) }
        case 4: VStack(spacing: 26) { HStack(spacing: 12) { TourKey(s: "esc", down: true); TourKey(s: "esc", down: true) }; TourPet(kind: pet, mood: .asking, t: t, k: 1.45) }
        case 5: ZStack(alignment: .topLeading) { TourPet(kind: pet, mood: .awake, t: t, k: 1.45).offset(x: -34, y: 96); menu.offset(x: 74, y: 0) }.frame(width: 250, height: 290)
        case 6: VStack(spacing: 6) { TourBubble(s: "Teach me!"); TourPet(kind: pet, mood: .thinking, t: t, k: 1.6) }
        default: VStack(spacing: 2) { TourBubble(s: "I'm all ears."); TourPet(kind: pet, mood: .listening, t: t, k: 1.75) }
        }
    }
    @ViewBuilder private var key: some View {
        switch way {
        case .shift: TourKey(s: "shift", wide: 138, sign: "\u{21E7}", down: true)
        case .control: TourKey(s: "control", wide: 84, sign: "\u{2303}", down: true)
        case .option: TourKey(s: "option", wide: 84, sign: "\u{2325}", down: true)
        case .custom: TourKey(s: keys.replacingOccurrences(of: "Press ", with: ""), wide: 190, down: true)
        case .none: EmptyView()
        }
    }
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) { ForEach(["Show eve a job\u{2026}", "Pet", "Think with", "Stage mode", "Check for updates"], id: \.self) { s in HStack { Text(s); Spacer(); if s == "Pet" || s == "Think with" { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).opacity(0.6) } }.font(.system(size: 13)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: 25).background(RoundedRectangle(cornerRadius: 5).fill(s == "Pet" ? Color.accentColor : .clear)) } }
            .padding(5).frame(width: 156).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(white: 0.16)).overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.7)).shadow(color: .black.opacity(0.5), radius: 12, y: 5))
    }
    @ViewBuilder private var more: some View {
        switch page {
        case 2: VStack(alignment: .leading, spacing: 9) { ForEach(["Open my downloads", "Set a timer for ten minutes", "Turn on dark mode", "What's 18 percent of 2,450?"], id: \.self) { TourChip(s: $0) } }
        case 3: VStack(alignment: .leading, spacing: 9) {
            ForEach(["Find my essay and make it a PDF", "Open Watch Later, play the volcano one"], id: \.self) { TourChip(s: $0) }
            Text("For these, your words and what's on your screen go to the AI you chose.").font(.system(size: 13)).foregroundStyle(TourLook.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
        case 4: VStack(alignment: .leading, spacing: 17) {
            TourLine(sign: "stop.fill", name: "Stop me any time", words: way == .none ? "Press Esc twice." : "Press Esc twice, or \(small).")
            TourLine(sign: "hand.raised.fill", name: "I ask first", words: "Before I spend money or delete something for good. Still keep an eye on me: I can get things wrong.")
            TourLine(sign: "arrow.uturn.backward", name: "Correct me", words: "If I mishear, say \u{201C}No, I said Bali\u{201D}.") }
        case 5: HStack(spacing: 2) { ForEach(PetHost.names.indices, id: \.self) { n in Button { pick(n) } label: { VStack(spacing: 3) { PetArt(kind: n, mood: .awake, t: 1.25).scaleEffect(0.42).frame(width: 60, height: 56); Text(PetHost.names[n]).font(.system(size: 9.5, weight: .medium)).foregroundStyle(n == pet ? .white : TourLook.soft).lineLimit(1).fixedSize() }.frame(width: 66, height: 80).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(n == pet ? 0.14 : 0)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(n == pet ? 0.5 : 0), lineWidth: 1.5))) }.buttonStyle(TourPress()) } }.padding(.horizontal, -6)
        case 6: VStack(alignment: .leading, spacing: 15) {
            TourLine(sign: "graduationcap.fill", name: "Learn a job", words: "Say \u{201C}watch me\u{201D}, do it once, and say \u{201C}done\u{201D}.")
            TourLine(sign: "music.note", name: "Play your music", words: "\u{201C}Play Hello by Adele.\u{201D}")
            TourLine(sign: "person.2.wave.2.fill", name: "Ignore other people", words: "Turn on Stage mode in my menu.")
            TourLine(sign: "power", name: "Be there from the start", words: "Tick \u{201C}Open when my Mac starts\u{201D} in my menu.") }
        case 7: VStack(alignment: .leading, spacing: 14) { TourChip(s: "Open my downloads"); Text("Your voice is turned into words on your Mac. The sound is never sent anywhere.").font(.system(size: 13)).foregroundStyle(TourLook.soft).fixedSize(horizontal: false, vertical: true) }
        default: EmptyView()
        }
    }
}


final class TourState: ObservableObject { @Published var page = 0; @Published var pet = PetHost.on ? PetHost.kind : 5; @Published var hears = false }
struct TourLive: View {
    @ObservedObject var s: TourState; @ObservedObject var k = Keys.shared; unowned let tour: Tour
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TourView(page: s.page, pet: s.pet, t: nil, ball: Orb.ball, hears: s.hears, way: k.way, keys: k.words, pick: tour.pick, go: tour.next, back: tour.back, skip: tour.skip).animation(calm ? nil : .easeOut(duration: 0.2), value: s.page)
    }
}
/// Return and the right arrow go on, the left arrow goes back. Esc does nothing here: one of the screens says to press it.
final class TourPanel: NSPanel {
    var next: () -> Void = {}, back: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func keyDown(with e: NSEvent) { if e.isARepeat { return }; switch e.keyCode { case 36, 76, 124: next(); case 123: back(); default: break } }
}
/// The window the walk is in, and where the user got to.
@MainActor final class Tour {
    static let shared = Tour(), done = TourView.pages
    /// Where to begin: where it was left, or at the start on a Mac that is new to eve. Whoever had eve before this came has no use for it.
    static func start(kept: Int?, used: Bool) -> Int { kept.map { min(max(0, $0), done) } ?? (used ? done : 0) }
    let state = TourState(); private(set) var panel: TourPanel?, first = false
    private var m: Model?, wake: () -> Void = {}, over: (Bool) -> Void = { _ in }
    private var kept: Int { get { Permissions.store.object(forKey: "tour") as? Int ?? Tour.done } set { Permissions.store.set(newValue, forKey: "tour") } }
    /// `wake` shows eve if it was turned off meanwhile. `over` comes after the last screen: true if the microphone is to be asked for now.
    func begin(_ m: Model, used: Bool, wake: @escaping () -> Void, over: @escaping (Bool) -> Void) {
        self.m = m; self.wake = wake; self.over = over; kept = Tour.start(kept: Permissions.store.object(forKey: "tour") as? Int, used: used); m.touring = kept < Tour.done
    }
    /// eve was opened. True while the walk isn't over: nothing else is asked for until then.
    func opened() -> Bool { guard kept < Tour.done else { return false }; first = true; show(kept); return true }
    /// From the menu, for whoever skipped it or wants to see it again.
    func again() { guard panel == nil else { return front() }; first = false; show(0) }
    /// eve was turned off. On the screen about turning it on and off the walk stays, since that is what the user is trying.
    func closed() { if state.page != 1 { close() } }
    func pick(_ n: Int) { state.pet = n; if let m { EveMenu.pick(n, m) } }
    func next() { wake(); if state.page == TourView.pages - 1 { end(!state.hears) } else { turn(state.page + 1) } }
    func back() { if state.page > 0 { turn(state.page - 1) } }
    func skip() { wake(); end(false) }
    /// The user asked for something instead: they know how.
    func leave() { if panel != nil || m?.touring == true { finish() } }
    private func turn(_ n: Int) { state.page = n; if first { kept = n } }
    private func finish() { close(); if first { kept = Tour.done }; m?.touring = false; m?.changed() }
    private func end(_ mic: Bool) { let f = first; Log.add(state.page == TourView.pages - 1 ? "walk finished" : "walk skipped"); finish(); if f || mic { over(mic) } }
    private func close() { panel?.orderOut(nil); panel?.contentView = nil; panel = nil }
    private func front() { panel?.orderFrontRegardless(); panel?.makeKey() }
    private func show(_ n: Int) {
        state.hears = Setup.now().mic == .on; state.pet = PetHost.on ? PetHost.kind : 5; if panel != nil { return front() }
        state.page = n; let z = TourLook.size, p = TourPanel(contentRect: .init(origin: .zero, size: z), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .floating; p.hidesOnDeactivate = false; p.isMovableByWindowBackground = true; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; p.title = "How eve works"; p.next = { [weak self] in self?.next() }; p.back = { [weak self] in self?.back() }
        let v = ClickHost(rootView: TourLive(s: state, tour: self)); v.sizingOptions = []; v.frame = .init(origin: .zero, size: z); p.contentView = v
        if let s = (m?.home() ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame { p.setFrameOrigin(Tour.spot(s)) }
        panel = p; front(); Log.add("walk shown")
    }
    /// The middle of the screen, but clear of the bar at the top.
    static func spot(_ s: CGRect) -> CGPoint { let z = TourLook.size; return .init(x: (s.midX - z.width / 2).rounded(), y: max(s.minY, min(s.midY - z.height / 2, s.maxY - 78 - z.height)).rounded()) }
}
