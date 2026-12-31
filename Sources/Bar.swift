import SwiftUI
import AppKit

/// The little floating ball. It only breathes in place, so nothing can drift out of the bar.
struct Orb: View {
    static let ball: NSImage? = Bundle.main.url(forResource: "Ball", withExtension: "png").flatMap(NSImage.init)
    var level: Float, busy: Bool, hearing = false
    @Environment(\.accessibilityReduceMotion) private var calm
    /// Its size, and the time it turns by. With Reduce Motion it keeps still: its rim and glow still show that eve hears, or is busy.
    static func pose(_ t: Double, level: Float, calm: Bool) -> (size: Double, t: Double) { calm ? (1, 0) : (1 + 0.03 * sin(t * 2) + Double(level) * 0.16, t) }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { c in
            let (k, t) = Orb.pose(c.date.timeIntervalSinceReferenceDate, level: level, calm: calm)
            ZStack {
                if let b = Orb.ball { Image(nsImage: b).resizable().interpolation(.high).rotationEffect(.radians(t * (busy ? 2.4 : 0.35))) } else { Circle().fill(AngularGradient(colors: [.cyan, .blue, .purple, .pink, .cyan], center: .center, angle: .radians(t * (busy ? 3.2 : 0.7)))).blur(radius: 3) }
                Circle().fill(RadialGradient(colors: [.white.opacity(Orb.ball == nil ? 0.95 : 0.28), .white.opacity(0)], center: .init(x: 0.33, y: 0.27), startRadius: 0, endRadius: 17))
                Circle().strokeBorder(.white.opacity(hearing || busy ? 0.95 : 0.55), lineWidth: hearing || busy ? 2.5 : 1)
            }.clipShape(Circle()).frame(width: 44, height: 44).scaleEffect(k).shadow(color: hearing ? .cyan.opacity(0.9) : .purple.opacity(0.5), radius: hearing ? 10 : 8)
        }.frame(width: 54, height: 54)
    }
}

struct Bar: View {
    @ObservedObject var m: Model; var close: () -> Void
    @ObservedObject private var phone = Phone.shared
    @ObservedObject private var keys = Keys.shared
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 8) {
            if m.listening { listening } else { pill }
            PhoneSign()
        }
        .frame(width: 440, alignment: .top).padding(.top, 10).padding(.bottom, 16)
        .contextMenu { choices }
        .onReceive(NotificationCenter.default.publisher(for: .init("JarvisFocus"))) { _ in typing = true }
    }

    /// Eve's menu, for a right-click anywhere on the bar and for its "…".
    @ViewBuilder private var choices: some View {
        Button("New conversation") { m.fresh() }
        Button("Show eve a job…") { m.teach.begin(nil) }
        Divider()
        Toggle("Stage mode: ignore talk around me", isOn: Binding(get: { Stage.on }, set: { Stage.on = $0; m.tell($0 ? "Stage mode is on. I'll only do commands I know, or what starts with \u{201C}Eve\u{201D}." : "Stage mode is off.") }))
        Toggle("Open when my Mac starts", isOn: Binding(get: { AtStart.on }, set: { on in if !AtStart.turn(on) { m.tell("I couldn't change that. Look in System Settings, under Login Items.") } }))
        Toggle("Find pages in my browser history", isOn: Binding(get: { Been.on }, set: { Been.shared.turn($0) }))
        Divider()
        Picker("Pet", selection: Binding(get: { PetHost.kind }, set: { PetHost.kind = $0; m.petTurned() })) { ForEach(PetHost.names.indices, id: \.self) { Text(PetHost.names[$0]).tag($0) }; Divider(); Text("None").tag(-1) }
        Picker("Think with", selection: Binding(get: { AI.now }, set: { m.use($0) })) { Text("Claude").tag(AI.claude); Text("ChatGPT (Codex)").tag(AI.codex) }
        Divider()
        Button("Set up eve…") { m.setup.again() }
        Button("Allow control of the Mac…") { m.need(.control, again: false) }
        Button("Allow seeing the screen…") { m.need(.sight, again: false) }
        Divider()
        PhoneMenu(m: m)
        Divider()
        if Update.able {
            Toggle("Update by itself", isOn: Binding(get: { Update.on }, set: { Update.on = $0 }))
            Button("Check for updates") { Updater.shared.look(byHand: true) }
            Divider()
        }
        Picker("Turn on and off with", selection: $keys.way) {
            Text("Holding Shift").tag(Keys.Way.shift); Text("Holding Control").tag(Keys.Way.control); Text("Holding Option").tag(Keys.Way.option)
            if let o = keys.own { Text(o.name).tag(Keys.Way.custom) }
            Text("No keys").tag(Keys.Way.none)
        }
        Button("Choose your own keys…") { m.pickKeys() }
        Divider()
        Button("Turn off") { close() }
        Button("Quit eve") { NSApp.terminate(nil) }
    }
    /// Not everybody thinks of a right-click.
    private var dots: some View {
        Menu { choices } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).frame(width: 18, height: 28).contentShape(Rectangle()) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Menu").accessibilityLabel("Menu")
    }

    @ViewBuilder private var pill: some View {
        if m.busy, let ask = m.typedAsk {
            VStack(alignment: .leading, spacing: 5) { Text(ask).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(2).padding(.trailing, 10); field }
                .padding(.leading, 15).padding(.trailing, 8).padding(.top, 10).padding(.bottom, 4).frame(width: 320).modifier(Glass(round: 20))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.cyan.opacity(0.85), lineWidth: 1.5)).overlay(alignment: .topLeading) { cross }
        } else { field.padding(.leading, 15).padding(.trailing, 8).frame(width: 240, height: 36).modifier(Glass()).overlay(alignment: .topLeading) { cross } }
    }
    private var cross: some View {
        Button(action: close) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).modifier(Glass()).contentShape(Circle()) }
            .buttonStyle(.plain).help("Hide").accessibilityLabel("Hide").offset(x: -4, y: -5).opacity(m.near ? 1 : 0).allowsHitTesting(m.near).animation(.easeOut(duration: 0.15), value: m.near)
    }
    private var field: some View {
        HStack(spacing: 8) {
            TextField("", text: $m.text).textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).focused($typing).onSubmit { m.submit(m.text) }.accessibilityLabel("Tell eve what to do")
                .overlay(alignment: .leading) { if m.text.isEmpty { Text(m.busy ? m.step : m.hint ?? "Control computer").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1).allowsHitTesting(false) } }
            if m.busy { stop("Stop eve", close) } else { dots.padding(.trailing, -4) }
            Button { m.voice.toggle() } label: { Image(systemName: "microphone").font(.system(size: 14, weight: .medium)).foregroundStyle(.white).frame(width: 26, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Talk").accessibilityLabel("Talk")
        }
    }
    private var listening: some View {
        VStack(spacing: -4) {
            Orb(level: m.level, busy: m.busy, hearing: m.hearing)
            HStack(spacing: 7) {
                Text(m.busy ? m.step : m.hint ?? "Listening").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1).frame(maxWidth: 230).fixedSize().contentTransition(.opacity).animation(.easeInOut(duration: 0.2), value: m.busy)
                if !m.busy { dots }
                stop("Stop eve", close)        // off completely: the job, the microphone and the bar, until it is opened again
            }.padding(.leading, 12).padding(.trailing, 6).frame(height: 28).modifier(Glass()).overlay(alignment: .topLeading) { cross }
        }
    }
    private func stop(_ name: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { ZStack { Circle().fill(.white); RoundedRectangle(cornerRadius: 1.5).fill(.black.opacity(0.75)).frame(width: 6.5, height: 6.5) }.frame(width: 16, height: 16).padding(2).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// See-through glass with a dark sheet over it, so that white text reads well even on a white page: glass alone went pale there. The thin light edge shows where the bar is on a black one.
struct Glass: ViewModifier {
    var round: CGFloat = 100
    static let dark = 0.62
    func body(content: Content) -> some View {
        let s = RoundedRectangle(cornerRadius: round, style: .continuous)
        content.shadow(color: .black.opacity(0.35), radius: 1.5).background(s.fill(.black.opacity(Glass.dark)).overlay(s.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))).glassEffect(.regular.tint(.black.opacity(0.5)), in: s)
    }
}
