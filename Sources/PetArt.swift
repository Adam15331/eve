import SwiftUI

/// The six pets, drawn in code so that they stay sharp and every part can move. `t` is the time in seconds.
private struct GazeKey: EnvironmentKey { static let defaultValue: CGSize? = nil }
extension EnvironmentValues { var petGaze: CGSize? { get { self[GazeKey.self] } set { self[GazeKey.self] = newValue } } }
private func w(_ t: Double, _ s: Double, _ p: Double = 0) -> CGFloat { CGFloat(sin(t * s + p)) }
private struct TalkKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var petTalks: Bool { get { self[TalkKey.self] } set { self[TalkKey.self] = newValue } } }
/// Opens and closes while the pet talks.
private struct PetMouth: View { var t: Double
    @Environment(\.petTalks) private var on
    var body: some View { let h: CGFloat = 3 + 8 * abs(w(t, 11)) * (0.55 + 0.45 * abs(w(t, 3.7)))
        if on { Ellipse().fill(Color(red: 0.12, green: 0.02, blue: 0.2)).overlay(alignment: .bottom) { Ellipse().fill(.pink).frame(width: 7, height: h * 0.45) }.clipShape(Ellipse()).frame(width: 12, height: h).offset(x: 3, y: 8) } } }

extension Mood {
    var glow: Color { switch self { case .listening: return .cyan; case .thinking: return Color(red: 0.7, green: 0.35, blue: 1); case .working: return Color(red: 0.2, green: 0.55, blue: 1); case .asking: return .orange; case .happy: return Color(red: 1, green: 0.35, blue: 0.65); case .awake: return .white; case .asleep: return .gray } }
    var pace: Double { switch self { case .asleep: return 0.4; case .awake: return 1; case .happy: return 2.2; case .working: return 2.4; default: return 1.4 } }
    /// Up and down, squash, and tilt.
    func body(_ t: Double) -> (y: CGFloat, squash: CGFloat, tilt: Double) {
        switch self {
        case .happy: let j = abs(sin(t * 6)); return (-15 * j, 1 + 0.13 * (0.35 - j), Double(w(t, 6)) * 12)
        case .working: return (-3 * abs(w(t, 9)), 1 + 0.03 * w(t, 18), 7)
        case .thinking: return (2 * w(t, 2), 1, Double(w(t, 1.5)) * 6)
        case .listening: return (0, 1 + 0.035 * w(t, 8), -5)
        case .asking: return (-1.5 * abs(w(t, 4)), 1, 12 + Double(w(t, 4)) * 3)
        case .asleep: return (4, 1 + 0.045 * w(t, 1.6), 5)
        case .awake: return (2.5 * w(t, 2), 1 + 0.015 * w(t, 2, 1), 0) }
    }
}
private struct PetEyes: View {
    var mood: Mood, t: Double, tint: Color, gap: CGFloat = 8, k: CGFloat = 1
    @Environment(\.petGaze) private var gaze
    var body: some View {
        let blink = t.truncatingRemainder(dividingBy: 2.7) < 0.1 && mood != .asleep && mood != .happy
        let look: CGSize = mood == .awake && gaze != nil ? .init(width: gaze!.width * 5, height: gaze!.height * 4) : mood == .thinking ? .init(width: 5 * w(t, 1.6), height: -4) : mood == .awake ? .init(width: 3.5 * w(t, 0.9), height: 1) : mood == .working ? .init(width: 4 * w(t, 7), height: 3) : .zero
        HStack(spacing: gap * k) { eye(blink, -1); eye(blink, 1) }.offset(look)
    }
    @ViewBuilder func eye(_ b: Bool, _ side: Double) -> some View {
        let z = CGSize(width: mood == .listening ? 10 : 8.5, height: b || mood == .asleep ? 2 : mood == .listening ? 15 + w(t, 8) : mood == .working ? 7 : 12)
        if mood == .happy { Path { p in p.move(to: .init(x: 0, y: 7)); p.addQuadCurve(to: .init(x: 11, y: 7), control: .init(x: 5.5, y: -5)) }.stroke(tint, style: .init(lineWidth: 3, lineCap: .round)).frame(width: 11 * k, height: 8 * k).shadow(color: tint, radius: 4) }
        else { Capsule().fill(LinearGradient(colors: [.white, tint], startPoint: .top, endPoint: .bottom)).frame(width: z.width * k, height: z.height * k).rotationEffect(.degrees(mood == .working ? side * 12 : 0)).shadow(color: tint, radius: 4).shadow(color: tint.opacity(0.7), radius: 8) }
    }
}
/// Each mood is a view of its own with every type written out, because older compilers give up on one long body.
private struct Extras: View {
    var mood: Mood, t: Double
    @ViewBuilder var body: some View {
        switch mood {
        case .asleep: ZStack { ForEach(0..<3, id: \.self) { n in snore(n) } }
        case .asking: ask
        case .happy: ZStack { ForEach(0..<8, id: \.self) { n in spark(n) } }
        case .listening: ZStack { ForEach(0..<2, id: \.self) { n in ripple(n) } }
        case .thinking: ZStack { ForEach(0..<3, id: \.self) { n in dot(n) } }
        case .working: ZStack { ForEach(0..<6, id: \.self) { n in dash(n) } }
        default: EmptyView()
        }
    }
    private func part(_ speed: Double, _ shift: Double) -> CGFloat { let x: Double = t * speed + shift; return CGFloat(x.truncatingRemainder(dividingBy: 1)) }
    private func snore(_ n: Int) -> some View {
        let f: CGFloat = part(0.45, Double(n) / 3), size: CGFloat = 8 + 8 * f, seen: Double = Double(sin(f * .pi)), x: CGFloat = 24 + 16 * f, y: CGFloat = -14 - 30 * f
        return Text("z").font(.system(size: size, weight: .black, design: .rounded)).foregroundStyle(Color.white.opacity(seen)).shadow(color: .black, radius: 1).offset(x: x, y: y)
    }
    private var ask: some View {
        let big: CGFloat = 1 + 0.14 * w(t, 5)
        return Text("?").font(.system(size: 24, weight: .black, design: .rounded)).foregroundStyle(Color.white).shadow(color: .orange, radius: 5).shadow(color: .black, radius: 1).scaleEffect(big).offset(x: 34, y: -32)
    }
    private func spark(_ n: Int) -> some View {
        let f: CGFloat = part(1.1, Double(n) * 0.37), a: Double = Double(n) * Double.pi / 4, far: CGFloat = 24 + 28 * f, x: CGFloat = CGFloat(cos(a)) * far, y: CGFloat = CGFloat(sin(a)) * far - 4
        let tints: [Color] = [.yellow, .pink, .cyan, .white], sign: String = n % 2 == 0 ? "sparkle" : "heart.fill"
        return Image(systemName: sign).font(.system(size: 8)).foregroundStyle(tints[n % 4]).opacity(Double(1 - f)).offset(x: x, y: y)
    }
    private func ripple(_ n: Int) -> some View {
        let f: CGFloat = part(1.1, Double(n) / 2), seen: Double = 0.75 * Double(1 - f), wide: CGFloat = 56 + 42 * f
        return Circle().stroke(Color.cyan.opacity(seen), lineWidth: 2).frame(width: wide)
    }
    private func dot(_ n: Int) -> some View {
        let up: CGFloat = max(0, w(t, 6, Double(-n) * 0.9)), x: CGFloat = CGFloat(n - 1) * 10, y: CGFloat = -46 - 4 * up
        return Circle().fill(Color.white).frame(width: 5.5).shadow(color: .purple, radius: 4).offset(x: x, y: y)
    }
    private func dash(_ n: Int) -> some View {
        let f: CGFloat = part(2, Double(n) * 0.29), seen: Double = Double(1 - f), x: CGFloat = -34 - 18 * f, y: CGFloat = CGFloat(n * 9 - 22)
        return Capsule().fill(Color.cyan.opacity(seen)).frame(width: 9, height: 2).offset(x: x, y: y)
    }
}
private struct Blob: Shape { var t: Double, amp: CGFloat, flame: CGFloat
    func path(in r: CGRect) -> Path { var p = Path(); let c = CGPoint(x: r.midX, y: r.midY), n = 72
        for i in 0...n { let a = Double(i) / Double(n) * 2 * .pi - .pi / 2, up = max(0, -sin(a)); let lick = flame * CGFloat(pow(up, 5)) * (1 + 0.22 * w(t, 7)) + flame * 0.42 * CGFloat(pow(max(0, cos(a + .pi / 2 - 0.75)), 24)) * (1 + 0.5 * w(t, 9, 1)) + flame * 0.42 * CGFloat(pow(max(0, cos(a + .pi / 2 + 0.75)), 24)) * (1 + 0.5 * w(t, 8, 3))
            let q = r.width / 2 + amp * (w(t, 4, a * 3) + w(t, 3, -a * 5) * 0.6) + lick, sway = lick * 0.18 * w(t, 5)
            let pt = CGPoint(x: c.x + CGFloat(cos(a)) * q + sway, y: c.y + CGFloat(sin(a)) * q); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
        p.closeSubpath(); return p } }

private struct Galaxy: View { var mood: Mood, t: Double
    func ring(_ front: Bool) -> some View { Ellipse().trim(from: front ? 0 : 0.5, to: front ? 0.5 : 1).stroke(AngularGradient(colors: [.cyan, .white, .pink, .purple, .cyan], center: .center, angle: .radians(t * 2)), style: .init(lineWidth: 4.5, lineCap: .round)).frame(width: 84, height: 24).shadow(color: mood.glow, radius: 4).rotationEffect(.degrees(-16 + Double(w(t, 1.2)) * 6)) }
    var body: some View { let v = t * mood.pace, on = mood != .asleep
        ZStack { ring(false)
            ZStack { Circle().fill(Color(red: 0.05, green: 0.02, blue: 0.16))
                Circle().fill(AngularGradient(colors: [.purple, .blue, .cyan, .pink, .indigo, .purple], center: .init(x: 0.42, y: 0.55))).rotationEffect(.radians(v)).blur(radius: 7).opacity(on ? 0.95 : 0.4)
                Circle().fill(AngularGradient(colors: [.clear, .pink.opacity(0.8), .clear, .cyan.opacity(0.8), .clear], center: .init(x: 0.6, y: 0.4))).rotationEffect(.radians(-v * 0.7)).blur(radius: 5)
                ForEach(0..<14, id: \.self) { n in
                    let turn: Double = Double(n) * 2.4, far: Double = Double(6 + n * 13 % 21), dx: CGFloat = CGFloat(cos(turn) * far), dy: CGFloat = CGFloat(sin(turn) * far), wide: CGFloat = n % 3 == 0 ? 2 : 1.2
                    Circle().fill(.white).frame(width: wide).opacity(0.5 + 0.5 * Double(w(t, 3, Double(n)))).offset(x: dx, y: dy) }
                Circle().fill(RadialGradient(colors: [.black.opacity(0.65), .clear], center: .center, startRadius: 4, endRadius: 24))
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .clear, .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.6)
                Ellipse().fill(.white.opacity(0.5)).frame(width: 17, height: 7).rotationEffect(.degrees(-32)).offset(x: -13, y: -18).blur(radius: 1.5)
                PetEyes(mood: mood, t: t, tint: on ? .cyan : .gray) }.frame(width: 56, height: 56).clipShape(Circle()).shadow(color: mood.glow.opacity(0.8), radius: 9)
            ring(true) } } }
private struct Blaze: View { var mood: Mood, t: Double
    var body: some View { let v = t * mood.pace, f: CGFloat = mood == .asleep ? 7 : mood == .happy || mood == .working ? 31 : 23
        let hot: [Color] = mood == .asleep ? [.gray, .indigo] : mood == .happy ? [.yellow, .pink, .purple] : mood == .asking ? [.yellow, .orange, .red] : [.white, .cyan, .blue, .purple]
        ZStack { Blob(t: v, amp: 1.6, flame: f * 1.15).fill(LinearGradient(colors: hot.reversed(), startPoint: .top, endPoint: .bottom)).frame(width: 54, height: 54).blur(radius: 7).opacity(0.85)
            Blob(t: v, amp: 1.4, flame: f).fill(LinearGradient(colors: hot.reversed(), startPoint: .top, endPoint: .bottom)).frame(width: 50, height: 50)
            Blob(t: v + 1, amp: 1.2, flame: f * 0.55).fill(LinearGradient(colors: [hot[1].opacity(0.4), hot[0].opacity(0.95)], startPoint: .top, endPoint: .bottom)).frame(width: 39, height: 39).offset(y: 3)
            Circle().fill(RadialGradient(colors: [Color(red: 0.03, green: 0.03, blue: 0.14), Color(red: 0.05, green: 0.05, blue: 0.3)], center: .center, startRadius: 6, endRadius: 20)).frame(width: 36, height: 31).offset(y: 4)
            PetEyes(mood: mood, t: t, tint: mood == .asleep ? .gray : hot[1], gap: 6, k: 0.88).offset(y: 4)
            if mood != .asleep { ForEach(0..<6, id: \.self) { n in let q = CGFloat((t * 0.9 + Double(n) * 0.31).truncatingRemainder(dividingBy: 1)); Circle().fill(hot[1]).frame(width: 3.2 * (1 - q)).offset(x: CGFloat(n * 11 - 27) + 5 * w(t, 4, Double(n)), y: -10 - 38 * q) } }
        }.offset(y: 8) } }
private struct Cat: View { var mood: Mood, t: Double
    func ear(_ s: CGFloat) -> some View { let tw = mood == .listening ? 6 * w(t, 10) : mood == .asleep ? 14 : 2.5 * w(t, 1.3, Double(s)); return Path { p in p.move(to: .init(x: 0, y: 24)); p.addQuadCurve(to: .init(x: 9, y: 0), control: .init(x: 1, y: 8)); p.addQuadCurve(to: .init(x: 24, y: 20), control: .init(x: 19, y: 6)) }.fill(Color(white: 0.07)).overlay(Path { p in p.move(to: .init(x: 0, y: 24)); p.addQuadCurve(to: .init(x: 9, y: 0), control: .init(x: 1, y: 8)); p.addQuadCurve(to: .init(x: 24, y: 20), control: .init(x: 19, y: 6)) }.stroke(neon, style: .init(lineWidth: 2.4, lineCap: .round))).frame(width: 24, height: 24).scaleEffect(x: s, y: 1).rotationEffect(.degrees(Double(s) * Double(tw)), anchor: .bottom).offset(x: 17 * -s, y: -23) }
    var neon: LinearGradient { LinearGradient(colors: mood == .asleep ? [.gray, .indigo] : [.cyan, Color(red: 0.55, green: 0.3, blue: 1), .pink], startPoint: .topLeading, endPoint: .bottomTrailing) }
    var body: some View { ZStack {
            Path { p in let s = 13 * w(t, mood == .happy ? 10 : 2.4); p.move(to: .init(x: 24, y: 58)); p.addCurve(to: .init(x: 54 + s * 0.4, y: 14 + abs(s) * 0.3), control1: .init(x: 58, y: 62), control2: .init(x: 38 + s, y: 28)) }.stroke(neon, style: .init(lineWidth: 6, lineCap: .round)).frame(width: 60, height: 60).offset(x: 22, y: -8).shadow(color: .purple, radius: 5)
            ear(1); ear(-1)
            RoundedRectangle(cornerRadius: 25, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.15), .black], startPoint: .top, endPoint: .bottom)).overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(neon, lineWidth: 2.6)).frame(width: 62, height: 50).shadow(color: mood.glow.opacity(0.75), radius: 9)
            PetEyes(mood: mood, t: t, tint: mood == .asleep ? .gray : .cyan, gap: 11, k: 1.05).offset(y: -2)
            Path { p in p.move(to: .init(x: 0, y: 0)); p.addQuadCurve(to: .init(x: 5, y: 0), control: .init(x: 2.5, y: 4)); p.addQuadCurve(to: .init(x: 10, y: 0), control: .init(x: 7.5, y: 4)) }.stroke(.white, style: .init(lineWidth: 1.8, lineCap: .round)).frame(width: 10, height: 4).offset(y: 12)
            ForEach([-1.0, 1.0], id: \.self) { s in ForEach(0..<2, id: \.self) { n in Capsule().fill(.white.opacity(0.65)).frame(width: 12, height: 1.4).rotationEffect(.degrees(s * (n == 0 ? -9 : 9) + Double(w(t, 3)) * 3)).offset(x: s * 32, y: CGFloat(n * 6) + 7) } }
        }.offset(y: 8) } }
private struct Bot: View { var mood: Mood, t: Double
    func hand(_ s: CGFloat) -> some View { let y: CGFloat = mood == .happy ? -26 + 7 * w(t, 12, Double(s)) : mood == .working ? 14 + 7 * w(t, 16, Double(s) * 1.6) : mood == .thinking && s > 0 ? 4 : 13 + 2 * w(t, 2, Double(s)); return Circle().fill(RadialGradient(colors: [.white, Color(white: 0.62)], center: .init(x: 0.35, y: 0.3), startRadius: 1, endRadius: 11)).frame(width: 14).overlay(Circle().strokeBorder(mood.glow.opacity(0.7), lineWidth: 1)).offset(x: s * (mood == .thinking && s > 0 ? 24 : 40), y: y + (mood == .thinking && s > 0 ? 16 : 0)) }
    var body: some View { ZStack {
            if mood != .asleep { ForEach(0..<3, id: \.self) { n in Ellipse().fill(LinearGradient(colors: [.white, .cyan, .blue.opacity(0)], startPoint: .top, endPoint: .bottom)).frame(width: 17 - CGFloat(n) * 4, height: 24 + 8 * w(t, 22, Double(n)) + (mood == .working ? 8 : 0)).offset(y: 37).blur(radius: 1.6).opacity(0.7) } }
            Capsule().fill(Color(white: 0.6)).frame(width: 3, height: 14).offset(y: -34); Circle().fill(mood.glow).frame(width: 9 + 2 * w(t, 6)).shadow(color: mood.glow, radius: 7).offset(y: -42)
            ForEach([-1.0, 1.0], id: \.self) { s in RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.45)], startPoint: .top, endPoint: .bottom)).frame(width: 9, height: 21).offset(x: s * 34) }
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(LinearGradient(colors: [.white, Color(white: 0.8), Color(white: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 64, height: 54).shadow(color: mood.glow.opacity(0.7), radius: 8)
            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.18), .black], startPoint: .top, endPoint: .bottom)).overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.black.opacity(0.5), lineWidth: 1.5)).frame(width: 52, height: 38)
            Capsule().fill(.white.opacity(0.16)).frame(width: 34, height: 6).rotationEffect(.degrees(-7)).offset(x: -4, y: -13)
            PetEyes(mood: mood, t: t, tint: mood == .asleep ? .gray : mood == .awake ? .cyan : mood.glow, gap: 11)
            hand(-1); hand(1) }.offset(y: -2) } }
private struct Cloak: Shape { var t: Double; func path(in r: CGRect) -> Path { var p = Path(); p.move(to: .init(x: r.midX + 5 * w(t, 2), y: r.minY)); p.addCurve(to: .init(x: r.maxX, y: r.maxY - 12), control1: .init(x: r.maxX - 4, y: r.minY + 4), control2: .init(x: r.maxX, y: r.midY)); let n = 5; for i in 0..<n { let x = r.maxX - r.width * CGFloat(i + 1) / CGFloat(n), y = r.maxY - 10 + 5 * w(t, 5, Double(i)); p.addQuadCurve(to: .init(x: x, y: y), control: .init(x: x + r.width / CGFloat(n) / 2 + 3 * w(t, 4), y: r.maxY + 9 + 5 * w(t, 5, Double(i) * 1.3))) }; p.addCurve(to: .init(x: r.midX + 5 * w(t, 2), y: r.minY), control1: .init(x: r.minX, y: r.midY), control2: .init(x: r.minX + 4, y: r.minY + 4)); return p } }
private struct Phantom: View { var mood: Mood, t: Double
    var body: some View { let v = t * mood.pace, c: Color = mood == .asleep ? .gray : mood == .awake ? Color(red: 0.6, green: 0.3, blue: 1) : mood.glow
        ZStack { Cloak(t: v).fill(c.opacity(0.75)).frame(width: 66, height: 74).blur(radius: 9)
            ForEach(0..<2, id: \.self) { n in Path { p in p.move(to: .init(x: 0, y: 8)); p.addCurve(to: .init(x: 40, y: 8 + 9 * w(v, 5, Double(n))), control1: .init(x: 13, y: 8 + 11 * w(v, 5, 2 + Double(n))), control2: .init(x: 27, y: 8 - 11 * w(v, 5, 1 + Double(n)))) }.stroke(LinearGradient(colors: [c, c.opacity(0.1)], startPoint: .leading, endPoint: .trailing), style: .init(lineWidth: 7, lineCap: .round)).frame(width: 40, height: 16).offset(x: 42, y: 12 + CGFloat(n) * 6) }
            Cloak(t: v).fill(LinearGradient(colors: [Color(white: 0.24), Color(red: 0.07, green: 0.04, blue: 0.14), .black], startPoint: .topLeading, endPoint: .bottom)).overlay(Cloak(t: v).stroke(LinearGradient(colors: [c, c.opacity(0.15)], startPoint: .top, endPoint: .bottom), lineWidth: 1.8)).frame(width: 62, height: 72)
            Ellipse().fill(.black).frame(width: 45, height: 36).offset(y: -5).shadow(color: c.opacity(0.7), radius: 4)
            PetEyes(mood: mood, t: t, tint: c, gap: 8).offset(y: -5)
            Capsule().fill(LinearGradient(colors: [c, c.opacity(0.65)], startPoint: .leading, endPoint: .trailing)).frame(width: 50, height: 9).offset(y: 16) } } }
private struct Dragon: View { var mood: Mood, t: Double
    func wing(_ s: CGFloat) -> some View { let a = mood == .asleep ? 38 : mood == .happy ? 32 * Double(w(t, 16)) : (mood == .working ? 26 : 15) * Double(w(t, mood == .working ? 14 : 4)); return Path { p in p.move(to: .init(x: 0, y: 28)); p.addQuadCurve(to: .init(x: 36, y: 0), control: .init(x: 7, y: 3)); p.addQuadCurve(to: .init(x: 29, y: 17), control: .init(x: 27, y: 8)); p.addQuadCurve(to: .init(x: 20, y: 25), control: .init(x: 21, y: 16)); p.addQuadCurve(to: .init(x: 0, y: 32), control: .init(x: 11, y: 23)) }.fill(LinearGradient(colors: [.pink, .purple, Color(red: 0.25, green: 0.1, blue: 0.6)], startPoint: .topTrailing, endPoint: .bottomLeading)).frame(width: 36, height: 32).rotationEffect(.degrees(-a), anchor: .bottomLeading).offset(x: 38, y: -12).scaleEffect(x: s, y: 1) }
    var body: some View { ZStack { wing(1); wing(-1)
            Path { p in let s = 7 * w(t, 3); p.move(to: .init(x: 0, y: 12)); p.addCurve(to: .init(x: 34, y: 2 + s), control1: .init(x: 14, y: 24), control2: .init(x: 26, y: 18 + s)) }.stroke(LinearGradient(colors: [.purple, .pink], startPoint: .leading, endPoint: .trailing), style: .init(lineWidth: 7, lineCap: .round)).frame(width: 34, height: 20).offset(x: 30, y: 22)
            ForEach([-1.0, 1.0], id: \.self) { s in Path { p in p.move(to: .init(x: 0, y: 17)); p.addQuadCurve(to: .init(x: 14, y: 0), control: .init(x: 1, y: 3)); p.addQuadCurve(to: .init(x: 10, y: 19), control: .init(x: 13, y: 11)) }.fill(LinearGradient(colors: [.white, .orange], startPoint: .top, endPoint: .bottom)).frame(width: 14, height: 19).offset(x: 15, y: -31).scaleEffect(x: s, y: 1) }
            Ellipse().fill(RadialGradient(colors: [Color(red: 0.68, green: 0.42, blue: 1), Color(red: 0.36, green: 0.13, blue: 0.75), Color(red: 0.16, green: 0.05, blue: 0.4)], center: .init(x: 0.36, y: 0.25), startRadius: 2, endRadius: 44)).frame(width: 60, height: 56).shadow(color: mood.glow.opacity(0.75), radius: 9)
            Ellipse().fill(LinearGradient(colors: [.orange.opacity(0.9), .pink.opacity(0.8)], startPoint: .top, endPoint: .bottom)).frame(width: 32, height: 21).offset(y: 16)
            ForEach(0..<2, id: \.self) { n in Capsule().fill(.white.opacity(0.35)).frame(width: 20 - CGFloat(n) * 5, height: 1.6).offset(y: 14 + CGFloat(n) * 5) }
            PetEyes(mood: mood, t: t, tint: mood == .asleep ? .gray : .yellow, gap: 11, k: 1.05).offset(y: -6); PetMouth(t: t)
            if mood == .working || mood == .happy { ForEach(0..<7, id: \.self) { n in let f = CGFloat((t * 2.2 + Double(n) / 7).truncatingRemainder(dividingBy: 1)); Circle().fill([Color.yellow, .orange, .red][min(2, Int(f * 3))].opacity(Double(1 - f))).frame(width: 5 + 11 * f).blur(radius: 1).offset(x: -8 - 34 * f, y: 7 + 4 * w(t, 20, Double(n)) * f) } } }.offset(y: 4) } }

struct PetArt: View { var kind: Int, mood: Mood, t: Double
    var body: some View { let b = mood.body(t)
        ZStack { Ellipse().fill(.black.opacity(0.3)).frame(width: 46 + b.y, height: 8).blur(radius: 3).offset(y: 48)
            Group { switch kind { case 0: Galaxy(mood: mood, t: t); case 1: Blaze(mood: mood, t: t); case 2: Cat(mood: mood, t: t); case 3: Bot(mood: mood, t: t); case 4: Phantom(mood: mood, t: t); default: Dragon(mood: mood, t: t) } }
                .scaleEffect(x: 2 - b.squash, y: b.squash, anchor: .bottom).rotationEffect(.degrees(b.tilt)).offset(y: b.y)
            Extras(mood: mood, t: t) }.frame(width: 128, height: 128) } }
