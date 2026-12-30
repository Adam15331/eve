import AppKit
import ServiceManagement

/// Opens eve again if it ever stops without being asked to. A tiny helper waits on a pipe that eve holds open, so it costs nothing, and hears at once when eve is gone.
/// Eve writes down how it is: shown, hidden, or closing on purpose. Whatever it said last decides what happens.
@MainActor final class Guard {
    static let shared = Guard()
    nonisolated(unsafe) static var lineNow: FileHandle?        // the freeze watcher is on another thread
    private var line: FileHandle? { didSet { Guard.lineNow = line } }
    private var term: DispatchSourceSignal?
    nonisolated static let back = "--back"
    /// $0 is the app, $1 what opens it, $2 how long to wait first, so that one that crashes as it starts isn't opened over and over.
    nonisolated static let wait = #"""
    last=; while read -r w; do last="$w"; done
    case "$last" in again|quiet) ;; *) exit 0 ;; esac
    sleep "$2"
    [ -d "$0" ] && "$1" "$0" --args "--$last" --back
    """#
    nonisolated static func start(app: String, opener: String = "/usr/bin/open", after: Double) -> FileHandle? {
        let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", wait, app, opener, "\(Int(after))"]
        p.standardInput = pipe; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let h = pipe.fileHandleForWriting; _ = fcntl(h.fileDescriptor, F_SETFD, FD_CLOEXEC); _ = fcntl(h.fileDescriptor, F_SETNOSIGPIPE, 1); return h
    }
    nonisolated static func tell(_ h: FileHandle?, _ w: String) { try? h?.write(contentsOf: Data((w + "\n").utf8)) }

    func begin(shown: Bool) {
        #if !TESTING
        let d = UserDefaults.standard, now = Date(); var past = Awake.lately(Awake.past(d.object(forKey: "cameBack")), now)
        if CommandLine.arguments.contains(Guard.back) { past.append(now); d.set(past, forKey: "cameBack"); Log.add("stopped by itself, open again") }
        line = Guard.start(app: Bundle.main.bundlePath, after: max(1, Awake.gap(past.count))); say(shown)
        // Asked to stop from outside, such as by Activity Monitor, it closes properly, and stays closed.
        signal(SIGTERM, SIG_IGN); let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); s.setEventHandler { NSApp.terminate(nil) }; s.resume(); term = s
        #endif
    }
    func say(_ shown: Bool) { Guard.tell(line, shown ? "again" : "quiet") }
    /// Closing on purpose: quitting, an update, or the Mac shutting down.
    func bye() { Guard.tell(line, "bye") }
}

/// Opening when the Mac starts, so that the key works after a restart. Only if someone asks for it. It opens out of sight, with the microphone off.
enum AtStart {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    static func turn(_ yes: Bool) -> Bool { do { if yes { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { Log.add("open at start failed") }; return on == yes }
    /// macOS opened eve just now because the Mac started.
    static var now: Bool { let e = NSAppleEventManager.shared().currentAppleEvent; return e?.eventID == AEEventID(kAEOpenApplication) && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) }
}
