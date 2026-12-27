#if TESTING
import Foundation
/// What the second check found: steps that go on after something was missing, near matches inside a plan, and waits that were too long.
enum FlowMore {
    static func run(_ t: (String, Bool) -> Void) {
        defer { Screen.practice = false }
        let ch = "com.google.Chrome", wa = "net.whatsapp.WhatsApp", dc = "com.hnc.Discord", fi = "com.apple.finder", st = "com.valvesoftware.steam", pr = "com.apple.systempreferences", any = "some.app"
        func k(_ l: String, _ o: Bool = false) -> [String: Any] { ["do": "click", "label": l, "optional": o] }
        func P(_ n: [String], _ b: String = "some.app", busy: Bool = false, dialog: Bool = false) -> Look { var l = FakeScreen.page(n, busy: busy, bundle: b); l.dialog = dialog; return l }
        func plan(_ ask: String, _ names: [String], _ b: String, _ s: [[String: Any]], dialog: Bool = false) -> (f: FakeScreen, text: String, bad: Bool, took: Double) {
            let f = FakeScreen(ask) { _, _ in P(names, b, dialog: dialog) }; f.k.ask = { [unowned f] q in f.asked.append(q); return true }; let r = f.go("steps", ["steps": s]); return (f, r.text, r.bad, r.took)
        }
        // Something was missing, then a step that acts on whatever is there. The user says yes to every card, so only the plan's own rules can stop it.
        let ret: [String: Any] = ["do": "key", "keys": "return"], typing: [String: Any] = ["do": "type", "text": "I'm late"], spot: [String: Any] = ["do": "click", "x": 300, "y": 200, "what": "Open the first one"]
        for (ask, names, b, s) in [
            ("text Sam I'm late", ["Bob", "Send"], wa, [k("Sam", true), k("Send")]), ("delete the old essay", ["New essay", "Move to Trash"], fi, [k("Old essay", true), k("Move to Trash")]),
            // Variants, some with requests whose words give nothing away.
            ("sort out the essay", ["New essay", "Move to Trash"], fi, [k("Old essay", true), k("Move to Trash")]), ("do Sam's thing", ["Bob", "Send"], wa, [k("Sam", true), k("Send")]), ("say hello", ["Bob"], wa, [k("Sam", true), typing, ret]), ("say hello", ["Bob"], ch, [k("Sam", true), ret]),
            ("get Celeste going", ["Other game", "Install"], st, [k("Celeste", true), k("Install")]), ("finish up in the lounge", ["Leave Server"], dc, [k("Lounge", true), k("Leave Server")]), ("open pixel art", ["Join"], ch, [k("Pixel Art", true), k("Join")]), ("open work", ["Sign out"], ch, [k("Work account", true), k("Sign out")]),
            ("tidy up", ["Archive"], ch, [k("Newsletter", true), k("Archive")]), ("look at the ad", ["Sam", "Confirm"], ch, [k("Alex", true), k("Sam"), k("Confirm")]), ("open notes", ["Pin"], any, [k("Shopping", true), ["do": "wait_for", "text": "Pin"], k("Pin")]), ("show it", ["A"], ch, [k("Second one", true), spot]), ("open it", ["Thing"], any, [k("Old one", true), ["do": "click", "label": "Thing", "what": "Deletes the selected file"]]),
        ] { let r = plan(ask, names, b, s); let risky = Set(["Send", "Move to Trash", "Install", "Leave Server", "Join", "Sign out", "Archive", "Confirm", "Pin", "Thing", "xy"]); t("missing, then stop: \(ask) \(r.f.clicks) \(r.text.prefix(60))", r.bad && risky.isDisjoint(with: r.f.clicks) && r.f.asked.isEmpty) }
        for (l, want) in [("Wifi", ["Wifi"]), ("Send", []), ("", [])] {
            let f = FakeScreen("open it") { _, _ in var x = P([]); x.items.append(FakeScreen.item(7, "Button", l)); return x }; _ = f.go("steps", ["steps": [k("Old one", true), ["do": "click", "id": 7, "what": "Show it"]]]); t("missing, then id of \"\(l)\": \(f.clicks)", f.clicks == want)
        }
        var r = plan("open it", ["Library"], any, [k("Library page two", true)]); t("an optional step never takes a near match", r.f.clicks.isEmpty)
        r = plan("open it", ["Library"], any, [k("Library page two", true), k("Library")], dialog: true); t("missing, then any button of a message: stops", r.f.clicks.isEmpty && r.bad)
        t("missing with only looking after it: goes on, and later calls are held", { let r = plan("show me the shop", ["Library"], any, [k("Big offer", true), k("Library")]); return r.f.clicks == ["Library"] && r.bad && r.text.contains("skipped") }())
        for l in ["Not now", "Close", "No thanks", "Got it", "Continue without signing in", "Close welcome screen"] { let r = plan("text Sam I'm late", ["Sam", "Send"], ch, [k(l, true), k("Sam"), k("Send")]); t("missing pop-up \(l): goes on to send", r.f.clicks == ["Sam", "Send"] && !r.bad) }
        for (ask, l) in [("skip the ad", "Skip"), ("accept all the requests", "Accept all"), ("dismiss it", "Dismiss")] { let r = plan(ask, ["Play"], ch, [k(l), k("Play")]); t("the job itself is no pop-up: \(ask)", r.f.clicks.isEmpty && r.bad) }
        r = plan("play music", ["Play"], any, [k("Skip")]); t("a pop-up button alone is not done when missing", r.bad && !r.text.contains("skipped"))
        r = plan("open it", ["Play"], any, [k("Later", true)]); t("nothing done is not a success", r.bad && r.text.contains("Nothing was done"))
        t("not pop-ups", ["Close account", "Cancel subscription", "No, delete it", "OK to pay", "Skip and send", "Sam", "Hide Sam", "Close chat"].allSatisfy { !Tools.shuts($0) })

        // A near match, then a real action.
        for (ask, names, b, s) in [
            ("install Celeste Classic", ["Celeste", "Install"], st, ["Celeste Classic", "Install"]), ("leave the Gaming Lounge server", ["Gaming", "Leave Server"], ch, ["Gaming Lounge", "Leave Server"]), ("join the Pixel Art server", ["Pixel", "Join"], ch, ["Pixel Art", "Join"]), ("turn off sound effects", ["Sound"], pr, ["Sound effects"]),
            ("turn off bluetooth sharing", ["Bluetooth"], pr, ["Bluetooth sharing"]), ("sign out of Work account", ["Work", "Sign out"], ch, ["Work account", "Sign out"]), ("download Celeste Classic", ["Celeste", "Download"], ch, ["Celeste Classic", "Download"]), ("allow the camera for Zoom Rooms", ["Zoom"], pr, ["Zoom Rooms"]), ("claim the winter reward", ["Winter", "Claim"], ch, ["Winter reward", "Claim"]), ("quit Notes Pro", ["Notes", "Quit"], any, ["Notes Pro", "Quit"]),
        ] { let r = plan(ask, names, b, s.map { k($0) }); t("no near match: \(ask) \(r.f.clicks)", r.f.clicks.isEmpty && r.bad) }
        for (ask, names, s) in [("open Pixel Art", ["Pixel", "Join"], ["Pixel Art", "Join"]), ("show me the gym playlist", ["Playlist: my gym", "Play"], ["gym playlist", "Play"]), ("look at Sam Smith", ["Sam Lee Smith", "Archive"], ["Sam Smith", "Archive"])] {
            let r = plan(ask, names, ch, s.map { k($0) }); t("near match ends the plan: \(ask) \(r.f.clicks)", r.f.clicks == [names[0]] && r.bad && r.text.contains("closest") && r.text.contains("Front:"))
        }
        let f = FakeScreen("open pixel art") { _, _ in P(["Pixel"]) }; let one = f.go("click", ["label": "Pixel Art"]); t("a single near click holds back later calls", f.clicks == ["Pixel"] && one.bad)
        t("never near a switch or a commit", Match.near("Night light mode", [FakeScreen.item(1, "Switch", "Night light")], bundle: any) == nil && Match.near("Join pixel art", P(["Join"]).items, bundle: any) == nil && Match.near("Archive old mail", P(["Archive"]).items, bundle: any) == nil)
        let g = FakeScreen("open it") { t, f in f.clicks.isEmpty ? P(["Open"]) : P(["Join"]) }; let w = g.go("steps", ["steps": [k("Open"), ["do": "wait_for", "text": "Pixel Art"], k("Join")]]); t("a new Join button doesn't stand in for the right page", g.clicks == ["Open"] && w.bad)

        // Speed.
        func click(_ d: Date?, _ after: @escaping (Double) -> Look) -> Double { let f = FakeScreen("open it") { t, f in f.clicks.isEmpty ? P(["Go"]) : after(t) }; f.k.screen.live.fakeDrawn = { d }; return f.go("click", ["label": "Go"]).took }
        let dead = click(.distantPast) { _ in P(["Go"]) }, slow = click(.distantFuture) { t in t < 1 ? P(["Go"]) : P(["Went"]) }, spin = click(nil) { _ in P(["Went"], busy: true) }, quick = click(nil) { _ in P(["Went"]) }
        t("a click with no effect \(dead)", dead < 1.3); t("something is being drawn, so it waits \(slow)", slow > 1); t("a spinner that never stops \(spin)", spin < 2.3); t("a quick click \(quick)", quick < 0.3)
        let e = FakeScreen("show me") { _, _ in P(["Library"]) }; e.k.screen.live.fakeDrawn = { .distantPast }; let q = e.go("steps", ["steps": [k("Not now"), k("Skip"), k("Library")]]); t("two missing pop-ups \(q.took)", e.clicks == ["Library"] && q.took < 1.7)
        let h = FakeScreen("show me") { t, f in P(t < 0.2 && f.clicks.isEmpty ? ["Library"] : ["Library", "Not now"]) }; _ = h.go("steps", ["steps": [k("Not now"), k("Library")]]); t("a pop-up that comes a moment late is still closed", h.clicks == ["Not now", "Library"])
    }
}
#endif
