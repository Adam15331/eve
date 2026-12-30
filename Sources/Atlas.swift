import Foundation

/// What Eve has seen behind each button, app by app, so that Claude can plan through screens that aren't up yet.
/// Kept only while Eve is running and never written down. Chats, mail and web pages are left out.
final class Atlas {
    static let shared = Atlas()
    private let lock = NSLock(); private var apps: [String: [(button: String, shows: [String], at: Date)]] = [:]
    static let most = 40
    private static let kinds: Set<String> = ["AXButton", "AXLink", "AXTab", "AXRadioButton", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXSwitch", "AXTextField", "AXSearchField", "AXCell", "AXRow"]
    static func covers(_ bundle: String) -> Bool { !bundle.isEmpty && !Safety.isBrowser(bundle) && !Safety.messaging.contains(bundle) && !Safety.offLimits.contains(bundle) && !Shell.covers(bundle) && !bundle.lowercased().contains("mail") }
    private static func fit(_ s: String) -> Bool { (2...32).contains(s.count) && !s.contains(where: \.isNewline) && !Safety.hasCardNumber(s) && s.filter(\.isNumber).count < 4 }
    /// A click brought up something new.
    func learn(_ clicked: Item, _ before: Look, _ after: Look) {
        guard before.pid == after.pid, before.bundle == after.bundle, Atlas.covers(after.bundle), after.problem == nil, !after.loading, Atlas.fit(clicked.label), !after.items.contains(where: { $0.el.map(AX.isSecure) ?? false }) else { return }
        let old = Set(before.items.map(\.label)); var shows: [String] = []
        for i in after.items where Atlas.kinds.contains(i.role) && !i.frill && Atlas.fit(i.label) && !old.contains(i.label) && !shows.contains(i.label) { shows.append(i.label); if shows.count == 10 { break } }
        guard !shows.isEmpty else { return }
        lock.withLock {
            var a = apps[after.bundle] ?? []; a.removeAll { $0.button == clicked.label }; a.append((clicked.label, shows, Date())); apps[after.bundle] = Array(a.suffix(Atlas.most)) }
    }
    /// The ways on from this screen, nearest first. Nil if nothing is known.
    func ways(_ l: Look) -> String? {
        guard let a = lock.withLock({ apps[l.bundle] }) else { return nil }
        let here = Set(l.items.filter(\.active).map(\.label)); var front = here, told = Set<String>(), lines: [String] = [], size = 0
        for _ in 0..<4 {
            var next = Set<String>()
            for w in a.reversed() where front.contains(w.button) && told.insert(w.button).inserted {
                let new = w.shows.filter { !here.contains($0) }; if new.isEmpty { continue }
                let s = "\"\(w.button)\" leads to: " + new.joined(separator: " | "); size += s.count; if size > 1000 { return lines.isEmpty ? nil : lines.joined(separator: "\n") }
                lines.append(s); next.formUnion(new)
            }
            front = next
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
    #if TESTING
    func fits(_ s: String) -> Bool { Atlas.fit(s) }
    #endif
    func wipe() { lock.withLock { apps = [:] } }
}
