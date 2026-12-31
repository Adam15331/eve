#if TESTING
import Foundation
/// "No, I said Bali", and "Bali or Bari?". No windows, no sound, no AI. Part of JARVIS_ONLY=just-fixes.
enum HearMisheardTests {
    static func run(_ t: (String, Bool) -> Void) {
        let now = Date(), B = "What's the weather in Boston?"
        func ear() -> (Misheard.Ear, Misheard.Book) { let b = Misheard.Book(URL(fileURLWithPath: NSTemporaryDirectory() + "misheard-\(UUID().uuidString).json")); return (Misheard.Ear(b), b) }
        func said(_ last: String, _ s: String, _ other: String = "", busy: Bool = false, order: Bool = false, after: Double = 8) -> String {
            let (e, b) = ear(); defer { b.wipe() }; e.began(last, now: now)
            switch e.hear(s, other, busy: busy, order: order, now: now.addingTimeInterval(after)) { case .go: return "-"; case .redo(let x, _): return x; case .instead(let x): return "instead " + x; case .ask(let q): return "ask " + q }
        }
        // Put right.
        for s in ["No, I said Bali.", "I meant Bali", "I said Bali.", "Not Boston, Bali.", "Not Boston Bali", "Bali, not Boston", "I said Bali, not Boston.", "Bali!", "No, Bali.", "No no, it's Bali", "Actually, Bali.", "No, in Bali", "No, what's the weather in Bali?", "I said what's the weather in Bali", "Eve, no, I said Bali please", "No. I said B-A-L-I.", "That's wrong. I said Bali.", "Not Boston. I said Bali."] {
            let r = said(B, s); t("misheard \(s) -> \(r)", r == "What's the weather in Bali?" || r.lowercased() == "what's the weather in bali")
        }
        for (l, s, w) in [("Open Discord", "No, I said Descript", "Open Descript"), ("Search for flights to Oslo", "I meant Osaka", "Search for flights to Osaka"), ("How far is Perth from Paris?", "No, not Paris, Ferris", "How far is Perth from Ferris?"), ("What's Newark's population?", "No, I said New York", "What's New York's population?"),
                          ("What's the time in Lyon today?", "No, I said Leeds", "What's the time in Leeds today?"), ("Play Hello by Adele", "No, I said Halo", "Play Halo by Adele"), ("Search YouTube for card games", "I said car games", "Search YouTube for car games"), ("Who is Drake?", "No, I said Blake", "Who is Blake?"), ("What's the weather in Greece?", "No, I said Nice", "What's the weather in Nice?")] {
            let r = said(l, s); t("misheard \(l) + \(s) -> \(r)", r == w)
        }
        // A remark isn't a name, an earlier question asked again isn't a mishearing, and money is never spent twice.
        for s in ["Brilliant.", "Lovely.", "Really?", "Thanks", "Interesting."] { let r = said(B, s); t("only a remark: \(s) -> \(r)", r == "-") }
        do { let (e, b) = ear(); defer { b.wipe() }; let a = ["What's the weather in Dubai?", "What's the weather in Mumbai?", "What's the weather in Dubai?"]; var went: [String] = []
            for (n, s) in a.enumerated() { let w = now.addingTimeInterval(Double(n) * 20); if case .go = e.hear(s, "", now: w) { went.append(s) }; e.began(s, "", now: w) }; t("back to an earlier question: \(went)", went == a) }
        for (l, s) in [("Go ahead with the payment for Boston", "No, I said Bali"), ("Take all my money out of savings", "No, I said earnings")] { let r = said(l, s); t("never again: \(l) -> \(r)", r == "-") }
        // Any word, not only names.
        for (l, s, w) in [("Set a timer for 50 minutes", "I said fifteen, not fifty", "Set a timer for fifteen minutes"), ("Set a timer for 50 minutes", "No, I said 15", "Set a timer for 15 minutes"), ("Make a new holder called receipts", "No, I said folder", "Make a new folder called receipts"), ("Search for the best paster recipe", "I said pasta", "Search for the best pasta recipe"),
                          ("What's 18% of 80?", "No, 18", "What's 18% of 18?"), ("How do I boil an egg in a cattle?", "No, I said kettle", "How do I boil an egg in a kettle?"), ("How long do carrots live?", "I meant parrots", "How long do parrots live?"), ("Show me pictures of a red vine", "Not vine, wine", "Show me pictures of a red wine"), ("Make this border", "I said bolder", "Make this bolder")] {
            let r = said(l, s); t("any word: \(l) + \(s) -> \(r)", r == w)
        }
        for s in ["No, it's cold", "No, that's enough", "Call Fatima", "Take a screenshot", "No, I want something else", "I said I was tired"] { let r = said(B, s); t("no correction: \(s) -> \(r)", r == "-") }
        for (l, s) in [("Make a new holder called receipts", "Folder"), ("Set a timer for 50 minutes", "15")] { let r = said(l, s); t("made something, so only after a no: \(s) -> \(r)", r == "-") }
        // Said again while the first is still being done, and heard differently.
        t("misheard again while busy", said(B, "What's the weather in Austin?", busy: true) == "What's the weather in Austin?")
        // Not corrections, or not clear of what: these go the usual way.
        for s in ["No", "Yes", "Thanks", "No thanks", "Stop", "What about tomorrow?", "I said stop", "It's raining", "No, the second one", "Open Steam", "No problem", "And Paris?", "I meant tomorrow", "Tell me more", "No, open Steam", "Actually open Steam", "Louder", "Nice", "I said to my friend that we should go", "Not now", "Not bad", "Do it again", "No, I don't want that"] {
            let r = said(B, s); t("no correction: \(s) -> \(r)", r == "-")
        }
        t("an order isn't a name", said("Open Steam", "Stream", order: true) == "-"); t("two apps in a row", said("Open Steam", "Open Discord", busy: true) == "-"); t("two cities in a row", said(B, "What's the weather in Tokyo?") == "-")
        t("a bare name much later", said(B, "Bali", after: 45) == "-"); t("a correction much later", said(B, "No, I said Bali", after: 200) == "-"); t("the same again while busy", said(B, B, "What's the weather in Bali?", busy: true) == "-")
        // Anything that sends, deletes or buys is never done again by this.
        for l in ["Send a message to Ben", "Text Ben I'm late", "Delete the file Boston", "Buy tickets to Boston", "Search for Boston and send it to Ben"] { for s in ["No, I said Bali", "No, I said Dan", "Dan!", "Not Ben, Dan"] { let r = said(l, s); t("left to the AI: \(l) + \(s) -> \(r)", r == "-") } }
        // The wrong word isn't chosen again.
        do {
            let (e, b) = ear(); e.began(B, now: now); _ = e.hear("No, I said Bali", now: now.addingTimeInterval(5)); t("wrong word kept out", e.out(now.addingTimeInterval(6)) == ["boston"] && e.out(now.addingTimeInterval(200)).isEmpty)
            if case .redo(let x, _) = e.hear(B, now: now.addingTimeInterval(12)) { t("wrong word heard again: \(x)", x == "What's the weather in Bali?") } else { t("wrong word heard again", false) }
            e.began("Open Steam", now: now.addingTimeInterval(20)); t("a new request clears it", e.out(now.addingTimeInterval(21)).isEmpty); b.wipe()
        }
        t("same question, other listener", said(B, B, "What's the weather in Bali?") == "What's the weather in Bali?"); t("same question, nothing else heard", said(B, B, B) == "-"); t("the same order again is only that", said("Open Steam", "Open Steam", "Open Stream") == "-")
        do {
            let (e, b) = ear(); e.began(B, now: now); let q = e.hear("No, I said Boston", now: now.addingTimeInterval(5)); t("hears the wrong one again: \(q)", q == .ask("I keep hearing Boston. Can you spell it?"))
            let r = e.hear("B A L I", now: now.addingTimeInterval(9)); t("spelled: \(r)", r == .instead("What's the weather in Bali?"))
            e.began(B, now: now.addingTimeInterval(200)); _ = e.hear("No, I said Boston", now: now.addingTimeInterval(205)); let y = e.hear("Yes", now: now.addingTimeInterval(209)); t("it was right: \(y)", y == .instead(B)); b.wipe()
        }
        // Two as likely.
        let P = "What's the weather in Bali?", R = "What's the weather in Bari?"
        func answer(_ s: String, _ other: String = "") -> String { let (e, b) = ear(); defer { b.wipe() }; guard e.ask(P, R, now: now) == "Bali or Bari?" else { return "not asked" }; switch e.hear(s, other, now: now.addingTimeInterval(4)) { case .go: return "-"; case .redo(let x, _): return "redo " + x; case .instead(let x): return x; case .ask(let q): return "ask " + q } }
        for (s, w) in [("Bali", P), ("Bari.", R), ("The first one", P), ("First.", P), ("the second one", R), ("Bali please", P), ("I said Bali", P), ("Neither", "ask Which one, then? You can spell it."), ("Neither of them.", "ask Which one, then? You can spell it."), ("No", "ask Which one, then? You can spell it."), ("No, Bologna", "What's the weather in Bologna?"), ("Yes", "ask Bali or Bari? Say first or second."), ("Open Steam", "-"), ("What time is it?", "-")] { let r = answer(s); t("answer \(s) -> \(r)", r == w) }
        t("answer by the other listener", answer("Barley", "Bali") == P || answer("Barley", "Bali").hasPrefix("ask")); let (e, k) = ear()
        t("no question about sending", e.ask("Send a message to Bali", "Send a message to Bari") == nil); t("no question about two things", e.ask("What's the weather in Bali?", "Who won the game?") == nil)
        _ = e.ask(P, R, now: now); _ = e.hear("Neither", now: now.addingTimeInterval(3)); let n = e.hear("Barley", now: now.addingTimeInterval(6)); t("after neither, a name: \(n)", n == .instead("What's the weather in Barley?"))
        _ = e.ask(P, R, now: now); t("too late to be an answer", e.hear("Bali", now: now.addingTimeInterval(100)) == .go); k.wipe()
        // Remembered.
        let (m, b) = ear(); m.began(R, now: now); _ = m.hear("No, I said Bali", now: now.addingTimeInterval(4)); t("kept as two words: \(b.all)", b.all.map(\.heard) == ["Bari"] && b.all.map(\.meant) == ["Bali"])
        let later = now.addingTimeInterval(4000); t("once: asks", m.hear("What time is it in Bari?", now: later) == .ask("Bari or Bali?")); m.forget(); t("once, and the other heard it", m.hear("What time is it in Bari?", "What time is it in Bali?", now: later) == .instead("What time is it in Bali?"))
        b.add("Bari", "Bali"); m.forget(); t("twice: at once", m.hear("What time is it in Bari?", now: later) == .instead("What time is it in Bali?")); t("not in a message", m.hear("Send a message to Bari", now: later) == .go); t("other words stay", m.hear("What time is it in Paris?", now: later) == .go)
        let copy = Misheard.Book(b.url); t("read back", copy.all.count == 1); m.forget(); m.began(P, now: later); _ = m.hear("No, I said Bari", now: later.addingTimeInterval(5)); t("taken back", b.all.isEmpty)
        b.add("card", "car"); m.forget(); t("an ordinary word stays", m.hear("Search for card games", now: later) == .go); m.forget(); t("unless the other heard it", m.hear("Search for card games", "Search for car games", now: later) == .instead("Search for car games")); b.wipe()
        b.add("Boston", "Bali"); m.forget(); t("far apart: never by itself", m.hear(B, now: later) == .go); m.forget(); t("far apart, but the other heard it", m.hear(B, P, now: later) == .instead(P)); b.add("1234", "1235"); b.add("a b c d", "a b c e"); b.add("fifty", "fifteen"); t("no numbers or sentences", b.all.count == 1)
        for i in 0..<80 { b.add("Bar" + String(UnicodeScalar(97 + i % 26)!) + String(UnicodeScalar(97 + i / 26)!), "Bali") }; t("small", b.all.count <= Misheard.Book.most); b.wipe(); t("gone", b.all.isEmpty && !FileManager.default.fileExists(atPath: b.url.path))
        #if !ALONE
        app(t)
        #endif
    }
    #if !ALONE
    /// The same through the app itself, up to where the AI would begin.
    private static func app(_ t: (String, Bool) -> Void) {
        let m = Model(); func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func say(_ s: String, _ other: String = "") { m.voice.heard(s, other); wait(0.05) }
        func fresh() { m.stop(); m.fresh(); m.ear.forget(); Misheard.book.wipe(); wait(0.05) }
        fresh(); say("What's the weather in Boston?"); say("No, I said Bali"); t("app: asks again with Bali: \(m.tools.request)", m.tools.request == "What's the weather in Bali?")
        fresh(); say("Set a timer for 50 minutes"); let one = Timers.shared.all.map(\.name); say("I said fifteen, not fifty"); let two = Timers.shared.all.map(\.name); t("app: one timer, the right one: \(one) \(two)", one == ["50 minute timer"] && two == ["15 minute timer"]); _ = Timers.shared.act("timer-all")
        fresh(); say("Make a new holder called receipts"); say("No, I said folder"); t("app: folder: \(m.tools.request)", m.tools.request == "Make a new folder called receipts")
        fresh(); say("Send a message to Ben"); say("No, I said Dan"); t("app: a message goes the usual way: \(m.tools.request)", !m.tools.request.contains("Send a message to Dan") && m.tools.request.contains("Dan"))
        fresh(); t("app: asks", m.unsure("What's the weather in Bali?", "What's the weather in Bari?") && m.note == "Bali or Bari?" && m.question == nil); say("the second one"); t("app: the second: \(m.tools.request)", m.tools.request == "What's the weather in Bari?")
        fresh(); _ = m.unsure("What's the weather in Bali?", "What's the weather in Bari?"); say("Neither"); t("app: neither: \(m.note ?? "-")", m.note?.hasPrefix("Which one") == true && m.tools.request.isEmpty)
        fresh(); _ = m.unsure("What's the weather in Bali?", "What's the weather in Bari?"); say("Stop"); say("What's two plus two?"); t("app: something else: \(m.tools.request)", m.tools.request == "What's two plus two?")
        Misheard.book.add("Bari", "Bali"); m.submit("forget everything you've learned"); t("app: forgotten when told to", Misheard.book.all.isEmpty); fresh()
        for s in ["Send a message to Omar", "Call Fatima", "Delete the file Boston", "Buy tickets to Boston", "Pay Ben 50 dollars", "Email Ben", "Post this on Reddit", "Search for Boston and send it to Ben", "Empty the trash", "Install Steam", "Subscribe to Netflix", "Restart my Mac", "Turn off the firewall", "Accept the call", "Unfollow Ben", "Move Boston to the trash", "Quit Word", "Order a pizza", "Book a flight to Bali", "Reply to Ben", "Share this with Ben", "Sign out", "Reserve a table", "Make a payment to Ben", "Make a reservation at Nobu", "Make an account on Reddit", "Create a post about cats", "Make a call to Ben", "Donate to Ben", "Turn on dark mode"] { t("app: not by itself: \(s)", !Misheard.gentle(s)) }
        for s in ["What's the weather in Bali?", "How hot is it in Doha?", "Will it rain in Beirut this weekend?", "Search YouTube for space rockets", "Open Spotify", "Find flights from Amman to Cairo", "Show me Phuket on the map", "Play Hello by Adele"] { t("app: harmless: \(s)", Misheard.harmless(s)) }
    }
    #endif
}
#endif
