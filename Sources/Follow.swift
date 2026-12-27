import AppKit

extension Tools {
    /// True while Eve repeats a job the user has shown. Having shown it counts as asking for its ordinary steps.
    /// Paying, deleting, and sending or posting to people still get a card every time.
    @TaskLocal static var taught = false
    /// These words go through the same rules as anything the user says. "Ask me first" comes first, so that whatever the rest doesn't cover is asked about.
    static let shown = Intent("ask me first\nopen the app\nchange the settings\nfollow them\nclose it")

    enum Followed: Equatable { case done, yours(Int), lost(Int, String), no, off }
    /// Repeats a job from step n. Each step waits for its own button, so it goes as fast as the apps do.
    func follow(_ j: Taught.Job, from n: Int = 0) async -> Followed {
        await Tools.$replaying.withValue(true) { await Tools.$taught.withValue(true) { await self.walk(j, n) } }
    }
    private func walk(_ j: Taught.Job, _ n: Int) async -> Followed {
        var was = "", slow = true, last = ""
        for i in n..<max(n, j.steps.count) {
            let s = j.steps[i]; Pulse.beat()
            if stopped { return .lost(i, Tools.halted) }
            do {
                // After a part the user did, another app may be in front.
                if i == n, n > 0, !["app", "url", "gap"].contains(s.kind), Memory.front != s.app, let a = j.steps[..<n].last(where: { $0.kind == "app" && $0.app == s.app }) { try await fresh("open_app", ["name": a.name], "Opened \(a.name).") }
                switch s.kind {
                case "gap": return .yours(i)
                case "app": try await fresh("open_app", ["name": s.name], "Opened \(s.name)."); was = ""; slow = true
                case "url": try await fresh("open_url", ["url": s.name], "Opened \(s.name)."); was = ""; slow = true
                case "click":
                    var a: [String: Any] = ["what": "Click \(s.label)"]
                    if s.label.isEmpty { let p = try await place(s); a = ["x": p.x, "y": p.y, "what": "Click the same place as before"] }
                    else { let k = try await find(s, was: was, most: slow ? 8 : 5); a["id"] = k.id; a["label"] = k.label }
                    if s.count > 1 { a["count"] = s.count }; if s.right { a["right"] = true }
                    was = Safety.textual.contains(s.role) ? "" : screen.latest.gist; slow = false
                    try await fresh("click", a, "Clicked \(s.label.isEmpty ? "the place shown" : "\"\(Safety.short(s.label))\"").")
                case "menu":
                    for d in 1...max(1, s.path.count) {
                        let end = Date().addingTimeInterval(4); var p: CGPoint?
                        while p == nil { if stopped { throw Fail(Tools.halted) }; if Memory.front == s.app, let f = Screen.frontApp { p = Eyes.menu(Array(s.path.prefix(d)), f.processIdentifier) }; if p == nil { if Date() > end { throw Fail("\"\(s.path.prefix(d).last ?? "")\" isn't in the menu.") }; try? await Task.sleep(nanoseconds: 50_000_000) } }
                        _ = screen.scan(); let q = screen.toPicture(p!)
                        try await fresh("click", ["x": q.x, "y": q.y, "what": "Choose \(s.path[d - 1])"], "Chose \"\(s.path[d - 1])\" in the menu.")
                    }
                    was = screen.latest.gist; slow = false
                case "type":
                    try await box(s, most: slow ? 8 : 4); was = screen.scan().gist; slow = false
                    try await fresh("type_text", ["text": s.text], "Typed \"\(Safety.short(s.text))\".")
                case "key":
                    let l = await turned(was, s.app, most: slow ? 6 : 3); guard l.bundle == s.app else { throw Fail("another app is in front") }
                    if last == "type", s.name == "return", screen.canFocus, !l.dialog { guard let f = AX.focused(), Safety.textual.contains(AX.str(f, kAXRoleAttribute)) else { throw Fail("the box lost the keyboard") } }
                    was = l.gist; slow = false
                    for _ in 0..<max(1, min(s.count, 60)) { try await fresh("press_key", ["keys": s.name], "Pressed \(s.name).") }
                default: throw Fail("unknown step")
                }
                last = s.kind
            } catch {
                let w = error.localizedDescription
                return w == Tools.wait ? .off : w.contains("The user said no") ? .no : .lost(i, w)
            }
        }
        return stopped ? .lost(j.steps.count, Tools.halted) : .done
    }

    static func same(_ a: String, _ b: String) -> Bool { Match.plain(Safety.short(a, 120)) == Match.plain(Safety.short(b, 120)) }
    /// The thing a step is about, among what is on screen. A counter in its name may have changed. Of several alike, the one in the place that was shown.
    static func pick(_ s: Taught.Step, _ l: Look, window: CGRect?) -> Item? {
        let all = l.items.filter { !$0.frill && !$0.label.isEmpty }
        let rounds: [(Item) -> Bool] = [{ $0.role == s.role && $0.label == s.label }, { $0.role == s.role && Tools.same($0.label, s.label) }, { $0.active == Item(role: s.role).active && Tools.same($0.label, s.label) },
                                        { $0.role == s.role && Match.plain(Look.still(s.label)).count > 3 && Match.plain(Look.still($0.label)) == Match.plain(Look.still(s.label)) && s.label.contains("(") }]
        for r in rounds {
            let h = all.filter(r); if h.isEmpty { continue }; if h.count == 1 || Screen.sameLink(h) { return h[0] }
            guard let w = window, w.width > 0 else { return nil }
            let p = CGPoint(x: w.minX + s.x * w.width, y: w.minY + s.y * w.height), d = h.map { ($0, $0.frame.contains(p) ? 0 : hypot($0.center.x - p.x, $0.center.y - p.y)) }.sorted { $0.1 < $1.1 }
            return d[0].1 < 60 && d[1].1 > d[0].1 + 20 ? d[0].0 : nil
        }
        return nil
    }
    private func window() -> CGRect? {
        #if TESTING
        if let f = Tools.pane { return f }
        #endif
        return Screen.frontApp.flatMap { AX.el(AXUIElementCreateApplication($0.processIdentifier), kAXFocusedWindowAttribute) }.flatMap(AX.frame)
    }
    #if TESTING
    static var pane: CGRect?
    #endif
    /// Waits for the thing to appear and stop moving.
    private func find(_ s: Taught.Step, was: String, most: Double) async throws -> Item {
        let began = Date(); var at: CGPoint?, last = "", since = began, looked = false
        while true {
            if stopped { throw Fail(Tools.halted) }
            let l = screen.scan(), took = Date().timeIntervalSince(began)
            // Still the page from before the last step: a button of the same name there could be the old one.
            let old = !was.isEmpty && l.gist == was && took < 0.6
            if l.problem == nil, l.bundle == s.app, !old, let i = Tools.pick(s, l, window: window()), i.enabled {
                if let a = at, abs(a.x - i.center.x) < 3, abs(a.y - i.center.y) < 3 { return i }; at = i.center
            } else { at = nil }
            if l.gist != last { last = l.gist; since = Date() }
            let quiet = Date().timeIntervalSince(since), still = l.problem == nil && l.bundle == s.app && l.window && !l.loading && !l.busy && !l.blankPage && at == nil && !old
            // Scrolled out of sight, perhaps. Nothing that spends or deletes is hunted for.
            if still, !looked, quiet > 0.5, Safety.acts(s.label, bundle: l.bundle).isDisjoint(with: Tools.grave) { looked = true; if let i = await screen.fetch(s.label, stop: { self.stopped }), i.role == s.role, Tools.same(i.label, s.label) { return i } }
            if took > most || still && quiet > 2 && took > 2.5 { throw Fail("\"\(Safety.short(s.label))\" isn't there.") }
            try? await Task.sleep(nanoseconds: at == nil ? 60_000_000 : 35_000_000)
        }
    }
    /// A place with no name. Where a button could send, buy or change something, Claude has a look instead.
    private func place(_ s: Taught.Step) async throws -> CGPoint {
        guard !Safety.isBrowser(s.app), !Safety.messaging.contains(s.app), !Safety.shops.contains(s.app), !Safety.careful.contains(s.app), !Shell.covers(s.app) else { throw Fail("The next button has no name.") }
        let l = await turned("", s.app, most: 4); guard l.bundle == s.app, !l.dialog, let w = window() else { throw Fail("The window isn't there.") }
        return screen.toPicture(CGPoint(x: w.minX + s.x * w.width, y: w.minY + s.y * w.height))
    }
    /// Waits for the right app, and a moment for the last step to show.
    private func turned(_ was: String, _ app: String, most: Double) async -> Look {
        let began = Date(); var l = screen.scan()
        while !stopped { let t = Date().timeIntervalSince(began); if l.bundle == app ? was.isEmpty || l.gist != was || t > 0.6 : t > most { break }; try? await Task.sleep(nanoseconds: 50_000_000); l = screen.scan() }
        return l
    }
    /// Puts the keyboard in the box a step types into, and empties it if it was empty before.
    private func box(_ s: Taught.Step, most: Double) async throws {
        let end = Date().addingTimeInterval(most), paper = Mend.paper(s.app, role: s.role); var clicked = false, value = ""
        func named(_ n: String) -> Bool { s.label.isEmpty || paper || Tools.same(n, s.label) }
        while true {
            if stopped { throw Fail(Tools.halted) }
            let l = screen.scan()
            if l.problem == nil, l.bundle == s.app {
                if screen.canFocus { if let f = AX.focused(), let x = AX.facts(f), AX.bundle(f) == s.app, !x.secure, Safety.textual.contains(x.role), named(x.name) { value = x.value; break } }
                else if let i = l.items.first(where: { Safety.textual.contains($0.role) && $0.focused && named($0.label) }) { value = i.value; break }
                if !clicked, !s.label.isEmpty, let i = Tools.pick(s, l, window: window()), Safety.textual.contains(i.role), i.enabled { clicked = true; try await fresh("click", ["id": i.id, "label": i.label, "what": "Click \(i.label)"], "Clicked \"\(Safety.short(i.label))\"."); continue }
            }
            if Date() > end { throw Fail("The box \"\(Safety.short(s.label))\" isn't there.") }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        guard !value.isEmpty, s.clear || s.blank else { return }
        // Old words in a box are replaced. A page of writing is never touched, unless that is what was shown.
        guard s.clear || s.role != "AXTextArea" else { throw Fail("There is already writing in the box.") }
        _ = try await one("press_key", ["keys": "cmd+a"]); try? await Task.sleep(nanoseconds: 60_000_000)
    }
}
