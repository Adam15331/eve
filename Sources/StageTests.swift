#if TESTING
import AppKit

/// Stage mode: talk to the room is not for eve. JARVIS_ONLY=stage
enum StageTests {
    static func run(_ t: (String, Bool) -> Void) {
        let was = Stage.fake; defer { Stage.fake = was }; Stage.fake = true
        for s in ["Eve, what's the weather", "hey Eve open the settings", "Eve make a note", "Okay Eve, stop there", "eave find my file", "So Eve, make a note"] { t("stage: \(s)", Stage.meant(s, sure: false)) }
        for s in ["so as you can see it's really fast", "thank you everyone", "even better, it works offline", "every one of these is quick", "Steve asked me that yesterday", "this is what eve does", "Eve's code is open", "what do you think", "evening everyone"] { t("stage, not for eve: \(s)", !Stage.meant(s, sure: false)) }
        t("stage: a known order needs no name", Stage.meant("open the calculator", sure: true)); t("stage: the second listener heard the name", Stage.meant("leave make a note", "Eve, make a note", sure: false)); Stage.fake = false; t("stage: off", Stage.meant("so as you can see", sure: false))
        // The whole way, as the microphone gives it.
        Stage.fake = true; let d = AppDelegate(), m = d.m
        func hear(_ s: String) -> Bool { m.fresh(); m.voice.heard(s, ""); let took = !m.tools.request.isEmpty; m.stop(); return took }
        for s in ["so as you can see it's really fast", "and that took less than a second", "thank you, any questions", "I built this over the holidays", "can everybody hear me at the back", "what do you all think of that"] { t("stage, on the way in: \(s)", !hear(s)) }
        Stage.fake = false; t("stage: off, it listens again", hear("tell me about the weather in Paris"))
    }
}
#endif
