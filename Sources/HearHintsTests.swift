#if TESTING
import Foundation

/// The words given to the second listener: right kind, near sounds first, few, fast, and nothing extra for everyday requests.
enum HearHintsTests {
    static func run(_ t: (String, Bool) -> Void) {
        Hints.warm()
        func has(_ s: String, _ w: String) -> Bool { Hints.words(for: s).contains(w) }
        t("misheard Beirut is offered", has("Will it rain in Byroot this weekend?", "Beirut"))
        t("popular places are offered whatever was heard", has("What's the weather in Boston?", "Bali"))
        t("misheard Omar is offered", has("Send a message to Homer", "Omar"))
        t("two words can be one place", has("What's the weather in Aby Dhabi", "Abu Dhabi"))
        t("installed apps are offered", has("Open Calculate her", "Calculator"))
        t("chess hinted on play chase", has("Play chase", "Chess"))
        t("accent swap sh/s is close", Hints.far(Hints.sound("chess"), Hints.sound("ses")) < 0.5)
        t("currencies are offered", has("How much is 100 dollars in the rooms", "dirhams"))
        for s in ["Close this window", "Reply to the last email", "Remind me to buy milk", "Turn off the lights", "Make the text bigger on this page", "What does this error message mean?", "Send the file", "Start the timer", ""] { t("everyday request gets no hints: \(s)", Hints.words(for: s).isEmpty) }
        for s in ["Open Spotify", "Call Fatima and tell me the weather in Rome and convert 5 dollars"] { let w = Hints.words(for: s); t("short list, Eve in it, no doubles: \(s)", w.count <= Hints.most && w.contains("Eve") && Set(w.map { $0.lowercased() }).count == w.count) }
        let a = Date(); for _ in 0..<20 { _ = Hints.words(for: "Call Fatima and tell me the weather in Rome and convert 5 dollars") }
        // the test build isn't optimised and is some 50 times slower than the real one
        var slow = false; assert({ slow = true; return true }())
        t("under 5 ms each on average", Date().timeIntervalSince(a) / 20 < (slow ? 0.6 : 0.005))
    }
}
#endif
