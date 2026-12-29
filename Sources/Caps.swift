import AppKit
import Carbon

/// Two taps on Caps Lock turn eve on, and off again. The second tap puts Caps Lock back as it was.
/// Only the state of the Caps Lock light is looked at, never what is typed, so this needs no permission.
struct TwoTaps {
    private var was: Bool?, first: Double?
    /// `now` in seconds, `typed` seconds since any other key went down. True on the second tap.
    mutating func see(_ on: Bool, now: Double, typed: Double) -> Bool {
        guard let w = was else { was = on; return false }
        guard on != w else { return false }
        was = on
        // A letter in between is somebody writing a capital.
        if let f = first, now - f < 1.2, typed > now - f { first = nil; return true }
        // Caps Lock hit by accident comes in the middle of typing.
        first = typed > 0.35 ? now : nil; return false
    }
    mutating func forget() { was = nil; first = nil }
}

/// The same two taps where Caps Lock changes the language: away and straight back.
struct TwoSwitches {
    private var now = "", left: (from: String, at: Double)?
    init(_ s: String) { now = s }
    mutating func see(_ s: String, now t: Double, typed: Double, other: Bool) -> Bool {
        guard s != now else { return false }
        let from = now; now = s
        if other { left = nil; return false }
        if let l = left, l.from == s, t - l.at < 1.2, typed > t - l.at { left = nil; return true }
        left = typed > 0.35 ? (from, t) : nil; return false
    }
}

@MainActor final class CapsKey {
    static let shared = CapsKey()
    private var light = TwoTaps(), speech = TwoSwitches(CapsKey.source), clock: DispatchSourceTimer?, awake: NSObjectProtocol?, moved = Date.distantPast, act: () -> Void = {}
    static var typed: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }
    private static var source: String { TISCopyCurrentKeyboardInputSource().flatMap { TISGetInputSourceProperty($0.takeRetainedValue(), kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } } ?? "" }

    func begin(_ f: @escaping () -> Void) {
        act = f
        // Out of sight, eve would be slowed down so far that taps were missed. The Mac can still go to sleep.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Double-tapping Caps Lock opens eve")
        let c = DispatchSource.makeTimerSource(queue: .main); c.schedule(deadline: .now(), repeating: 0.07, leeway: .milliseconds(15)); c.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look() } }; c.resume(); clock = c
        let n = NSWorkspace.shared.notificationCenter
        n.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.moved = Date() } }
        n.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.light.forget() } }
        // With two languages, one tap can change the language and leave the light alone. Then it is two changes, there and back.
        DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.spoke() } }
    }
    private func look() { if light.see(CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift), now: ProcessInfo.processInfo.systemUptime, typed: Self.typed) { act() } }
    private func spoke() {
        // Changing apps, clicking the menu or another shortcut can change the language too.
        let other = Date().timeIntervalSince(moved) < 1 || !CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]) || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < 1
        if speech.see(Self.source, now: ProcessInfo.processInfo.systemUptime, typed: Self.typed, other: other) { light.forget(); act() }
    }
}
