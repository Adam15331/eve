import AppKit
import ScreenCaptureKit

/// A value that the bar and the job may both touch.
@propertyWrapper final class Held<T> {
    private let lock = NSLock(); private var v: T
    init(wrappedValue: T) { v = wrappedValue }
    var wrappedValue: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}

/// A job done in an app that isn't in front, while the user goes on using the mouse, the keyboard and their own app.
/// It is tied to the number of its request, so only that request's own actions see this app instead of the one in front.
final class Back: @unchecked Sendable {
    private static let lock = NSLock(); private static var jobs: [Int: Back] = [:]
    static func bind(_ n: Int, _ b: Back?) { lock.withLock { jobs[n] = b; if jobs.count > 8, let old = jobs.keys.min() { jobs[old] = nil } } }
    static func of(_ n: Int) -> Back? { lock.withLock { jobs[n] } }
    /// The background job this very action belongs to. Nil for everything else, which then works exactly as always.
    static var here: Back? { Tools.mine.flatMap(of) }
    /// The last gate before the real mouse and keyboard: nothing of a background job ever gets through it.
    static func bars() -> Bool {
        guard here != nil else { return false }
        #if TESTING
        trapped += 1
        #endif
        return true
    }
    #if TESTING
    static var trapped = 0, made: ((Back) -> Void)?
    init() { Back.made?(self) }
    #endif
    /// The app the user really has in front.
    static var real: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    @Held var app: NSRunningApplication?
    @Held var name = ""
    /// Something can only be done with the real mouse, or in front. Nothing more is done until the user says so.
    @Held var needed = false
    @Held private var paused = false
    /// The box the next words go into. An app behind others doesn't always say which one is selected.
    @Held var box: Item?
    /// Until when the app coming to the front is Eve's doing, not the user's.
    @Held private var ours = Date.distantPast
    @Held private var windows: [AXUIElement] = []        // the one worked in is last; what it came from is before it
    @Held private var known: [AXUIElement] = []
    var hands = Hands()
    /// The user's words for this job, and the browser it has made a window of its own in.
    @Held var asked = ""
    @Held var own: pid_t = 0

    var sign: String { let n = Safety.short(name, 18); return n.isEmpty ? "Working in the background" : paused ? "Waiting for \(n)" : "Working in \(n)" }
    var done: String { name.isEmpty ? "Done in the background." : "Done in \(name)." }
    static let ask = "This part needs the screen. Say go ahead."
    static let none = "No app has been chosen for this background job yet. Start with open_app or open_url."
    func over() -> Fail { needed = true; return Fail("This part can't be done behind the user's other windows. The app is asking the user about it now. Do nothing more for this request. Reply only: ok") }
    /// What Claude is told with the request.
    var words: String {
        "[A background job: the user keeps using their own app, so you work in one behind it. \"Front\" in lists and pictures means the app you work in, never the user's.\n" +
        (app == nil ? "No app is chosen yet: start with open_app or open_url.]\n" : "You are in \(name). open_app changes that.]\n")
    }

    // MARK: The app and its window
    var root: AXUIElement { AXUIElementCreateApplication(app?.processIdentifier ?? -1) }
    func take(_ a: NSRunningApplication, _ n: String, new: Bool) {
        if new || app?.processIdentifier != a.processIdentifier { windows = []; known = [] }
        app = a; name = n; box = nil
    }
    /// The window a safety check or a reading is about.
    static func window(_ a: NSRunningApplication) -> AXUIElement? { if let b = here { return b.window() }; return AX.el(AXUIElementCreateApplication(a.processIdentifier), kAXFocusedWindowAttribute) }
    private static func gone(_ e: AXUIElement) -> Bool { var v: CFTypeRef?; return AX.hop(e, { AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &v) }) == .invalidUIElement }
    private func isKnown(_ w: AXUIElement) -> Bool { known.contains { CFEqual($0, w) } }
    /// The same window all through the job, whatever the user does in others of that app, or a new one that has come up since, such as a dialog.
    func window() -> AXUIElement? {
        guard app != nil else { return nil }
        let r = root, f = AX.el(r, kAXFocusedWindowAttribute) ?? AX.el(r, kAXMainWindowAttribute)
        while let w = windows.last, Back.gone(w) { windows.removeLast() }
        if let w = windows.last {
            if let f, !CFEqual(f, w), !isKnown(f), !mingled || ["AXDialog", "AXSystemDialog"].contains(AX.str(f, kAXSubroleAttribute)) { windows.append(f); known.append(f); return f }
            return w
        }
        guard let w = f ?? AX.kids(r, kAXWindowsAttribute, max: 1).first else { return nil }
        windows = [w]; known = AX.kids(r, kAXWindowsAttribute) + [w]; return w
    }
    /// Keys and menu commands reach whichever window of the app is its main one. That has to be the one worked in, not another the user left open there.
    func aimed() -> Bool {
        func so() -> Bool { guard let f = AX.el(root, kAXFocusedWindowAttribute) ?? AX.el(root, kAXMainWindowAttribute), let w = window() else { return true }; return CFEqual(f, w) }
        if so() { return true }; guard !mingled, let w = window() else { return false }
        AX.hop(w, { _ = AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue) }); usleep(80_000); return so()
    }
    var frame: CGRect? { window().flatMap(AX.frame) }
    /// The user went back to something else after using that app. Whatever windows they opened there are theirs.
    func left() { guard app != nil else { return }; let r = root; DispatchQueue.global(qos: .userInitiated).async { let all = AX.kids(r, kAXWindowsAttribute); self.known += all.filter { !self.isKnown($0) }; self.box = nil } }
    /// The selected box, if it is in the window worked in. The app may have another window of the user's selected.
    func focus() throws -> Item? {
        guard let f = try hands.focus() else { return nil }; if hands.inside(f) { return f }
        guard aimed(), let g = try hands.focus(), hands.inside(g) else { throw over() }; return g
    }
    /// What is at a point of that window. Another window of the same app may lie over it.
    func at(_ p: CGPoint) throws -> Item? { guard let i = try hands.at(p) else { return nil }; if !hands.inside(i) { throw over() }; return i }

    // MARK: Keeping out of the user's way
    private var mingled: Bool { app != nil && Back.real() == app?.processIdentifier }
    /// The user is using that very app.
    var clash: Bool { mingled && Date().timeIntervalSince(Screen.lastUserInput) < 3 }
    /// Waits while the user is busy in the app of the job. What they do anywhere else doesn't matter. Hands back whether it had to wait.
    @discardableResult func turn(_ t: Tools) async throws -> Bool {
        if needed { throw over() }
        guard clash else { return false }
        let from = Date(); paused = true; t.note(sign); defer { paused = false }
        while clash, !t.stopped {
            Pulse.beat(); try? await Task.sleep(nanoseconds: 100_000_000)
            if Date().timeIntervalSince(from) > 600 { throw Fail("The user is using \(name) themselves, so this was left. Do nothing more.") }
        }
        if t.stopped { throw Fail(Tools.halted) }
        known = AX.kids(root, kAXWindowsAttribute); box = nil; paused = false; t.note(sign); return true       // windows they opened are theirs
    }
    func acting(_ secs: Double = 1.2) { ours = Date().addingTimeInterval(secs) }
    /// Some apps come forward by themselves when something is done in them. Then the user's app goes back in front.
    static func came(_ a: NSRunningApplication, _ b: Back?, last: String) -> Bool {
        guard let b, a.processIdentifier == b.app?.processIdentifier || b.app == nil, Date() < b.ours, !last.isEmpty, last != a.bundleIdentifier else { return false }
        // Clicked or switched to by the user: it stays.
        if CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < 0.3 { return false }
        b.ours = .distantPast; Log.add("background app came forward"); Model.front(last); return true
    }

    // MARK: Pictures of that one window, also when it is covered
    private func shot(_ part: CGRect? = nil) async throws -> (Data, Int, Int) {
        guard let app, !Safety.offLimits.contains(app.bundleIdentifier ?? ""), let f = frame else { throw Fail("Couldn't take the picture.") }
        guard Screen.sight else { throw Fail(Tools.blind) }
        let title = window().map { AX.str($0, kAXTitleAttribute) } ?? "", c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        func off(_ w: SCWindow) -> CGFloat { abs(w.frame.minX - f.minX) + abs(w.frame.minY - f.minY) + abs(w.frame.width - f.width) + abs(w.frame.height - f.height) + (w.title == title ? 0 : 10) }
        guard let w = c.windows.filter({ $0.owningApplication?.processID == app.processIdentifier }).min(by: { off($0) < off($1) }), off(w) < 60 else { throw Fail("Couldn't take the picture.") }
        let s = SCStreamConfiguration(), k = Back.scale(f), r = part ?? CGRect(origin: .zero, size: f.size), z = part == nil ? 1 / k : 3 / k
        if part != nil { s.sourceRect = r }; s.width = Int(r.width * z); s.height = Int(r.height * z); s.showsCursor = false
        let i = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: s)
        guard let d = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else { throw Fail("Couldn't take the picture.") }
        return (d, s.width, s.height)
    }
    static func scale(_ f: CGRect) -> CGFloat { max(1, max(f.width, f.height) / Screen.side) }
    func picture() async throws -> (Data, Int, Int) {
        #if TESTING
        if Screen.practice { return (Data(), 800, 600) }
        #endif
        return try await shot()
    }
    /// `x` and `y` are in the units of the full picture, and so is the part handed back.
    func closeUp(_ x: Double, _ y: Double) async throws -> (Data, CGRect) {
        guard let f = frame else { throw Fail("Couldn't take the picture.") }
        let k = Back.scale(f), w = min(288, f.width / k), h = min(180, f.height / k), p = CGRect(x: min(max(0, x - w / 2), f.width / k - w), y: min(max(0, y - h / 2), f.height / k - h), width: w, height: h)
        return (try await shot(CGRect(x: p.minX * k, y: p.minY * k, width: w * k, height: h * k)).0, p)
    }

    // MARK: How a thing can be clicked without the mouse
    private static let frames: Set<String> = ["AXWindow", "AXSheet", "AXWebArea", "AXApplication", "AXScrollArea"], dials: Set<String> = ["AXSlider", "AXIncrementor", "AXScrollBar", "AXSplitter"]
    /// The thing itself or what it is part of, and what to ask of it. Nil if only a real click would do.
    func way(_ on: Item, count: Int, right: Bool, byEye: Bool) -> (item: Item, act: String)? {
        var e: Item? = on
        for _ in 0..<5 {
            guard let x = e, !Back.frames.contains(x.role), !Back.dials.contains(x.role) else { return nil }
            // One big drawing: where in it matters, and that can't be said without a mouse.
            if byEye, x.frame.width > 360, x.frame.height > 240 { return nil }
            let w = hands.ways(x)
            if right { if w.contains("AXShowMenu") { return (x, "AXShowMenu") } }
            else if count == 2 { if w.contains("AXOpen") { return (x, "AXOpen") } }
            else if Safety.textual.contains(x.role) { return w.contains("AXFocused") ? (x, "AXFocused") : nil }
            else if let a = ["AXPress", "AXPick", "AXConfirm", "AXSelected"].first(where: w.contains) { return (x, a) }
            e = hands.up(x)
        }
        return nil
    }

    // MARK: Text
    enum Put { case done, nothing, odd }
    private static func bare(_ s: String) -> String { s.filter { $0.isLetter || $0.isNumber } }
    /// Puts text in where the cursor is, by asking the box itself, or else with keys that only this app gets. Checks that it arrived.
    func put(_ s: String, in i: Item, stop: @escaping () -> Bool) async -> Put {
        let old = hands.value(i) ?? ""
        func took() async -> Put {
            let end = Date().addingTimeInterval(0.6)
            while true {
                if let v = hands.value(i), v != old || v == s { let t = Back.bare(s); return t.isEmpty || Back.bare(v).contains(t) ? .done : .odd }
                if Date() > end || stop() { return .nothing }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        acting()
        if hands.insert(i, s) { let r = await took(); if r != .nothing { return r } }
        // Setting everything at once would lose the look of a longer text, so only small or empty boxes are filled that way.
        if !stop(), old.isEmpty || i.role != "AXTextArea", hands.fill(i, s) { let r = await took(); if r != .nothing { return r } }
        guard !stop(), !needed, aimed(), hands.act(i, "AXFocused"), hands.holds(i) else { return .nothing }
        hands.type(s, stop); return await took()
    }
    private static let secret = try! NSRegularExpression(pattern: #"\b(?:pass ?(?:word|code|phrase|key)s?|pin|cvv|cvc|(?:security|verification|one.?time|login|sms|2fa) code|otp|card number|ssn|social security)\b"#, options: .caseInsensitive)
    /// Whether an app behind others has its password box selected can't be asked of the Mac, so the box's own kind and name decide, and a doubt is a no.
    static func hides(_ x: Hands.Box) -> Bool { x.secure || x.role.isEmpty || [x.label, x.hint].contains { secret.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil } }
    /// The box words go into: the one just chosen, the one the app has selected, or the only one they can be meant for.
    func field(_ l: Look, _ hint: Tools.Hint, _ intent: Intent) throws -> Item? {
        if let b = box, hands.box(b) != nil { return b }
        if let f = try focus(), Safety.textual.contains(f.role) { return f }
        return hint.lacks == nil ? Mend.box(l, was: hint.was, clicked: hint.clicked, intent: intent) : nil
    }

    // MARK: What the user says
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive, .dotMatchesLineSeparators]) }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> [String]? {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" } }
    }
    private static let hello = rx(#"^(?:(?:hey|hi|ok|okay|so|um|uh|eve|jarvis|please|just|(?:can|could|will|would) you|i want you to|i need you to)\b[,. ]*)+"#), bye = rx(#"[,. ]*(?:\b(?:please|for me|thanks|thank you|eve)\b[,. ]*)*[.!?, ]*$"#)
    private static let ahead = rx(#"^(?:(?:in|on) (?:the )?background|quietly)\b(?! (?:of|colou?r|music|noise|image|picture|tasks?|apps?)\b)[,:. ]*(.+)$"#)
    private static let during = #"(?:play|playing|gam(?:e|ing)|work|working|watch|watching|stream|streaming|study|studying|do|doing|use|using|type|typing|finish|write|writing|read|reading)"#
    private static let meanwhile = rx(#"^while i(?:'m| am)?(?: still| just| keep)? "# + during + #"\b(.*)$"#), playing = rx(#"^(.+?),? while i(?:'m| am)?(?: still| just| keep)? (?:play|playing|gam(?:e|ing)|work|working|stream|streaming|watch|watching)\b[\w' ]{0,30}$"#)
    private static let behind = rx(#"^(.+?)(,?) (?:quietly )?(?:in|on) (?:the )?background$"#)
    private static let orders = Set("open add write make create send message text reply answer search look find put type check save turn close start launch download upload update change delete remove move copy rename play set pick join order buy remind finish do run clean organize organise sort fill email tell post get go click scroll read show record book reserve schedule mark google draft pause skip mute follow press select sign subscribe insert place replace edit use switch install continue carry keep".split(separator: " ").map(String.init))
    /// Verbs that also describe what a picture should look like: "add a tree in the background".
    private static let scenic: Set<String> = ["add", "put", "place", "insert", "remove", "delete", "change", "make", "create", "replace", "set", "turn", "fill", "use", "keep", "edit", "get", "show", "find", "click", "select", "move", "press", "write"]
    private static let art = rx(#"\b(?:picture|photo|image|video|slide|drawing|scene|canvas|thumbnail|wallpaper|logo|poster|character|sprite|frame|layer|portrait|selfie|person|people|sky|colou?r)s?\b"#)
    private static let place = rx(#"\b(?:to|into|onto|in|on|from|called|named|saying|that says|and)\b|\b(?:notes?|reminders?|lists?|documents?|docs?|e?mails?|messages?|events?|calendar|folders?|files?|playlists?|tabs?|spreadsheets?|timer|alarm|app|it|this|that)\b"#)
    /// The request without "in the background" or "while I play", or nil if it doesn't ask for that. "Change my desktop background" is an ordinary request.
    static func words(_ s: String) -> String? {
        func trim(_ x: String) -> String { x.trimmingCharacters(in: .whitespacesAndNewlines) }
        func cut(_ r: NSRegularExpression, _ x: String) -> String { r.stringByReplacingMatches(in: x, range: NSRange(x.startIndex..., in: x), withTemplate: "") }
        guard s.range(of: "background", options: .caseInsensitive) != nil || s.range(of: "while i", options: .caseInsensitive) != nil || s.range(of: "quietly", options: .caseInsensitive) != nil else { return nil }
        let t = trim(cut(hello, trim(s.replacingOccurrences(of: "’", with: "'")))), short = trim(cut(bye, t))
        func order(_ x: String, trailing: Bool) -> String? {
            let b = trim(cut(hello, trim(x).trimmingCharacters(in: .init(charactersIn: ",:. ")))), v = b.lowercased().split { !$0.isLetter }.first.map(String.init) ?? ""
            guard orders.contains(v) else { return nil }
            if scenic.contains(v), hit(art, b) != nil { return nil }
            if trailing, scenic.contains(v), !["show", "find", "click", "press", "get"].contains(v), hit(place, b) == nil { return nil }
            if trailing, ["search", "look", "find", "google", "tell", "show", "check"].contains(v), b.range(of: #"\b(?:what|who|which)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return nil }
            return b
        }
        if let m = hit(ahead, t) { return order(m[1], trailing: false) }
        if let m = hit(meanwhile, t) {
            if let c = m[1].firstIndex(of: ",") { return order(String(m[1][m[1].index(after: c)...]), trailing: false) }
            // Spoken words have no commas, so the order starts at its verb.
            var from = m[1].startIndex
            while let r = m[1].range(of: #"[A-Za-z']+"#, options: .regularExpression, range: from..<m[1].endIndex) { if orders.contains(m[1][r].lowercased()) { return order(String(m[1][r.lowerBound...]), trailing: false) }; from = r.upperBound }
            return nil
        }
        if let m = hit(behind, short) { return order(m[1], trailing: m[2].isEmpty) }
        if let m = hit(playing, short) { return order(m[1], trailing: false) }
        return nil
    }
    /// The user lets Eve have the screen.
    static func takes(_ s: String, asked: Bool) -> Bool {
        let j = Model.core(s).joined(separator: " ")
        return ["do it in front", "do it in the front", "take over", "take the screen", "use the screen", "use my screen", "use the mouse"].contains(j) || asked && ["go ahead", "go on", "yes", "yeah", "yep", "sure", "ok", "okay", "do it", "yes go ahead", "ok go ahead", "yeah go ahead", "sure go ahead", "yes do it", "carry on", "continue"].contains(j)
    }
    /// Where a new request belongs. `going`: a job is still being done. `follows`: it only makes sense with the one before.
    static func choose(_ t: String, was: Back?, going: Bool, follows: Bool) -> (back: Back?, words: String, note: String) {
        if let was, was.needed || going, takes(t, asked: was.needed) {
            return (nil, t, "\n[The user lets you have the screen: finish the request in front now, as usual" + (was.name.isEmpty ? "" : ", starting with open_app \(was.name)") + ". Don't repeat what is already done." + (was.asked.isEmpty ? "" : " What they asked: \(was.asked)") + "]")
        }
        if let w = words(t) { let b = going && was?.needed == false ? was! : Back(); b.asked += (b.asked.isEmpty ? "" : ". ") + w; return (b, w, "") }
        guard let was, going || follows else { return (nil, t, "") }
        was.needed = false; was.asked += ". " + t; return (was, t, "")
    }
    /// Plainly opening an app or a well-known site needs no Claude, here too.
    static func quick(_ words: String) -> Model.Quick? { switch Model.quick(words) { case .app(let a): return .app(a); case .site(let n, let u): return .site(n, u); default: return nil } }
}

/// Everything a background job does to an app: only by asking that app. The checks swap these for a pretend one.
struct Hands {
    struct Box { var role = "", sub = "", label = "", hint = "", value = "", secure = false }
    static func item(_ e: AXUIElement) -> Item? { AX.facts(e).map { Item(role: $0.role, label: $0.label, enabled: $0.enabled, focused: $0.focused, frame: $0.frame ?? .zero, el: e) } }
    private static func can(_ e: AXUIElement, _ a: String) -> Bool { var y: DarwinBoolean = false; return AX.hop(e, { AXUIElementIsAttributeSettable(e, a as CFString, &y) }) == .success && y.boolValue }
    private static func set(_ e: AXUIElement, _ a: String, _ v: CFTypeRef) -> Bool { AX.hop(e, { AXUIElementSetAttributeValue(e, a as CFString, v) }) == .success }
    private static var root: AXUIElement { Back.here?.root ?? AXUIElementCreateApplication(-1) }

    /// What this app has at a point of its window, whatever may cover it.
    var at: (CGPoint) throws -> Item? = { p in var e: AXUIElement?; return try AX.ask { AX.hop(root, { AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &e) }) } ? e.flatMap(item) : nil }
    /// The label, app and kind that the safety rules judge.
    var name: (Item, Screen) throws -> (label: String, bundle: String, role: String) = { i, s in guard let e = i.el else { throw Fail("That can't be read any more.", look: true) }; return try s.name(e, insides: true) }
    var ways: (Item) -> Set<String> = { i in
        guard let e = i.el else { return [] }; var n: CFArray?; _ = AX.hop(e, { AXUIElementCopyActionNames(e, &n) })
        return Set(n as? [String] ?? []).union(["AXFocused", "AXSelected"].filter { can(e, $0) })
    }
    var up: (Item) -> Item? = { $0.el.flatMap { AX.el($0, kAXParentAttribute) }.flatMap(item) }
    /// False only if it certainly didn't happen. A slow answer usually means it opened something.
    var act: (Item, String) -> Bool = { i, a in
        guard let e = i.el else { return false }; if ["AXFocused", "AXSelected"].contains(a) { return set(e, a, kCFBooleanTrue) }
        let r = AX.hop(e, { AXUIElementPerformAction(e, a as CFString) }); return r == .success || r == .cannotComplete
    }
    /// Whether something is in the window of the job. A menu belongs to no window.
    var inside: (Item) -> Bool = { i in
        guard let e = i.el else { return true }; guard let w = Back.here?.window() else { return false }
        if AX.el(e, kAXWindowAttribute).map({ CFEqual($0, w) }) == true { return true }
        var x: AXUIElement? = e; for _ in 0..<40 { guard let y = x else { return false }; if CFEqual(y, w) || AX.str(y, kAXRoleAttribute) == "AXMenu" { return true }; x = AX.el(y, kAXParentAttribute) }; return false
    }
    var focus: () throws -> Item? = { try AX.focus().flatMap(item) }
    var holds: (Item) -> Bool = { i in guard let e = i.el, let f = AX.focused() else { return false }; return AX.related(e, f) }
    var box: (Item) -> Box? = { i in
        guard let e = i.el, let f = AX.facts(e), !f.role.isEmpty else { return nil }
        let h = f.secure ? "" : [f.sub, AX.str(e, kAXDescriptionAttribute), AX.str(e, kAXTitleAttribute), AX.str(e, "AXPlaceholderValue")].joined(separator: " ").lowercased()
        return Box(role: f.role, sub: f.sub, label: f.name, hint: h, value: f.value, secure: f.secure)
    }
    var value: (Item) -> String? = { i in i.el.flatMap { AX.isSecure($0) ? nil : AX.get($0, kAXValueAttribute) as? String } }
    var insert: (Item, String) -> Bool = { i, s in i.el.map { can($0, kAXSelectedTextAttribute) && set($0, kAXSelectedTextAttribute, s as CFString) } ?? false }
    /// The words go in where the cursor is, or at the end.
    var fill: (Item, String) -> Bool = { i, s in
        guard let e = i.el, can(e, kAXValueAttribute) else { return false }
        let old = (AX.get(e, kAXValueAttribute) as? String ?? "") as NSString; var r = CFRange(location: old.length, length: 0)
        if let v = AX.get(e, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cfRange, &r) }
        if r.location < 0 || r.length < 0 || r.location + r.length > old.length { r = CFRange(location: old.length, length: 0) }
        return set(e, kAXValueAttribute, old.replacingCharacters(in: NSRange(location: r.location, length: r.length), with: s) as CFString)
    }
    var selectAll: (Item) -> Bool = { i in
        guard let e = i.el, can(e, kAXSelectedTextRangeAttribute) else { return false }
        var r = CFRange(location: 0, length: ((AX.get(e, kAXValueAttribute) as? String ?? "") as NSString).length); return AXValueCreate(.cfRange, &r).map { set(e, kAXSelectedTextRangeAttribute, $0) } ?? false
    }
    /// The dialog in that app: its words, the name of its main button, and the buttons Return and Escape stand for.
    var alert: () -> (text: String, main: String, yes: Item?, no: Item?)? = {
        guard let a = AX.alert(), let w = Back.here?.window() else { return nil }
        let b = AX.kids(w).first { AX.str($0, kAXRoleAttribute) == "AXSheet" } ?? w
        func button(_ k: String) -> Item? { (AX.el(b, k) ?? AX.el(w, k)).flatMap(item) }
        return (a.text, a.main, button(kAXDefaultButtonAttribute), button(kAXCancelButtonAttribute))
    }
    /// A warning the page itself has up, wherever the keyboard is. A click asks this as well: `alert` leaves it out while the keyboard is in a text box outside it.
    var warning: () -> String? = { Back.here == nil ? nil : AX.warning() }
    /// The menu command a shortcut stands for. Menus work in an app behind others, where the shortcut itself may be lost.
    var menu: (String, Set<String>) -> Item? = { k, mods in
        guard k.count == 1, mods.contains("cmd"), let bar = AX.el(root, kAXMenuBarAttribute) else { return nil }
        let want = (mods.contains("shift") ? 1 : 0) | (mods.contains("alt") ? 2 : 0) | (mods.contains("ctrl") ? 4 : 0), end = Date().addingTimeInterval(1.5)
        var q = AX.kids(bar).dropFirst().map { ($0, 0) }, i = 0
        while i < q.count, Date() < end {
            let (e, d) = q[i]; i += 1
            if AX.str(e, "AXMenuItemCmdChar").lowercased() == k, (AX.get(e, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue == want { return item(e) }
            if d < 3 { q += AX.kids(e).map { ($0, d + 1) } }
        }
        return nil
    }
    /// Keys for this one app. The user's own app never gets them.
    private static let source = CGEventSource(stateID: .privateState)
    private static func send(_ e: CGEvent?) {
        guard let e, let p = Back.here?.app?.processIdentifier else { return }; e.setIntegerValueField(.eventSourceUserData, value: ourMark)
        #if !TESTING
        e.postToPid(p)
        #else
        _ = p
        #endif
    }
    var type: (String, () -> Bool) -> Void = { s, stop in
        for (n, ch) in s.enumerated() {
            if n % 5 == 0, stop() { return }; var u = Array(String(ch).utf16)
            for down in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down); e?.flags = []; e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u); send(e) }
            usleep(3_000)
        }
    }
    var key: (String, Set<String>) -> Void = { k, mods in
        guard let c = Screen.stroke(k, mods) else { return }; var f: CGEventFlags = c.shift ? .maskShift : []
        for (m, x) in [("cmd", CGEventFlags.maskCommand), ("shift", .maskShift), ("alt", .maskAlternate), ("ctrl", .maskControl)] where mods.contains(m) { f.insert(x) }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(c.code), keyDown: down); e?.flags = f; send(e); usleep(down ? 35_000 : 5_000) }
    }
    /// Moves the page by its own scroll bar, or by bringing something further on into view. `far`: things out of sight, nearest first.
    var scroll: (Item?, Look, String, Int, () -> [Item]) -> Bool = { on, l, dir, px, far in
        let side = ["left", "right"].contains(dir), on = on?.el; var area = on
        while let a = area, AX.str(a, kAXRoleAttribute) != "AXScrollArea" { area = AX.el(a, kAXParentAttribute) }
        if area == nil, let w = Back.here?.window() {        // the biggest one in the window
            var q = [w], i = 0, best: CGFloat = 0
            while i < q.count, i < 400 { let e = q[i]; i += 1; if AX.str(e, kAXRoleAttribute) == "AXScrollArea", let f = AX.frame(e), f.width * f.height > best { best = f.width * f.height; area = e }; q += AX.kids(e, max: 30) }
        }
        if let a = area {
            if let bar = AX.el(a, side ? kAXHorizontalScrollBarAttribute : kAXVerticalScrollBarAttribute), can(bar, kAXValueAttribute), let now = (AX.get(bar, kAXValueAttribute) as? NSNumber)?.doubleValue, let f = AX.frame(a), let d = AX.kids(a, max: 1).first.flatMap(AX.frame) {
                let rest = side ? d.width - f.width : d.height - f.height, step = rest > 1 ? Double(px) / Double(rest) : 1
                if set(bar, kAXValueAttribute, min(1, max(0, now + (["down", "right"].contains(dir) ? step : -step))) as CFNumber) { return true }
            }
            var n: CFArray?; _ = AX.hop(a, { AXUIElementCopyActionNames(a, &n) }); let page = "AXScroll\(dir.capitalized)ByPage"
            if (n as? [String])?.contains(page) == true, AX.hop(a, { AXUIElementPerformAction(a, page as CFString) }) == .success { return true }
        }
        return far().prefix(4).contains { i in i.el.map { e in AX.hop(e, { AXUIElementPerformAction(e, "AXScrollToVisible" as CFString) }) == .success } ?? false }
    }
    /// Opens an app, or a page or file in one, without bringing it forward.
    var open: (_ app: URL, _ doc: URL?) async throws -> NSRunningApplication? = { app, doc in
        #if TESTING
        print("(pretending to open \(doc ?? app) behind)"); return nil
        #else
        let id = Bundle(url: app)?.bundleIdentifier, now = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == id && id != nil }
        let has = now.map { !AX.kids(AXUIElementCreateApplication($0.processIdentifier), kAXWindowsAttribute, max: 1).isEmpty } ?? false
        if doc == nil, let now, has { return now }        // its window is there already
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        guard let doc else { return try await NSWorkspace.shared.openApplication(at: app, configuration: c) }
        return try await NSWorkspace.shared.open([doc], withApplicationAt: app, configuration: c)
        #endif
    }
}

extension Tools {
    /// The actions that work differently behind other windows. Nil for the rest, which only read, or end up in `tapBehind`.
    func behind(_ b: Back, _ name: String, _ a: [String: Any], _ hint: Hint) async throws -> Done? {
        try live(); if b.needed { throw b.over() }
        if ["open_app", "open_url", "open_file"].contains(name) { return try await openBehind(b, name, a, hint) }
        if name == "find_files" || Native.kinds.contains(name) { return nil }
        guard b.app != nil else { throw Fail(Back.none) }
        switch name {
        case "type_text": return try await typeBehind(b, a, hint)
        case "press_key": return try await keyBehind(b, a, hint)
        case "scroll": return try await scrollBehind(b, a)
        case "read_screen", "screenshot", "click", "wait": return nil
        case "menu" where ["copy", "cut"].contains(Native.parts(a["label"] as? String ?? "").last?.split(separator: " ").first ?? ""): throw Fail("Copying would replace what the user has copied. Read it on the screen and type it instead.")
        case "menu": try await b.turn(self); if try b.focus() == nil, !b.aimed() { throw b.over() }; b.acting(3); return nil        // chosen by asking the app, with no mouse
        default: throw b.over()        // a drag, an arrow on the screen, Finder's own window
        }
    }

    private func openBehind(_ b: Back, _ name: String, _ a: [String: Any], _ hint: Hint) async throws -> Done {
        var app: URL, title: String, doc: URL?, say: String
        switch name {
        case "open_app":
            let want = try str(a, "name"), all = Tools.apps()
            guard let x = Tools.match(want, all.map(\.name)).flatMap({ n in all.first { $0.name == n } }) else { throw Fail("No app called \(want). Installed: " + all.map(\.name).joined(separator: ", ")) }
            (app, title, say) = (x.url, x.name, "\(x.name) is open.")
        case "open_url":
            var s = try str(a, "url"); if !s.contains("://") { s = "https://" + s }
            try await passes(Safety.url(s, intent: intent))
            guard let u = URL(string: s), let x = NSWorkspace.shared.urlForApplication(toOpen: u) else { throw Fail("Bad web address.") }
            (app, title, doc, say) = (x, Back.called(x), u, "Opened \(u.host ?? s) in the browser.")
        default:
            let u = URL(fileURLWithPath: (try str(a, "path") as NSString).expandingTildeInPath).resolvingSymlinksInPath(); var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { throw Fail("That file isn't there.") }
            try await passes(Safety.file(u, isDirectory: dir.boolValue, intent: intent))
            guard let x = NSWorkspace.shared.urlForApplication(toOpen: u) else { throw Fail("Nothing here opens that file.") }
            (app, title, doc, say) = (x, Back.called(x), u, "Opened \(u.lastPathComponent).")
        }
        let id = Bundle(url: app)?.bundleIdentifier ?? ""
        if Safety.offLimits.contains(id) { throw Fail("\(title) is off limits to eve.") }
        try live(); ahead = nil; var again = false
        if doc != nil, let r = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == id && !id.isEmpty }) {
            // A page would open on top of the one they are looking at.
            if Back.real() == r.processIdentifier { throw b.over() }
            again = name == "open_url" && b.own == r.processIdentifier && b.app == r; if !again { b.take(r, title, new: true) }
            // In a window of its own, so that the page they left open there stays as it is.
            if name == "open_url", !again, b.window() != nil, let n = b.hands.menu("n", ["cmd"]) { b.acting(); if b.hands.act(n, "AXPress") { try? await Task.sleep(nanoseconds: 400_000_000) } }
        }
        try live(); b.acting(8); let r: NSRunningApplication?
        do { r = try await b.hands.open(app, doc) } catch { throw Fail("\(title) didn't open: \(error.localizedDescription)") }
        guard let r else { b.name = title; return Done(say) }
        b.take(r, title, new: doc != nil && !again); if name == "open_url" { b.own = r.processIdentifier }; note(b.sign)
        guard a["look"] as? Bool != false, Screen.trusted else { return Done(say) }
        var l = Look(); let end = Date().addingTimeInterval(8)
        repeat { try live(); var p = Screen.Pace(); p.spot = { hint.spot($0, since: nil) }; l = await screen.settle(from: nil, grace: 0, cap: doc == nil ? 3 : 5, pace: p, until: { $0.window && !(doc != nil && $0.blankPage) }) { self.stopped } } while !l.window && l.problem == nil && Date() < end
        var d = Done(l.window ? say : "\(title) was opened, but it shows no window yet.", l); d.there = l.window; return d
    }

    /// A click without the mouse. The same rules as in front, on the very thing that will be pressed, and once more right before it is.
    func tapBehind(_ b: Back, _ p: CGPoint, _ i: Item?, _ what: String, count: Int, right: Bool) async throws {
        if b.needed { throw b.over() }; guard b.app != nil else { throw Fail(Back.none) }
        guard count < 3, let on = try i ?? b.at(p) else { throw b.over() }
        guard let to = b.way(on, count: count, right: right, byEye: i == nil) else { throw b.over() }
        if !to.item.enabled { throw Fail("\"\(Safety.short(on.label))\" is greyed out.", look: true) }
        func judge() throws -> (Verdict, String) {
            let n = try [on, to.item].map { try b.hands.name($0, screen) }, words = b.hands.alert()?.text ?? b.hands.warning(), asked = intent
            if to.act == "AXFocused" { guard let x = b.hands.box(to.item), !Back.hides(x) else { return (Safety.typing("", bundle: n[0].bundle, secure: true), "") } }
            return (Tools.strictest(n.map { Safety.click(bundle: $0.bundle, label: $0.label, described: what, role: $0.role, count: count, right: right, alert: words, intent: asked) }), n.map { "\($0.label)|\($0.bundle)|\($0.role)" }.joined() + (words ?? "-"))
        }
        let (v, was) = try judge(); try await passes(v)
        // The user may have been in that app, or the screen may have changed while they were deciding.
        let waited = try await b.turn(self), (w, now) = try judge()
        if case .refuse(let why) = w { throw Fail(why) }
        if waited || now != was { throw Fail("The screen changed.", look: true) }
        note(b.sign); try live(); b.acting()
        guard b.hands.act(to.item, to.act) else { throw b.over() }
        b.box = to.act == "AXFocused" ? to.item : nil
    }

    private func typeBehind(_ b: Back, _ a: [String: Any], _ hint: Hint) async throws -> Done {
        var s = try str(a, "text"); try await b.turn(self)
        // Still being written: it goes in as one piece, once it is all there.
        if let feed = a["_feed"] as? Feed, let n = a["_n"] as? Int {
            var idle = Date(), size = 0
            while true {
                let (t, over) = feed.text(n); try live(); if t.count != size { size = t.count; idle = Date() }
                if over { if feed.broken { throw Fail("The connection dropped before the text was all there. Nothing was typed.", look: true) }; s = t; break }
                if Date().timeIntervalSince(idle) > 20 { throw Fail("The rest of the text never came.", look: true) }
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
        }
        guard s.count <= 6000 else { throw Fail("Too long. Type at most 6000 letters at a time.") }
        guard !Safety.completesCard(typed, s) else { throw Fail("That looks like a card number. The user must type payment details.") }
        let before = screen.scan(); if let p = before.problem { throw Fail(p) }
        guard let i = try b.field(before, hint, intent) else { throw Fail("No text box is chosen. Click the right one first.", look: true) }
        func check() throws -> (Verdict, Hands.Box) {
            guard let x = b.hands.box(i) else { throw Fail("The selected box can't be read right now.", look: true) }
            let bundle = try b.hands.name(i, screen).bundle, flat = Mend.paper(bundle, role: x.role) ? s.replacingOccurrences(of: "\n", with: " ") : s
            return (Safety.typing(flat, bundle: bundle, secure: Back.hides(x), role: x.role, intent: intent), x)
        }
        let (v, x) = try check(); guard Safety.textual.contains(x.role) || Back.hides(x) else { throw Fail("No text box is chosen. Click the right one first.", look: true) }
        try await passes(v)
        if Shell.answers(s, bundle: before.bundle, title: before.title, focus: x.hint + " " + x.label, screen: x.value, typed: written) { throw Fail(Shell.yours) }
        if try await b.turn(self) { throw Fail("The screen changed.", look: true) }
        let (w, y) = try check(); if case .refuse(let why) = w { throw Fail(why) }
        if y.role != x.role || y.label != x.label || y.value != x.value { throw Fail("What's in the box changed.", look: true) }
        try live(); note(b.sign); typed = (typed + [s]).suffix(24)
        let here = "\(b.app?.processIdentifier ?? 0)"; if writtenIn != here { written = ""; writtenIn = here }; written += s
        switch await b.put(s, in: i, stop: { self.stopped || b.clash }) {
        case .nothing: try live(); throw b.clash ? Fail("Typing stopped, because the user is in that app.", look: true) : b.over()
        case .odd: throw Fail("The box doesn't show that text as it was meant. Look at it before going on.", look: true)
        case .done: break
        }
        try live(); b.box = i
        let l = await settle(before, grace: 0.25, cap: 0.8); return Done("Typed.", l)
    }

    private func keyBehind(_ b: Back, _ a: [String: Any], _ steps: Hint) async throws -> Done {
        try await b.turn(self)
        let alias = ["command": "cmd", "option": "alt", "opt": "alt", "control": "ctrl", "esc": "escape", "backspace": "delete"]
        let parts = try str(a, "keys").lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map { alias[String($0)] ?? String($0) }, mods = Set(parts.dropLast())
        guard let k = parts.last, Screen.stroke(k, mods) != nil else { throw Fail(Screen.missing(parts.last ?? "")) }
        guard mods.isSubset(of: ["cmd", "alt", "ctrl", "shift"]) else { throw Fail("Unknown shortcut.") }
        if mods.contains("cmd"), ["c", "x"].contains(k) { throw Fail("Copying would replace what the user has copied. Read it on the screen and type it instead.") }
        if k.count == 1, k.first!.isNumber { if Safety.completesCard(typed, k) { throw Fail("That looks like a card number. The user must type payment details.") }; typed = (typed + [k]).suffix(24) }
        let before = screen.scan(); if let p = before.problem { throw Fail(p) }
        let i = try b.box.flatMap { b.hands.box($0) == nil ? nil : $0 } ?? b.focus(), item = b.hands.menu(k, mods), enter = ["return", "enter"].contains(k)
        func judge() throws -> (v: Verdict, mark: String, x: Hands.Box?, text: Bool) {
            let x = try i.map { i throws -> Hands.Box in guard let x = b.hands.box(i) else { throw Fail("The selected box can't be read right now.", look: true) }; return x }
            if let x, x.secure || Safety.textual.contains(x.role) && Back.hides(x) { throw Fail("That is a password field. Leave it to the user.") }
            let front = b.hands.alert(), role = x?.role ?? "", text = Safety.textual.contains(role), hint = (x?.hint ?? "").lowercased(), draft = x?.value ?? "", bundle = try i.map { try b.hands.name($0, screen).bundle } ?? before.bundle
            let shell = front == nil ? Shell.key(k, mods: mods, bundle: bundle, title: before.title, focus: hint + " " + (x?.label ?? ""), isText: text, screen: draft, typed: written, intent: intent) : nil
            var all = [shell ?? Safety.key(k, mods: mods, bundle: bundle, focusIsSearch: hint.contains("search") || hint.contains("address") && !(i?.el.map(AX.inPage) ?? true), focusIsText: text, draft: draft, role: role, dialog: front != nil, alert: front?.text, focus: front?.main ?? (text ? hint : x?.label ?? ""), intent: intent)]
            if let item { all.append(Safety.click(bundle: before.bundle, label: item.label, described: "Choose \(item.label)", role: item.role, alert: front?.text, intent: intent)) }
            return (Tools.strictest(all), "\(role)|\(x?.label ?? "")|\(draft)|\(front.map { $0.text + "|" + $0.main } ?? "-")", x, text)
        }
        let j = try judge(); try await passes(j.v)
        if try await b.turn(self) { throw Fail("What's on screen changed.", look: true) }
        let n = try judge(); if case .refuse(let why) = n.v { throw Fail(why) }; if n.mark != j.mark { throw Fail("What's on screen changed.", look: true) }
        try live(); note(b.sign); if enter || mods.contains("ctrl") || ["up", "down", "escape"].contains(k) { written = "" }
        b.acting(); var posted = false; let front = b.hands.alert(), plain = mods.isEmpty
        if enter, plain, let front { guard let y = front.yes, y.label == front.main, b.hands.act(y, "AXPress") else { throw b.over() } }        // what the rules judged is that button
        else if k == "escape", plain, let no = front?.no { guard b.hands.act(no, "AXPress") else { throw b.over() } }
        else if enter, plain, let i, let x = j.x, Mend.paper(before.bundle, role: x.role) { if await b.put("\n", in: i, stop: { self.stopped || b.clash }) == .nothing { throw b.over() } }
        else if enter, plain, let i, j.text, b.hands.ways(i).contains("AXConfirm") { guard b.hands.act(i, "AXConfirm") else { throw b.over() } }
        else if enter || k == "space", plain, let i, !j.text, b.hands.ways(i).contains("AXPress") { guard b.hands.act(i, "AXPress") else { throw b.over() } }
        else if k == "a", mods == ["cmd"], j.text, let i, b.hands.selectAll(i) {}
        else if let item { if !item.enabled { throw Fail("\"\(Safety.short(item.label))\" is greyed out.", look: true) }; guard b.aimed(), b.hands.act(item, "AXPress") else { throw b.over() } }
        else {
            if let i, j.text { guard b.hands.act(i, "AXFocused"), b.hands.holds(i) else { throw b.over() } }
            guard b.aimed() else { throw b.over() }; b.hands.key(k, mods); posted = true
        }
        if !j.text || enter || k == "tab" || k == "escape" || item != nil { b.box = nil }
        let enters = enter && plain && j.text
        let l = await settle(before, grace: enters ? 1.4 : mods.contains("cmd") ? 0.7 : 0.35, cap: 1.5, enters ? steps : Hint(), leads: enters)
        // Sent as keys, and nothing came of it: this app only listens in front.
        if posted, enters, before.gist == l.gist, i.flatMap(b.hands.box)?.value == j.x?.value { try live(); throw b.over() }
        return Done(effect("Pressed \(Safety.name(k, mods)).", before, l), l)
    }

    private func scrollBehind(_ b: Back, _ a: [String: Any]) async throws -> Done {
        try await b.turn(self); let before = screen.scan(); if let p = before.problem { throw Fail(p) }
        var on: Item?
        if a["id"] != nil || a["label"] != nil { on = try await target(a).item } else if a["x"] != nil { on = try b.at(screen.toScreen(try num(a, "x"), try num(a, "y"))) }
        let dir = try str(a, "direction").lowercased(), px = min(20, max(1, int(a, "amount") ?? 5)) * 80
        guard ["up", "down", "left", "right"].contains(dir) else { throw Fail("Unknown direction.") }
        try live(); note(b.sign); b.acting()
        let edge = before.items.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        func far() -> [Item] {
            let all = screen.scan(1, all: true).items
            let step = CGFloat(px)
            func off(_ i: Item) -> CGFloat { let gap: CGFloat = dir == "down" ? i.frame.minY - edge.maxY : edge.minY - i.frame.maxY; return abs(gap - step) }
            switch dir {
            case "down": return all.filter { $0.frame.minY > edge.maxY }.sorted { off($0) < off($1) }
            case "up": return all.filter { $0.frame.maxY < edge.minY }.sorted { off($0) < off($1) }
            default: return []
            }
        }
        guard b.hands.scroll(on, before, dir, px, far) else { throw b.over() }
        let l = await settle(before, grace: 0.3, cap: 1); return Done(effect("Scrolled.", before, l), l)
    }
}
extension Back {
    static func called(_ u: URL) -> String { FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "") }
}

extension Model {
    /// Opening something or changing the volume while a background job goes on: done at once, on the side, and the job isn't disturbed.
    func aside(_ t: String) -> Bool {
        guard busy, brain.taken, let b = tools.back, !b.needed, Back.words(t) == nil, let q = Model.quick(t) else { return false }
        switch q {
        case .app(let a): Tools.launch(a) { _ in }; brain.news += "[Meanwhile the user said \"\(t)\" and eve opened \(a) in front.]\n"; return true
        case .act(let tool, _, _, let did, _) where ["volume", "open_place", "music"].contains(tool):
            let args = plan(q).args; Task { _ = await Tools.$instant.withValue(true) { await self.tools.run(tool, args) } }
            brain.news += "[Meanwhile the user said \"\(t)\" and eve \(did).]\n"; return true
        default: return false
        }
    }
    /// The job stopped at something that takes the real mouse, or the app in front.
    func handsOver(_ b: Back) -> Bool {
        guard b.needed else { return false }
        NSSound(named: "Tink")?.play(); tell(Back.ask, answer: true, button: .init(name: "Go ahead") { [weak self] in self?.submit("go ahead") }); return true
    }
}
