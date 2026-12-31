#if TESTING
import Foundation
/// Putting together what several listeners heard. No sound is needed for these.
enum HearListenerTests {
    static func run(_ t: (String, Bool) -> Void) {
        func j(_ a: String, _ b: String?, live: String = "", _ sa: Double = 0.8, _ sb: Double = 0.8, from: String = "speech") -> Ears.Final { Ears.join(.init(words: a, sure: sa, mean: sa, from: from), b.map { .init(words: $0, sure: sb, mean: sb, from: "dictation") }, live: live) }
        func says(_ n: String, _ f: Ears.Final, _ best: String, _ other: String? = nil) { t("listeners \(n): \(f.best) | \(f.other)", f.best == best && (other == nil || f.other == other)) }
        says("both the same", j("Show me the garden.", "Show me the garden"), "Show me the garden.", "")
        t("listeners agree", j("Set it to 5.", "set it to five").agreed && !j("Set it to 5.", "set it to nine").agreed)
        says("dictation is better", j("Tell me about the Boston tea.", "Tell me about the buttered tea"), "Tell me about the buttered tea.", "Tell me about the Boston tea.")
        says("keeps the question mark", j("Is it warm in the shed?", "Is it warm in the shade"), "Is it warm in the shade?")
        says("something was left out", j("Look up trains and also buses.", "Look up trains"), "Look up trains and also buses.")
        says("a word less, and surer", j("Bring me to the the garden.", "Bring me to the garden", 0.6, 0.9), "Bring me to the garden."); says("a word less, not surer", j("Put it up there now.", "Put it there now", 0.9, 0.6), "Put it up there now.")
        says("a lost s", j("Find me some wooden chairs.", "Find me some wooden chair"), "Find me some wooden chairs.")
        says("no dictation", j("What is a comet?", nil), "What is a comet?", "")
        says("dictation heard nothing", j("What is a comet?", ""), "What is a comet?")
        says("only dictation", j("", "What is a comet"), "What is a comet")
        says("commas stay", j("Bring rope, tape, and glue.", "Bring rope tape and glue"), "Bring rope, tape, and glue.")
        says("nothing at all", j("", nil), "", "")
        // Anything that can't be undone needs both.
        says("deleting needs both", j("Complete the list.", "Delete the list"), "Complete the list.")
        says("deleting needs both, the other way", j("Delete the list.", "Complete the list"), "Complete the list.")
        says("sending needs both", j("Spend an hour on it.", "Send an hour on it"), "Spend an hour on it.")
        for (a, b) in [("Set down the book.", "Shut down the book"), ("Tell me what quiet means.", "Tell me what quit means"), ("I can't delete it.", "I can delete it"), ("You mustn't open it.", "You must open it")] { says("the careful one: \(b)", j(a, b), a) }
        says("both of apple's the same", j("Open the harbour page.", "Open the harbour page", live: "open the harbour page"), "Open the harbour page.")
        says("don't stays", j("Don't open that.", "Do open that"), "Don't open that.")
        says("don't stays, the other way", j("Do open that.", "Don't open that"), "Don't open that.")
        says("a don't out of nowhere", j("Pass me the red folder.", "Pass me the red folder don't"), "Pass me the red folder.")
        says("a don't that was said", j("Whatever you do, don't.", "Whatever you do don't"), "Whatever you do, don't.")
        // One word: what eve knows wins.
        says("a word it knows", j("Next.", "Text"), "Next."); says("a word it knows, from dictation", j("Muse.", "Mute"), "Mute"); says("a word misheard by both", j("Cause.", "Cause"), "Pause")
        says("unsure dictation", j("Read me the second line.", "Read me the reckoned lime", 0.9, 0.1), "Read me the second line.")
        says("the strong one first", j("Show me the harbour.", "Show me the barber", from: "strong"), "Show me the harbour.", "Show me the barber")
        do { let y = Ears.Take(words: "Show me the barber", sure: 0.9, mean: 0.9, from: "dictation"), z = Ears.Take(words: "Show me the barber.", from: "speech"); func q(_ m: Double, _ c: Ears.Take?) -> String { Ears.join(.init(words: "Show me the harbour.", sure: m, mean: m, from: "strong"), y, c, live: "").best }
            t("the strong one, when it's sure", q(0.97, z) == "Show me the harbour."); t("not so sure, and the other two agree", q(0.9, z) == "Show me the barber."); t("not so sure, alone against one", q(0.9, nil) == "Show me the harbour."); t("not sure at all, and the others say something else", { let r = Ears.join(.init(words: "Show me the arbour now.", sure: 0.5, mean: 0.5, from: "strong"), .init(words: "Show me the barber", from: "dictation"), .init(words: "Show me the barbers.", from: "speech"), live: "").best; return r.hasPrefix("Show me the barber") }()); t("how close two sentences are", Ears.close(["a", "b", "c", "d"], ["a", "x", "c"]) == 0.5 && Ears.close([], ["a"]) == 0) }
        // Alone it never deletes anything, and never loses a "don't".
        do { func r(_ s: String, _ y: String?, _ z: String) -> String { Ears.join(.init(words: s, sure: 0.97, mean: 0.97, from: "strong"), y.map { .init(words: $0, sure: 0.9, mean: 0.9, from: "dictation") }, .init(words: z, from: "speech"), live: "").best.filter { $0 != "." } }
            for (s, y, z, want) in [("Delete the list", nil, "Complete the list", "Complete the list"), ("Open that", nil, "Don't open that", "Don't open that"), ("Do it", "Don't do it", "Don't do it", "Don't do it"), ("Don't go", "Go on", "Don't go", "Don't go"), ("", "Delete that", "Select that", "Select that"), ("I can delete it", "I cannot delete it", "I cannot delete it", "I cannot delete it"), ("Open the list", nil, "Open the lift", "Open the list")] as [(String, String?, String, String)] { let g = r(s, y, z); t("careful: \(s) / \(y ?? "-") / \(z): \(g)", g == want) }
            t("made up from a hum", ["Yeah.", "Okay.", "Mm-hmm."].allSatisfy(Voice.murmur) && !["Stop.", "Pause.", "Mute.", "Undo."].contains(where: Voice.murmur)) }
        // The strong one often writes numbers as words. These still need no AI.
        for (q, a) in [("What's eighteen percent of two thousand four hundred and fifty?", "441."), ("What's eighteen per cent of two thousand four hundred and fifty?", "441."), ("What's 18% of 2450?", "441."), ("What's fifteen percent of eighty?", "12."), ("What's seven times eight?", "56."), ("How much is twenty plus twenty two?", "42.")] { t("a sum in words: \(q)", Instant.answer(q) == a) }
        for q in ["What's the difference between these two files?", "What's one good thing to eat?", "What's on at five?", "When's the first of these two meetings?", "What's two for one mean?", "What's up?"] { t("not a sum: \(q)", Instant.answer(q) == nil) }
        t("timers in words", Timers.key("Set a timer for fifteen minutes.") == Timers.key("Set a timer for 15 minutes.") && Timers.key("Set a timer for five seconds.") == Timers.key("Set a timer for 5 seconds.") && Timers.key("Set a timer for five seconds.") != nil)
        // What eve can do decides between two that sound alike.
        do { let can: (String) -> Bool = { ["turn on light mode", "open chess and calculator", "set a timer for five seconds", "close the tab", "turn it up", "delete the note", "what time is it?"].contains($0.lowercased().filter { $0 != "." }) }
            func k(_ b: String, _ o: String...) -> String { Voice.known(.init(best: b, all: [b] + o), can).best.filter { $0 != "." } }
            t("known: light mode", k("Turn on live mode.", "Turn on live mode.", "Turn on light mode") == "Turn on light mode"); t("known: chess", k("Open chase and calculator.", "Open chess and calculator") == "Open chess and calculator"); t("known: two heard a timer", k("Set a time of the five seconds.", "Set a timer for five seconds.", "Set a timer for five seconds") == "Set a timer for five seconds")
            t("known: the place stays", k("What time is it in Kuala Lumpur?", "What time is it?", "What time is it?") == "What time is it in Kuala Lumpur?")
            t("known: a longer sentence stays", k("Close the tab group.", "Close the tab") == "Close the tab group"); t("known: never into a delete", k("Repeat the note.", "Delete the note") == "Repeat the note"); t("known: a don't stays", k("Don't turn it up.", "Turn it up", "Turn it up") == "Don't turn it up"); t("known: nothing alike", k("Tell me a joke.", "Turn it up") == "Tell me a joke") }
        // Its files: checked one by one, and nothing is used that isn't exactly right.
        do { let d = URL(fileURLWithPath: NSTemporaryDirectory() + "strong-\(UUID().uuidString)"), f = d.appendingPathComponent("a"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try? Data("abc".utf8).write(to: f); defer { try? FileManager.default.removeItem(at: d) }
            let sum = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"; t("a right file", Strong.good(f, 3, sum)); t("a wrong size", !Strong.good(f, 4, sum)); t("a changed file", { try? Data("abd".utf8).write(to: f); return !Strong.good(f, 3, sum) }()); t("a missing file", !Strong.good(d.appendingPathComponent("b"), 3, sum))
            let s = Strong(d); t("not there yet", !s.there && !s.ready); t("the whole listener is under half a gigabyte", Strong.size < 500_000_000 && Strong.files.count == 21 && Set(Strong.files.map(\.name)).count == 21); t("one fixed version", Strong.from.hasPrefix("https://huggingface.co/FluidInference/") && Strong.from.contains("/resolve/ee09c569")) }
        says("two against the strong one", j("Show me the harbour.", "Show me the barber", live: "show me the barber", from: "strong"), "Show me the barber.", "Show me the harbour.")
        let w3 = Ears.join(.init(words: "Open the shutter.", from: "strong"), .init(words: "Open the shed", sure: 0.8, mean: 0.8, from: "dictation"), .init(words: "Open the shed.", from: "speech"), live: "Open"); says("three listeners", w3, "Open the shed.", "Open the shutter."); t("three listeners, all kept", w3.all.contains("Open the shutter.") && w3.all.contains("Open"))
        let p = j("What's the weather in Perth?", "What's the weather in Porto"); t("a place in doubt isn't changed: \(p.best) maybe \(p.maybe ?? "-")", p.maybe == nil || p.maybe != p.best)
        // A late answer is not waited for.
        let s = DispatchSemaphore(value: 0), box = Box(), t0 = Date()
        Task.detached { let a: Int? = await Ears.within(0.1, Task { try? await Task.sleep(nanoseconds: 3_000_000_000); return 1 }), b: Int? = await Ears.within(2, Task { 2 }); box.v = (a, b); s.signal() }
        _ = s.wait(timeout: .now() + 2.5); t("listeners time limit", box.v.0 == nil && box.v.1 == 2 && Date().timeIntervalSince(t0) < 2)
        let k = Ears.Ask(); k.end(); t("listeners switched off", k.off)
    }
    private final class Box: @unchecked Sendable { var v: (Int?, Int?) = (nil, nil) }
}
#endif
