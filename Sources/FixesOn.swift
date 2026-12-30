#if TESTING
import AppKit

/// Eve was on and couldn't be seen, 30 December 2026: windows left on another desktop, turning on, and opening again after a crash. JARVIS_ONLY=fixes-on
enum FixesOn {
    /// A window that behaves as macOS did: left on one desktop, and showing it again or setting the same thing again doesn't help. Only a setting that was different for a moment does.
    @MainActor final class Left: NSWindow {
        var here = false, up = true, since = Date.distantFuture, fronts = 0, cures = true
        override var isVisible: Bool { up }
        override var isOnActiveSpace: Bool { here }
        override func orderFrontRegardless() { fronts += 1 }
        override var collectionBehavior: NSWindow.CollectionBehavior { didSet {
            if !collectionBehavior.contains(.canJoinAllSpaces) { since = Date() } else if cures, Date().timeIntervalSince(since) > 0.05 { here = true } } }
        init(_ b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]) { super.init(contentRect: .init(x: 0, y: 0, width: 9, height: 9), styleMask: .borderless, backing: .buffered, defer: true); isReleasedWhenClosed = false; collectionBehavior = b; since = .distantFuture }
    }
    static func run(_ t: (String, Bool) -> Void) {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        MainActor.assumeIsolated {
            let r = Roam.shared, keep = (r.windows, r.freed); defer { (r.windows, r.freed) = keep }
            var n = 0; r.freed = { n += 1 }
            let w = Left(), all = w.collectionBehavior; r.windows = { [w] }
            r.look(); t("once can be a desktop still sliding in", n == 0 && w.fronts == 0 && w.collectionBehavior == all)
            r.look(); wait(0.3); t("a window left behind is freed", w.here && n == 1 && w.fronts == 1); t("and keeps its setting", w.collectionBehavior == all)
            r.look(); r.look(); wait(0.2); t("then it is left alone", n == 1)
            w.here = false; r.look(); r.look(); wait(0.3); t("a second time as well", w.here && n == 2)
            let h = Left(); h.up = false; r.windows = { [h] }; n = 0; for _ in 0..<4 { r.look() }; wait(0.2); t("a closed bar stays closed", n == 0 && h.fronts == 0)
            let o = Left([.fullScreenAuxiliary]); r.windows = { [o] }; for _ in 0..<4 { r.look() }; wait(0.2); t("windows meant for one desktop stay there", n == 0)
            let s = Left(); s.cures = false; r.windows = { [s] }; for _ in 0..<12 { r.look(); wait(0.12) }; t("nothing helps on a locked screen, so it gives up: \(n)", n == 3)
            s.cures = true; r.soon(); wait(1.9); t("and tries again after waking", s.here)
        }
        // Looks every 0.08 s. Each part: how long, key down, seconds since typing, since clicking, pointer.
        func hold(_ on: Bool, _ x: [(Double, Bool, Double, Double, CGFloat)]) -> Double? {
            var h = Hold(), now = 100.0; for (d, down, typed, clicked, p) in x { var s = 0.0; while s < d { if h.see(alone: down, up: !down, on: on, now: now, typed: typed + s, clicked: clicked + s, at: .init(x: p, y: 0)) { return now - 100 }; s += 0.08; now += 0.08 } }; return nil }
        t("turning on doesn't wait for the key to come up", hold(false, [(3, true, 9, 9, 0)]).map { $0 < 0.95 } == true)
        t("turning off takes longer", hold(true, [(3, true, 9, 9, 0)]).map { $0 > 1.2 } == true)
        t("a hand on the trackpad: on", hold(false, [(0.4, true, 9, 9, 0), (1, true, 9, 9, 25)]) != nil); t("a hand on the trackpad: not off", hold(true, [(0.4, true, 9, 9, 0), (1.5, true, 9, 9, 25)]) == nil)
        for on in [true, false] {
            t("a capital letter", hold(on, [(0.3, true, 9, 9, 0), (2, true, 0, 9, 0)]) == nil); t("shift and click", hold(on, [(0.4, true, 9, 9, 0), (2, true, 9, 0, 0)]) == nil)
            t("moving to click", hold(on, [(0.4, true, 9, 9, 0), (2, true, 9, 9, 80)]) == nil); t("a tap", hold(on, [(0.3, true, 9, 9, 0), (1, false, 9, 9, 0)]) == nil)
        }
        t("Voice Control, on and off", CardKey.voiced(NSNumber(value: 1)) && !CardKey.voiced(NSNumber(value: 0)) && !CardKey.voiced(nil))
        // Starting on a sentence before it is surely over.
        for (x, y): (String, String) in [("What's the capital of Japan?", "what is the capital of Japan"), ("What's 5 plus 5?", "what's five plus five"), ("Hey Eve, open YouTube, please.", "open you tube"), ("How much is $20 in euros?", "how much is $20 in euros")] { t("the same request: \(x)", Ahead.same(x, y)) }
        for (x, y): (String, String) in [("When is Christmas Eve?", "When is Christmas?"), ("Send $5.50", "Send $550"), ("what's 5-3", "what's 53"), ("Delete the photo", "Don't delete the photo"), ("Open the file", "Open a file"), ("What's the weather?", "What's the weather in New York?"), ("turn it on", "turn it off"), ("set it to 1.5", "set it to 15"), ("is it -5", "is it 5"), ("", "")] { t("another request: \(x) / \(y)", !Ahead.same(x, y)) }
        for x in ["What's the capital of Japan?", "How many people live in Canada?", "Why is the sky blue?", "Scroll down a little bit."] { t("surely over: \(x)", Ahead.wait(x, x) != nil) }
        for x in ["What's the weather?", "Open the", "I want to make a video.", "So the thing is.", "Tell me about", "Search for cats and...", "If it rains.", "What is"] { t("not surely over: \(x)", Ahead.wait(x, x) == nil) }
        // The helper that opens eve again.
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("guard-\(UUID().uuidString)"), app = d.appendingPathComponent("my eve.app"), said = d.appendingPathComponent("said"), opener = d.appendingPathComponent("opener")
        try? FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try? "#!/bin/sh\necho \"$@\" >> \"\(said.path)\"\n".write(to: opener, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        func after(_ words: [String], _ s: Double = 0, look: Double = 0.7, at a: String? = nil) -> String {
            try? FileManager.default.removeItem(at: said); let h = Guard.start(app: a ?? app.path, opener: opener.path, after: s); words.forEach { Guard.tell(h, $0) }; wait(0.2)
            let early = FileManager.default.fileExists(atPath: said.path); try? h?.close(); wait(look); return early ? "too early" : ((try? String(contentsOf: said, encoding: .utf8)) ?? "").trimmingCharacters(in: .newlines) }
        t("a crash with the bar open", after(["quiet", "again"]) == "\(app.path) --args --again --back"); t("a crash out of sight", after(["again", "quiet"]) == "\(app.path) --args --quiet --back")
        t("quitting is quitting", after(["again", "bye"]) == ""); t("it never got as far as starting", after([]) == "")
        t("crashing again and again, it waits", after(["again"], 2) == ""); t("an app that was thrown away", after(["again"], at: d.path + "/gone.app") == "")
        t("the waits grow", [0, 1, 2, 3].map { Int(Awake.gap($0)) } == [0, 30, 120, 480])
        wait(1.6); try? FileManager.default.removeItem(at: d)
    }
}
#endif
