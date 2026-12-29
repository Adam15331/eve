import AppKit

/// The names of the front app's menu commands, kept ready so that saying one runs it without asking Claude.
final class MenuBook: @unchecked Sendable {
    static let shared = MenuBook()
    private let lock = NSLock(), queue = DispatchQueue(label: "menubook", qos: .userInitiated)
    private var app = "", all: [Native.Entry] = [], at = Date.distantPast, busy = false

    /// Reads the menus again if they are old or belong to another app. Never waits.
    func refresh() {
        guard Screen.trusted, let a = NSWorkspace.shared.frontmostApplication, let id = a.bundleIdentifier, a.processIdentifier != getpid(), !Safety.offLimits.contains(id) else { return }
        guard lock.withLock({ let go = !busy && (app != id || Date().timeIntervalSince(at) > 15); if go { busy = true }; return go }) else { return }
        queue.async {
            let m = Native.menus(AXUIElementCreateApplication(a.processIdentifier), only: nil, skip: Self.lists)
            self.lock.withLock { self.app = id; self.all = m; self.at = Date(); self.busy = false }
        }
    }
    func set(_ id: String, _ m: [Native.Entry]) { lock.withLock { app = id; all = m; at = Date() } }
    func find(_ s: String, front: String) -> Native.Entry? { let m = lock.withLock { app == front ? all : [] }; return m.isEmpty ? nil : Self.match(s, m) }

    /// These hold the user's own pages, files and windows, whose names could be anything.
    static let lists: Set<String> = ["history", "bookmarks", "favorites", "favourites", "window", "profiles", "people", "help", "open recent", "recent items", "services", "share"]
    /// Losing, sending or paying for something, or leaving: Claude weighs those.
    private static let weighty = try! NSRegularExpression(pattern: #"\b(?:delete|trash|bin|empty|remove|erase|clear|discard|revert|quit|exit|close|send|share|post|publish|log|sign|reset|restart|shut|buy|order|pay|subscribe|install|update|uninstall|eject|format|cut|paste|merge|leave|end|block|report|force|unsubscribe|archive|junk|spam|reply|forward|call|password|passwords|permissions?|allow)\b"#)
    /// Said on their own these mean many things, or belong to what is on the page.
    private static let vague: Set<String> = ["left", "right", "top", "bottom", "center", "centre", "middle", "none", "other", "custom", "default", "automatic", "more", "less", "yes", "no", "ok", "all", "new", "open", "help", "about", "search", "back", "forward", "home", "next", "previous", "up", "down", "stop", "start", "go", "show", "hide", "view", "edit", "file", "text", "image", "music", "settings", "preferences", "general", "on", "off", "do it", "enter", "select", "move", "insert", "tools", "small", "large", "medium", "big", "black", "white", "red", "blue", "green", "print"]
    /// Commands ending in … open a window to fill in. Only for these is the open window all that was asked.
    private static let windows: Set<String> = ["find", "find and replace", "replace", "word count", "spelling and grammar", "go to folder", "page setup", "customize toolbar", "customise toolbar"]
    private static let verb = try! NSRegularExpression(pattern: #"^(?:(?:choose|pick|use|select|click|press|hit|do)(?: on)? |make (?:it|this|that|the text) |(?:turn|switch) (?:it|this|that) (?:into |to )?)(?:the )?"#)
    private static let tail = try! NSRegularExpression(pattern: #" (?:it|this|that|them|these|those|here|in here|(?:the|this|my) (?:document|doc|file|page|window|tab|text|selection|slide|layer|image|picture|photo|project|note|folder|song|track|app)|(?:in|from) the (?:[a-z]+ )?menu|command|option)$"#)

    static func match(_ s: String, _ all: [Native.Entry]) -> Native.Entry? {
        // "Press 5" is a key or a button. A menu line that is only a number needs the rest of its name said.
        let all = all.filter { $0.title.filter(\.isLetter).count > 1 }
        let said = Native.plain(Direct.trim(s)); guard !said.isEmpty, said.count < 50, said.split(separator: " ").count <= 7 else { return nil }
        func cut(_ r: NSRegularExpression, _ t: String) -> String { r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "").trimmingCharacters(in: .whitespaces) }
        let v = cut(verb, said); var ways = [said]; for w in [v, cut(tail, said), cut(tail, v)] where !w.isEmpty && !ways.contains(w) { ways.append(w) }
        for w in ways {
            guard !vague.contains(w), weighty.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) == nil else { return nil }
            let h = all.filter { squash(Native.plain($0.title)) == squash(w) && !$0.path.contains { lists.contains(Native.plain($0)) } }
            if h.isEmpty { continue }
            guard h.count == 1, let e = h.first, e.enabled else { return nil }
            if e.title.hasSuffix("…") || e.title.hasSuffix("..."), !windows.contains(w) { return nil }
            return e
        }
        return nil
    }
    /// "Export as a PDF" and "Export as PDF" are the same.
    private static func squash(_ s: String) -> String { s.split(separator: " ").filter { !["a", "an", "the"].contains($0) }.joined() }
}
