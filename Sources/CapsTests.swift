#if TESTING
import Foundation
enum CapsTests {
    /// Each tap: when, and how long since a letter was typed.
    static func taps(_ x: [(Double, Double)], from on: Bool = false) -> Int { var k = TwoTaps(), o = on, n = 0; _ = k.see(o, now: 0, typed: 99); for (at, typed) in x { o.toggle(); if k.see(o, now: at, typed: typed) { n += 1 }; if k.see(o, now: at + 0.05, typed: typed + 0.05) { n += 100 } }; return n }
    static func run(_ t: (String, Bool) -> Void) {
        t("two taps", taps([(5, 9), (5.3, 9.3)]) == 1); t("with Caps Lock already on", taps([(5, 9), (5.3, 9.3)], from: true) == 1)
        t("quick and slow pairs", taps([(5, 9), (5.12, 9)]) == 1 && taps([(5, 9), (5.65, 9)]) == 1 && taps([(5, 9), (6.1, 9)]) == 1)
        t("one tap is only Caps Lock", taps([(5, 9)]) == 0); t("two far apart", taps([(5, 9), (6.5, 10)]) == 0)
        t("a capital letter in between", taps([(5, 9), (5.6, 0.2)]) == 0); t("by accident while typing", taps([(5, 0.1), (5.4, 0.5)]) == 0)
        t("soon after typing", taps([(5, 0.4), (5.9, 1.3)]) == 1); t("three taps act once", taps([(5, 9), (5.3, 9), (5.6, 9)]) == 1); t("four taps, on and off", taps([(5, 9), (5.3, 9), (5.6, 9), (5.9, 9)]) == 2)
        t("a slow first, then a pair", taps([(5, 9), (7, 9), (8, 9)]) == 1)
        func words(_ x: [(String, Double)], typed: Double = 9, other: Bool = false) -> Int { var k = TwoSwitches("ABC"); return x.filter { k.see($0.0, now: $0.1, typed: typed, other: other) }.count }
        t("there and back in another language", words([("Arabic", 5), ("ABC", 5.3)]) == 1); t("one change of language", words([("Arabic", 5)]) == 0 && words([("Arabic", 5), ("ABC", 8)]) == 0)
        t("on to a third language", words([("Arabic", 5), ("French", 5.3)]) == 0); t("changed by changing apps", words([("Arabic", 5), ("ABC", 5.3)], other: true) == 0); t("changed while typing", words([("Arabic", 5), ("ABC", 5.3)], typed: 0.1) == 0)
        var k = TwoTaps(); t("already on when eve starts", !k.see(true, now: 0, typed: 99) && !k.see(true, now: 1, typed: 99))
    }
}
#endif
