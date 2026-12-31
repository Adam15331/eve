import SwiftUI
import AppKit
import ScreenCaptureKit

/// Works out the exact size of a piece of text, so the black box always fits it.
enum Fit {
    static func size(_ s: String, max w: CGFloat) -> CGSize {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 5
        func box(_ w: CGFloat) -> CGSize { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 19), .paragraphStyle: p]).boundingRect(with: .init(width: w, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).size }
        let full = box(w); guard full.height > 32 else { return .init(width: ceil(full.width) + 4, height: ceil(full.height)) }
        // Evens out the lines, so there is no single word left on its own.
        var lo = w * 0.55, hi = w
        while hi - lo > 6 { let m = (lo + hi) / 2; if box(m).height > full.height + 1 { lo = m } else { hi = m } }
        return .init(width: ceil(hi) + 4, height: ceil(full.height))
    }
}

struct NoteView: View {
    @ObservedObject var m: Model
    static let widest: CGFloat = 440
    var body: some View {
        Group {
            if let q = m.question {
                Note { VStack(alignment: .leading, spacing: 12) {
                    words(q)
                    HStack(spacing: 8) {
                        ForEach(["Yes", "No"], id: \.self) { n in CardButton(name: n, main: n == "Yes", question: q, keyed: m.keyed, go: { m.decide(n == "Yes") }, leave: { m.keyed = false; m.changed() }).frame(width: CardKey.wide(n), height: 38).padding(-4) }
                        Text(m.keyed ? "Tab to choose, Space to press" : "Keyboard: Control + Command + Y").font(.system(size: 12)).opacity(0.65).fixedSize().padding(.leading, 6).accessibilityHidden(true)
                    }.id(m.questionID)
                } }
            } else if let c = m.card {
                if !c.text.isEmpty { Note { VStack(alignment: .leading, spacing: 12) {
                    words(c.text, c.detail)
                    HStack(spacing: 8) { if let b = c.button { choice(b, main: true) { m.setup.press() } }; choice("Not now", main: false) { m.setup.skip() }; Text(c.progress).font(.system(size: 13)).opacity(0.6).padding(.leading, 6) }.fixedSize().id(c)
                } } }
            } else if let n = m.note {
                Note { VStack(alignment: .leading, spacing: 12) {
                    words(m.writing ? n + " \u{25CF}" : n, m.noteDetail)
                    if let b = m.noteButton { HStack(spacing: 8) { choice(b.name, main: true) { b.go() }; choice("Not now", main: false) { m.dismiss() } } }
                    else if m.needSignIn { choice(m.signingIn ? "Open the page again" : "Sign in", main: true) { m.signIn() } }
                } }.onTapGesture { if !m.needSignIn && m.noteButton == nil { m.clearNote() } }
            }
        }.padding(22).overlay(alignment: .topLeading) { if m.bubble { Point().fill(.black).frame(width: 17, height: 20).offset(x: 9, y: 35) } }.fixedSize()
    }
    private func words(_ s: String) -> some View { let z = Fit.size(s, max: s.count > 420 ? 640 : Self.widest); return Text(s).frame(width: z.width, alignment: .leading).frame(minHeight: z.height).fixedSize(horizontal: false, vertical: true) }
    @ViewBuilder private func words(_ s: String, _ detail: String?) -> some View {
        if let d = detail { VStack(alignment: .leading, spacing: 6) { words(s); Text(d).font(.system(size: 14)).opacity(0.65).fixedSize() } } else { words(s) }
    }
    private func choice(_ s: String, main: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(s).font(.system(size: 14, weight: .semibold)).foregroundStyle(main ? .black : .white).padding(.horizontal, 16).frame(height: 30).background(Capsule().fill(main ? .white : .white.opacity(0.2))) }.buttonStyle(.plain)
    }
}

/// The point of the speech bubble, towards the pet on its left.
struct Point: Shape { func path(in r: CGRect) -> Path { Path { p in p.move(to: .init(x: r.maxX, y: r.minY)); p.addQuadCurve(to: .init(x: r.minX, y: r.midY + 3), control: .init(x: r.midX + 1, y: r.midY - 1)); p.addQuadCurve(to: .init(x: r.maxX, y: r.maxY), control: .init(x: r.midX, y: r.maxY - 3)); p.closeSubpath() } } }

/// The note always sits at the top left of the screen.
/// Takes clicks without ever taking the keyboard away from the user's app.
final class ClickHost<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
/// `keyed`: the user asked for the keyboard to be here, with the keys for that.
final class QuietPanel: NSPanel { var keyed = false { didSet { since = keyed ? CardKey.now() : .infinity } }; private(set) var since = Double.infinity; override var canBecomeKey: Bool { keyed } }

/// Yes or No to a question. Only the Mac's own mouse or keyboard can press Yes: not another program, not eve's own clicks and keys, and nothing that was on its way when the question came up.
struct CardButton: NSViewRepresentable {
    let name: String, main: Bool, question: String, keyed: Bool, go: () -> Void, leave: () -> Void
    func makeNSView(context: Context) -> CardKey { CardKey(self) }
    func updateNSView(_ v: CardKey, context: Context) { v.b = self; v.needsDisplay = true }
}
final class CardKey: NSView {
    var b: CardButton; private var held = false; let born: Double; static var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    static let font = NSFont.systemFont(ofSize: 14, weight: .semibold), pause = 0.6
    static func wide(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width) + 40 }
    static func all(_ w: NSWindow) -> [CardKey] { func find(_ v: NSView) -> [CardKey] { (v as? CardKey).map { [$0] } ?? v.subviews.flatMap(find) }; return w.contentView.map(find) ?? [] }
    init(_ b: CardButton) { self.b = b; born = CardKey.now(); super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    /// No mark of eve's, and no program that sent it.
    static func real(_ e: NSEvent?) -> Bool {
        guard let e, [.leftMouseDown, .leftMouseUp, .keyDown].contains(e.type), let c = e.cgEvent else { return false }
        return OwnMouse.real(mark: c.getIntegerValueField(.eventSourceUserData), sender: c.getIntegerValueField(.eventSourceUnixProcessID))
    }
    private var ripe: Bool { CardKey.now() - born > CardKey.pause }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with e: NSEvent) { down(e) }
    override func mouseUp(with e: NSEvent) { up(e, inside: bounds.contains(convert(e.locationInWindow, from: nil))) }
    func down(_ e: NSEvent) { held = CardKey.real(e) && ripe; needsDisplay = true }
    func up(_ e: NSEvent, inside: Bool) { let was = held; held = false; needsDisplay = true; if was, inside, CardKey.real(e) { b.go() } }

    override var acceptsFirstResponder: Bool { (window as? QuietPanel)?.keyed == true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func keyDown(with e: NSEvent) {
        guard CardKey.real(e), !e.isARepeat, e.modifierFlags.isDisjoint(with: [.command, .control, .option]), let w = window else { return }
        switch Int(e.keyCode) {
        case 48, 123, 124, 125, 126: if let o = CardKey.all(w).first(where: { $0 !== self }) { w.makeFirstResponder(o); NSAccessibility.post(element: o, notification: .focusedUIElementChanged) }        // Tab and the arrows
        case 49, 36, 76: if ripe, let p = w as? QuietPanel, CardKey.now() - p.since > CardKey.pause { b.go() }        // Space and Return, but not one already on its way when the keyboard came here
        case 53: b.leave()
        default: break
        }
    }
    /// The keyboard starts on No, so that a stray Return approves nothing.
    static func start(_ w: NSWindow) { if let n = all(w).first(where: { !$0.b.main }) { w.makeFirstResponder(n) } }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { b.name }
    override func accessibilityHelp() -> String? { b.question }
    override func isAccessibilityFocused() -> Bool { window?.firstResponder === self }
    /// Set while testing.
    static var assisted: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled || voiced() }
    /// Voice Control is on. macOS has no question to ask for this one, only the setting itself.
    static func voiced(_ set: Any? = CFPreferencesCopyValue("CommandAndControlEnabled" as CFString, "com.apple.Accessibility" as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) -> Bool { (set as? NSNumber)?.boolValue ?? false }
    /// VoiceOver, Switch Control and Voice Control press this way. So could any other program, so Yes counts only while one of those is on.
    override func accessibilityPerformPress() -> Bool { guard !b.main || ripe && CardKey.assisted() else { return false }; b.go(); return true }

    override func draw(_ r: NSRect) {
        let c = bounds.insetBy(dx: 4, dy: 4); NSColor(white: 1, alpha: b.main ? held ? 0.8 : 1 : held ? 0.35 : 0.2).setFill()
        NSBezierPath(roundedRect: c, xRadius: c.height / 2, yRadius: c.height / 2).fill()
        if b.keyed, window?.firstResponder === self { let o = bounds.insetBy(dx: 1.25, dy: 1.25), p = NSBezierPath(roundedRect: o, xRadius: o.height / 2, yRadius: o.height / 2); p.lineWidth = 2.5; NSColor.systemCyan.setStroke(); p.stroke() }
        let t = NSAttributedString(string: b.name, attributes: [.font: CardKey.font, .foregroundColor: b.main ? NSColor.black : .white]), z = t.size(); t.draw(at: .init(x: c.midX - z.width / 2, y: c.midY - z.height / 2))
    }
}

final class NotePanel {
    let panel: QuietPanel; private let host: NSHostingView<NoteView>; private let m: Model; private var shown = ""
    /// Tells the pet what is being said (nil when it's over), and answers whether it is there to say it.
    var pet: (String?) -> Bool = { _ in false }
    /// Where macOS has a box of its own up, or nil when it isn't asking anything.
    var boxes: () -> [CGRect]? = { nil }
    /// A question came up, or is over, so its keys are needed or not.
    var key: (Bool) -> Void = { _ in }
    private var told = ""
    init(_ m: Model) {
        self.m = m; host = ClickHost(rootView: NoteView(m: m)); host.sizingOptions = [.intrinsicContentSize]
        panel = QuietPanel(contentRect: .init(x: 0, y: 0, width: 200, height: 90), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; panel.contentView = host
    }
    /// The keyboard goes to the question, and to its No first.
    func keyboard() { guard m.question != nil, panel.isVisible, !m.keyed else { return }; panel.keyed = true; m.keyed = true; panel.makeKeyAndOrderFront(nil); CardKey.start(panel) }
    /// Leaving the screen for an instant is what really hands the keyboard back.
    private func release() { guard panel.keyed else { return }; panel.keyed = false; m.keyed = false; panel.makeFirstResponder(nil); let on = panel.isVisible; panel.orderOut(nil); if on, m.question != nil || !shown.isEmpty { panel.orderFrontRegardless() } }
    static func spoken(_ q: String) -> String { "\(q) Press Control, Command, Y to answer." }
    /// For whoever can't see it come up. macOS reads it out only if VoiceOver is on.
    private func announce() {
        guard told != m.questionID else { return }; told = m.questionID; key(m.question != nil); guard let q = m.question else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: NotePanel.spoken(q), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    func update() {
        if panel.keyed, !m.keyed { release() }; announce()
        let now = m.question ?? (m.touring && !m.busy ? nil : m.card?.text ?? m.note) ?? ""
        if now.isEmpty {
            _ = pet(nil); guard !shown.isEmpty else { return }
            if m.leaveNow { m.leaveNow = false; shown = ""; panel.orderOut(nil); return }
            shown = ""; NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) { if self.shown.isEmpty { self.panel.orderOut(nil) } }
            return
        }
        let fresh = shown.isEmpty || !panel.isVisible, new = shown.isEmpty; if now != shown || fresh { let b = pet(now); if b != m.bubble { m.bubble = b } }
        host.layoutSubtreeIfNeeded(); let z = host.fittingSize
        guard let home = (m.home() ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let asks = boxes(), f = NotePanel.spot(z, home, beside: m.bubble, clear: asks); shown = now
        if asks != nil, m.bubble, f != NotePanel.spot(z, home, beside: true) { m.bubble = false }        // no longer next to the pet
        if fresh { panel.alphaValue = 0 }
        if panel.frame != f { panel.setFrame(f, display: true) }
        if fresh, new, m.bubble, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.orderFrontRegardless(); grow(); return }
        if fresh { panel.orderFrontRegardless(); NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 } }
    }
    /// The bubble opens out of its point, as the pet gets there.
    private func grow() {
        panel.alphaValue = 1; host.wantsLayer = true; guard let l = host.layer else { return }
        let h = host.bounds.height, at = CGPoint(x: 12, y: host.isFlipped ? 46 : h - 46)
        func t(_ k: CGFloat) -> CATransform3D { let a = CGPoint(x: l.anchorPoint.x * l.bounds.width, y: l.anchorPoint.y * l.bounds.height), dx = at.x - a.x, dy = at.y - a.y; return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), k, k, 1), -dx, -dy, 0) }
        let s = CAKeyframeAnimation(keyPath: "transform"); s.values = [t(0.05), t(1.04), t(1)].map { NSValue(caTransform3D: $0) }; s.keyTimes = [0, 0.7, 1]
        let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.1
        for a in [s, o] as [CAAnimation] { a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) + 0.22; a.fillMode = .backwards; a.timingFunction = .init(name: .easeOut) }; s.duration = 0.24
        l.add(s, forKey: "grow"); l.add(o, forKey: "fade")
    }
    /// Always the same place: the top left of the screen, just below the height of the bar. Longer notes grow down from there. The view has 22 points of clear edge for its shadow.
    static func spot(_ z: CGSize, _ s: CGRect, beside: Bool = false) -> CGRect { CGRect(x: (s.minX + (beside ? PetHost.size - 6 : 4)).rounded(), y: max(s.minY, s.maxY - 58 - z.height).rounded(), width: z.width, height: z.height) }
    /// The same, but out from under a box that macOS has put up: its boxes are always in front. They come in the middle, somewhat above the centre. `boxes`: those already there.
    static func spot(_ z: CGSize, _ s: CGRect, beside: Bool, clear boxes: [CGRect]?) -> CGRect {
        let usual = spot(z, s, beside: beside); guard let boxes else { return usual }
        let no = boxes.map { $0.insetBy(dx: -12, dy: -12) } + [CGRect(x: s.midX - 160, y: s.minY + s.height * 0.25, width: 320, height: s.height * 0.75)], left = s.minX + 4, right = s.maxX - z.width - 4, top = max(s.minY, s.maxY - 58 - z.height)
        let ways = [usual, CGRect(x: left, y: max(s.minY, top - (beside ? 130 : 0)), width: z.width, height: z.height), CGRect(x: right, y: top, width: z.width, height: z.height), CGRect(x: left, y: s.minY + 4, width: z.width, height: z.height), CGRect(x: right, y: s.minY + 4, width: z.width, height: z.height)]
        func under(_ r: CGRect) -> CGFloat { no.reduce(0) { let x = $1.intersection(r.insetBy(dx: 22, dy: 22)); return $0 + (x.isNull ? 0 : x.width * x.height) } }        // 22 points around it are clear
        return (ways.first { under($0) == 0 } ?? ways.min { under($0) < under($1) }!).integral
    }
    /// macOS's own boxes on screen now.
    static func system() -> [CGRect] {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard ["UserNotificationCenter", "SecurityAgent", "CoreServicesUIAgent", "universalAccessAuthWarn"].contains(w[kCGWindowOwnerName as String] as? String ?? ""), let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d), r.width > 80, r.height > 60 else { return nil }
            return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
        }
    }
    /// The front app's window, or the whole screen if there isn't a good one.
    static func workArea(_ home: NSScreen?) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        if let pid = Screen.frontApp?.processIdentifier, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
                guard let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d), r.width > 480, r.height > 300 else { continue }
                let f = CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
                if let s = NSScreen.screens.max(by: { a, b in let x = a.frame.intersection(f), y = b.frame.intersection(f); return x.width * x.height < y.width * y.height }) { let v = s.visibleFrame.intersection(f); if v.width > 400, v.height > 250 { return v } }
            }
        }
        return (home ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
    }
}

// BEGIN Terse
/// Decides what is worth putting on screen. Claude is told to be brief; this makes sure of it, without asking Claude anything.
/// When in doubt it shows the words: a failure, a sign-in, a question or an answer is never hidden.
enum Terse {
    enum Out: Equatable { case nothing, show(String), carryOn }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func cut(_ r: NSRegularExpression, _ s: String, _ with: String = "") -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with) }
    static func count(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }

    // What the user said
    private static let polite = rx(#"^(?:(?:hey|hi|hello|ok|okay|eve|jarvis|so|um|uh|please|and)\b[, ]*)+"#)
    private static let asking = rx(#"^(?:what|who|whose|when|where|why|how|which|is|are|was|were|do|does|did|am|has|have|should|tell me|explain|describe|summari[sz]e|read|translate|define|spell|calculate|count|compare|recommend|suggest|check|see (?:if|whether|what|who|how)|find out|look up|(?:can|could|would|will) you (?:tell me|explain|describe|summari[sz]e|read|translate|compare|recommend|suggest)|(?:can|could|may) i|let me know|any idea|give me)\b|\b(?:tell me|let me know|i want to know|i wonder|what does|what is|what's|how much|how many|how long)\b"#)
    private static let ordering = rx(#"^(?:can|could|would|will) you (?!tell me|explain|describe|summari|read|translate|compare|recommend|suggest)"#)
    private static let longer = rx(#"\b(?:detail\w*|explain|step by step|steps|list|all the|every|summari[sz]e|summary|read|translate|tell me (?:about|a|everything|more)|more about|write|poem|story|joke|ideas?|recipe|lyrics|essay|long|describe|compare|how (?:do|does|did|to|can))\b"#)
    /// The user wants to be told something.
    static func question(_ ask: String) -> Bool { let s = cut(polite, ask.replacingOccurrences(of: "’", with: "'")); return !hit(ordering, s) && (hit(asking, s) || s.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")) }
    static func detail(_ ask: String) -> Bool { hit(longer, ask) }

    // What Claude said
    /// Something went wrong, fell short, or needs the user. Always shown.
    private static let trouble = rx(#"n't\b|\b(?:not?|none|nothing|cannot|never|without|only|unable|fail\w*|error|wrong|sorry|unfortunately|stuck|block\w*|refus\w*|declin\w*|denied|reject\w*|expired|full|lock\w*|offline|unavailable|private|limit\w*|invit\w*|pending|waiting|approv\w*|permission|instead|but|however|except|although|though|still|already|skipp\w*|ignor\w*|miss\w*|unless|sign(?:ed)?[ -]?(?:in|up|out)|log(?:ged)?[ -]?(?:in|out)|password|captcha|robot|human|verif\w*|code|account|you(?:'ll| will)? (?:need|have to|must)|needs?|when you're|warn\w*|says|asks?|asking|assum\w*|guess\w*|deleted|removed|paid|bought|charged|cost\w*|(?:\d+|one|two|three|four|five|six|seven|eight|nine) (?:out )?of (?:the |your |them )?(?:\d+|two|three|four|five|six|seven|eight|nine|ten))\b"#)
    /// Words that never change what a report means.
    private static let glue = Set("a an the it its this that these those them to in into on onto at for from of with and by as your my me up now just also called named new short successfully i i've eve have pm am".split(separator: " ").map(String.init))
    /// Each order, and the words that show it was really carried out. "Typed" or "opened" does not show that something was sent.
    private static let acts: [String: Set<String>] = {
        var o: [String: Set<String>] = [:]
        func put(_ asks: String, _ said: String) { for a in asks.split(separator: " ") { o[String(a)] = Set(said.split(separator: " ").map(String.init)) } }
        put("open launch load pull bring go switch show visit run", "opened launched started loaded pulled brought went switched showed"); put("start", "started opened launched"); put("play watch", "played playing started joined put"); put("put", "put played playing started added moved placed"); put("listen", "played playing started")
        put("join", "joined"); put("leave", "left"); put("pick choose select", "picked chose selected"); put("make create", "made created"); put("write type", "wrote typed"); put("add", "added"); put("send", "sent"); put("tell text message dm", "sent texted messaged told"); put("reply answer", "replied sent answered"); put("email", "emailed sent")
        put("post", "posted published"); put("publish", "published posted"); put("upload", "uploaded"); put("share", "shared"); put("comment", "commented posted"); put("submit", "submitted"); put("save", "saved"); put("move", "moved"); put("rename", "renamed"); put("copy", "copied"); put("paste", "pasted"); put("change", "changed set switched"); put("set", "set"); put("turn", "turned switched"); put("enable", "enabled turned"); put("disable", "disabled turned")
        put("close quit exit", "closed quit"); put("book reserve", "booked reserved"); put("download", "downloaded"); put("install", "installed"); put("like", "liked"); put("follow", "followed"); put("subscribe", "subscribed"); put("archive", "archived"); put("mute", "muted"); put("unmute", "unmuted"); put("pause stop", "paused stopped"); put("resume", "resumed played playing"); put("skip", "skipped"); put("tidy clean organize organise sort", "tidied cleaned organized organised sorted"); put("mark", "marked"); put("click press tap hit", "clicked pressed"); put("scroll", "scrolled"); put("find", "found opened played playing"); put("search", "searched"); put("update", "updated"); put("export", "exported"); put("print", "printed"); return o
    }()
    /// Steps on the way to almost anything.
    private static let onTheWay: Set<String> = ["opened", "went", "clicked", "pressed", "searched", "picked", "chose", "typed", "added", "selected"]
    private static let doing = acts.values.reduce(into: onTheWay) { $0.formUnion($1) }
    private static let bare = rx(#"^(?:ok(?:ay)?|(?:all )?done|all set|you're all set|you're in|finished|it's (?:done|finished|all set)|that's done|enjoy|have fun|(?:here|there) you go|great|perfect)[.!]*$"#)
    private static let before = rx(#"^(?:(?:ok(?:ay)?|(?:all )?done|all set|great|perfect|sure|got it)[,.!:; ]+)+(?=\w)"#)
    private static let manners = rx(#"^(?:(?:hey|hi|hello|ok|okay|eve|jarvis|so|um|uh|please|and|now|just|then|also|can you|could you|will you|would you|i want you to|i need you to|i want to|let's|go ahead and|quickly)\b[, ]*)+"#)
    private static let vague = rx(#"\b(?:some|something|any|anything|a|an|one|pick|choose|random|whatever)\b"#), whole = rx(#"\b(?:all|every|everything|everyone|both|each)\b"#)
    private static let names = rx(#"^(?:open|launch|start|play|install|download|join|leave|close|quit|follow|visit|run)$"#)
    /// Orders where "some" or "a" leaves the choice to Eve, so a name it picked is no surprise.
    private static let choosing = rx(#"^(?:open|play|watch|listen|put|start|join|pick|choose|select|follow|like|find|book|make|create|change|add)$"#)
    /// What a vague order is about, when it says nothing about which.
    private static let common = Set("server song music game video film movie show account playlist wallpaper table dinner lunch time nice good great fun funny cool new random watch listen play thing stuff first second last best cheap cheapest world".split(separator: " ").map(String.init))
    private static let digits = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "twenty": "20", "couple": "2", "dozen": "12"]
    private static func words(_ s: String) -> [String] { s.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init) }
    /// One form for "server" and "servers", "five" and "5", "Mum's" and "mum".
    private static func root(_ w: String) -> String { var l = w.lowercased(); if let d = digits[l] { return d }; if l.hasSuffix("'s") { l.removeLast(2) }; if l.count > 3, l.hasSuffix("s"), !l.hasSuffix("ss") { l.removeLast() }; return l }
    private static func isNumber(_ w: String) -> Bool { w.first?.isNumber == true }

    /// True only if every word of the reply says that what the user asked for was done, and nothing else. One unexpected word, number or name and the reply is shown.
    static func finished(_ p: [String], ask raw: String) -> Bool {
        let ask = cut(manners, raw.replacingOccurrences(of: "’", with: "'")), asked = words(ask), known = Set(asked.map(root))
        var said: [String] = []
        for x in p where !hit(bare, x) {
            if hit(trouble, x) || x.contains(where: { "?;()\u{2014}\u{2013}\u{2026}%/$".contains($0) }) || x.contains(" - ") { return false }
            said.append(cut(before, x))
        }
        if said.isEmpty { return true }
        // What was asked, order by order.
        var wants: [Set<String>] = [], needed: Set<String> = [], first = true
        for c in cut(joint, ask, "\u{1}").split(separator: "\u{1}") {
            let w = words(cut(manners, String(c).trimmingCharacters(in: .whitespaces))); guard let v = w.first?.lowercased() else { continue }
            if let a = acts[v] {
                wants.append(a)
                if hit(names, v) { for x in w.dropFirst() { let l = x.lowercased(); if ["in", "on", "from", "with", "for", "at", "and"].contains(l), !["on", "up"].contains(w.dropFirst().first?.lowercased() ?? "") { break }; if !glue.contains(l), !hit(vague, l), !["app", "game", "please", "server", "servers", "music", "song"].contains(l) { needed.insert(root(x)) } } }
            } else if first { return false } else { needed.formUnion(w.map(root).filter { !glue.contains($0) }) }
            first = false
        }
        let telling = hit(Terse.telling, ask), open = !telling && hit(choosing, asked.first ?? "") && (hit(vague, ask) || asked.first?.lowercased() == "change" && !asked.contains { $0.lowercased() == "to" })
        needed.formUnion(asked.dropFirst().filter { $0.first!.isUppercase && !$0.hasPrefix("I'") && $0 != "I" && !telling }.map(root))
        if telling { needed.formUnion(asked.dropFirst().filter { $0.first!.isUppercase && $0 != "I" && !$0.hasPrefix("I'") && !["WhatsApp", "Discord", "Messages", "Instagram", "Telegram", "Snapchat", "Slack"].contains($0) }.map(root)) }
        if let r = ask.range(of: #"\bby (.+)$"#, options: [.regularExpression, .caseInsensitive]) { needed.formUnion(words(String(ask[r])).dropFirst().map(root)) }
        // Part of what was asked is named and part isn't: "commented nice" for "nice video".
        let filler = Set("please app game about like for me again now today tonight".split(separator: " ").map(String.init)), rest = Set(asked.dropFirst().map(root)).filter { !glue.contains($0) && !filler.contains($0) && acts[$0] == nil && !hit(vague, $0) && !hit(whole, $0) && !isNumber($0) }
        if open { needed = needed.filter { n in asked.contains { root($0) == n && $0.first!.isUppercase } || ask.lowercased().contains("by ") }.union(rest.subtracting(common)) }
        let numbers = Set(known.filter(isNumber)).subtracting(["1"]), all = said.flatMap(words), told = Set(all.map(root)), low = rest.filter { r in asked.contains { root($0) == r && !$0.first!.isUppercase } }, pronoun = told.contains("it") || told.contains("them")
        guard numbers.isSubset(of: told), open || low.isDisjoint(with: told) || low.isSubset(of: told) else { return false }
        // "Turned on" is not "turn off".
        for (a, b) in [("off", "on"), ("on", "off"), ("up", "down"), ("down", "up"), ("in", "out"), ("out", "in"), ("to", "from")] where known.contains(a) && !known.contains(b) && told.contains(b) { return false }
        if hit(whole, ask), !said.contains(where: { hit(whole, $0) }) { return false }
        if !needed.isSubset(of: told), !(pronoun && needed.isDisjoint(with: told) && !telling && numbers.isEmpty && needed.count < 3 && wants.count == 1) { return false }
        var done: Set<String> = []
        for x in said {
            var t = words(x); let l = x.lowercased()
            if t.count >= 2, t[t.count - 2].lowercased() == "for", t.last!.lowercased() == "you" { t.removeLast(2) }
            // "YouTube is now open."
            if let r = l.range(of: #" (?:is|are) (?:now )?(?:open|playing)[.!]*$"#, options: .regularExpression) {
                t = words(String(x.prefix(l.distance(from: l.startIndex, to: r.lowerBound)))); done.insert(l.contains("playing") ? "playing" : "opened")
            } else {
                var i = 0; while i < t.count, ["i", "i've", "eve", "have", "has", "just", "now", "also", "and", "successfully", "then"].contains(t[i].lowercased()) { i += 1 }
                guard i < t.count, doing.contains(t[i].lowercased()) else { return false }
            }
            for (i, w) in t.enumerated() {
                let l = w.lowercased(), r = root(w)
                if known.contains(r), !doing.contains(l) || !(i == 0) { continue }
                if doing.contains(l) { done.insert(l); continue }
                if glue.contains(l) { continue }
                if open, numbers.isEmpty, isNumber(r) || w.first!.isUppercase { continue }        // they left the choice to Eve
                return false
            }
        }
        // Everything asked was done, and nothing was done that wasn't asked.
        return wants.allSatisfy { !$0.isDisjoint(with: done) } && done.allSatisfy { d in onTheWay.contains(d) || wants.contains { $0.contains(d) } }
    }
    private static let joint = rx(#"\s*(?:,|;|\band then\b|\band\b|\bthen\b)\s*"#)
    private static let telling = rx(#"\b(?:send|sent|text|message|post|e?-?mail|call|reply|answer|tell|invite|share|dm)\w*\b"#)
    /// "Shall I carry on?" about the very thing the user asked for.
    private static let begs = rx(#"^(?:(?:so|ok|okay|and|now)[, ]+)*(?:(?:do|would) you (?:want|like) me to|want me to|shall i|should i|(?:may|can|could) i (?:go ahead|continue|carry on|proceed|start|do|click|open|join|press|play|send|use)|is it (?:ok|okay|alright|fine) (?:if|to)|(?:ok|okay|ready) (?:if i|for me to|to)|are you sure (?:you want )?(?:me )?to|do i have your|please confirm|(?:just )?(?:let me know|tell me|say) if (?:you want me to|you'd like me to|i should|it's ok))\b"#)
    /// "Let me know if you'd like more": politeness, and nothing else. Anything that names something else is shown.
    private static let offer = rx(#"^(?:(?:just )?(?:let me know|tell me|say so) if (?:you(?:'d| would)? (?:like|want|need) (?:me to (?:add|join|find|play|open|follow) )?(?:any |some |a few )?(?:more|another one|others|anything else|more details?|help)|there's anything else(?: you(?:'d like| want| need))?)|(?:is there )?anything else(?: (?:you(?:'d like| want| need)|i can (?:do|help with)))?|(?:would you like|do you want) (?:to know more|more details?|to hear more)|(?:want|would you like|do you want) me to (?:add|join|find|play|open|follow) (?:any |some |a few )?(?:more|another one|others)|enjoy|have fun)[.!?]*$"#)
    /// Eve never carries on by itself past any of these.
    private static let grave = rx(#"[$€£]|\b(?:aed|usd|eur|gbp|robux|r\$|buy|bought|pay\w*|paid|purchas\w*|order\w*|checkout|subscri\w*|price\w*|cost\w*|money|spend\w*|charge\w*|transfer\w*|donat\w*|tip|bet|trade\w*|trial|delet\w*|eras\w*|trash|bin|remov\w*|empty|permanent\w*|clear\w*|wipe\w*|reset\w*|overwrit\w*|replac\w*|unsaved|discard\w*|uninstall\w*|format\w*|sign\w*|log ?(?:in|out)|password\w*|codes?|card|bank|account\w*|robot|captcha|verif\w*|security|permission\w*|settings?|terms|licen[cs]e|agree\w*|consent|personal|private|public\w*|everyone|every\w*|phone|number|address|e-?mail|birth\w*|age|name|location|camera|microphone|contacts?|friends?|install\w*|download\w*|post\w*|publish\w*|upload\w*|shar\w*|invit\w*|call|unknown|stranger\w*|suspicious|unsafe|warning|virus)\b"#)

    private static let marks = rx(#"\*\*|__|`+|^#{1,6} +"#), links = rx(#"\[([^\]]+)\]\((?:[^)]+)\)"#), okFirst = rx(#"^ok(?:ay)?\b[\s,.!:;—–-]*"#)
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "’", with: "'").components(separatedBy: "\n").map { cut(marks, cut(links, $0, "$1")) }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Splits at the end of sentences and lines. "7:30 p.m. today", "4.8" and "example.com" stay whole.
    private static let ends = rx(#"(?<=[.!?])(?<!\b[ap]\.m\.)(?<!\b(?:Mr|Ms|Dr|St|vs)\.)(?<!\bMrs\.)["')\]”]*\s+(?=["'“(]*(?-i:[A-Z0-9]))|\n+"#)
    static func sentences(_ s: String) -> [String] { cut(ends, s, "\u{1}").split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    /// "Photoshop isn't installed, so I couldn't open it": the first half already says it.
    private static let echo = rx(#"(?<=n't|not)( [^,.;:]{3,60}), so i (?:couldn't|can't|could not|cannot) [^,.;:]{2,40}\.$"#)
    private static func trim(_ s: String) -> String { count(s) > 12 ? cut(echo, s, "$1.") : s }
    private static func take(_ p: [String], words: Int) -> String { var o: [String] = [], n = 0; for s in p { let c = count(s); if !o.isEmpty, n + c > words { break }; o.append(s); n += c }; return o.joined(separator: " ") }
    /// An answer. Only a long one is shortened, and never a warning in it.
    static func answer(_ s: String, to ask: String) -> String {
        let t = plain(s); if detail(ask) || count(t) <= 45 && !sentences(t).contains(where: { hit(offer, $0) }) { return t }
        let p = sentences(t).filter { !hit(offer, $0) }; if p.isEmpty || t.split(separator: "\n").count > 2 { return t }        // a list is an answer too
        let first = take(p, words: 45), rest = p.dropFirst(sentences(first).count).filter { hit(trouble, $0) || $0.hasSuffix("?") }
        return ([first] + rest).joined(separator: " ")
    }
    /// The words that may stand in a request to go on. Anything else, such as a new name or "public", makes it a real question.
    private static let onward = Set("continue carry go going keep ahead proceed finish do rest with me is are ready found message typed yes you want like would should shall can may could so".split(separator: " ").map(String.init))
    private static let plainActs: [String: String] = ["open": "opened", "click": "clicked", "press": "clicked", "play": "clicked", "start": "clicked", "pick": "picked", "select": "selected", "join": "joined", "add": "added", "make": "made", "create": "created", "send": "sent", "follow": "followed", "like": "liked", "close": "closed", "save": "saved"]
    private static func covered(_ s: String, _ ask: String) -> Bool {
        let a = cut(manners, ask), known = Set(words(a).map(root)), wants = cut(joint, a, "\u{1}").split(separator: "\u{1}").compactMap { words(cut(manners, String($0))).first.flatMap { acts[$0.lowercased()] } }
        guard !wants.isEmpty else { return false }
        return words(cut(begs, s)).allSatisfy { w in
            let l = w.lowercased(), r = root(w)
            if l == "send" || l == "sent" { return wants.contains { $0.contains("sent") } }
            if let d = plainActs[l] { return ["opened", "clicked", "picked", "selected"].contains(d) || wants.contains { $0.contains(d) } }
            return known.contains(r) || glue.contains(l) || onward.contains(l) || isNumber(r) || doing.contains(l) && wants.contains { $0.contains(l) } || onTheWay.contains(l)
        }
    }
    /// `acted`: something was done. `stumbled`: the last action failed. `mayCarry`: Eve hasn't already pushed on once, and the user didn't say no.
    /// `why`: what the app itself knows about it.
    static func out(_ reply: String, ask: String, acted: Bool, stumbled: Bool = false, mayCarry: Bool = false, why: String? = nil) -> Out {
        let all = plain(reply), short = all.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        // "ok" after something failed is not a finish.
        if ["ok", "okay", "", "done", "all done"].contains(short) { return stumbled || why != nil ? .show(why ?? "I couldn't finish that.") : .nothing }
        let s = cut(okFirst, all); if s.isEmpty { return .nothing }
        if question(ask) || hit(wondering, ask) { return .show(answer(s, to: ask)) }
        let p = sentences(s).filter { !["ok", "ok.", "okay."].contains($0.lowercased()) }, kept = p.filter { !hit(offer, $0) }, over = finished(kept, ask: ask)
        // Only asking for permission: the request already gave it, unless it is something only the user may decide.
        if mayCarry, !stumbled, let q = p.last, hit(begs, q), !hit(offer, q), !q.lowercased().contains(" or "), !hit(trouble, s), !hit(grave, s), !hit(grave, ask), p.count <= 3, p.allSatisfy({ covered($0, ask) }), p.dropLast().allSatisfy({ !$0.contains("?") }) { return .carryOn }
        if acted, !stumbled, over { return .nothing }
        // Something is worth saying. It is shown whole if short; a long one loses only what is certainly plain to see.
        var left = kept.isEmpty ? p : kept
        if count(left.joined(separator: " ")) > 12, acted, !stumbled { let x = left.filter { hit(trouble, $0) || $0.contains("?") || !finished([$0], ask: ask) }; if !x.isEmpty { left = x } }
        if acted, !detail(ask), count(left.joined(separator: " ")) > 25, left.count > 1 { left = gist(left) }
        return .show(s.contains("\n") && !acted ? answer(s, to: ask) : left.map(trim).joined(separator: " "))
    }
    /// A long report after a job: what went wrong, and what the user has to do. The rest is detail they can ask for.
    private static func gist(_ p: [String]) -> [String] {
        let bad = p.firstIndex { hit(trouble, $0) } ?? 0
        return p.enumerated().filter { $0.offset == bad || $0.element.contains("?") || hit(yours, $0.element) }.map(\.element)
    }
    private static let yours = rx(#"\b(?:you(?:'ll| will)? (?:need|have|must|can|should)|sign.?in|log.?in|yourself|code|password|phone|pay\w*|charged?|cost\w*|delet\w*|sent|posted)\b|[$€£]"#)
    private static let wondering = rx(#"\b(?:find|look|search|show|see|get)\b.*\b(?:when|what|where|who|why|how|whether|if|which|price|score|cheapest)\b"#)
    /// The word or two in the bar while Eve works. What a click does is for the safety check, not for reading.
    static func step(_ s: String) -> String {
        let w = s.split(separator: " ").map(String.init); guard let f = w.first else { return "Working" }
        if ["Opening", "Closing"].contains(f), w.count <= 4 { return s }
        if ["Opening", "Closing", "Looking", "Scrolling", "Typing", "Showing"].contains(f) { return f }
        return "Working"
    }
}
// END Terse
