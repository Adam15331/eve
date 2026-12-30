#if TESTING
import SwiftUI

enum PetTests {
    static func run(_ t: (String, Bool) -> Void) {
        func m(_ b: Bool = false, _ a: Bool = false, _ h: Bool = false, _ q: Bool = false, _ d: Double = 99, _ s: Double = 1) -> Mood { Mood.now(busy: b, acting: a, hearing: h, question: q, sinceDone: d, sinceStir: s) }
        t("pet moods", m() == .awake && m(true) == .thinking && m(true, true) == .working && m(false, false, true) == .listening && m(true, true, true, true) == .asking && m(false, false, false, false, 0.5) == .happy && m(false, false, false, false, 99, 60) == .asleep)
        t("ids past 20000", Tools.whole(25_000) == 25_000 && Tools.whole("900000001") == 900_000_001 && Tools.whole("x") == nil && Tools.whole(Double.infinity) == nil && Tools.whole(1e300) == nil)
        let v = CGRect(x: 0, y: 70, width: 1470, height: 860), s = PetHost.spots(v)
        t("pet stays inside", s.allSatisfy { v.contains(CGRect(origin: $0, size: .init(width: PetHost.size, height: PetHost.size))) })
        func c(_ n: Int) -> CGPoint { .init(x: s[n].x + 59, y: s[n].y + 59) }
        t("pet dodges", (0..<3).allSatisfy { n in PetHost.dodge(n, mouse: c(n), spots: s).map { $0 != n } ?? false } && PetHost.dodge(0, mouse: .init(x: 700, y: 500), spots: s) == nil)
        t("the pet talks beside its bubble", { let p = CGRect(origin: PetHost.perch(v), size: .init(width: PetHost.size, height: PetHost.size)), b = NotePanel.spot(.init(width: 300, height: 91), v, beside: true), c = NotePanel.spot(.init(width: 480, height: 300), v, beside: true); return v.contains(p) && v.contains(c) && b.minX == c.minX && b.maxY == c.maxY && b.minX + 22 > p.maxX - 12 && abs(b.maxY - 46 - p.midY) < 4 }())
        t("the mouth stops", PetHost.mouth("Done") < 1.2 && PetHost.mouth(String(repeating: "a ", count: 500)) == 6)
        t("the pet is there over full-screen apps", PetHost.places.contains(.fullScreenAuxiliary) && !PetHost.places.contains(.fullScreenNone) && PetHost.places.contains(.canJoinAllSpaces))
        t("the pet is on unless turned off", UserDefaults.standard.object(forKey: "petKind") != nil || PetHost.on && PetHost.names[PetHost.kind] == "Baby dragon")
        t("a full-screen game is told from one in a window", { let s = CGRect(x: 0, y: 0, width: 1710, height: 1107); return PetHost.fills([.init(x: 0, y: 34, width: 1710, height: 1073)], s) && PetHost.fills([s], s) && !PetHost.fills([.init(x: 0, y: 34, width: 1710, height: 900)], s) && !PetHost.fills([.init(x: 200, y: 100, width: 1280, height: 720)], s) && !PetHost.fills([], s) }())
        t("pet looks", PetHost.gaze(from: .init(x: 1400, y: 100), to: .init(x: 100, y: 100)).width == -1 && PetHost.gaze(from: .zero, to: .init(x: 0, y: 500)).height == -1 && PetHost.gaze(from: .zero, to: .zero) == .zero)
    }
    /// A picture of every mood, without opening a window.
    @MainActor static func picture(_ path: String) {
        let v = VStack(spacing: 0) { ForEach(0..<2, id: \.self) { row in HStack(spacing: 6) { ForEach(Mood.allCases, id: \.self) { k in VStack(spacing: 0) { PetArt(kind: row == 0 ? 4 : 5, mood: k, t: 1.25); Text(k.rawValue).font(.system(size: 11)).foregroundStyle(row == 0 ? .black : .white) }.padding(6) } }.background(row == 0 ? Color(white: 0.93) : Color(red: 0.1, green: 0.13, blue: 0.25)) } }
        let r = ImageRenderer(content: v); r.scale = 2; if let i = r.nsImage, let d = i.tiffRepresentation, let b = NSBitmapImageRep(data: d) { try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
    }
}
#endif
