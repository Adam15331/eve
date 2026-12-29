#if TESTING
import AppKit
import Carbon
enum KeysTests {
    /// Looks every 0.08 s, as eve does. Each part: how long, key alone or not, seconds since typing at its start, since clicking, pointer.
    static func hold(_ x: [(Double, Bool, Double, Double, CGFloat)]) -> Int { var h = Hold(), now = 100.0, n = 0; for (d, on, typed, clicked, x) in x { var t = 0.0; while t < d { if h.see(alone: on, now: now, typed: typed + t, clicked: clicked + t, at: .init(x: x, y: 0)) { n += 1 }; t += 0.08; now += 0.08 } }; return n }
    static func run(_ t: (String, Bool) -> Void) {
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
