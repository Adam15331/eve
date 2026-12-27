#if TESTING
import AppKit
/// Plays recordings to Eve's ears, and prints only the words she takes for a request. JARVIS_HEAR=files with commas.
enum HearTests {
    static func run(_ files: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        for f in files.split(separator: ",").map(String.init) {
            setenv("JARVIS_WAV", f, 1); let v = Voice(), t0 = Date(); var got: [String] = [], at = 0.0, live = ""
            v.heard = { w, _ in got.append(w); at = Date().timeIntervalSince(t0) }; v.partial = { live = $0 }; v.problem = { got.append("PROBLEM " + $0) }
            v.listen(); while Date().timeIntervalSince(t0) < 11.5 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            v.stop(); v.ears.close(); RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            print(String(format: "HEARD %-14@ %4.1fs", ((f as NSString).lastPathComponent as NSString).deletingPathExtension as NSString, at), got, got.isEmpty && !live.isEmpty ? "(shown: \(live))" : "")
        }
    }
}
#endif
