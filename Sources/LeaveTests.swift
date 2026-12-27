#if TESTING
import AppKit

/// Finishing as soon as the page asked for is on its way, and only then.
enum LeaveTests {
    static func run(_ t: (String, Bool) -> Void) {
        let ch = "com.google.Chrome"
        func page(_ l: [String], _ title: String, loading: Bool = false, dialog: Bool = false, _ b: String) -> Look { var p = FakeScreen.page(l, title: title, loading: loading, bundle: b); p.dialog = dialog; return p }
        /// A page that starts loading 0.2 s after Return and takes 4 s.
        func go(_ ask: String, then: String = "done", bundle: String = "com.google.Chrome", starts: Bool = true, dialog: Bool = false, more: Bool = false) -> (r: (text: String, bad: Bool, took: Double), plain: Bool) {
            var at: Date?
            let f = FakeScreen(ask) { _, _ in
                guard let at, starts else { return page(["Home", "News"], "Start", bundle) }; let s = Date().timeIntervalSince(at)
                return s < 0.2 ? page(["Home", "News"], "Start", bundle) : s < 4 ? page(["Home", "News"], "Start", loading: true, dialog: dialog, bundle) : page(["Funny cat", "Cat video", "Filters", "More cats"], "Results", bundle)
            }
            f.k.screen.fakeDo = { n, _ in if n == "press_key" { at = Date(); return "Pressed return." }; return nil }
            var steps: [[String: Any]] = [["do": "key", "keys": "return"]]; if more { steps.append(["do": "click", "label": "Funny cat"]) }
            let r = f.go("steps", ["steps": steps, "then": then]); return (r, f.plain)
        }
        let a = go("search for funny cats"); t("leave: search ends at once: \(a.r)", !a.r.bad && a.r.took < 1.2 && a.plain); print("page takes 4 s; plain search ends after", String(format: "%.1f s", a.r.took))
        let b = go("what is the first funny cats result"); t("leave: a question waits: \(b.r.took)", b.r.took > 3); print("a question about the page still waits", String(format: "%.1f s", b.r.took))
        let c = go("search for funny cats", then: "answer"); t("leave: an answer waits: \(c.r.took)", c.r.took > 3)
        let d = go("search for funny cats", bundle: "some.app"); t("leave: only in a browser: \(d.r.took)", d.r.took > 3)
        let e = go("search for funny cats", starts: false); t("leave: nothing happened isn't cut short: \(e.r.took)", e.r.took > 1)
        let g = go("search for funny cats", dialog: true); t("leave: a dialog isn't left: \(g.r.took)", g.r.took > 3)
        let h = go("search for funny cats and open the first", more: true); t("leave: more steps wait for the page: \(h.r.text.prefix(90))", h.r.text.contains("Clicked \"Funny cat\""))
        for s in ["open youtube", "take me to my youtube history", "google cheap flights", "go to my roblox profile", "show me pictures of dogs"] { t("goes: " + s, Proof.goes(s)) }
        for s in ["open spotify and play drake", "join the server", "send mum a text", "go to amazon and buy a cable", "find the game and join it", "how do I open a file", "turn on dark mode", "delete that", "go and book a table", "open the form and submit it", "sign in to google"] { t("doesn't only go: " + s, !Proof.goes(s)) }
        let f = Feed(); f.add(#"{"steps":[{"do":"key","keys":"return"}]"#); t("closes: not known yet", !f.closes(0)); f.add(#","then":"done"}"#); f.end(); t("closes: last", f.closes(0) && !f.closes(1))
        let i = Feed(); i.add(#"{"steps":[{"do":"type","text":"],\"then\":\"done\"}"}],"then":"more"}"#); i.end(); t("closes: words don't count", !i.closes(0))
        let j = Feed(); j.add(#"{"then":"done","steps":[{"do":"key","keys":"return"},{"do":"key","keys":"tab"}]}"#); j.end(); t("closes: said first", j.closes(1) && !j.closes(0))
        let k = Feed(); k.add(#"{"steps":[{"do":"key","keys":"return"}],"then":"done"}"#); k.end(broken: true); t("closes: not when cut off", !k.closes(0))
    }
}
#endif
