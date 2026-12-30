import AppKit

/// Keeps eve's windows where the user is. They belong on every desktop and over full-screen apps, but macOS can leave one behind on a single desktop, for example after the lid was closed.
/// Showing it again doesn't help then: eve was on and listening, and nobody could see it. So eve looks, and frees any window that is left behind.
@MainActor final class Roam {
    static let shared = Roam()
    private var missed: [ObjectIdentifier: Int] = [:], tried: [ObjectIdentifier: Int] = [:], freeing: Set<ObjectIdentifier> = [], seen: [NSObjectProtocol] = []
    /// Set while testing.
    var windows: () -> [NSWindow] = { NSApp.windows }, freed: () -> Void = { Log.add("window freed") }
    /// Shown as far as eve knows, meant for every desktop, and not on this one.
    static func lost(shown: Bool, everywhere: Bool, here: Bool) -> Bool { shown && everywhere && !here }
    func begin() {
        let n = NSWorkspace.shared.notificationCenter
        seen = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification].map { n.addObserver(forName: $0, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Roam.shared.soon() } } }
    }
    /// A few looks, close together: after eve is shown, a change of desktop, or waking up.
    func soon() { tried = [:]; for s in [0.15, 0.4, 0.8, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { MainActor.assumeIsolated { self.look() } } } }
    /// Lost twice in a row, it is freed. Once can be a desktop that is still sliding in.
    func look() {
        var now: [ObjectIdentifier: Int] = [:]; let all = windows(); for w in all where w.isVisible && w.isOnActiveSpace { tried[ObjectIdentifier(w)] = nil }
        for w in all where Roam.lost(shown: w.isVisible, everywhere: w.collectionBehavior.contains(.canJoinAllSpaces), here: w.isOnActiveSpace) {
            let k = ObjectIdentifier(w); guard !freeing.contains(k), tried[k] ?? 0 < 3 else { continue }
            let n = (missed[k] ?? 0) + 1; if n >= 2 { free(w) } else { now[k] = n }
        }
        missed = now
    }
    /// macOS only takes the setting afresh if it has been something else for a moment.
    private func free(_ w: NSWindow) {
        let k = ObjectIdentifier(w), all = w.collectionBehavior; freeing.insert(k); tried[k, default: 0] += 1        // on a locked screen nothing helps, so it doesn't go on for ever
        w.collectionBehavior = all.subtracting([.canJoinAllSpaces, .stationary]).union(.moveToActiveSpace)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated {
            w.collectionBehavior = all; self.freeing.remove(k); if w.isVisible { w.orderFrontRegardless() }; self.freed()
        } }
    }
}
