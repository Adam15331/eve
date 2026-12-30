#if TESTING
import AppKit
import AVFoundation

/// The second round of fixes from the outside test of 30 December 2026: video editing. JARVIS_ONLY=fixes-video, and JARVIS_BUG=3 for one of them.
enum FixesVideo {
    /// A sound track for a test clip: its format, its tone, when that is heard, its language, and at which second the track begins.
    struct Hum { var rate = 44100.0, ch = 1, hz = 300.0; var loud: [(Double, Double)]; var tongue: String? = nil; var late = 0 }
    /// A small grey clip with any number of sound tracks. `group` marks them as "play one of these", the way ffmpeg does.
    static func film(_ p: String, _ secs: Double, _ hums: [Hum], group: Bool = false, turn: CGAffineTransform = .identity) async throws {
        let u = URL(fileURLWithPath: p); try? FileManager.default.removeItem(at: u); let w = try AVAssetWriter(outputURL: u, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180]), ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        let a = hums.map { h in let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: h.rate, AVNumberOfChannelsKey: h.ch]); if let l = h.tongue { i.languageCode = l }; return i }
        v.transform = turn; w.add(v); a.forEach { w.add($0) }; if group { w.add(AVAssetWriterInputGroup(inputs: a, defaultInput: a[0])) }; w.startWriting(); w.startSession(atSourceTime: .zero)
        func ready(_ i: AVAssetWriterInput) async throws { while !i.isReadyForMoreMediaData { if w.status != .writing { throw Fail("clip \(w.error?.localizedDescription ?? "")") }; try await Task.sleep(nanoseconds: 1_000_000) } }
        // All at once: the writer waits for whichever track is behind.
        let all = zip(hums, a).map { h, i in Task {
            defer { i.markAsFinished() }
            for s in h.late..<Int(secs.rounded(.up)) {
                try await ready(i); let n = Int(min(1, secs - Double(s)) * h.rate), m = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: h.rate, channels: AVAudioChannelCount(h.ch), interleaved: true)!, x = AVAudioPCMBuffer(pcmFormat: m, frameCapacity: AVAudioFrameCount(n))!; x.frameLength = AVAudioFrameCount(n)
                for k in 0..<n { let t = Double(s) + Double(k) / h.rate, o = h.loud.contains { t >= $0.0 && t < $0.1 } ? Int16(7000 * sin(t * 2 * .pi * h.hz)) : 0; for c in 0..<h.ch { x.int16ChannelData![0][k * h.ch + c] = o } }
                var sb: CMSampleBuffer?; var ti = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(h.rate)), presentationTimeStamp: CMTime(value: CMTimeValue(Double(s) * h.rate), timescale: CMTimeScale(h.rate)), decodeTimeStamp: .invalid)
                CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: m.formatDescription, sampleCount: n, sampleTimingEntryCount: 1, sampleTimingArray: &ti, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sb)
                CMSampleBufferSetDataBufferFromAudioBufferList(sb!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: x.audioBufferList); i.append(sb!)
            }
        } }
        for f in 0..<Int(secs * 25) {
            try await ready(v); var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &b); CVPixelBufferLockBaseAddress(b!, []); memset(CVPixelBufferGetBaseAddress(b!)!, 90 + Int32(f % 25), CVPixelBufferGetDataSize(b!)); CVPixelBufferUnlockBaseAddress(b!, []); ad.append(b!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 25))
        }
        v.markAsFinished(); for x in all { try await x.value }; await w.finishWriting(); if w.status != .completed { throw Fail("clip \(w.error?.localizedDescription ?? "")") }
    }
    /// How loud one tone is in every fiftieth of a second, in dB. Reads the file itself, so that it doesn't lean on what it tests.
    static func tone(_ p: String, _ hz: Double) async throws -> [Double] {
        let a = AVURLAsset(url: URL(fileURLWithPath: p)), ts = try await a.loadTracks(withMediaType: .audio); guard !ts.isEmpty else { return [] }
        let r = try AVAssetReader(asset: a), o = AVAssetReaderAudioMixOutput(audioTracks: ts, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]); r.add(o); r.startReading(); var all: [Float] = []
        while let b = o.copyNextSampleBuffer() { guard let d = CMSampleBufferGetDataBuffer(b) else { continue }; let c = CMBlockBufferGetDataLength(d) / 4; var x = [Float](repeating: 0, count: c); CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: c * 4, destination: &x); all += x }
        return stride(from: 0, to: all.count - 319, by: 320).map { s in var re = 0.0, im = 0.0; for k in 0..<320 { let w = 2 * Double.pi * hz * Double(k) / 16000; re += Double(all[s + k]) * cos(w); im += Double(all[s + k]) * sin(w) }; return 20 * log10(max((re * re + im * im).squareRoot() / 160, 1e-6)) }
    }
    /// From when to when a tone is heard.
    static func heard(_ l: [Double]) -> [(Double, Double)] {
        var o: [(Double, Double)] = []; for (i, v) in l.enumerated() where v > -30 { let t = Double(i) * 0.02; if let e = o.last, t - e.1 < 0.05 { o[o.count - 1].1 = t + 0.02 } else { o.append((t, t + 0.02)) } }; return o
    }
    static func near(_ a: [(Double, Double)], _ b: [(Double, Double)], _ off: Double = 0.07) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0.0 - $1.0) < off && abs($0.1 - $1.1) < off } }
    static func say(_ a: [(Double, Double)]) -> String { a.map { String(format: "%.2f-%.2f", $0.0, $0.1) }.joined(separator: " ") }
    private final class Box<T>: @unchecked Sendable { let l = NSLock(); var v: T? }
    /// Gives up after a while: a hang must fail one check, not stop the tests.
    static func within<T>(_ s: Double, _ f: @escaping () async throws -> T) async throws -> T {
        let b = Box<Result<T, Error>>(); Task.detached { let r: Result<T, Error>; do { r = .success(try await f()) } catch { r = .failure(error) }; b.l.withLock { b.v = r } }
        let end = Date().addingTimeInterval(s); while Date() < end { if let r = b.l.withLock({ b.v }) { return try r.get() }; try await Task.sleep(nanoseconds: 20_000_000) }; throw Fail("hung for \(Int(s)) s")
    }

    static func run(_ t: (String, Bool) -> Void) { withoutActuallyEscaping(t) { all($0) } }
    private static func all(_ t: @escaping (String, Bool) -> Void) {
        let done = DispatchSemaphore(value: 0); setlinebuf(stdout)
        Task.detached {
            defer { done.signal() }
            let home = Native.home, d = NSTemporaryDirectory() + "eve-fixes-video-\(getpid())"; Native.home = d; Reel.other = URL(fileURLWithPath: d + "/reel.json"); defer { Native.home = home; Reel.other = nil; try? FileManager.default.removeItem(atPath: d) }
            let k = Tools(), only = ProcessInfo.processInfo.environment["JARVIS_BUG"]; k.begin()
            func go(_ files: [String]?, _ e: [[String: Any]]) async -> (String, Bool) { do { return (try await within(40) { var a: [String: Any] = ["edits": e]; if let files { a["files"] = files }; return try await k.video(a) }, true) } catch { return (error.localizedDescription, false) } }
            func last() -> (Cut, String) { let p = Reel.load().all.last!; return (p.past.last!, p.files.last ?? "") }
            func made(_ c: Cut, _ most: Double = 20) async throws -> String { let o = URL(fileURLWithPath: d + "/made-\(UUID().uuidString.prefix(6)).mp4"); _ = try await within(most) { var l: [String: [Float]] = [:]; for f in Set(c.pieces.map(\.file)) { l[f] = try await Cut.levels(f) }; return try await c.make(o, sound: l, progress: { _ in }, stopped: { false }) }; return o.path }
            func part(_ n: String, _ f: () async throws -> Void) async { if let only, only != n { return }; let at = Date(); do { try await f() } catch { t("\(n): \(error.localizedDescription)", false) }; print("bug", n, String(format: "%.1f s", Date().timeIntervalSince(at))) }
            func none(_ c: Cut) async throws -> [String: [Float]] { [:] }
            let A = d + "/a.mov", B = d + "/b.mov", M = d + "/mic.mov"
            do {
                try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
                try await film(A, 3, [Hum(loud: [(1, 2)])]); try await film(B, 3, [Hum(rate: 48000, ch: 2, loud: [(1, 2)])]); try await film(M, 3, [Hum(rate: 48000, ch: 2, loud: [(0, 1)]), Hum(rate: 48000, ch: 1, hz: 1000, loud: [(1.5, 2.5)])])
            } catch { t("fixes-video clips: \(error.localizedDescription)", false); return }
            let was = try? Data(contentsOf: URL(fileURLWithPath: M))

            await part("1") {
                for (n, v, want) in [("faster", 2.0, [(0.5, 1.0), (2.0, 2.5)]), ("slower", 0.5, [(2.0, 4.0), (8.0, 10.0)]), ("a bit faster", 1.3, [(0.77, 1.54), (3.08, 3.85)])] {
                    var c = Cut(pieces: [.init(file: A, from: 0, to: 3), .init(file: B, from: 0, to: 3)]); c.change(0, 6) { $0.speed = v }
                    do { let h = heard(try await tone(try await made(c), 300)); t("1 \(n): sound in step over two formats \(say(h))", near(h, want)) } catch { t("1 \(n): \(error.localizedDescription)", false) }
                }
            }
            await part("1") {
                let N = d + "/none.mov", L = d + "/late.mov"; try await film(N, 3, []); try await film(L, 3, [Hum(loud: [(1, 2)], late: 1)])
                for v in [1.0, 2.0] { var c = Cut(pieces: [N, A, L, B].map { .init(file: $0, from: 0, to: 3) }); c.change(0, 12) { $0.speed = v }; let h = heard(try await tone(try await made(c), 300)); t("1 at \(v), after one without sound, and one whose sound starts late: \(say(h))", near(h, [(4 / v, 5 / v), (7 / v, 8 / v), (10 / v, 11 / v)])) }
                var c = Cut(pieces: [.init(file: A, from: 0, to: 3), .init(file: B, from: 0, to: 3)]); c.change(0, 6) { $0.speed = 2 }; c.change(2, 3) { $0.volume = 0 }; let x = try await tone(try await made(c), 300); t("1 muted is silent when faster too: \(x[103...147].max()!)", x.count > 147 && x[30] > -20 && x[103...147].max()! < -70)
                let F = d + "/full.mov"; try await film(F, 3, [Hum(loud: [(0, 3)])]); c = Cut(pieces: [(0, 1), (1, 0), (2, 0.5)].map { .init(file: F, from: $0.0, to: $0.0 + 1, speed: 0.5, volume: $0.1) }, fade: true); let y = try await tone(try await made(c), 300), v = [50, 90, 110, 150, 190, 210, 250, 296].map { Int(y[$0]) }
                t("1 slower: loud, silent, half as loud, then a fade \(v)", v[0] > -14 && abs(v[0] - v[1]) < 2 && v[2...4].max()! < -70 && abs(v[5] - v[0] + 6) < 2 && abs(v[6] - v[5]) < 2 && v[7] < v[6] - 6)
                t("1 nothing left behind", try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()).allSatisfy { !$0.hasPrefix("eve-pace") })
            }
            await part("2") {
                for (n, e) in [("keep a frame", [["op": "keep", "from": 1, "to": 1.02]]), ("keep a little", [["op": "keep", "from": 1, "to": 1.08]]), ("a short one made faster", [["op": "keep", "from": 0, "to": 0.5], ["op": "speed", "by": 8]]), ("then more", [["op": "keep", "from": 1, "to": 1.02], ["op": "speed", "by": 2]])] as [(String, [[String: Any]])] { let r = await go([A], e); t("2 \(n): \(r.0)", !r.1 && r.0.contains("0.1") && Reel.load().all.isEmpty) }
            }
            await part("3") {
                for x in [2.5, 2.0, 1.5] { _ = await go(x == 2.5 ? [A] : nil, [["op": "keep", "from": 0, "to": x]]) }
                var r = await go(nil, [["op": "undo"], ["op": "undo"]]); t("3 undo, undo goes back two: \(last().0.length) \(r.0)", r.1 && abs(last().0.length - 2.5) < 0.01)
                r = await go(nil, [["op": "keep", "from": 0, "to": 2]]); r = await go(nil, [["op": "undo"], ["op": "undo"]]); t("3 back to the original: \(r.0)", r.1 && r.0.hasPrefix("Undone") && abs(last().0.length - 3) < 0.01)
                r = await go(nil, [["op": "undo"]]); t("3 then there is nothing left: \(r.0)", !r.1)
                r = await go(nil, [["op": "keep", "from": 0, "to": 2], ["op": "fade"], ["op": "undo"]]); t("3 undo in one go takes back only the last: \(r.0)", r.1 && last().0.length == 2 && !last().0.fade)
                r = await go(nil, [["op": "keep", "from": 0, "to": 1], ["op": "undo"], ["op": "undo"]]); t("3 undo past this go: \(r.0)", r.1 && abs(last().0.length - 3) < 0.01)
            }
            await part("4") {
                func long(_ p: String) async -> Double { ((try? await Edits.length(p)) ?? 0) }
                var r = await go([A], [["op": "keep", "from": 0, "to": 2.5]]); let one = last().1; r = await go(nil, [["op": "keep", "from": 0, "to": 1]]); let two = last().1
                r = await go([one], [["op": "fade"]]); let got = await long(last().1); t("4 naming the first one edits that one: \(got) \(r.0)", r.1 && last().0.fade && abs(got - 2.5) < 0.1)
                r = await go(nil, [["op": "undo"]]); t("4 and undo goes back to it: \(last().0.length)", r.1 && abs(last().0.length - 2.5) < 0.01 && !last().0.fade)
                r = await go([two], [["op": "volume", "by": 0.5]]); t("4 the second one is still the second: \(last().0.length)", r.1 && abs(last().0.length - 1) < 0.01 && last().0.pieces[0].file == A)
                r = await go(nil, [["op": "undo"], ["op": "undo"]]); t("4 with its own past: \(last().0.length)", r.1 && abs(last().0.length - 2.5) < 0.01)
                r = await go(nil, [["op": "undo"]]); r = await go([one], [["op": "undo"]]); t("4 undo on a named one goes back from that one: \(r.0)", r.1 && r.0.hasPrefix("Undone")); r = await go(nil, [["op": "fade"]]); t("4 without a name it is still the last state: \(last().0.length)", r.1 && abs(last().0.length - 3) < 0.01)
            }
            await part("4") {
                // A list saved before this fix: the last video goes on, an earlier one is edited as the file it is.
                func old(_ f: String) -> Reel { Reel(all: [.init(past: [Cut(pieces: [.init(file: A, from: 0, to: 3)]), Cut(pieces: [.init(file: A, from: 0, to: 2)])], files: [B, f], at: Date())]) }
                let j = String(decoding: try JSONEncoder().encode(old(M)), as: UTF8.self); t("4 an old list has nothing new in it", !j.contains("made")); old(M).save()
                var r = await go([M], [["op": "fade"]]); t("4 an old list, the last one: \(last().0.length)", r.1 && last().0.length == 2); old(M).save()
                r = await go([B], [["op": "fade"]]); t("4 an old list, an earlier one: \(last().0.length)", r.1 && last().0.pieces[0].file == B && last().0.pieces.count == 1)
            }
            await part("5") {
                func l(_ quiet: Int, _ loud: Int) -> [Float] { let q: [Float] = (0..<quiet).map { -68 + Float($0 % 5) }; return Array(q.prefix(quiet / 2)) + [Float](repeating: -20, count: loud) + Array(q.suffix(quiet - quiet / 2)) }
                for (q, n) in [(1900, 100), (2950, 50), (8900, 100)] { let x = Cut.quiet(l(q, n)); var all = 0.0; for (a, b) in x { all += b - a }; let off = abs(all - Double(q) * 0.02); t("5 \(q * 100 / (q + n))% silent: \(say(x))", x.count == 2 && off < 0.4) }
                var clicks = [Float](repeating: -68, count: 2000); for i in stride(from: 50, to: 2000, by: 100) { clicks[i] = -20 }; t("5 clicks aren't talking", Cut.bar(clicks) == nil); t("5 nor is silence", Cut.bar([Float](repeating: -90, count: 2000)) == nil)
                let S = d + "/still.mov"; try await film(S, 20, [Hum(loud: [(9, 10)])]); let r = await go([S], [["op": "quiet"]]); t("5 a real one: \(r.0)", r.1 && abs(last().0.length - 1.24) < 0.2)
            }
            await part("6") {
                func f(_ ts: [Cut.Title], _ ps: [(String, Double)], _ o: [Int]) async throws -> String { var c = Cut(pieces: ps.map { .init(file: $0.0, from: 0, to: $0.1) }); c.titles = ts; _ = try await Edits.apply(["op": "order", "order": o], to: &c, sound: none); return c.titles.map { "\($0.text) \(say([($0.from, $0.to)]))" }.joined(separator: ", ") }
                let two = [("a", 4.0), ("b", 6.0)]; var s = try await f([.init(text: "A", from: 1, to: 3), .init(text: "B", from: 5, to: 7)], two, [2, 1]); t("6 titles go with their clips: \(s)", s == "A 7.00-9.00, B 1.00-3.00")
                s = try await f([.init(text: "all", from: 0, to: 10)], two, [2, 1]); t("6 one over everything stays: \(s)", s == "all 0.00-10.00")
                s = try await f([.init(text: "x", from: 0, to: 4.5)], two, [2, 1]); t("6 one that ran a little into the next clip: \(s)", s == "x 6.00-10.00")
                s = try await f([.init(text: "y", from: 1, to: 6)], [("a", 2.0), ("b", 5.0), ("c", 3.0)], [3, 1, 2]); t("6 clips that stay together keep it whole: \(s)", s == "y 4.00-9.00")
                s = try await f([.init(text: "B", from: 4, to: 5)], [("a", 1.0), ("b", 2.0), ("a", 1.0), ("b", 2.0)], [2, 1]); t("6 clips in several parts: \(s)", s == "B 2.00-3.00")
            }
            await part("7") {
                let c = Cut(pieces: [.init(file: M, from: 0, to: 3)]), o = try await made(c), a = heard(try await tone(o, 300)), m = heard(try await tone(o, 1000)); t("7 both tracks are heard: \(say(a)), \(say(m))", near(a, [(0, 1)]) && near(m, [(1.5, 2.5)]))
                let l = try await Cut.levels(M); t("7 and listened to: \(l.count > 110 ? l[100] : 0)", l.count > 110 && l[100] > -25 && l[25] > -25 && l[62] < -50)
                var f = c; f.pieces.append(.init(file: A, from: 0, to: 3)); f.change(0, 6) { $0.speed = 2 }; let p = try await made(f), b = heard(try await tone(p, 300)), n = heard(try await tone(p, 1000)); t("7 in step when faster, with another clip: \(say(b)), \(say(n))", near(b, [(0, 0.5), (2, 2.5)]) && near(n, [(0.75, 1.25)]))
                var q = c; q.change(1.8, 2.2) { $0.volume = 0 }; let x = try await tone(try await made(q), 1000); t("7 muted is silent in both: \(x[92...108].max()!)", x[92...108].max()! < -70 && x[80] > -20 && x[118] > -20)
                let R = d + "/turned.mov"; try await film(R, 2, [Hum(loud: [(0, 1)]), Hum(hz: 1000, loud: [(1, 2)])], turn: CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 0, y: -180)); let ro = try await made(Cut(pieces: [.init(file: R, from: 0, to: 2, speed: 2)])), rn = heard(try await tone(ro, 1000)), rs = try await AVURLAsset(url: URL(fileURLWithPath: ro)).loadTracks(withMediaType: .video)[0].load(.naturalSize); t("7 a turned clip: \(rs) \(say(rn))", rs == CGSize(width: 180, height: 320) && near(rn, [(0.5, 1)]))
                let G = d + "/group.mov", L = d + "/tongues.mov"; try await film(G, 2, [Hum(loud: [(0, 1)]), Hum(hz: 1000, loud: [(1, 2)])], group: true); try await film(L, 2, [Hum(loud: [(0, 1)], tongue: "eng"), Hum(hz: 1000, loud: [(1, 2)], tongue: "fra")], group: true)
                let g = heard(try await tone(try await made(Cut(pieces: [.init(file: G, from: 0, to: 2)])), 1000)); t("7 a track that is switched off is mixed in too: \(say(g))", near(g, [(1, 2)]))
                let y = heard(try await tone(try await made(Cut(pieces: [.init(file: L, from: 0, to: 2)])), 1000)); t("7 another language isn't: \(say(y))", y.isEmpty)
                t("7 the original is untouched", was != nil && (try? Data(contentsOf: URL(fileURLWithPath: M))) == was)
            }
            await part("8") {
                let s = ["a": [Float](repeating: -20, count: 3100), "b": (0..<3100).map { (i: Int) -> Float in (i / 40) % 2 == 0 ? -20 : -60 }]
                for (f, long, want) in [("a", 60.4, 60.0), ("b", 60.4, 60.0), ("b", 60.06, 60.0), ("a", 30.1, 30.0), ("b", 60.4, 20.0)] { var c = Cut(pieces: [.init(file: f, from: 0, to: long)]); let r = try await Edits.apply(["op": "shorten", "seconds": want], to: &c, sound: { _ in s }); t("8 \(long) to \(want): \(c.length) \(r)", abs(c.length - want) < 0.03 && c.pieces.allSatisfy { $0.from >= 0 && $0.to <= long + 0.001 }) }
            }
            await part("9") {
                let x = [d + "/r.mp4", d + "/g.mp4", d + "/b.mp4"]; for (p, c) in zip(x, [(0.7, 0.5, 0.35), (0.4, 0.5, 0.65), (0.5, 0.5, 0.5)]) { try await VideoTests.film(URL(fileURLWithPath: p), 1, c, loud: nil) }
                var c = Cut(pieces: x.map { .init(file: $0, from: 0, to: 1) }); for e in [["op": "match", "clip": 1, "like": 2], ["op": "match", "clip": 3, "like": 1]] { _ = try await Edits.apply(e, to: &c, sound: none) }
                let o = try await made(c), a = try await Cut.look(.init(file: o, from: 0.1, to: 0.9)).mean, b = try await Cut.look(.init(file: o, from: 2.1, to: 2.9)).mean; t("9 matched to how the other looks now: \(a) \(b)", zip(a, b).allSatisfy { abs($0 - $1) < 0.04 })
            }
            await part("10") {
                // These lengths and speeds stopped Apple's exporter for good nearly every time.
                for (f, long, v) in [(A, 2.0, 14.0), (A, 2.0, 12.0), (A, 2.0, 3.0), (B, 0.77, 3.0), (A, 3.0, 16.0), (A, 1.65, 16.0)] as [(String, Double, Double)] { do { let n = try await Edits.length(try await made(Cut(pieces: [.init(file: f, from: 0, to: long, speed: v)]), 5)); t("10 \(long) s \(v) times as fast: \(n)", abs(n - long / v) < 0.05) } catch { t("10 \(long) s \(v) times as fast: \(error.localizedDescription)", false) } }
                let r = await go([A], [["op": "speed", "by": 8], ["op": "speed", "by": 2]]); t("10 twice: \(r.0)", r.1)
            }
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }
}
#endif
