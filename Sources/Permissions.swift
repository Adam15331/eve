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
        d.set(v, forKey: "version")
        #endif
    }
    /// A switch that is on but does nothing belongs to another build. Taking it out of the list lets macOS ask afresh.
    static func clear(_ what: String) {
        #if !TESTING
        _ = Tools.output("/usr/bin/tccutil", ["reset", what, app])
        #endif
    }
    static func openPane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)")!) }
    static func reopen() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; open \"$0\"", Bundle.main.bundlePath]; try? p.run(); NSApp.terminate(nil)
    }
}
