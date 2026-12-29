import AppKit
import Security
import AVFoundation

/// macOS ties each permission to one exact version of an app. After an update the old switch still looks on, but does nothing.
enum Permissions {
    static let app = "local.eve.app"
    /// Who macOS thinks this app is. The same after every update, as long as it is signed with Eve's own key.
    static func version() -> String {
        var me: SecCode?, st: SecStaticCode?, r: SecRequirement?, t: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &st) == errSecSuccess, let st, SecCodeCopyDesignatedRequirement(st, [], &r) == errSecSuccess, let r, SecRequirementCopyString(r, [], &t) == errSecSuccess else { return "" }
        return t as String? ?? ""
    }
    /// Removes only Eve's own switches, and only ones left over from an older version.
    static func clearOld() {
        #if !TESTING
        let v = version(), d = UserDefaults.standard; guard !v.isEmpty, d.string(forKey: "version") != v else { return }
        if !AXIsProcessTrusted() { _ = Tools.output("/usr/bin/tccutil", ["reset", "Accessibility", app]) }
        if !CGPreflightScreenCaptureAccess() { _ = Tools.output("/usr/bin/tccutil", ["reset", "ScreenCapture", app]) }
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { _ = Tools.output("/usr/bin/tccutil", ["reset", "Microphone", app]) }
        // To macOS this is a new app, so each may be asked for once more.
        for k in key.values { d.removeObject(forKey: k) }
        d.set(v, forKey: "version")
        #endif
    }
    /// A switch that is on but does nothing belongs to another build. Taking it out of the list lets macOS ask afresh.
    static func clear(_ what: String) {
        #if !TESTING
        _ = Tools.output("/usr/bin/tccutil", ["reset", what, app])
        #endif
    }
    #if TESTING
    static let store = UserDefaults(suiteName: "eve-practice")!        // never the user's own settings
    #else
    static let store = UserDefaults.standard
    #endif
    private static let lock = NSLock(), key = [Model.Need.control: "askedControl", .sight: "askedSight"]
    private static var _seen = false, looking = false
    static func asked(_ n: Model.Need) -> Bool { store.bool(forKey: key[n]!) }
    static func askedNow(_ n: Model.Need) { store.set(true, forKey: key[n]!) }
    /// Switched on in System Settings, though this eve was opened too early to be told.
    static var seen: Bool { lock.withLock { _seen } }
    /// Asks macOS afresh, through a second eve that opens for a moment and shows nothing. It only looks and never asks the user.
    static func sees() -> Bool {
        #if TESTING
        let yes = pretendSees
        #else
        let yes = Tools.output(Bundle.main.executablePath ?? "", ["--sees"]).contains("sees")
        #endif
        lock.withLock { _seen = yes }; return yes
    }
    static func look(_ yes: @escaping () -> Void) {
        guard lock.withLock({ let l = looking; looking = true; return !l }) else { return }
        DispatchQueue.global(qos: .utility).async { let y = sees(); lock.withLock { looking = false }; if y { DispatchQueue.main.async(execute: yes) } }
    }
    /// Once in a while at most, so it can never go round and round.
    static var mayReopen: Bool { let d = store, last = d.object(forKey: "reopenedToSee") as? Date ?? .distantPast; guard Date().timeIntervalSince(last) > 120 else { return false }; d.set(Date(), forKey: "reopenedToSee"); return true }
    #if TESTING
    static var pretendSees = false, reopened = 0
    #endif
    static func openPane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)")!) }
    static func reopen() {
        #if TESTING
        reopened += 1; return
        #else
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; open \"$0\"", Bundle.main.bundlePath]; try? p.run(); NSApp.terminate(nil)
        #endif
    }
}
