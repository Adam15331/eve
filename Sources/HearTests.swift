#if TESTING
import AppKit
/// Plays recordings to Eve's ears, and prints only the words she takes for a request. JARVIS_HEAR=files with commas.
enum HearTests {
    static func run(_ files: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        for f in files.split(separator: ",").map(String.init) {
            if f.hasSuffix("mic.wav") { unsetenv("JARVIS_WAV") } else { setenv("JARVIS_WAV", f, 1) }        // the real microphone
            let v = Voice(); var t0 = Date(); var got: [String] = [], at = 0.0, live = "", begun: [String] = [], how: [String] = []; let long = ProcessInfo.processInfo.environment["JARVIS_LONG"] != nil
            v.soon = { w, _ in begun.append(w); how.append(String(format: "start %.2f", v.hushed)) }; v.goesOn = { begun.append(""); how.append("went on") }
            v.heard = { w, _ in let b = begun.last ?? ""; how.append(String(format: "over %.2f", v.hushed)); how.append(b.isEmpty ? "none" : Ahead.same(b, w) ? "same" : "differs: " + b); got.append(w); at = Date().timeIntervalSince(t0) }; v.partial = { live = $0 }; v.problem = { got.append("PROBLEM " + $0) }
            if long { v.ears.warm(); RunLoop.main.run(until: Date().addingTimeInterval(4)); t0 = Date() }
            v.instant = { Model.quick($0)?.whole == true }; v.song = Songs.named; v.ready = { _ in how.append(String(format: "ready %.2f", v.hushed)) }; v.listen(); while Date().timeIntervalSince(t0) < (long ? 8 : 11.5) { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            v.stop(); v.ears.close(); RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            print(String(format: "HEARD %-14@ %4.1fs", ((f as NSString).lastPathComponent as NSString).deletingPathExtension as NSString, at), got, got.isEmpty && !live.isEmpty ? "(shown: \(live))" : "", long ? how.joined(separator: ", ") : "")
        }
    }
}
#endif
