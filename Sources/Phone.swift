import AppKit
import Carbon.HIToolbox
import CoreImage
import SwiftUI

/// Whether a click came from this Mac's own mouse. Clicks made by Eve or by any other program carry a mark or a sender.
enum OwnMouse {
    static func real(mark: Int64, sender: Int64) -> Bool { mark == 0 && sender == 0 }
    static func real(_ e: NSEvent?) -> Bool {
        guard let e, [.leftMouseDown, .leftMouseUp].contains(e.type), let c = e.cgEvent else { return false }
        return real(mark: c.getIntegerValueField(.eventSourceUserData), sender: c.getIntegerValueField(.eventSourceUnixProcessID))
    }
    /// A menu has no click of its own to look at. So: something was really pressed just now, it wasn't by a program, and Eve isn't doing anything itself.
    static func menu() -> Bool {
        if let c = NSApp?.currentEvent?.cgEvent, !real(mark: c.getIntegerValueField(.eventSourceUserData), sender: c.getIntegerValueField(.eventSourceUnixProcessID)) { return false }
        let last = [CGEventType.leftMouseUp, .rightMouseUp, .leftMouseDown, .keyDown].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 99
        return last < 2 && Pulse.tool == nil
    }
}

/// Phone control: a page on the user's own phone, on the same Wi-Fi, that shows this Mac and passes on what the user says.
/// Off until the user turns it on from the bar's menu. No tool, no spoken words and nothing on the screen can turn it on.
final class Phone: ObservableObject {
    static let shared = Phone()
    enum Show: Equatable { case starting, code(NSImage, String, String), old, ask(String), done }
    @Published private(set) var on = false
    @Published private(set) var inside = false
    @Published fileprivate(set) var show = Show.starting
    static let longest = 7200.0, unusedFor = 600.0
    private weak var m: Model?
    private var server: PhoneServer?, turn = 0, since = 0.0, clock: Timer?, seen: [(NotificationCenter, NSObjectProtocol)] = [], spot: PhoneNet.Spot?, codeEnd = 0.0, address = "", check = "", window: PhoneWindow?
    private let eye = DispatchQueue(label: "phone picture", qos: .userInitiated)
    private static var time: Double { ProcessInfo.processInfo.systemUptime }

    static var screenLocked: Bool { let s = CGSessionCopyCurrentDictionary() as? [String: Any]; return s == nil || s?["CGSSessionScreenIsLocked"] as? Bool == true || s?["kCGSSessionOnConsoleKey"] as? Bool == false }

    /// From the menu only.
    func choose(_ m: Model) {
        if on { off(); m.say("Phone is off"); return }
        guard OwnMouse.menu() else { m.say("Try again in a moment"); return }
        start(m)
    }
    private func start(_ m: Model) {
        guard !on, !m.locked, !Phone.screenLocked else { return }
        guard let n = PhoneNet.spot() else { m.tell("Connect to Wi-Fi first."); return }
        begin(m, n, home: Brain.home, window: true)
    }
    private func begin(_ m: Model, _ n: PhoneNet.Spot, home: URL, window w: Bool) {
        self.m = m; on = true; inside = false; spot = n; since = Phone.time; turn += 1; let mine = turn; show = .starting; Log.add("phone on")
        if w { window = PhoneWindow(self) }
        watch()
        DispatchQueue.global(qos: .userInitiated).async {
            let k = PhoneKey.get(home, n.address)
            DispatchQueue.main.async {
                guard self.turn == mine, self.on else { return }; guard let k else { return self.off("Phone control didn't start. Try again.") }
                self.check = k.print; let s = PhoneServer(n); self.server = s
                s.lost = { DispatchQueue.main.async { if self.turn == mine { self.off("Your Wi-Fi changed, so I turned phone control off.") } } }
                s.start(k.id) { port in        // on the server's own queue
                    guard let port else { return DispatchQueue.main.async { if self.turn == mine { self.off("Phone control didn't start. Try again.") } } }
                    let d = PhoneDoor(host: "\(n.address):\(port)", desk: self.desk(mine)); s.door = d
                    d.knock = { x in DispatchQueue.main.async { if self.turn == mine { self.show = .ask(x); if let w = self.window { w.asked(); NSSound(named: "Tink")?.play() } } } }
                    d.welcome = { DispatchQueue.main.async { if self.turn == mine { self.inside = true; self.show = .done; self.window?.close(); self.window = nil; self.m?.say("Phone connected") } } }
                    d.shut = { y in s.stop(); DispatchQueue.main.async { if self.turn == mine {
                        switch y { case .tries: self.off("Something kept trying to get in, so I turned phone control off."); case .refused: self.off(); self.m?.say("Phone is off"); case .unused: self.off(); self.m?.say("Phone is off") } } } }
                    DispatchQueue.main.async { if self.turn == mine { self.address = "https://\(n.address):\(port)"; self.renew() } }
                }
            }
        }
    }
    /// A fresh code, good for two minutes and one phone.
    func renew() {
        guard let s = server, on, !inside else { return }; let mine = turn
        s.q.async { [weak self] in
            guard let c = s.door?.code() else { return }
            DispatchQueue.main.async { if let self, self.turn == mine {
                #if TESTING
                self.lastCode = c
                #endif
                self.codeEnd = Phone.time + PhoneDoor.codeLife; self.show = Phone.qr(self.address + "/#" + c).map { .code($0, self.address, self.check) } ?? .old; self.window?.fit() } }
        }
    }
    /// The Mac's Yes or No. Only called with the click itself.
    fileprivate func decide(_ yes: Bool, _ e: NSEvent) { if yes, !OwnMouse.real(e) { return }; settle(yes) }
    private func settle(_ yes: Bool) { guard on, case .ask = show else { return }; let s = server; s?.q.async { s?.door?.decide(yes) } }

    /// Safe to call at any time. Everything the phone had stops working at once.
    func off(_ why: String? = nil) {
        guard on else { return }; on = false; inside = false; turn += 1; server?.stop(); server = nil; clock?.invalidate(); clock = nil; address = ""; check = ""; show = .done
        for (c, o) in seen { c.removeObserver(o) }; seen = []; window?.close(); window = nil; Log.add("phone off")
        #if TESTING
        lastCode = ""
        #endif
        if let why { m?.tell(why) }
    }

    private func watch() {
        let w = NSWorkspace.shared.notificationCenter
        func add(_ c: NotificationCenter, _ n: Notification.Name) { seen.append((c, c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.off() })) }
        add(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")); add(w, NSWorkspace.willSleepNotification);
        add(w, NSWorkspace.sessionDidResignActiveNotification); add(NotificationCenter.default, NSApplication.willTerminateNotification)
        clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }; RunLoop.main.add(clock!, forMode: .common)
    }
    private func tick() {
        guard on else { return }; let t = Phone.time - since
        if m == nil || m?.locked == true || Phone.screenLocked { return off() }
        if t > Phone.longest { return off("Phone control was on for 2 hours, so I turned it off.") }
        if !inside, t > Phone.unusedFor { return off() }
        #if TESTING
        if spot?.address == "127.0.0.1" { return ticked() }
        #endif
        if PhoneNet.all().contains(where: { $0.address == spot?.address && $0.mask == spot?.mask }) == false { return off("Your Wi-Fi changed, so I turned phone control off.") }
        ticked()
    }
    private func ticked() {
        if case .code = show, Phone.time > codeEnd { show = .old; window?.fit() }
        let s = server; s?.q.async { s?.door?.tick() }
    }

    // MARK: What the phone may do
    /// Four things, each checked again here on the main thread: still on, the same session, and the screen unlocked.
    private func desk(_ mine: Int) -> PhoneDoor.Desk {
        Phone.desk(gate: { guard self.on, self.inside, self.turn == mine, let m = self.m else { return nil }; if m.locked || Phone.screenLocked { self.off(); return nil }; return m }, back: { self.back($0) }, eye: eye)
    }
    /// `gate` gives the model only while the phone may use it. `closed` is asked when it may not: true means eve is only closed.
    static func desk(gate: @escaping () -> Model?, back: @escaping (@escaping () -> Void) -> Void, eye: DispatchQueue, closed: @escaping () -> Bool = { false }) -> PhoneDoor.Desk {
        func main(_ no: @escaping () -> Void, _ f: @escaping (Model) -> Void) { DispatchQueue.main.async { if let m = gate() { f(m) } else { back(no) } } }
        return .init(
            state: { done in main({ DispatchQueue.main.async { let c = closed(); back { done(c ? ["closed": true] : nil) } } }) { m in
                var o: [String: Any] = ["busy": m.busy, "step": String((m.busy || m.question != nil ? m.step : m.hint ?? "").prefix(200)), "note": String((m.note ?? "").prefix(6000))]
                if let q = m.question { o["ask"] = ["id": m.questionID, "text": String(q.prefix(2000))] }
                back { done(o) }
            } },
            ask: { s, done in main({ done(false) }) { m in Log.add("asked by phone"); if Model.stops(s) { m.stop() } else if m.teach.own(s) { return back { done(false) } } else { m.submit(s) }; back { done(true) } } },
            answer: { id, yes, done in main({ done(false) }) { m in
                guard m.question != nil, !m.questionID.isEmpty, m.questionID == id else { return back { done(false) } }        // a late tap can't answer another question
                Log.add("answered by phone"); m.decide(yes); back { done(true) }
            } },
            stop: { done in main({ done() }) { m in Log.add("stopped by phone"); m.stop(); back(done) } },
            picture: { was, done in main({ done(.hidden) }) { m in let live = m.tools.screen.live; eye.async { let s = Phone.shot(live, was); back { done(s) } } } })
    }
    private func back(_ f: @escaping () -> Void) { if let s = server { s.q.async(execute: f) } }

    /// Nothing is shown while a password is being typed or the screen is locked.
    private static var secret: Bool { IsSecureEventInputEnabled() || screenLocked || AX.focused().map(AX.isSecure) == true }
    private static func shot(_ live: Live, _ was: Int) -> PhoneDoor.Shot {
        #if TESTING
        if let f = shared.fakeShot { return f(was) }
        #endif
        guard !secret else { return .hidden }; let id = Screen.home()
        guard let at = live.drawn(id), let i = live.picture(id) else { return .hidden }
        let no = Int(at.timeIntervalSince1970 * 1000); if no == was { return .same }
        guard let d = small(i), !secret else { return .hidden }; return .new(d, no)
    }
    static func small(_ i: CGImage, side: CGFloat = 1000) -> Data? {
        let k = min(1, side / CGFloat(max(i.width, i.height, 1))), w = max(1, Int(CGFloat(i.width) * k)), h = max(1, Int(CGFloat(i.height) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.5]) }
    }
    static func qr(_ s: String) -> NSImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }; f.setValue(Data(s.utf8), forKey: "inputMessage"); f.setValue("M", forKey: "inputCorrectionLevel")
        guard let o = f.outputImage?.transformed(by: .init(scaleX: 8, y: 8)), let c = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: .init(width: 200, height: 200))
    }

    #if TESTING
    // Only in test builds: this Mac alone, no window, a made-up picture, and a pretend click.
    private(set) var lastCode = ""
    var fakeShot: ((Int) -> PhoneDoor.Shot)?
    func pretendStart(_ m: Model, _ home: URL) { begin(m, .init(address: "127.0.0.1", mask: 0xFFFFFFFF), home: home, window: false) }
    func pretendClick(_ yes: Bool) { settle(yes) }
    func pretendAge(_ s: Double) { since -= s; tick() }
    var pretendAddress: String { address }; var check1: String { check }
    func pretendDoor(_ f: @escaping (PhoneDoor) -> Void) { let s = server; s?.q.sync { if let d = s?.door { f(d) } } }
    #endif
}

// MARK: - On the Mac's screen
/// The sign on the bar for as long as phone control is on.
struct PhoneSign: View {
    @ObservedObject var p = Phone.shared
    var body: some View {
        if p.on { HStack(spacing: 5) { Image(systemName: "iphone").font(.system(size: 11, weight: .bold)); Text(p.inside ? "Phone connected" : "Phone control on").font(.system(size: 11, weight: .semibold)) }
            .foregroundStyle(.black).padding(.horizontal, 10).frame(height: 22).background(Capsule().fill(.orange)).accessibilityElement(children: .combine) }
    }
}
struct PhoneMenu: View {
    let m: Model; @ObservedObject var p = Phone.shared
    var body: some View { Button(p.on ? "Turn off phone" : "Use from my phone") { p.choose(m) } }
}

/// Never takes the keyboard, so nothing can be answered with Return.
final class PhoneWindow {
    private let panel: QuietPanel, host: NSHostingView<PhoneCard>
    init(_ p: Phone) {
        host = ClickHost(rootView: PhoneCard(p: p)); host.sizingOptions = [.intrinsicContentSize]
        panel = QuietPanel(contentRect: .init(x: 0, y: 0, width: 340, height: 460), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.isMovableByWindowBackground = true
        panel.sharingType = .none        // the code never shows in a recording or a shared screen
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.contentView = host; fit(first: true); panel.orderFrontRegardless()
    }
    func fit(first: Bool = false) { DispatchQueue.main.async { [self] in
        host.layoutSubtreeIfNeeded(); let z = host.fittingSize; guard let s = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else { return }
        let old = panel.frame; panel.setFrame(.init(origin: first ? .init(x: s.midX - z.width / 2, y: s.midY - z.height / 2) : .init(x: old.midX - z.width / 2, y: old.maxY - z.height), size: z), display: true)
    } }
    func asked() { fit(); panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil); DispatchQueue.main.async { self.panel.contentView = nil } }        // after the click that closed it is over
}
struct PhoneCard: View {
    @ObservedObject var p: Phone
    var body: some View {
        VStack(spacing: 14) {
            switch p.show {
            case .starting, .done: Text("Getting ready").font(.system(size: 17, weight: .semibold)).frame(height: 80)
            case .code(let i, let a, let c):
                Text("Scan this with your phone").font(.system(size: 19, weight: .semibold))
                Image(nsImage: i).interpolation(.none).resizable().frame(width: 200, height: 200).padding(12).background(RoundedRectangle(cornerRadius: 10).fill(.white)).accessibilityLabel("Code to scan")
                Text(a).font(.system(size: 13, weight: .medium)).textSelection(.disabled)
                Text("Your phone will warn you once about this page. It's your own Mac, so choose to go on.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 2) { Text("To be sure, the certificate's SHA-256 starts with").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)); Text(c).font(.system(size: 12, weight: .medium, design: .monospaced)) }
            case .old:
                Text("That code ran out").font(.system(size: 19, weight: .semibold))
                RealButton(name: "New code", main: true) { e in if OwnMouse.real(e) { p.renew() } }.frame(width: 120, height: 32)
            case .ask(let n):
                Text("Let this phone in?").font(.system(size: 19, weight: .semibold))
                Text(n).font(.system(size: 46, weight: .bold, design: .monospaced)).kerning(4)
                Text("Only if your phone shows the same number.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 10) { RealButton(name: "Yes", main: true) { p.decide(true, $0) }.frame(width: 90, height: 32); RealButton(name: "No", main: false) { p.decide(false, $0) }.frame(width: 90, height: 32) }.id(n)
            }
            if case .ask = p.show {} else { Button("Turn off") { p.off() }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(height: 24) }
        }.foregroundStyle(.white).padding(22).frame(width: 320).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.08)))
    }
}

/// A button that only the Mac's own mouse can press. Other programs, Eve's own clicks, the keyboard and voice all do nothing here.
struct RealButton: NSViewRepresentable {
    let name: String, main: Bool, go: (NSEvent) -> Void
    func makeNSView(context: Context) -> V { V(self) }
    func updateNSView(_ v: V, context: Context) { v.b = self; v.needsDisplay = true }
    final class V: NSView {
        var b: RealButton; private var down = false; private let born = ProcessInfo.processInfo.systemUptime
        init(_ b: RealButton) { self.b = b; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        // Nothing is pressed by a click that was already on its way when this appeared.
        override func mouseDown(with e: NSEvent) { down = OwnMouse.real(e) && ProcessInfo.processInfo.systemUptime - born > 0.6; needsDisplay = true }
        override func mouseUp(with e: NSEvent) { let was = down; down = false; needsDisplay = true; if was, OwnMouse.real(e), bounds.contains(convert(e.locationInWindow, from: nil)) { b.go(e) } }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { b.name }
        override func accessibilityPerformPress() -> Bool { false }
        override func draw(_ r: NSRect) {
            (b.main ? NSColor.white : NSColor(white: 1, alpha: 0.2)).withAlphaComponent(down ? 0.6 : b.main ? 1 : 0.2).setFill(); NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
            let s = NSAttributedString(string: b.name, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: b.main ? NSColor.black : .white]), z = s.size()
            s.draw(at: .init(x: bounds.midX - z.width / 2, y: bounds.midY - z.height / 2))
        }
    }
}
