#if TESTING
import AppKit
/// The first-run steps, with pretend switches. Nothing real is asked for or opened. JARVIS_ONLY=setup
enum SetupTests {
    static func run(_ check: (String, Bool) -> Void) {
        func t(_ w: String, _ ok: Bool) { check("setup: " + w, ok) }
        let none = Setup.read("ask,off,off"), all = Setup.read("on,on,on"), t0 = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
        func again(_ g: Guide) -> Guide { var n = Guide(); n.kept = try! JSONDecoder().decode(Guide.Kept.self, from: JSONEncoder().encode(g.kept)); return n }
        // Somebody who has everything never sees it.
        var g = Guide(); t("nothing to do", g.open(all, t0) == .nothing && g.card(all) == nil && g.kept.seen == 0)
        // A fresh Mac, start to finish.
        g = Guide(); var s = none
        let desk = CGRect(x: 0, y: 60, width: 1470, height: 860), small = NotePanel.spot(.init(width: 200, height: 90), desk), tall = NotePanel.spot(.init(width: 520, height: 300), desk)
        t("notes stay put", small.minX == tall.minX && small.maxY == tall.maxY && desk.contains(small) && desk.contains(tall))
        t("starts", g.open(s, t0, all: true) == .going && g.card(s) == .init(text: "Hi, I'm eve! Turn on the microphone so we can talk.", detail: "I only listen while I'm open.", button: "Turn on", progress: "1 of 3"))
        t("pop-up", g.press(s, t0) == .ask(.mic) && g.card(s)?.text == "Press Allow and we're good to go." && g.card(s)?.button == nil)
        t("waits for an answer", g.tick(s, at(500)) == .going && g.step == .mic && !g.stuck)
        s.mic = .on; t("heard", g.tick(s, at(501)) == .going && g.card(s) == .init(text: "Next, clicking and typing, so I can do jobs for you.", detail: "Press Esc twice to stop me any time.", button: "Open Settings", progress: "2 of 3"))
        t("control asks", g.press(s, at(502)) == .ask(.control) && g.card(s)?.text == "Find eve in the list and switch it on.")
        t("not stuck yet", g.tick(s, at(530)) == .going && !g.stuck)
        s.control = .on; t("clicks", g.tick(s, at(531)) == .going && g.card(s) == .init(text: "Last one: screen access, so I can find the right buttons.", detail: "Your Mac calls this recording. Only your AI sees it, and I don't save any.", button: "Open Settings", progress: "3 of 3"))
        t("sight asks", g.press(s, at(532)) == .ask(.sight) && g.card(s)?.button == "Continue"); t("no hurry", g.tick(s, at(900)) == .going && !g.stuck)
        t("reopen", g.press(s, at(901)) == .reopen)
        // Restarted by the button or by macOS itself.
        var b = again(g); s.sight = .on; t("ready after a restart", b.open(s, at(905)) == .ready && b.card(s) == nil); b = again(b); t("said once", b.open(s, at(910)) == .nothing)
        s.sight = .off; b = again(g); t("still can't see", b.open(s, at(905)) == .going && b.stuck && b.card(s)?.button == "Reset it" && b.card(s)?.progress == "3 of 3")
        t("fix", b.press(s, at(906)) == .fix(.sight)); b = again(b); t("afresh", b.open(s, at(908)) == .going && !b.stuck && b.card(s) == .init(text: "Last one: screen access, so I can find the right buttons.", detail: "Your Mac calls this recording. Only your AI sees it, and I don't save any.", button: "Open Settings", progress: "3 of 3"))
        b = again(g); s.sight = .on; t("much later", b.open(s, at(9000)) == .nothing)
        g.close(); s.sight = .off; t("closed and opened, not restarted", g.open(s, at(902)) == .going && !g.stuck && g.card(s)?.progress == "3 of 3")
        // A switch that is on but does nothing.
        g = Guide(); s = Setup.read("on,off,on"); _ = g.open(s, t0, all: true); t("one step has no count, and isn't next", g.card(s)?.progress == "" && g.card(s)?.text == "Switch on clicking and typing, so I can do jobs for you."); _ = g.press(s, t0); _ = g.press(s, at(30))
        t("stuck", g.tick(s, at(41)) == .going && g.card(s) == .init(text: "This switch needs a quick reset.", detail: "Not on yet? Just switch it on.", button: "Reset it")); t("fixes control", g.press(s, at(42)) == .fix(.control) && !g.stuck && g.card(s)?.text == "Find eve in the list and switch it on.")
        t("time to do it", g.tick(s, at(60)) == .going && !g.stuck); s.control = .on; t("fixed", g.tick(s, at(61)) == .ready)
        g = Guide(); s = Setup.read("on,dead,on"); _ = g.open(s, t0, all: true); _ = g.tick(s, at(1)); t("dead at once", g.stuck && g.card(s) == .init(text: "This switch needs a quick reset.", button: "Reset it"))
        g = Guide(); s = Setup.read("off,on,on"); _ = g.open(s, t0); t("microphone was refused before", g.card(s)?.button == "Open Settings" && g.press(s, t0) == .ask(.mic) && !g.popup && g.tick(s, at(1)) == .going && g.step == .mic)
        // Skipping, and never nagging.
        g = Guide(); s = none; _ = g.open(s, t0, all: true); _ = g.press(s, t0); s.mic = .off; t("Don't Allow moves on", g.tick(s, at(2)) == .going && g.step == .control)
        t("skip", g.skip(s, at(3)) == .going && g.step == .sight); t("skipped all", g.skip(s, at(4)) == .nothing); g = again(g); t("stays skipped", g.open(s, at(5)) == .nothing && g.open(s, at(90_000)) == .nothing)
        g = Guide(); s = none; var shown = 0; for d in 0..<9 { g = again(g); if g.open(s, at(Double(d) * 90_000)) == .going { shown += 1 } }; t("ignored \(shown) times", shown == Guide.most)
        s.mic = .on; g = again(g); t("the other two wait for a job that needs them", g.open(s, at(1_000_000)) == .nothing && g.card(s) == nil)
        // What a new user sees: the microphone, then nothing more until something needs it.
        g = Guide(); s = none; t("only the microphone at first", g.open(s, t0) == .going && g.step == .mic && g.card(s)?.progress == ""); _ = g.press(s, t0); s.mic = .on; t("then ready", g.tick(s, at(2)) == .ready && g.step == nil && g.card(s) == nil)
        for d in 1..<6 { g = again(g); t("opened again \(d): asks nothing", g.open(s, at(Double(d) * 90_000)) == .nothing) }
        g = again(g); t("everything, from the menu", g.open(s, at(900_000), all: true) == .going && g.card(s)?.progress == "1 of 2")
        for w in ["open chrome", "Open Google Chrome.", "can you open my downloads please", "open my downloads", "hey eve, open Safari", "could you please launch Spotify", "go to youtube", "show me my documents folder"] { t("only opens: " + w, Tools.onlyOpens(w)) }
        for w in ["open chrome and search for cats", "open my downloads, then delete the first file", "open Notes and write milk", "click the first video", "what's on my screen", "open the second email and read it", "turn on dark mode", "summarise this page"] { t("more than opening: " + w, !Tools.onlyOpens(w)) }
        // It worked, then went away, for instance after a rebuild.
        g = Guide(); s = none; _ = g.open(s, t0, all: true); for _ in 0..<3 { _ = g.skip(s, t0) }; _ = g.open(all, at(10)); s = Setup.read("on,off,on"); g = again(g); t("lost after an update: asked by the job, not at the start", g.open(s, at(20)) == .nothing)
        live(t)
    }
    /// The same through the real app's model: what is on screen, and in what order.
    private static func live(_ t: (String, Bool) -> Void) {
        func wait(_ s: Double, _ until: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while Date() < e, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        let before = (Setup.pretend, Setup.saved); defer { (Setup.pretend, Setup.saved) = before }
        Setup.pretend = nil; let q = Model(); q.setup.open(true) {}; t("other tests are left alone", q.card == nil && q.setup.mayListen)
        Setup.saved = .init(plan: [0, 1, 2], at: Date()); Setup.pretend = Setup.read("ask,off,off")
        let m = Model(); wait(3); m.clearNote(); var listened = 0, after = 0; let done = { listened += 1 }
        m.setup.open(false, done: done); t("holds the place", m.card == .init() && !m.setup.mayListen)
        m.needSignIn = true; m.tell("Sign in once.", stay: true); m.setup.after { after += 1 }
        m.setup.open(true, done: done); t("on top of signing in", m.card?.progress == "1 of 3" && m.note == "Sign in once." && after == 0)
        m.setup.press(); Setup.pretend!.mic = .on; wait(2) { m.card?.progress == "2 of 3" }; t("moves on by itself", m.card?.progress == "2 of 3" && !m.setup.mayListen && m.setup.did == [.ask(.mic)])
        m.setup.stepAside(); wait(0.4); t("out of the way", m.card == nil && m.setup.active); m.clearNote(); wait(2) { m.card != nil }; t("comes back", m.card?.progress == "2 of 3")
        m.setup.close(); t("closed", m.card == nil && !m.setup.active); m.setup.open(true, done: done); t("opened again", m.card?.progress == "2 of 3")
        m.tell("Sign in once.", stay: true); Setup.pretend!.control = .on; wait(2) { m.card?.progress == "3 of 3" }; m.setup.skip()
        t("then signing in", m.card == nil && m.note == "Sign in once." && after == 1); wait(3.5) { listened > 0 }; t("signing in stays, and the microphone may go on", m.note == "Sign in once." && listened == 1 && m.setup.mayListen)
        m.needSignIn = false; m.clearNote(); m.setup.again(); t("from the menu", m.card?.text == "Switch on screen access, so I can find the right buttons."); m.setup.press(); Setup.pretend!.sight = .on; wait(2) { m.note != nil }; t("ready", m.note == "All set! Try saying: open my downloads" && m.card == nil)
        // What the notes promise. Esc twice stops a job; one press, or two slow ones, doesn't.
        let d = AppDelegate(), e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        d.m.tools.begin(); d.m.busy = true; d.esc(e); t("one Esc", d.m.busy && !d.m.tools.stopped); d.lastEsc = Date().addingTimeInterval(-3); d.esc(e); t("slow Esc", d.m.busy && !d.m.tools.stopped); d.esc(e); t("Esc twice stops", !d.m.busy && d.m.tools.stopped)
        m.brain.reset(); q.brain.reset(); d.m.brain.reset(); once(t, wait)
    }
    /// Each permission is asked for one time, whatever the user did about it.
    private static func once(_ t: (String, Bool) -> Void, _ wait: (Double, () -> Bool) -> Void) {
        let keys = ["askedControl", "askedSight", "reopenedToSee"], clean = { for k in keys { Permissions.store.removeObject(forKey: k) } }; clean(); Screen.pretend = (false, false); Permissions.pretendSees = false; Permissions.reopened = 0
        defer { clean(); Screen.pretend = nil; Permissions.pretendSees = false; _ = Permissions.sees() }
        Setup.pretend = nil; let m = Model(); m.tools.need = { [weak m] n in DispatchQueue.main.async { m?.need(n, again: true) } }; wait(1) { false }; m.clearNote()
        m.need(.control, again: true); t("clicking is asked for", m.note?.hasPrefix("To do that, I need clicking") == true && m.noteButton != nil && Permissions.asked(.control)); m.clearNote(); m.stop()
        for n in 0..<3 { m.need(.control, again: true); t("not asked again \(n)", m.note?.hasPrefix("I can't click or type yet") == true && m.noteButton == nil); m.clearNote() }
        m.need(.control, again: false); t("still in the menu", m.note?.hasPrefix("Let's get clicking") == true); m.clearNote(); m.stop()
        func shot() -> String { let tools = m.tools; tools.begin(); var out = "", over = false; Task.detached { let d = await tools.run("screenshot", [:]); out = ((d["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "picture"; over = true }; wait(6) { over }; return out }
        Screen.pretend = (true, false); m.need(.sight, again: true); t("seeing is asked for", m.note?.hasPrefix("To do that, I need screen access") == true && Permissions.asked(.sight)); m.clearNote(); m.stop()
        for n in 0..<3 { let r = shot(); wait(0.3) { false }; t("a picture is wanted again \(n): \(r.prefix(60)) | \(m.note ?? "-")", r == Tools.blind && m.note == nil) }
        // Switched on, but this eve was opened too early to know.
        Permissions.pretendSees = true; let r = shot(); wait(2) { Permissions.reopened > 0 }; t("already on: it reopens and says nothing", r == Tools.wait && Permissions.reopened == 1 && m.note == nil); _ = shot(); wait(0.5) { false }; t("never round and round", Permissions.reopened == 1)
        clean(); Permissions.pretendSees = false; _ = Permissions.sees(); m.clearNote(); m.stop(); m.need(.sight, again: false); Permissions.pretendSees = true; wait(5) { Permissions.reopened > 1 }; t("switched on while the note is up: carries on by itself", Permissions.reopened == 2); m.stop(); m.brain.reset()
    }

    /// Walks through every step in the running app with pretend switches and takes a picture of each note. JARVIS_SETUP=ask,off,off JARVIS_SETUPPIC=/folder/name-
    static func show(_ d: AppDelegate, _ path: String) {
        let m = d.m; var n = 0
        func pic(_ name: String) {
            let w = d.notes.panel, v = w.contentView!; n += 1; guard w.isVisible, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("step \(n) \(name): no note"); return }
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)\(n)-\(name).png"))
            print("step \(n) \(name): \(m.card?.text ?? m.note ?? "-") | fits \(v.fittingSize == w.frame.size) | on screen \(w.screen?.visibleFrame.contains(w.frame) ?? false) | microphone \(m.voice.on)")
        }
        let steps: [(String, () -> Void)] = [
            ("microphone", {}), ("press-allow", { m.setup.press() }), ("control", { Setup.pretend!.mic = .on }), ("control-settings", { m.setup.press() }), ("control-stuck", { Setup.pretend!.control = .dead }),
            ("sight", { Setup.pretend!.control = .on }), ("sight-settings", { m.setup.press() }), ("just-in-time-control", { Setup.pretend!.control = .on; m.tell("To do that, I need clicking and typing switched on.", stay: true, button: .init(name: "Open Settings") {}, detail: Guide.stops); m.card = nil; m.setup.stepAside() }), ("just-in-time-screen", { m.tell("To do that, I need screen access switched on.", stay: true, button: .init(name: "Open Settings") {}, detail: Guide.sees) }), ("after", { m.clearNote(); if ProcessInfo.processInfo.environment["JARVIS_SETUPSIGNED"] != nil { m.needSignIn = false; m.clearNote() }; Setup.pretend!.sight = .on })]
        for (k, x) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(k) * 1.6) { x.1(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { pic(x.0); if k == steps.count - 1 { fflush(stdout); NSApp.terminate(nil) } } } }
    }
}
#endif
