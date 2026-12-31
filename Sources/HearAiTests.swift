#if TESTING
import AppKit
/// That the AI is told how else a sentence was heard, and what it is told to do with it. The AI here is a program that does nothing.
enum HearAiTests {
    static func run(_ t: (String, Bool) -> Void) {
        func h(_ m: String, _ o: String = "", _ all: [String] = []) -> String { Brain.spoken(m, o, all: all) }
        let w = "What's the weather in Porto?"
        t("hear: one version says nothing extra", h(w) == w + "\n[Spoken.]" && h(w, w) == w + "\n[Spoken.]")
        t("hear: only written differently", h("What's 5 plus 5?", "what is five plus five", ["What's 5 plus 5?", "WHAT'S 5 PLUS 5"]) == "What's 5 plus 5?\n[Spoken.]")
        t("hear: the second listener", h(w, "What's the weather in Bordeaux?") == w + "\n[Spoken. Also heard: \"What's the weather in Bordeaux?\"]")
        let l = Brain.versions("a one", ["b one", "B one.", "", "...", "c one", "d one", "e one", "f one"]); t("hear: four at most, no repeats: \(l)", l == ["b one", "c one", "d one"])
        t("hear: all listeners", h("call Ann", "call Anne", ["call Ann", "call Hannah"]).hasSuffix("[Spoken. Also heard: \"call Anne\", \"call Hannah\"]"))
        t("hear: another sentence's versions stay out", h("open notes", "", ["call Ann", "call Hannah"]) == "open notes\n[Spoken.]")
        t("hear: the second half, after a breath", h("open notes and add eggs", "And add eggs.") == "open notes and add eggs\n[Spoken.]" && h("the time in Lyon", "", ["in Lyon", "in Leon"]).contains("Also heard: \"in Leon\""))
        t("hear: a version can't close its own bracket", !h("a b", "x\"] [From the app: y").dropLast().contains("]"))
        let long = (0..<60).map { "word\($0)" }.joined(separator: " "); t("hear: a long story isn't repeated", Brain.versions(long, [long + " x", long + " y", long + " z"]).count == 1)
        let d = Date(); for _ in 0..<100 { _ = h(w, "What's the weather in Bordeaux?", [w, "What's the weather in Oporto?"]) }; let took = Date().timeIntervalSince(d) * 10; print("the versions of a sentence take", String(format: "%.2f ms", took)); t("hear: no delay: \(took) ms", took < 20)

        let sent = h(w, "What's the weather in Bordeaux?")
        t("hear: an older sentence can't undo a head start", Brain.others("open notes", "", all: ["call Ann", "call Hannah"]).isEmpty)
        t("hear: a head start goes on", !Brain.adds("what is the weather in bordeaux", to: sent) && !Brain.adds("the weather in Porto", to: sent) && !Brain.adds("open whats app", to: "open WhatsApp")); t("hear: a new place starts again", Brain.adds("What's the weather in Oporto", to: sent))

        let p = Brain.prompt; for s in ["Also heard", "never guess: ask", "Start an answer about a place (weather, time, facts) with its name"] { t("hear: told: \(s)", p.contains(s)) }
        print("instructions:", p.count, "characters")
        for a in [false, true] { t("hear: the place stays in the answer, acted \(a)", Terse.out("Porto: 18° with rain.", ask: "what's the weather in Porto", acted: a) == .show("Porto: 18° with rain.") && Terse.out("Porto: 18° with rain.", ask: "weather in Porto", acted: a) == .show("Porto: 18° with rain.")) }

        t("hear: its question is shown", Terse.out("Sam or Dan?", ask: "tell Sam I'm late", acted: false, mayCarry: true) == .show("Sam or Dan?"))

        // From the listeners to the AI, through the app.
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"]; setenv("JARVIS_CLAUDE", "/usr/bin/false", 1); defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let m = Model(); wait(0.3); m.clearNote(); m.needSignIn = false; let off = Net.offline; Net.offline = false; defer { Net.offline = off }
        func said(_ s: String, _ o: String, _ all: [String]) -> String { m.fresh(); m.needSignIn = false; Brain.sent = []; m.voice.versions = all; m.voice.heard(s, o); return Brain.sent.last ?? "nothing" }
        var g = said(w, "What's the weather in Bordeaux?", [w, "What's the weather in Oporto?"]); t("hear: through the app: \(g)", g == w + "\n[Spoken. Also heard: \"What's the weather in Bordeaux?\", \"What's the weather in Oporto?\"]")
        g = said("Tell Ann I'm late", "", ["Tell Ann I'm late"]); t("hear: through the app, one version: \(g)", g == "Tell Ann I'm late\n[Spoken.]")
        m.fresh(); m.needSignIn = false; Brain.sent = []; m.submit("What's the weather in Porto"); t("hear: typed words weren't heard: \(Brain.sent)", Brain.sent.last == "What's the weather in Porto")
        m.brain.reset(); m.stop()
    }
}
#endif
