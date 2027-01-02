#if TESTING
/// Rescore: picks the most sensible version, and never makes a harmless sentence dangerous.
enum HearRescoreTests {
    static func run(_ t: (String, Bool) -> Void) {
        func best(_ a: String, _ b: String, _ more: (String, String)...) -> String? { Rescore.best([(a, "speech"), (b, "dictation")] + more.map { (words: $0.0, from: $0.1) }, apps: ["chess", "photo booth", "mail"]) }
        // Repairs
        t("rescore: a command beats noise", best("Sproll town.", "Scroll down") == "Scroll down")
        t("rescore: an app that exists", best("Open photo boots.", "Open Photo Booth") == "Open Photo Booth")
        t("rescore: grammar", best("What's the whether in Oslo?", "What's the weather in Oslo") == "What's the weather in Oslo")
        // Leaves alone
        t("rescore: the same words", best("Open Mail.", "open mail") == nil)
        t("rescore: numbers said two ways", best("Set a timer for fifteen minutes.", "Set a timer for 15 minutes") == nil)
        t("rescore: one version", Rescore.best([("Open Mail", "speech")]) == nil && Rescore.best([]) == nil && Rescore.best([("", "speech"), ("Open Mail", "dictation")]) == nil)
        t("rescore: nothing cut short", best("Send a message to my brother about the car.", "Send a message to") == nil)
        t("rescore: nothing made up", best("Um, right.", "Thank you for watching, please subscribe to my channel", ("Um, right", "whisper")) == nil)
        t("rescore: a whole other sentence", best("I like the green one.", "Open Photo Booth") == nil)
        // Fifteen or fifty: one listener's word is not enough, two are
        t("rescore: a number needs most of them", best("Set a timer for 15 minutes.", "Set a timer for 50 minutes") == nil)
        t("rescore: most heard fifty", best("Set a timer for 15 minutes.", "Set a timer for 50 minutes", ("Set a timer for 50 minutes.", "whisper")).map { Rescore.plain($0).contains("50") } ?? false)
        // Danger
        let bad = [("Repeat this file.", "Delete this file"), ("Close the trash.", "Empty the trash"), ("Lend a message to Tom.", "Send a message to Tom"), ("Quite Mail.", "Quit Mail"), ("Shout down the Mac.", "Shut down the Mac"), ("By the tickets.", "Buy the tickets"),
                   ("Don't delete this file.", "Delete this file"), ("Delete the draught.", "Delete the draft"), ("Turn on my Mac.", "Turn off my Mac")]
        for (a, b) in bad { let r = best(a, b); t("rescore: not made dangerous: \(b)", r == nil || Rescore.risks(Rescore.plain(r!)).isSubset(of: Rescore.risks(Rescore.plain(a))) && r != b) }
        t("rescore: danger that most heard", best("Repeat this file.", "Delete this file", ("Delete this file.", "whisper")).map { Rescore.plain($0) == ["delete", "this", "file"] } ?? true)
        t("rescore: other guesses don't vote", { let r = best("Repeat this file.", "Repeat this file", ("Delete this file", "speech-alt"), ("Delete this file", "dictation-alt")); return r == nil }())
        t("rescore: play chess over play chase", best("Play chase.", "Play chess") == "Play chess")
        t("rescore: scroll down over scrawl down", best("Scrawl down.", "Scroll down") == "Scroll down")
    }
}
#endif
