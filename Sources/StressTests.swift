#if TESTING
import AppKit
import SwiftUI
/// The real app with its real windows open and changing, while a job keeps looking at what is under the pointer and moving them out of the way.
/// JARVIS_STRESS=20 is how many seconds. It ends by saying how often it looked and the longest eve was held up, or that it froze.
enum StressTests {
    static func run(_ d: AppDelegate, _ secs: Double) {
        let pace = ProcessInfo.processInfo.environment["JARVIS_PACE"].flatMap(Double.init) ?? 0.03
        Screen.practice = false; let m = d.m; var beat = ProcessInfo.processInfo.systemUptime, worst = 0.0, looks = 0, own = 0, ducks = 0, n = 0, step = "start"
        let extra = QuietPanel(contentRect: .init(x: 300, y: 300, width: 340, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); extra.level = .statusBar
        extra.contentView = NSHostingView(rootView: Bar(m: m) {}.frame(width: 340, height: 200)); extra.orderFrontRegardless()
        Timer.scheduledTimer(withTimeInterval: pace, repeats: true) { _ in
            let now = ProcessInfo.processInfo.systemUptime; worst = max(worst, now - beat); beat = now; n += 1
            if n % 9 == 0 { m.tell("Note number \(n) " + String(repeating: "word ", count: n % 13), stay: true, button: n % 2 == 0 ? .init(name: "Press \(n)") {} : nil, detail: n % 3 == 0 ? "More about it" : nil) }
            withAnimation(.easeOut(duration: 0.1)) { m.objectWillChange.send() }
            if n % 3 == 0 { extra.setContentSize(.init(width: 300 + n % 60, height: 180 + n % 30)); extra.contentView?.layoutSubtreeIfNeeded(); extra.displayIfNeeded() }
            if n % 31 == 0 { m.busy.toggle(); m.hint = "Step \(n)" }; if n % 23 == 0 { m.clearNote() }; if n % 50 == 0 { extra.orderOut(nil); extra.orderFrontRegardless() }
        }
        let H = NSScreen.screens[0].frame.maxY
        for k in 0..<6 { Thread.detachNewThread {
            var seen: [CGRect] = []
            while true {
                if k == 0 || looks % 20 == 0 || seen.isEmpty { step = "asking where eve's windows are"; seen = m.tools.ownFrames() }; guard let r = seen.randomElement() else { usleep(2000); continue }
                let p = CGPoint(x: .random(in: r.minX...r.maxX), y: .random(in: r.minY...r.maxY))
                step = "looking under the pointer"; if let e = try? AX.at(p) { if AX.pid(e) == getpid() { own += 1 }; step = "reading it"; _ = AX.facts(e); _ = AX.kids(e) }
                _ = try? m.tools.screen.under(p); looks += 1
                if k == 0, looks % 60 == 0 { step = "moving aside"; m.tools.duck(true); _ = try? AX.at(p); m.tools.duck(false); ducks += 1 }
            }
        } }
        Thread.detachNewThread {
            let end = Date().addingTimeInterval(secs); var told = false
            while Date() < end { usleep(100_000); let held = ProcessInfo.processInfo.systemUptime - beat; if held > 6 { print("FROZE after \(looks) looks, \(own) at eve itself, while \(step)"); fflush(stdout)
                let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/bin/sample"); t.arguments = ["\(getpid())", "1", "-file", NSTemporaryDirectory() + "eve-froze.txt"]; t.standardOutput = FileHandle.nullDevice; t.standardError = FileHandle.nullDevice; try? t.run(); t.waitUntilExit(); _exit(3) } }
            print(String(format: "no freeze: %d looks, %d at eve itself, %d times aside, longest hold-up %.2f s", looks, own, ducks, worst)); fflush(stdout); _exit(0)
        }
        _ = H
    }
}
#endif
