#if TESTING
import AppKit
import Carbon
enum KeysTests {
    /// eve asks what is under the pointer while one of its own windows is there. It must be answered on the main thread, and never hold eve up.
    private static func own(_ t: (String, Bool) -> Void) {
        let p = NSPanel(contentRect: .init(x: 200, y: 200, width: 300, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.level = .statusBar
        final class Seen: NSView { var on = 0, off = 0; override func isAccessibilityElement() -> Bool { Thread.isMainThread ? (on += 1) : (off += 1); return true }; override func accessibilityRole() -> NSAccessibility.Role? { Thread.isMainThread ? (on += 1) : (off += 1); return .button }; override func accessibilityLabel() -> String? { Thread.isMainThread ? (on += 1) : (off += 1); return "Mine" } }
        let v = Seen(frame: .init(x: 0, y: 0, width: 300, height: 60)); p.contentView = v; p.orderFrontRegardless(); defer { p.orderOut(nil) }; NSApp.finishLaunching()
        let was = Screen.practice; Screen.practice = false; defer { Screen.practice = was }
        let at = CGPoint(x: 260, y: (NSScreen.screens.first?.frame.maxY ?? 0) - 230); var mine = 0, name = "", over = false
        DispatchQueue.global().async { let until = Date().addingTimeInterval(3); while Date() < until, (try? AX.at(at)).flatMap({ $0 }).map(AX.pid) != getpid() { usleep(50_000) }; for _ in 0..<40 { if let e = try? AX.at(at), AX.pid(e) == getpid() { mine += 1; name = AX.facts(e)?.label ?? ""; _ = AX.str(e, kAXRoleAttribute); _ = AX.kids(e) } }; over = true }
        let end = Date().addingTimeInterval(8); while !over, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        t("eve's own window under the pointer: \(mine) of 40, \(name), main \(v.on), background \(v.off)", over && mine == 40 && name == "Mine" && v.on > 0 && v.off == 0)
        t("frozen", Awake.frozen(130, beat: 100, last: 125) && !Awake.frozen(120, beat: 100, last: 115)); t("the whole Mac was busy, or asleep", !Awake.frozen(200, beat: 100, last: 105))
    }
    /// Looks every 0.08 s, as eve does. Each part: how long, key alone or not, seconds since typing at its start, since clicking, pointer.
    static func hold(_ x: [(Double, Bool, Double, Double, CGFloat)]) -> Int { var h = Hold(), now = 100.0, n = 0; for (d, on, typed, clicked, x) in x { var t = 0.0; while t < d { if h.see(alone: on, now: now, typed: typed + t, clicked: clicked + t, at: .init(x: x, y: 0)) { n += 1 }; t += 0.08; now += 0.08 } }; return n }
    static func run(_ t: (String, Bool) -> Void) {
        own(t)
        t("holding it", hold([(1, true, 9, 9, 0)]) == 1); t("held very long, still once", hold([(6, true, 9, 9, 0)]) == 1); t("let go early", hold([(0.6, true, 9, 9, 0), (1, false, 9, 9, 0)]) == 0)
        t("two holds, on and off", hold([(1, true, 9, 9, 0), (0.3, false, 9, 9, 0), (1, true, 9, 9, 0)]) == 2)
        t("quick taps", hold(Array(repeating: [(0.2, true, 9, 9, 0), (0.1, false, 9, 9, 0)], count: 8).flatMap { $0 }) == 0)
        t("a capital letter", hold([(0.3, true, 9, 9, 0), (1, true, 0, 9, 0)]) == 0); t("in the middle of typing", hold([(1.5, true, 0.1, 9, 0)]) == 0)
        t("shift and click", hold([(0.4, true, 9, 9, 0), (1, true, 9, 0, 0)]) == 0); t("moving to click", hold([(0.4, true, 9, 9, 0), (1, true, 9, 9, 80)]) == 0)
        t("a hand resting on the trackpad", hold([(0.4, true, 9, 9, 0), (0.6, true, 9, 9, 3)]) == 1); t("with another key of its kind", hold([(2, false, 9, 9, 0)]) == 0)
        func c(_ k: Int, _ f: NSEvent.ModifierFlags, _ l: String = "k", _ taken: Set<[Int]> = []) -> String { switch MainActor.assumeIsolated({ Keys.check(code: k, flags: f, letter: l, taken: taken) }) { case .success(let o): return o.name; case .failure(let w): return "no: " + w.why.prefix(12) } }
        t("your own keys", c(kVK_ANSI_K, [.control, .option]) == "Control + Option + K" && c(kVK_Space, [.control, .shift], " ") == "Control + Shift + Space" && c(kVK_F5, [.option, .command], "\u{F708}") == "Option + Command + F5")
        t("one helper key isn't enough", c(kVK_ANSI_C, .command, "c").hasPrefix("no: Use") && c(kVK_ANSI_K, []).hasPrefix("no: Use")); t("no such key", c(200, [.control, .option], "").hasPrefix("no: I can't"))
        MainActor.assumeIsolated { t("screenshots stay the Mac's", c(kVK_ANSI_Q, [.control, .command], "q", Keys.system()).hasPrefix("no: Your Mac")); t("free ones are free", !Keys.system().contains([kVK_ANSI_K, controlKey | optionKey])) }
    }
}
#endif
