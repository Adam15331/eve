#if TESTING
import AppKit
/// How long Eve goes on waiting once the screen is really there, on pretend screens that change over time. JARVIS_ONLY=pace prints the table.
enum PaceTests {
    /// What a pretend screen shows a number of seconds after the click, and what the live view would say.
    struct Case {
        var name = "", ready = 0.0, role = "Button", app = false, target = ""        // `target`: the step after the click, if any
        var old: Look, look: (Double) -> Look
        var draws: [Double] = [0.03], always = false        // when something small is drawn; `always`: a video that never stops
        var nothing = false                                  // the click does nothing, so only the time counts
        var most = 0.5                                       // the most that may be lost
        var next: [String: Any] = [:]
        var known = false                                    // too early is accepted: nothing on the screen tells
    }
    static func page(_ names: [String], _ title: String, filler: Int = 8, role: String = "Button", app: Bool = false, loading: Bool = false, busy: Bool = false) -> Look {
        var l = FakeScreen.page(names, filler: filler, title: title, loading: loading, busy: busy); if app { l.page = false }
        for n in l.items.indices { l.items[n].page = !app; if l.items[n].label == "Go" { l.items[n].role = "AX" + role } }; return l
    }
    static func cases() -> [Case] {
        var out: [Case] = []
        for app in [false, true] { for d in [0.2, 0.5, 0.9, 1.5, 3] { for flag in app ? [false] : [false, true] { for plan in [false, true] {
            if d == 3, !flag { continue }        // nothing on the screen says that it is coming
            if d == 1.5, app { continue }
            let old = page(["Go", "Home", "Other"], "Old", role: app ? "Button" : "Link", app: app)
            out.append(Case(name: "\(app ? "app" : "web") page after \(d) s\(flag ? ", says it's loading" : "")", ready: d, role: app ? "Button" : "Link", app: app, target: plan ? "Target" : "", old: old, look: { t in
                t < d ? { var o = old; o.loading = flag && t > 0.12; return o }() : page(["Target", "Home", "Else"], "New", app: app) }, draws: [0.03, d], known: d == 1.5 && !flag && !plan))
        } } } }
        for plan in [false, true] {
            let goal = plan ? "Target" : "", old = page(["Go", "Home"], "Old", role: "Link"), new = page(["Target", "Home", "Else"], "New")
            for flag in [false, true] { out.append(Case(name: "skeleton at 0.4, contents at 0.8\(flag ? ", loading" : "")", ready: 0.8, role: "Link", target: goal, old: old, look: { $0 < 0.4 ? old : $0 < 0.8 ? page(["Home"], "New", filler: 2, loading: flag) : new }, draws: [0.03, 0.4, 0.8])) }
            for flag in [false, true] { out.append(Case(name: "shimmering skeleton at 0.4, contents at 1.1\(flag ? ", loading" : "")", ready: 1.1, role: "Link", target: goal, old: old, look: { $0 < 0.4 ? old : $0 < 1.1 ? page(["Home"], "New", filler: 2, loading: flag) : new }, draws: [0.03] + (4...11).map { Double($0) / 10 })) }
            out.append(Case(name: "spinner that never stops", ready: 0.5, target: goal, old: old, look: { t in t < 0.5 ? { var o = old; o.busy = t > 0.1; return o }() : page(["Target", "Home", "Else"], "New", busy: true) }, always: true, most: 0.9))
            out.append(Case(name: "says it's loading for ever", ready: 0.6, target: goal, old: old, look: { t in t < 0.6 ? { var o = old; o.loading = t > 0.1; return o }() : page(["Target", "Home", "Else"], "New", loading: true) }, always: true, most: 1.2))
            out.append(Case(name: "video page, words always changing", ready: 0.6, target: goal, old: old, look: { t in t < 0.6 ? old : page(["Target", "Home", "Else", "Caption " + String(UnicodeScalar(97 + UInt8(Int(t * 8) % 26)))], "New") }, always: true, most: 1.1))
            out.append(Case(name: "menu opens in place", ready: 0.12, target: goal, old: old, look: { t in t < 0.12 ? old : page(["Go", "Home", "Target", "Two"], "Old", role: "Link") }, draws: [0.03, 0.12]))
        }
        let both = page(["Go", "Target"], "Old", role: "Link"), bothApp = page(["Go", "Target"], "Old", app: true)
        for d in [0.3, 0.6, 0.9] { out.append(Case(name: "web: old page has the same button, \(d) s", ready: d, role: "Link", target: "Target", old: both, look: { $0 < d ? both : page(["Target", "Else"], "New") }, draws: [0.03, d])) }
        out.append(Case(name: "web: old page has the same button, 1.5 s, loading", ready: 1.5, role: "Link", target: "Target", old: both, look: { t in t < 1.5 ? { var o = both; o.loading = t > 0.12; return o }() : page(["Target", "Else"], "New") }, draws: [0.03, 1.5]))
        for d in [0.3, 0.6] { out.append(Case(name: "app: old page has the same button, \(d) s", ready: d, app: true, target: "Target", old: bothApp, look: { $0 < d ? bothApp : page(["Target", "Else"], "New", app: true) }, draws: [0.03, d])) }
        var ticked = page(["Go", "Home"], "Old", role: "CheckBox"); let n = ticked.items.firstIndex { $0.label == "Go" }!; ticked.items[n].on = false; let off = ticked; ticked.items[n].on = true; let on = ticked
        out.append(Case(name: "checkbox", ready: 0.05, role: "CheckBox", old: off, look: { $0 < 0.05 ? off : on }, draws: [0.05]))
        let plain = page(["Go", "Home"], "Old"), link = page(["Go", "Home"], "Old", role: "Link")
        out.append(Case(name: "button that does nothing", old: plain, look: { _ in plain }, nothing: true, most: 1.3))
        out.append(Case(name: "link that does nothing", role: "Link", old: link, look: { _ in link }, nothing: true, most: 1.3))
        out.append(Case(name: "checkbox that does nothing", role: "CheckBox", old: off, look: { _ in off }, nothing: true, most: 1))
        out.append(Case(name: "does nothing, on a video page", old: plain, look: { _ in plain }, always: true, nothing: true, most: 1.5))
        var f = page(["Go", "Home"], "Old", role: "TextField"); let k = f.items.firstIndex { $0.label == "Go" }!; let blur = f; f.items[k].focused = true; let focus = f
        out.append(Case(name: "text field", ready: 0.05, role: "TextField", old: blur, look: { $0 < 0.05 ? blur : focus }, draws: [0.05]))
        out.append(Case(name: "text field that was already chosen", role: "TextField", old: focus, look: { _ in focus }, nothing: true, most: 0.4))
        out.append(Case(name: "a choice that shows nothing", app: true, target: "Target", old: bothApp, look: { _ in bothApp }, nothing: true, most: 1))
        // A box that comes up late and takes the keyboard a moment later: typed text must land in it.
        let form = page(["Cancel", "Else"], "Name it", app: true); var ready = form; ready.items.append(FakeScreen.item(77, "TextField", "Name", page: false)); let blank = ready; ready.items[ready.items.count - 1].focused = true; let typing = ready
        for d in [0.3, 0.9] { out.append(Case(name: "app: box after \(d) s, chosen 0.2 s later > type", ready: d + 0.2, app: true, target: "(type)", old: page(["Go", "Home"], "Old", app: true), look: { $0 < d ? page(["Go", "Home"], "Old", app: true) : $0 < d + 0.2 ? blank : typing }, draws: [0.03, d, d + 0.2])) }
        // Waiting on its own.
        let still = page(["Home", "Else"], "Page"), many = page(["Home", "Else"], "Page", filler: 22)
        func w(_ n: String, _ a: [String: Any], always: Bool, most: Double, _ l: @escaping (Double) -> Look) { out.append(Case(name: n, old: still, look: l, always: always, nothing: true, most: most, next: a)) }
        w("wait for words that never come, still page", ["text": "Never here"], always: false, most: 1.9) { _ in still }
        w("the same, asked for 8 s", ["text": "Never here", "seconds": 8], always: false, most: 2.6) { _ in still }
        w("the same, on a video page", ["text": "Never here"], always: true, most: 3) { _ in still }
        w("the same, page says it's loading for ever", ["text": "Never here"], always: true, most: 5.5) { _ in var l = many; l.loading = true; return l }
        w("wait 5 s behind a spinner that never stops", ["seconds": 5], always: true, most: 3) { _ in var l = many; l.busy = true; return l }
        w("wait 5 s on a video page", ["seconds": 5], always: true, most: 2.5) { _ in still }
        return out
    }
    static func run(_ t: (String, Bool) -> Void, show: Bool = false) {
        defer { Screen.practice = false }
        var total = 0.0, early = 0
        for c in cases() {
            var at: Date?, second: Date?, secondOK = false
            let f = FakeScreen("open it") { t, _ in var l = !c.next.isEmpty ? c.look(t) : at.map { c.look(Date().timeIntervalSince($0)) } ?? c.old; l.pid = NSRunningApplication.current.processIdentifier; return l }
            f.k.screen.fakeClick = { _, i in
                if at == nil { at = Date(); return }
                if second == nil { second = Date(); secondOK = second!.timeIntervalSince(at!) >= c.ready }
            }
            f.k.screen.fakeDo = { n, _ in guard n == "type_text" else { return nil }; if second == nil { second = Date(); secondOK = second!.timeIntervalSince(at!) >= c.ready }; return "Typed." }
            func last(_ d: [Double]) -> Date { guard let at else { return c.always ? Date() : .distantPast }; if c.always { return Date() }; let now = Date().timeIntervalSince(at); return d.last { $0 <= now }.map { at.addingTimeInterval($0) } ?? .distantPast }
            f.k.screen.live.fakeDrawn = { last(c.draws) }; f.k.screen.live.fakeMoved = { last(c.draws.filter { $0 > 0.04 && c.ready > 0.06 }) }
            let r: (text: String, bad: Bool, took: Double)
            if !c.next.isEmpty { r = f.go("wait", c.next) }
            else if c.target.isEmpty { r = f.go("click", ["label": "Go"]) }
            else { r = f.steps([["do": "click", "label": "Go"], c.target == "(type)" ? ["do": "type", "text": "Homework"] : ["do": "click", "label": c.target]]) }
            let done = c.next.isEmpty ? (second ?? Date()).timeIntervalSince(at ?? Date()) : r.took
            let there = c.nothing || (c.target.isEmpty ? done >= c.ready && !r.text.contains("Nothing visible") : secondOK), lost = done - c.ready
            let ok = c.known && !there || there && (c.nothing || !c.target.isEmpty || lost <= c.most) && lost <= c.most
            if there { total += lost } else { early += 1 }
            let name = c.name + (c.target.isEmpty ? "" : " > next step")
            if show { print(String(format: "PACE %-62@ %@ %5.2f", name as NSString, there ? "lost " : c.target.isEmpty || second != nil ? "EARLY" : "FAILED", there ? lost : done)) }
            t("pace: \(name) \(there ? "lost" : "too early,") \(String(format: "%.2f", lost))", ok)
        }
        if show { print(String(format: "PACE total lost %.1f s, too early %d of %d", total, early, cases().count)) }
    }
}
#endif
