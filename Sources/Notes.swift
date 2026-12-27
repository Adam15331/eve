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
                Note { VStack(alignment: .leading, spacing: 12) { words(q); HStack(spacing: 8) { choice("Yes", main: true) { m.decide(true) }; choice("No", main: false) { m.decide(false) } } } }
            } else if let n = m.note {
                Note { VStack(alignment: .leading, spacing: 12) {
                    words(m.writing ? n + " \u{25CF}" : n)
                    if m.needSignIn { choice(m.signingIn ? "Open the page again" : "Sign in to \(AI.now.name)", main: true) { m.signIn() } }
                    else if let b = m.noteButton { HStack(spacing: 8) { choice(b.name, main: true) { b.go() }; choice("Not now", main: false) { m.dismiss() } } }
                } }.onTapGesture { if !m.needSignIn && m.noteButton == nil { m.clearNote() } }
            }
        }.padding(22).fixedSize()
    }
    private func words(_ s: String) -> some View { let z = Fit.size(s, max: s.count > 420 ? 640 : Self.widest); return Text(s).frame(width: z.width, alignment: .leading).frame(minHeight: z.height).fixedSize(horizontal: false, vertical: true) }
    private func choice(_ s: String, main: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(s).font(.system(size: 14, weight: .semibold)).foregroundStyle(main ? .black : .white).padding(.horizontal, 16).frame(height: 30).background(Capsule().fill(main ? .white : .white.opacity(0.2))) }.buttonStyle(.plain)
    }
}

/// The note floats near the top left of whatever window the user is working in.
/// Takes clicks without ever taking the keyboard away from the user's app.
final class ClickHost<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
final class QuietPanel: NSPanel { override var canBecomeKey: Bool { false } }

final class NotePanel {
    let panel: NSPanel; private let host: NSHostingView<NoteView>; private let m: Model; private var shown = ""
    init(_ m: Model) {
        self.m = m; host = ClickHost(rootView: NoteView(m: m)); host.sizingOptions = [.intrinsicContentSize]
        panel = QuietPanel(contentRect: .init(x: 0, y: 0, width: 200, height: 90), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; panel.contentView = host
    }
    func update(move: Bool = false) {
        let now = m.question ?? m.note ?? ""
        if now.isEmpty {
            placing = false
            guard !shown.isEmpty else { return }
            if m.leaveNow { m.leaveNow = false; shown = ""; panel.orderOut(nil); return }
            shown = ""; NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) { if self.shown.isEmpty { self.panel.orderOut(nil) } }
            return
        }
        host.layoutSubtreeIfNeeded(); let z = host.fittingSize
        // Stays put while the same note is up.
        if !move, now == shown, panel.isVisible, panel.frame.size == z { return }
        // An answer still being written grows where it is.
        if !move, !shown.isEmpty, now.hasPrefix(shown), m.question == nil, panel.isVisible || placing {
            shown = now
            if panel.isVisible { var f = panel.frame; let s = (panel.screen ?? m.home())?.visibleFrame ?? f; f.origin.y = max(f.maxY - z.height, s.minY); f.size = z; f.origin.x = max(s.minX, min(f.minX, s.maxX - z.width)); panel.setFrame(f, display: true) }
            return
        }
        let area = NotePanel.workArea(m.home()), spots = NotePanel.spots(z, area, avoid: m.taken()); turn += 1; let mine = turn
        let fresh = shown.isEmpty; shown = now; placing = true
        if fresh { panel.alphaValue = 0 }
        func put(_ o: CGPoint) {
            guard mine == turn, !shown.isEmpty else { return }; turn += 1; placing = false
            host.layoutSubtreeIfNeeded(); let was = z, z = host.fittingSize, o = CGPoint(x: max(area.minX, min(o.x, area.maxX - z.width)), y: max(area.minY, o.y + was.height - z.height))        // it may have grown while a place was found
            panel.setFrame(.init(origin: .init(x: o.x.rounded(), y: o.y.rounded()), size: z), display: true); panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        }
        // Sits beside System Settings, so it never covers the switch.
        if Screen.frontApp?.bundleIdentifier == "com.apple.systempreferences", let s = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: area.midX, y: area.midY)) })?.visibleFrame, area.width < s.width - 40 {
            put(.init(x: area.maxX + z.width <= s.maxX ? area.maxX : area.minX - z.width >= s.minX ? area.minX - z.width : spots[0].x, y: area.maxY - z.height - 40)); return
        }
        // Normally near the top left. If that would cover something, it goes where there is free space.
        Task { @MainActor in if let p = await Peek.look(area) { put(NotePanel.best(spots, z, p)) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { put(spots[0]) }
    }
    private var turn = 0, placing = false
    /// Places to try, favourite first: near the top left, then the other edges. The view has 22 points of clear edge for its shadow.
    static func spots(_ z: CGSize, _ a: CGRect, avoid: [CGRect]) -> [CGPoint] {
        let l = a.minX + 18, r = a.maxX - z.width - 18, t = a.maxY - z.height - 44, b = a.minY + 18, my = a.midY - z.height / 2, mx = a.midX - z.width / 2
        let all = [CGPoint(x: l, y: t), .init(x: l, y: (t + my) / 2), .init(x: l, y: my), .init(x: r, y: t), .init(x: r, y: (t + my) / 2), .init(x: r, y: my), .init(x: l, y: (b + my) / 2), .init(x: r, y: (b + my) / 2), .init(x: l, y: b), .init(x: r, y: b), .init(x: mx, y: b), .init(x: mx, y: t)]
            .map { CGPoint(x: max(a.minX, min($0.x, a.maxX - z.width)), y: max(a.minY, min($0.y, a.maxY - z.height))) }
        let clear = all.filter { p in !avoid.contains { CGRect(origin: p, size: z).insetBy(dx: 16, dy: 16).intersects($0) } }
        return clear.isEmpty ? all : clear
    }
    static func best(_ spots: [CGPoint], _ z: CGSize, _ p: Peek) -> CGPoint {
        let busy = spots.map { p.busy(CGRect(origin: $0, size: z).insetBy(dx: 18, dy: 18)) }
        if busy[0] < 0.015 { return spots[0] }
        return zip(spots, busy.enumerated().map { $0.element + Double($0.offset) * 0.0012 }).min { $0.1 < $1.1 }!.0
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

/// A small grey picture of the window, used only to find empty space. It is never saved or sent.
struct Peek {
    let area: CGRect, w: Int, h: Int, px: [UInt8]
    @MainActor static func look(_ area: CGRect) async -> Peek? {
        #if TESTING
        if let f = ProcessInfo.processInfo.environment["JARVIS_PEEK"], let i = NSImage(contentsOfFile: f)?.cgImage(forProposedRect: nil, context: nil, hints: nil) { return Peek(i, area) }
        #endif
        guard CGPreflightScreenCaptureAccess(), let s = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: area.midX, y: area.midY)) }),
              let id = s.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
              let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), let d = c.displays.first(where: { $0.displayID == id }) else { return nil }
        let g = SCStreamConfiguration(); g.sourceRect = CGRect(x: area.minX - s.frame.minX, y: s.frame.maxY - area.maxY, width: area.width, height: area.height)
        g.width = Int(area.width / 2); g.height = Int(area.height / 2); g.showsCursor = false
        guard let i = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, excludingApplications: c.applications.filter { $0.processID == getpid() }, exceptingWindows: []), configuration: g) else { return nil }
        return Peek(i, area)
    }
    init?(_ i: CGImage, _ area: CGRect) {
        self.area = area; w = Int(area.width / 2); h = Int(area.height / 2); guard w > 8, h > 8 else { return nil }
        var b = [UInt8](repeating: 0, count: w * h); let (w, h) = (w, h)
        let ok = b.withUnsafeMutableBytes { m -> Bool in
            guard let c = CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { return nil }; px = b
    }
    /// The share of points here that sit on an edge, such as text or buttons. Nearly 0 for empty space.
    func busy(_ r: CGRect) -> Double {
        let x0 = max(0, Int((r.minX - area.minX) / 2)), x1 = min(w - 1, Int((r.maxX - area.minX) / 2)), y0 = max(0, Int((area.maxY - r.maxY) / 2)), y1 = min(h - 1, Int((area.maxY - r.minY) / 2))
        guard x1 > x0, y1 > y0 else { return 1 }; var n = 0
        for y in y0..<y1 { for x in x0..<x1 { let p = Int(px[y * w + x]); if abs(p - Int(px[y * w + x + 1])) > 22 || abs(p - Int(px[(y + 1) * w + x])) > 22 { n += 1 } } }
        return Double(n) / Double((x1 - x0) * (y1 - y0))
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
