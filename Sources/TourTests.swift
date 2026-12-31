#if TESTING
import SwiftUI
import AppKit

/// The walk for somebody new: when it comes, what its buttons do, and that every screen says something true and fits.
enum TourTests {
    static func run(_ check: (String, Bool) -> Void) {
        func t(_ w: String, _ ok: Bool) { check("walk: " + w, ok) }
        MainActor.assumeIsolated {
            t("a new Mac gets it, one that had eve doesn't", Tour.start(kept: nil, used: false) == 0 && Tour.start(kept: nil, used: true) == Tour.done)
            t("it goes on where it was", Tour.start(kept: 4, used: true) == 4 && Tour.start(kept: Tour.done, used: false) == Tour.done && Tour.start(kept: -3, used: false) == 0 && Tour.start(kept: 99, used: false) == Tour.done)
            for s in [CGRect(x: 0, y: 70, width: 1470, height: 860), .init(x: 0, y: 0, width: 1280, height: 695), .init(x: -1920, y: 200, width: 1920, height: 1050), .init(x: 0, y: 40, width: 1024, height: 640)] {
                let f = CGRect(origin: Tour.spot(s), size: TourLook.size); t("on the screen, under the bar: \(Int(s.width))", s.contains(f) && f.maxY <= s.maxY - 66)
            }
            _ = NSApplication.shared; let store = Permissions.store, was = PetHost.kind, kept = store.object(forKey: "tour"); defer { PetHost.kind = was; store.set(kept, forKey: "tour"); Setup.pretend = nil }
            Setup.pretend = Setup.read("ask,off,off"); let m = Model(); var woken = 0, over: [Bool] = []; let x = Tour()
            @MainActor func fresh() { store.removeObject(forKey: "tour"); x.begin(m, used: false, wake: { woken += 1 }, over: { over.append($0) }) }
            fresh(); t("the microphone waits for it", m.touring && !m.setup.mayListen); t("comes up, and takes the keyboard", x.opened() && x.panel?.isVisible == true && x.panel?.canBecomeKey == true && x.state.page == 0)
            for n in 1..<TourView.pages { x.next(); t("next: \(n)", x.state.page == n && store.integer(forKey: "tour") == n && over.isEmpty) }
            x.back(); t("back", x.state.page == TourView.pages - 2); x.next(); x.next()
            t("the last button asks for the microphone, once", over == [true] && x.panel == nil && !m.touring && !x.opened() && store.integer(forKey: "tour") == Tour.done)
            over = []; fresh(); _ = x.opened(); x.next(); x.skip(); t("skip ends it for good", over == [false] && x.panel == nil && !x.opened())
            over = []; fresh(); _ = x.opened(); x.back(); t("no back on the first", x.state.page == 0); x.next(); x.closed(); t("trying the key leaves it up", x.panel != nil && m.touring)
            x.next(); x.closed(); t("turned off elsewhere, it goes", x.panel == nil && m.touring && over.isEmpty); t("and comes back at the same screen", x.opened() && x.state.page == 2)
            x.leave(); t("asking for something ends it", x.panel == nil && !m.touring && !x.opened() && over.isEmpty)
            var turned = 0; m.petTurned = { turned += 1 }; for n in PetHost.names.indices { x.pick(n); t("choosing \(PetHost.names[n])", PetHost.kind == n && x.state.pet == n && turned == n + 1) }
            x.again(); t("again, from the menu", x.panel != nil && x.state.page == 0 && !m.touring); for _ in 1..<TourView.pages { x.next() }; let done = store.integer(forKey: "tour"); x.next(); t("again doesn't count as new", done == Tour.done && over == [true])
            Setup.pretend!.mic = .on; over = []; x.again(); t("with the microphone on it isn't asked for", x.state.hears); for _ in 0..<TourView.pages { x.next() }; t("done", over.isEmpty && x.panel == nil)
            // Keys, as the keyboard gives them.
            x.again(); @MainActor func key(_ c: UInt16) { x.panel?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)!) }
            key(36); key(124); key(53); let two = x.state.page; key(123); t("Return and the arrows, not Esc", two == 2 && x.state.page == 1); x.skip()
            t("the menu has it", EveMenu.make(m).items.contains { $0.title == "How eve works…" })
            // Nothing is cut off, whichever key turns eve on.
            for w in Keys.Way.allCases { for p in 0..<TourView.pages {
                let h = NSHostingView(rootView: TourView(page: p, pet: 5, t: 1.25, ball: nil, way: w, keys: w == .shift ? "Hold Shift" : w == .custom ? "Press Control + Option + Command + K" : w == .none ? "Click me in the Dock" : "Hold Control").fixedSize()); h.layoutSubtreeIfNeeded()
                if h.fittingSize != TourLook.size { t("fits: \(w) \(p) \(h.fittingSize)", false) }
            } }
        }
    }
    /// A pretend new Mac: the real app, with real clicks on what is on the screen, and a picture of every step.
    static func show(_ d: AppDelegate, _ path: String) {
        MainActor.assumeIsolated {
            let x = Tour.shared, m = d.m; var n = 0
            @MainActor func click(_ a: CGFloat, _ b: CGFloat) { guard let w = x.panel else { return print("no window to click") }
                for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { w.sendEvent(NSEvent.mouseEvent(with: k, location: .init(x: a, y: b), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!) } }
            @MainActor func pic(_ s: String) { n += 1
                print("\(n) \(s): page \(x.panel == nil ? "-" : "\(x.state.page + 1)") | in front \(x.panel?.isKeyWindow ?? false) | bar \(d.panel.isVisible) | pet \(PetHost.names[max(0, PetHost.kind)]) | note \(d.notes.panel.isVisible ? m.card?.text ?? m.note ?? "?" : "-") | microphone \(m.voice.on) | would \(m.setup.did)")
                if let v = x.panel?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)\(n)-\(s).png")) } }
            let next: @MainActor () -> Void = { click(690, 41) }, steps: [(String, @MainActor () -> Void)] = [
                ("start", {}), ("shift", next), ("turned-off", { d.flip() }), ("turned-on", { d.flip() }), ("say", next), ("back", { click(600, 41) }), ("say-again", next), ("ai", next), ("charge", next), ("menu", next), ("robot", { click(288 + 34 + 3 * 68 + 33, 185) }),
                ("dragon", { click(288 + 34 + 5 * 68 + 33, 185) }), ("more", next), ("ready", next), ("microphone", { click(650, 41) }), ("allowed", { Setup.pretend!.mic = .on }), ("all-set", {}), ("again", { x.again() }), ("skipped", { click(711, 447) })]
            for (k, s) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(k) * 1.1) { s.1(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { pic(s.0); if k == steps.count - 1 { fflush(stdout); NSApp.terminate(nil) } } } }
        }
    }
}
#endif
