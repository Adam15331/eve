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
        let now = Date(), old = now.addingTimeInterval(-7 * 3600)
        func due(_ l: Date, _ st: Double = 300, open: Bool = false, busy: Bool = false, saving: Bool = false) -> Bool { MainActor.assumeIsolated { Updater.due(looked: l, now: now, still: st, open: open, busy: busy, saving: saving) } }
        t("looks when nobody is at the Mac", due(old)); t("not while they use the Mac", !due(old, 5)); t("not while eve is open or busy", !due(old, open: true) && !due(old, busy: true)); t("not in Low Power Mode", !due(old, saving: true)); t("not again within six hours", !due(now.addingTimeInterval(-3600)))
        func calm(_ o: Bool, _ b: Bool, _ s: Double) -> Bool { MainActor.assumeIsolated { Updater.calm(open: o, busy: b, still: s) } }
        t("changes over only when out of use", calm(false, false, 0) && !calm(true, false, 60) && calm(true, false, 700) && !calm(false, true, 9999))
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
