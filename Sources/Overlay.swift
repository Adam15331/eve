import SwiftUI
import AppKit

let noteFont = Font.system(size: 19, weight: .regular)

/// A small black note with white writing.
struct Note<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        content.font(noteFont).foregroundStyle(.white).lineSpacing(5)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.black))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

/// A hand-drawn looking white arrow.
struct Arrow: Shape {
    var from: CGPoint, to: CGPoint
    func path(in _: CGRect) -> Path {
        var p = Path(); let a = atan2(to.y - from.y, to.x - from.x), l = hypot(to.x - from.x, to.y - from.y)
        let mid = CGPoint(x: (from.x + to.x) / 2 + sin(a) * l * 0.04, y: (from.y + to.y) / 2 - cos(a) * l * 0.04)
        p.move(to: from); p.addQuadCurve(to: to, control: mid)
        let e = atan2(to.y - mid.y, to.x - mid.x)
        for d in [2.55, -2.45] { p.move(to: to); p.addLine(to: CGPoint(x: to.x + cos(e + d) * 24, y: to.y + sin(e + d) * 24)) }
        return p
    }
}

struct MarkView: View {
    let at: CGPoint, note: String, size: CGSize
    @State private var box = CGSize(width: 200, height: 46)
    var body: some View {
        let right: CGFloat = at.x < size.width / 2 ? 1 : -1, down: CGFloat = at.y < size.height * 0.62 ? 1 : -1
        let halfW: CGFloat = box.width / 2, halfH: CGFloat = box.height / 2, want: CGFloat = at.x + right * (halfW + 76), most: CGFloat = size.width - halfW - 12
        let c = CGPoint(x: min(max(want, halfW + 12), most), y: at.y + down * (halfH + 66))
        let from = CGPoint(x: c.x - right * (halfW - 14), y: c.y - down * (halfH + 4)), a = atan2(at.y - from.y, at.x - from.x)
        ZStack {
            Arrow(from: from, to: CGPoint(x: at.x - cos(a) * 20, y: at.y - sin(a) * 20)).stroke(.white, style: .init(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.65), radius: 3)
            Note { Text(note).frame(maxWidth: 320, alignment: .leading).fixedSize() }
                .background(GeometryReader { g in Color.clear.onAppear { box = g.size } }).position(c)
        }
    }
}

/// Eve's own pointer: a rounded black arrowhead with a white edge. Its tip is at (20, 20).
struct Pointer: View {
    var body: some View {
        Path { p in p.move(to: .init(x: 21, y: 21)); p.addLine(to: .init(x: 43, y: 30)); p.addLine(to: .init(x: 33.5, y: 33.5)); p.addLine(to: .init(x: 30, y: 43)); p.closeSubpath() }
            .stroke(.white, style: .init(lineWidth: 8, lineCap: .round, lineJoin: .round))
            .overlay(Path { p in p.move(to: .init(x: 21, y: 21)); p.addLine(to: .init(x: 43, y: 30)); p.addLine(to: .init(x: 33.5, y: 33.5)); p.addLine(to: .init(x: 30, y: 43)); p.closeSubpath() }
                .stroke(.black, style: .init(lineWidth: 4.5, lineCap: .round, lineJoin: .round)))
            .overlay(Path { p in p.move(to: .init(x: 21, y: 21)); p.addLine(to: .init(x: 43, y: 30)); p.addLine(to: .init(x: 33.5, y: 33.5)); p.addLine(to: .init(x: 30, y: 43)); p.closeSubpath() }.fill(.black))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1).frame(width: 64, height: 64)
    }
}

/// Draws arrows over everything. Clicks pass straight through, and it never appears in Eve's own screenshots.
final class Overlay {
    private let panel: NSPanel; private var clear: Timer?
    /// The part of the screen the arrow and its note use.
    private(set) var taken: [CGRect] = []
    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.level = .init(NSWindow.Level.statusBar.rawValue - 1); panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
    /// Points at a spot, given in screen points measured from the top left.
    func mark(_ p: CGPoint, _ note: String) {
        let q = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
        guard let f = (NSScreen.screens.first { $0.frame.contains(q) } ?? NSScreen.main)?.frame else { return }
        panel.contentView = NSHostingView(rootView: MarkView(at: .init(x: q.x - f.minX, y: f.maxY - q.y), note: note, size: f.size).ignoresSafeArea())
        taken = [CGRect(x: q.x - 40, y: q.y - 40, width: 80, height: 80), CGRect(x: q.x < f.midX ? q.x - 20 : q.x - 440, y: f.maxY - q.y < f.height * 0.62 ? q.y - 190 : q.y, width: 460, height: 190)]
        panel.setFrame(f, display: true); panel.orderFrontRegardless()
        clear?.invalidate(); clear = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in self?.unmark() }
    }
    func unmark() { taken = []; clear?.invalidate(); panel.orderOut(nil); panel.contentView = nil }
}
