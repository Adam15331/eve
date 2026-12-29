#if TESTING
import AppKit
import AVFoundation

/// Teaching and video, the way people really use them: odd names, two jobs of one name, short last clips, times that make no sense. Small clips, made here.
enum ExtrasTests {
    /// JARVIS_ONLY=extras
    static func run(_ t: @escaping (String, Bool) -> Void) { teaching(t); films(t) }

    private static func teaching(_ t: (String, Bool) -> Void) {
        // Boxes that hold a secret, and ones that don't.
        for (l, s) in [("CVV2", "123"), ("CVC2", "123"), ("Exp. date", "12/27"), ("Card security", "123"), ("Passwd", "hunter2"), ("new_password", "hunter2"), ("Password1", "hunter2"), ("Passwort", "hunter2"), ("Contraseña", "hunter2"), ("Mot de passe", "hunter2"), ("كلمة المرور", "hunter2"), ("Security question", "rosebud"), ("Mother's maiden name", "rosebud")] { t("extras secret: \(l)", Secret.why(s, label: l, bundle: "com.google.Chrome") != nil) }
        for (l, s) in [("Search", "cats"), ("Name", "Sam"), ("Passenger name", "Sam"), ("Subject", "Expected dates"), ("Compass heading", "north"), ("Expenses", "lunch")] { t("extras not secret: \(l)", Secret.why(s, label: l, bundle: "com.google.Chrome") == nil) }
        // Names people really give.
        let k = Taught(URL(fileURLWithPath: NSTemporaryDirectory() + "eve-extras-\(getpid()).json")); defer { k.wipe() }
        for n in ["job 1", "job 2", "task A", "🎉 party"] { t("extras name: \(n)", Teach.tidy(n) == n && Teach.end("done, call it \(n)")?.name == n); k.keep(.init(name: n, steps: [])) }
        for n in ["job 1", "job 2", "task A", "🎉 party"] { t("extras found: \(n)", k.asked("do \(n)") { false }?.name == n) }; t("extras no job 3", k.asked("do job 3") { false } == nil && k.names.count == 4)
        t("extras done with a name that can't be", Teach.end("done, call it 🎉")?.over == true && Teach.end("done, call it 🎉")?.name == nil && Teach.end("call it that") == nil)

        // The whole way, with nothing to think with.
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], practice = Screen.practice; setenv("JARVIS_CLAUDE", "/usr/bin/false", 1); Screen.practice = true
        defer { Screen.practice = practice; Taught.shared.wipe(); if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") } }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        let m = Model(); wait(0.4); m.needSignIn = false; m.clearNote(); Taught.shared.wipe(); m.tools.screen.live.fakeMoved = { nil }
        func show(_ b: String) { m.teach.begin(nil); m.teach.eyes?.lesson.click(.init(label: b, role: "AXButton", bundle: "some.app")); m.clearNote(); m.teach.finish(); wait(1) { m.note != nil } }
        guard Screen.trusted else { t("extras teaching needs a pretend screen", false); return }
        show("One"); t("extras an odd name is asked about again: \(m.note ?? "-")", m.teach.take("call it 🎉") && m.note?.contains("can't use") == true); t("extras then a good one", m.teach.take("call it job 1") && Taught.shared.names == ["job 1"])
        show("Two"); _ = m.teach.take("call it morning"); t("extras a new job says nothing of an old one", m.note?.contains("replaces") == false)
        _ = m.teach.take("call it job 1"); t("extras a new name never wipes another job: \(Taught.shared.names)", Set(Taught.shared.names) == ["job 1", "morning"] && Taught.shared.exact("job 1")?.steps.last?.label == "One")
        show("Three"); _ = m.teach.take("call it morning"); t("extras same name says so: \(m.note ?? "-")", m.note?.contains("replaces") == true && Taught.shared.names.count == 2); m.clearNote()
    }

    private static func films(_ t: @escaping (String, Bool) -> Void) {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            let home = Native.home, d = NSTemporaryDirectory() + "eve-extras-\(getpid())", dir = d + "/Clips"; Native.home = d; Reel.other = URL(fileURLWithPath: d + "/reel.json"); defer { Native.home = home; Reel.other = nil; try? FileManager.default.removeItem(atPath: d) }
            let k = Tools(); k.begin()
            func go(_ files: [String], _ e: [[String: Any]], name: String? = nil) async -> (String, Cut, String)? { var a: [String: Any] = ["files": files, "edits": e]; if let name { a["name"] = name }; guard let s = try? await k.video(a), let p = Reel.load().all.last, let c = p.past.last else { return nil }; return (s, c, p.files.last ?? "") }
            do {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true); let A = dir + "/a.mp4", T = dir + "/tall.mp4", E = dir + "/🎉.mp4", L = dir + "/" + String(repeating: "n", count: 248) + ".mp4"
                try await VideoTests.film(URL(fileURLWithPath: A), 4, (0.8, 0.5, 0.3), loud: [(0, 4)]); for x in [E, L] { try FileManager.default.copyItem(atPath: A, toPath: x) }; let same = try Data(contentsOf: URL(fileURLWithPath: A))
                // A time that can't be read is never taken as the start.
                for (a, b) in [("2s", 3), ("inf", 3), ("nan", 3), (1, "soon")] as [(Any, Any)] { let r = await go([A], [["op": "cut", "from": a, "to": b]]); t("extras time \(a) to \(b)", r == nil) }
                var r = await go([A], [["op": "cut", "from": 3, "to": 99]]); t("extras a cut past the end", r.map { abs($0.1.length - 3) < 0.05 } == true)
                r = await go([A], [["op": "title", "text": "x", "from": 2, "to": 4], ["op": "speed", "by": 2]]); t("extras titles follow the speed \(r?.1.titles ?? [])", r?.1.titles.first.map { abs($0.from - 1) < 0.05 && abs($0.to - 2) < 0.05 } == true)
                r = await go([A], [["op": "title", "text": "x", "from": 0, "to": 1], ["op": "title", "text": "y", "from": 1, "to": 2], ["op": "shorten", "seconds": 2]]); t("extras titles live through shorten \(r?.1.titles ?? []) \(r?.0 ?? "")", r.map { $0.1.titles.first?.text == "x" && $0.1.titles.allSatisfy { $0.to <= 2.05 } && ($0.1.titles.count == 1 || $0.1.titles[1].from >= $0.1.titles[0].to - 0.01) } == true)
                r = await go(["🎉"], [["op": "keep", "from": 0, "to": 1]]); t("extras a name that is only an emoji", r?.1.pieces.first?.file.hasSuffix("🎉.mp4") == true)
                r = await go([L], [["op": "keep", "from": 0, "to": 1]]); t("extras a very long file name", r != nil); r = await go([A], [["op": "keep", "from": 0, "to": 1]], name: String(repeating: "long 🎬 ", count: 60) + "\n x"); t("extras a very long new name", r.map { !$0.2.contains("\n") } == true)
                r = await go([A], [["op": "keep", "from": 0, "to": 1]], name: "a"); t("extras a name already taken", r?.2.hasSuffix("/a 2.mp4") == true)
                // A tall clip after a wide one keeps the person in it. The picture is one of the Mac's own.
                let face = "/System/Library/PrivateFrameworks/HealthDaemon.framework/Versions/A/Resources/LaniMartinez.png"
                if let i = NSImage(contentsOfFile: face)?.cgImage(forProposedRect: nil, context: nil, hints: nil) { try await still(URL(fileURLWithPath: T), i); r = await go([A, T], []); let p = r.map { Cut.Piece(file: $0.2, from: 4.2, to: 5.8) }; var seen: Double?; if let p { seen = await Cut.faces(p) }; t("extras the face stays in", seen != nil) }
                // Fades over a short last piece used to stop the whole app.
                r = await go([A, E], [["op": "cut", "from": 4.2, "to": 8], ["op": "fade"]]); t("extras fade over a short last piece", r != nil)
                if let r { let l = try await Cut.levels(r.2); t("extras the sound fades \(l.suffix(3))", l.count > 150 && l[100] > -25 && l[l.count - 3] < l[100] - 6) }
                t("extras the original is untouched", try Data(contentsOf: URL(fileURLWithPath: A)) == same)
            } catch { t("extras films: \(error.localizedDescription)", false) }
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }
    /// Two seconds of grey, 360 by 640, with a picture near the top.
    private static func still(_ u: URL, _ i: CGImage) async throws {
        let w = try AVAssetWriter(outputURL: u, fileType: .mp4), v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 360, AVVideoHeightKey: 640]), ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 360, kCVPixelBufferHeightKey as String: 640])
        w.add(v); w.startWriting(); w.startSession(atSourceTime: .zero)
        for f in 0..<50 {
            while !v.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &b); CVPixelBufferLockBaseAddress(b!, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(b!), width: 360, height: 640, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b!), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.setFillColor(gray: 0.5, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 360, height: 640)); c.draw(i, in: CGRect(x: 80, y: 440, width: 200, height: 200)); CVPixelBufferUnlockBaseAddress(b!, []); ad.append(b!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 25))
        }
        v.markAsFinished(); await w.finishWriting(); if w.status != .completed { throw Fail("still \(w.error?.localizedDescription ?? "")") }
    }
}
#endif
