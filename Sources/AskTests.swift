#if ASKS
import AppKit

/// Uses the running app from outside: each line put in `ask` is typed into eve, and everything it shows is written to `said`.
/// Only in builds made with -D ASKS, never in the real one, and only in the folder named when starting one.
enum AskTests {
    private static var file: URL?, began = Date()
    static func put(_ s: String) { guard let f = file, let h = try? FileHandle(forWritingTo: f) else { return }; h.seekToEndOfFile(); h.write(Data((String(format: "%6.1f ", Date().timeIntervalSince(began)) + s.replacingOccurrences(of: "\n", with: " / ") + "\n").utf8)); try? h.close() }
    static func follow(_ d: AppDelegate, _ dir: URL) {
        let ask = dir.appendingPathComponent("ask"), said = dir.appendingPathComponent("said"); var last = "", was = false; file = said
        FileManager.default.createFile(atPath: said.path, contents: nil)
        put("ready, may click: \(AXIsProcessTrusted()), may see: \(CGPreflightScreenCaptureAccess())")
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let m = d.m
            if let t = try? String(contentsOf: ask, encoding: .utf8) {
                try? FileManager.default.removeItem(at: ask); let x = t.trimmingCharacters(in: .whitespacesAndNewlines); began = Date(); put("> " + x)
                if x.hasPrefix("#hear ") { m.voice.heard(String(x.dropFirst(6)), ""); return }; if x.hasPrefix("#offline ") { Net.offline = x.hasSuffix("on"); return }; if x.hasPrefix("#stage ") { Stage.on = x.hasSuffix("on"); return }
                switch x { case "#yes": m.decide(true); case "#no": m.decide(false); case "#hide": d.hide(); case "#show": d.show(); case "#new": m.fresh(); case "#button": m.noteButton?.go(); case "#quit": NSApp.terminate(nil); case "#elsewhere": Screen.lastUserInput = Date(); Model.front("com.apple.calculator"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Screen.lastUserInput = Date() }; default: m.submit(x) }
            }
            let now = "\(m.busy ? "busy" : "idle") | step: \(m.step) | question: \(m.question ?? "-") | card: \(m.card?.text ?? "-") | hint: \(m.hint ?? "-") | note: \(m.note ?? "-")"
            if now != last { last = now; put(now) }; if was, !m.busy { put("finished") }; was = m.busy
        }
    }
}
#endif
