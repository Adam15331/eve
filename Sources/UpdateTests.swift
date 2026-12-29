#if TESTING
import CryptoKit
import Foundation

enum UpdateTests {
    static func run(_ t: (String, Bool) -> Void) {
        let k = Curve25519.Signing.PrivateKey(), pub = k.publicKey.rawRepresentation.base64EncodedString(), h = String(repeating: "a", count: 64)
        func made(_ n: String, _ files: [String], by: Curve25519.Signing.PrivateKey? = nil) -> Data { let b = files.map { "\(h)  \($0)\n" }.joined(); return Data("eve \(n) \(try! (by ?? k).signature(for: Data("eve \(n)\n\(b)".utf8)).base64EncodedString())\n\(b)".utf8) }
        let fine = ["build.sh", "Eve.icns", "Ball.png", "Sources/App.swift"], good = made("7", fine)
        t("a signed release is read", Update.read(good, key: pub)?.number == 7 && Update.read(good, key: pub)?.files.count == 4)
        t("someone else's signature is refused", Update.read(made("7", fine, by: .init()), key: pub) == nil && Update.read(good) == nil)
        let s = String(data: good, encoding: .utf8)!
        for (w, x) in [("a changed file", s.replacingOccurrences(of: "aaaa  build.sh", with: "aaab  build.sh")), ("a changed number", s.replacingOccurrences(of: "eve 7", with: "eve 8")), ("an added file", s + "\(h)  Sources/Bad.swift\n"), ("a missing line", s.components(separatedBy: "\n").dropLast(2).joined(separator: "\n") + "\n"), ("no signature", s.replacingOccurrences(of: #" \S+=\n"#, with: "\n", options: .regularExpression)), ("a web page", "<html>404</html>\n"), ("nothing", "")] { t("refused: \(w)", Update.read(Data(x.utf8), key: pub) == nil) }
        for f in ["../build.sh", "/etc/hosts", "Sources/../../x.swift", "Sources/a/b.swift", "Sources/x.sh", "Sources/x.swift ", ".zshrc", "build.sh"] { t("refused even when signed: \(f)", Update.read(made("7", fine + [f]), key: pub) == nil) }
        for n in ["0", "-1", "07", "+7", "x"] { t("not a release number: \(n)", Update.read(made(n, fine), key: pub) == nil) }
        let now = Date()
        func due(_ wait: Double = 0, busy: Bool = false, saving: Bool = false, game: Bool = false) -> Bool { MainActor.assumeIsolated { Updater.due(next: now.addingTimeInterval(wait), now: now, busy: busy, saving: saving, game: game) } }
        t("looks while the Mac is in use", due()); t("not before a minute is over", !due(5)); t("not in the middle of a job", !due(busy: true)); t("not in Low Power Mode", !due(saving: true)); t("not during a game", !due(game: true))
        func calm(_ o: Bool, _ b: Bool, _ s: Double, _ q: Double = 999) -> Bool { MainActor.assumeIsolated { Updater.calm(open: o, busy: b, still: s, quiet: q) } }
        t("out of sight it changes over at once", calm(false, false, 0)); t("open, it waits for a pause", !calm(true, false, 5) && calm(true, false, 30)); t("not while someone talks or has typed something", !calm(true, false, 30, 3)); t("never in a job", !calm(false, true, 9999) && !calm(true, true, 9999))
        let sha = String(repeating: "0a", count: 20), said = "001e# service=git-upload-pack\n0000015b\(sha) HEAD\0multi_ack\n003d\(sha) refs/heads/main\n0000"
        t("the newest change is read", Update.change(Data(said.utf8)) == sha); t("anything else isn't", Update.change(Data("<html>".utf8)) == nil && Update.change(Data(said.replacingOccurrences(of: "0a0a", with: "../x").utf8)) == nil && Update.change(Data("003d\(sha) refs/heads/other\n".utf8)) == nil)
        #if !SHARED
        t("a private copy never updates itself", !Update.able)
        #endif
    }
    /// The whole way with a stand-in: download, check, build, change over. UPD=folder with page, files, app, opener.
    static func trip() {
        let e = ProcessInfo.processInfo.environment, d = URL(fileURLWithPath: e["UPD"]!), app = d.appendingPathComponent("Applications/eve.app"), done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            do {
                let r = try await Update.newest("file://" + d.path + "/RELEASE"); print("release", r.number)
                let new = try await Update.build(r, files: "file://" + d.path + "/eve.tgz", app: app, room: d.appendingPathComponent("room"), env: ["EVE_KEYS": e["EVE_KEYS"]!]); print("built")
                if e["ONLYBUILD"] != nil { return }
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["1"]; try p.run(); DispatchQueue.global().async { p.waitUntilExit() }
                print("handed over", Update.handOver(new, app, number: r.number, quiet: true, opener: d.appendingPathComponent("opener").path, pid: p.processIdentifier)); p.waitUntilExit()
            } catch { print("stopped:", (error as? Update.Fail).map { "\($0.why.suffix(120)) bad=\($0.bad)" } ?? "\(error)") }
        }
        done.wait()
    }
}
#endif
