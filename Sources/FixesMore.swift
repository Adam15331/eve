#if TESTING
import AppKit
import AVFoundation

/// The last small fixes of 30 December 2026: captions and muted parts, exporting as a PDF, "copy that", and colours of one part only. JARVIS_BUG=1 for one of them.
enum FixesMore {
    /// A film with real speech in it, made by the Mac's own voice into a file: nothing is played. Every entry of `tracks` is a sound track of its own.
    static func talk(_ p: String, _ tracks: [(String, Double)], secs: Double) async throws {
        let v = p + ".film.mp4"; try await VideoTests.film(URL(fileURLWithPath: v), secs, (0.4, 0.5, 0.6), loud: nil); var gone = [v]; defer { for f in gone { try? FileManager.default.removeItem(atPath: f) } }
        let c = AVMutableComposition(), a = AVURLAsset(url: URL(fileURLWithPath: v)), sv = try await a.loadTracks(withMediaType: .video)[0], all = CMTimeRange(start: .zero, duration: CMTime(seconds: secs, preferredTimescale: 600)); var hold = [a]
        try c.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(all, of: sv, at: .zero)
        for (i, (words, at)) in tracks.enumerated() {
            let f = p + ".\(i).wav"; gone.append(f); _ = Tools.output("/usr/bin/say", ["-v", "Samantha", "-r", "150", "-o", f, "--data-format=LEI16@44100", words]); let s = AVURLAsset(url: URL(fileURLWithPath: f)); hold.append(s)
            guard let sa = try await s.loadTracks(withMediaType: .audio).first else { throw Fail("no speech") }; let r = try await sa.load(.timeRange), start = CMTime(seconds: at, preferredTimescale: 44100)
            try c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(CMTimeRange(start: .zero, duration: min(r.duration, all.duration - start)), of: sa, at: start)
        }
        try? FileManager.default.removeItem(atPath: p); guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetPassthrough) else { throw Fail("no film") }; try await e.export(to: URL(fileURLWithPath: p), as: .mov); withExtendedLifetime(hold) {}
    }
    static func run(_ t: (String, Bool) -> Void) { withoutActuallyEscaping(t) { all($0) } }
    private static func all(_ t: @escaping (String, Bool) -> Void) {
        let only = ProcessInfo.processInfo.environment["JARVIS_BUG"]; func on(_ n: String) -> Bool { only == nil || only == n }
        if on("2") { menus(t) }; if on("3") { copies(t) }; guard on("1") || on("4") else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            let home = Native.home, d = NSTemporaryDirectory() + "eve-fixes-more-\(getpid())"; Native.home = d; defer { Native.home = home; try? FileManager.default.removeItem(atPath: d) }
            do { try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); if on("4") { try await colours(d, t) }; if on("1") { try await captions(d, t) } } catch { t("fixes-more: \(error.localizedDescription)", false) }
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }

    // MARK: Captions
    private static func captions(_ d: String, _ t: @escaping (String, Bool) -> Void) async throws {
        // The rule alone: a word said in a muted stretch goes, its neighbours stay, and one after it doesn't come up early.
        let w = [("My", 0.0, 0.2), ("brother", 0.2, 0.7), ("Zachary", 0.7, 1.35), ("likes", 0.75, 1.8)], k = Cut.spoken(w, hush: [(0.72, 1.0), (1.0, 1.4)]); t("1 the rule: \(k)", k.map(\.0) == ["My", "brother", "likes"] && k[2].1 == 1.4 && Cut.spoken(w, hush: []).count == 4)
        let A = d + "/a.mov", B = d + "/b.mov", T = d + "/two.mov"
        try await talk(A, [("My brother Benjamin likes warm pancakes. The weather is lovely today.", 0)], secs: 6); try await talk(B, [("Penguins cannot fly. Bananas are yellow.", 0)], secs: 4)
        try await talk(T, [("Penguins cannot fly.", 0), ("Bananas are yellow.", 2.5)], secs: 5)
        /// Every word heard in a file, and when, asked of the file itself.
        func when(_ f: String, _ word: String) async throws -> (Double, Double) {
            let u = URL(fileURLWithPath: d + "/x.m4a"); try? FileManager.default.removeItem(at: u); guard let e = AVAssetExportSession(asset: AVURLAsset(url: URL(fileURLWithPath: f)), presetName: AVAssetExportPresetAppleM4A) else { throw Fail("no sound") }; try await e.export(to: u, as: .m4a)
            guard let x = try await Cut.words(u).first(where: { Match.plain($0.0) == word }) else { throw Fail("\(word) wasn't heard at all") }; return (x.1, x.2)
        }
        func said(_ c: Cut) async throws -> [Cut.Title] { var c = c; c.captions = true; let o = URL(fileURLWithPath: d + "/o.mp4"), x = c; try? FileManager.default.removeItem(at: o); return try await FixesVideo.within(40) { try await x.make(o, sound: [:], progress: { _ in }, stopped: { false }) }.captions }
        func text(_ s: [Cut.Title]) -> String { Match.plain(s.map(\.text).joined(separator: " ")) }
        func check(_ n: String, _ c: Cut, has: [String], not: [String]) async { do { let s = try await said(c), x = text(s); print("  captions, \(n): \(x)"); t("1 \(n): \(x)", has.allSatisfy { Match.has(x, $0) } && !not.contains { x.contains($0) }) } catch { t("1 \(n): \(error.localizedDescription)", false) } }
        let z = try await when(A, "benjamin"), a = Cut.Piece(file: A, from: 0, to: 6), b = Cut.Piece(file: B, from: 0, to: 4); print(String(format: "  the name is said from %.2f to %.2f", z.0, z.1))
        let rest = ["brother", "likes", "pancakes", "weather", "lovely", "today"]
        await check("nothing muted", Cut(pieces: [a]), has: rest + ["benjamin"], not: [])
        var m = Cut(pieces: [a]); m.change(z.0 - 0.03, z.1 + 0.03) { $0.volume = 0 }; await check("a muted name", m, has: rest, not: ["benjamin", "ben"])
        var rough = Cut(pieces: [a]); rough.change(z.0 + 0.1, z.1 - 0.07) { $0.volume = 0 }; await check("muted a little too short", rough, has: ["brother", "pancakes", "today"], not: ["benjamin"])
        var cut = m; cut.cut(0, z.0 - 0.6); await check("and the start cut off", cut, has: ["likes", "pancakes", "today"], not: ["benjamin", "ben"])
        var o = m; o.pieces.append(b); let n = m.pieces.count; o.order([n] + Array(0..<n), of: Array(repeating: 0, count: n) + [1]); await check("and in another order", o, has: rest + ["penguins", "yellow"], not: ["benjamin", "ben"])
        for v in [1.3, 0.8] { var f = m; f.change(0, f.length) { $0.speed = v }; await check("and at \(v) times the speed", f, has: ["brother", "pancakes", "weather", "today"], not: ["benjamin", "ben"]) }
        var part = m; part.change(3.5, 6) { $0.speed = 1.25 }; await check("only the end faster", part, has: ["brother", "pancakes", "today"], not: ["benjamin", "ben"])
        var low = Cut(pieces: [a]); low.change(0, 6) { $0.volume = 0.3 }; await check("quieter is not muted", low, has: rest, not: [])
        // The newer sound code: two tracks in one file, also faster, and next to a clip of another kind.
        await check("two sound tracks", Cut(pieces: [.init(file: T, from: 0, to: 5)]), has: ["penguins", "fly", "bananas", "yellow"], not: [])
        await check("two sound tracks, faster", Cut(pieces: [.init(file: T, from: 0, to: 5, speed: 1.3)]), has: ["penguins", "fly", "bananas", "yellow"], not: [])
        var q = Cut(pieces: [.init(file: T, from: 0, to: 5), a]); q.change(2.4, 5) { $0.volume = 0 }; await check("the second track muted, then another clip", q, has: ["penguins", "fly", "my brother", "today"], not: ["banana", "yellow"])
        // In step with the finished video, not with the file.
        var f = Cut(pieces: [b, a]); f.change(0, 4) { $0.speed = 2 }; f.cut(0, 1); let s = try await said(f), at = s.first { Match.plain($0.text).contains("brother") }?.from ?? -1; t("1 captions keep step after a cut and a change of speed: \(at)", abs(at - 1) < 0.35)
        do { _ = try await said(Cut(pieces: [.init(file: A, from: 0, to: 6, volume: 0)])); t("1 all of it muted", false) } catch { t("1 all of it muted: \(error.localizedDescription)", error.localizedDescription.contains("nothing to caption")) }
    }

    // MARK: Colours
    private static func colours(_ d: String, _ t: @escaping (String, Bool) -> Void) async throws {
        let A = d + "/warm.mp4", B = d + "/cold.mp4"; try await VideoTests.film(URL(fileURLWithPath: A), 4, (0.7, 0.5, 0.35), loud: nil); try await VideoTests.film(URL(fileURLWithPath: B), 2, (0.4, 0.5, 0.65), loud: nil)
        func P(_ f: String, _ a: Double, _ b: Double) -> Cut.Piece { .init(file: f, from: a, to: b) }
        func go(_ c: Cut, _ e: [String: Any]) async -> (Cut, String) { var c = c; do { return try await { let s = try await Edits.apply(e.merging(["op": "match"]) { x, _ in x }, to: &c, sound: { _ in [:] }); return (c, s) }() } catch { return (c, error.localizedDescription) } }
        func on(_ c: Cut) -> [Bool] { c.pieces.map { $0.tint != nil } }
        var r = await go(Cut(pieces: [P(A, 0, 2), P(A, 2, 4)]), ["clip": 2, "like": 1]); t("4 only the second part: \(on(r.0)) \(r.1)", on(r.0) == [false, true])
        r = await go(Cut(pieces: [P(A, 0, 2), P(A, 2, 4)]), ["clip": 1, "path": B]); t("4 like another video: \(on(r.0)) \(r.1)", on(r.0) == [true, false])
        r = await go(Cut(pieces: [P(A, 0, 4), P(B, 0, 2), P(A, 0, 4)]), ["clip": 3, "like": 2]); t("4 a file put in twice: \(on(r.0)) \(r.1)", on(r.0) == [false, false, true])
        r = await go(Cut(pieces: [P(A, 0, 1), P(A, 3, 4), P(B, 0, 2)]), ["clip": 1, "like": 2]); t("4 a clip with a piece cut out is still one clip: \(on(r.0)) \(r.1)", on(r.0) == [true, true, false])
        r = await go(Cut(pieces: [P(A, 0, 4), P(B, 0, 2)]), ["clip": 3, "like": 1]); t("4 no such clip: \(r.1)", on(r.0) == [false, false] && r.1.contains("1 to 2"))
        // In the finished film: the first half looks as it did.
        r = await go(Cut(pieces: [P(A, 0, 2), P(A, 2, 4)]), ["clip": 2, "path": B]); let o = d + "/o.mp4"; _ = try await r.0.make(URL(fileURLWithPath: o), sound: [:], progress: { _ in }, stopped: { false })
        let x = try await Cut.look(P(o, 0.2, 1.8)).mean, y = try await Cut.look(P(A, 0.2, 1.8)).mean, z = try await Cut.look(P(o, 2.2, 3.8)).mean, k = try await Cut.look(P(B, 0, 2)).mean
        t("4 in the film: \(x) was \(y), then \(z) like \(k)", zip(x, y).allSatisfy { abs($0 - $1) < 0.03 } && zip(z, k).allSatisfy { abs($0 - $1) < 0.05 })
    }

    // MARK: Exporting
    private static func menus(_ t: (String, Bool) -> Void) {
        defer { Screen.practice = false }
        typealias E = Native.Entry
        for (s, w) in [("export this as a PDF", "pdf"), ("save it as pdf please", "pdf"), ("turn this into a word document", "word"), ("export a pdf of this", "pdf"), ("download the sheet as csv", "csv"), ("export this", nil), ("open the pdf", nil), ("save this pdf to my desktop", nil), ("don't export it as a pdf", nil), ("export it as a pdf and convert the other to png", nil), ("find a word to rhyme with cat", nil)] as [(String, String?)] { let g = Native.form(s)?.first; t("2 kind of file: \(s) -> \(g ?? "nil")", g == w) }
        let plain = [E(title: "Duplicate", path: ["File"]), E(title: "Export…", path: ["File"]), E(title: "Export as PDF…", path: ["File"]), E(title: "Print…", path: ["File"])], pages = [E(title: "PDF…", path: ["File", "Export To"]), E(title: "Word…", path: ["File", "Export To"]), E(title: "EPUB…", path: ["File", "Export To"])], bare = [E(title: "Print…", path: ["File"]), E(title: "Import PDF…", path: ["File"])]
        func go(_ ask: String, _ steps: [[String: Any]], _ m: [E], dialog: Bool = false, opens: Bool = true) -> (did: [String], text: String, plain: Bool) {
            var c: [String] = []; let f = FakeScreen(ask) { _, f in var l = FakeScreen.page(["Export", "Share"] + (f.clicks.isEmpty && c.isEmpty || !opens ? [] : ["Export", "File name"]), bundle: "docs.app"); if dialog || opens && !c.isEmpty { l.dialog = true; l.items = l.items.filter { $0.label != "Export" } + [FakeScreen.item(7, "Button", "Export", y: 500)] }; return l }
            f.k.screen.fakeMenus = m; f.k.screen.fakeChose = { c.append(($0.path + [$0.title]).joined(separator: " > ")) }; f.k.ask = { _ in true }; f.k.exported = -1
            let r = f.go("steps", ["steps": steps, "then": "done"]); return (c.map { "menu " + $0 } + f.clicks.map { "click " + $0 }, r.text, f.plain)
        }
        let press: [String: Any] = ["do": "click", "label": "Export", "what": "Export the page"], ask = "export this as a PDF"
        var r = go(ask, [press], plain); t("2 the exact command, not the button: \(r.did)", r.did == ["menu File > Export as PDF…"])
        r = go(ask, [press], pages); t("2 one level down: \(r.did)", r.did == ["menu File > Export To > PDF…"])
        r = go(ask, [["do": "menu", "label": "File > Export"]], plain); t("2 not the general one: \(r.did)", r.did == ["menu File > Export as PDF…"])
        r = go(ask, [["do": "menu", "label": "File > Export as PDF…"]], pages); t("2 under another name: \(r.did) \(r.text.prefix(90))", r.did == ["menu File > Export To > PDF…"])
        r = go(ask, [["do": "menu", "label": "File > Export as PDF…"], press], plain); t("2 then the button in its window: \(r.did)", r.did == ["menu File > Export as PDF…", "click Export"])
        r = go(ask, [press], plain, dialog: true); t("2 a window that is open already: \(r.did)", r.did == ["click Export"])
        r = go("export this", [press], plain); t("2 no kind named, the button it is: \(r.did)", r.did == ["click Export"])
        r = go(ask, [press], bare); t("2 no such command: \(r.did)", r.did == ["click Export"])
        r = go(ask, [press, ["do": "click", "label": "PDF"]], plain); t("2 a plan that picks the kind next: \(r.did.prefix(1))", r.did.first == "click Export")
        // Nothing came of it: said plainly, and never taken for done.
        r = go(ask, [press], bare, opens: false); t("2 nothing changed, and it says so: \(r.text.components(separatedBy: "\nFront").first!.suffix(230))", !r.plain && r.text.contains("Never say it was exported"))
        r = go(ask, [["do": "menu", "label": "File > Export as PDF…"]], plain, opens: false); t("2 the same after a menu", !r.plain && r.text.contains("Never say it was exported"))
        r = go(ask, [press], bare); t("2 not when something did happen", !r.text.contains("Never say it was exported"))
        r = go("click share", [["do": "click", "label": "Share", "what": "Click Share"]], plain, opens: false); t("2 nor for other buttons", !r.text.contains("Never say it was exported"))
    }

    // MARK: Copy that
    private static func copies(_ t: (String, Bool) -> Void) {
        let was = Screen.practice; Screen.practice = true; defer { Picked.fake = nil; Screen.practice = was }
        func q(_ s: String) -> String { switch Model.quick(s, in: ["steam": "Steam"], front: "some.app") { case .act(let k, let a, _, _, _)?: return k + " " + (a["keys"] ?? ""); case .answer(let a)?: return Direct.answer(a); default: return "-" } }
        for s in ["copy that", "okay, copy that", "Copy that, thanks."] {
            Picked.fake = .some(false); t("3 nothing selected: \(s) -> \(q(s))", q(s) == "Nothing is selected."); Picked.fake = .some(nil); t("3 can't tell: \(s) -> \(q(s))", q(s).hasPrefix("I can't see anything selected"))
            Picked.fake = .some(true); t("3 selected: \(s) -> \(q(s))", q(s) == "press_key cmd+c")
        }
        for p in [true, false, nil] as [Bool?] { Picked.fake = .some(p); for s in ["copy this", "copy it", "copy"] { t("3 \(s) is as before", q(s) == "press_key cmd+c") }; for s in ["copy and paste", "copy this text", "copy the selected paragraph"] { t("3 \(s) still goes to the AI: \(q(s))", q(s) == "-") } }
        // Real boxes in a window of our own, off the screen and never in front, asked the way another app's would be.
        let w = NSPanel(contentRect: CGRect(x: -4000, y: -4000, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; let v = NSTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 100)); v.string = "Some words to copy"; w.contentView?.addSubview(v); w.orderBack(nil); defer { w.close() }
        let app = AXUIElementCreateApplication(getpid()); var all = AX.kids(app), box: AXUIElement?, i = 0; while i < all.count, i < 200 { if AX.str(all[i], kAXValueAttribute) == v.string { box = all[i]; break }; all += AX.kids(all[i]); i += 1 }
        guard let box else { print("  (the Mac doesn't let this test read a real box)"); return }
        v.setSelectedRange(NSRange(location: 0, length: 0)); let none = Picked.look(app, loose: true, at: box); v.setSelectedRange(NSRange(location: 5, length: 5)); let some = Picked.look(app, loose: true, at: box); print("  a real box:", none.map(String.init(describing:)) ?? "nil", some.map(String.init(describing:)) ?? "nil"); t("3 a real text box, nothing marked", none == false); t("3 a real text box, a word marked", some == true)
    }
}
#endif
