#if TESTING
import AppKit
import AVFoundation

/// Real edits on small clips made here: a tone for talking, silence between.
enum VideoTests {
    /// Colour in 0 to 1, and when there is sound.
    static func film(_ u: URL, _ secs: Double, _ col: (Double, Double, Double), loud: [(Double, Double)]?, size: (Int, Int) = (320, 180)) async throws {
        try? FileManager.default.removeItem(at: u); let w = try AVAssetWriter(outputURL: u, fileType: .mp4)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.0, AVVideoHeightKey: size.1]), ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.0, kCVPixelBufferHeightKey as String: size.1])
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]); v.expectsMediaDataInRealTime = false
        w.add(v); if loud != nil { w.add(a) }; w.startWriting(); w.startSession(atSourceTime: .zero)
        func hum() async throws {
            guard let loud else { return }; defer { a.markAsFinished() }
            for f in stride(from: 0, to: Int(secs * 25), by: 25) {
                while !a.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
                let n = min(44100, Int((secs - Double(f) / 25) * 44100)); guard n > 0 else { continue }; let m = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44100, channels: 1, interleaved: true)!, s = AVAudioPCMBuffer(pcmFormat: m, frameCapacity: AVAudioFrameCount(n))!; s.frameLength = AVAudioFrameCount(n)
                for i in 0..<n { let t = Double(f) / 25 + Double(i) / 44100; s.int16ChannelData![0][i] = loud.contains { t >= $0.0 && t < $0.1 } ? Int16(9000 * sin(t * 2 * .pi * 300)) : Int16.random(in: -12...12) }
                var sb: CMSampleBuffer?; var ti = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44100), presentationTimeStamp: CMTime(value: CMTimeValue(f / 25 * 44100), timescale: 44100), decodeTimeStamp: .invalid)
                CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: m.formatDescription, sampleCount: n, sampleTimingEntryCount: 1, sampleTimingArray: &ti, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sb)
                CMSampleBufferSetDataBufferFromAudioBufferList(sb!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: s.audioBufferList); a.append(sb!)
            }
        }
        async let sound: Void = hum()
        for f in 0..<Int(secs * 25) {
            while !v.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &b); CVPixelBufferLockBaseAddress(b!, []); let p = CVPixelBufferGetBaseAddress(b!)!.assumingMemoryBound(to: UInt8.self), r = CVPixelBufferGetBytesPerRow(b!)
            for y in 0..<size.1 { for x in 0..<size.0 { let k = 0.6 + 0.4 * Double(x) / Double(size.0), o = y * r + x * 4; p[o] = UInt8(col.2 * k * 255); p[o + 1] = UInt8(col.1 * k * 255); p[o + 2] = UInt8(col.0 * k * 255); p[o + 3] = 255 } }
            CVPixelBufferUnlockBaseAddress(b!, []); ad.append(b!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 25))
        }
        v.markAsFinished()
        try await sound; await w.finishWriting(); if w.status != .completed { throw Fail("clip \(w.error?.localizedDescription ?? "")") }
    }
    static func run(_ t: @escaping (String, Bool) -> Void) {
        // The list of cuts.
        var c = Cut(pieces: [.init(file: "a", from: 0, to: 10), .init(file: "b", from: 5, to: 15)]); c.titles = [.init(text: "x", from: 6, to: 8)]
        c.cut(4, 12); t("cut: over a join", c.pieces.map { [$0.from, $0.to] } == [[0, 4], [7, 15]] && c.length == 12 && c.titles.isEmpty)
        c.keep(2, 6); t("keep", c.pieces.map { [$0.from, $0.to] } == [[2, 4], [7, 9]]); c.change(1, 3) { $0.speed = 2 }; t("speed: only there", c.pieces.count == 4 && abs(c.length - 3) < 0.001)
        for (v, w) in [("0:12", 12), ("12.5", 12.5), ("1:02:03", 3723), (7 as NSNumber, 7), ("x", nil), ("-3", nil), ("", nil), ("1::2", nil)] as [(Any, Double?)] { t("time \(v)", Edits.secs(v) == w) }
        let l = [Float](repeating: -20, count: 100) + [Float](repeating: -70, count: 100) + [-20] + [Float](repeating: -70, count: 50) + [Float](repeating: -20, count: 100), q = Cut.quiet(l)
        t("quiet: a click doesn't split it \(q)", q.count == 1 && abs(q[0].0 - 2.12) < 0.03 && abs(q[0].1 - 4.9) < 0.05); t("quiet: steady noise", Cut.quiet([Float](repeating: -30, count: 500)).isEmpty)
        let g = Cut.group([("Hello", 0, 0.4), ("there", 0.4, 0.8), ("friend.", 0.8, 1.2), ("Now", 1.3, 1.5), ("we", 2.4, 2.6), ("go", 2.6, 3)]); t("captions: \(g.map(\.text))", g.map(\.text) == ["Hello there friend.", "Now", "we go"] && g[0].to <= g[1].from)
        t("tips", Edits.tips("com.apple.iMovieApp")?.contains("cmd+b") == true && Edits.tips("com.apple.Notes") == nil && Edits.editors.allSatisfy { Edits.tips($0) != nil })
        t("time from the end", Edits.back(-2 as NSNumber, 12) == 10 && Edits.back("-0:03", 12) == 9 && Edits.back(3 as NSNumber, 12) == nil && Edits.back(-20 as NSNumber, 12) == 0)
        // Real files.
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            let home = Native.home, fake = Native.fake, d = NSTemporaryDirectory() + "eve-video-\(getpid())"; Native.home = d; Reel.other = URL(fileURLWithPath: d + "/reel.json"); defer { Native.home = home; Native.fake = fake; Reel.other = nil; try? FileManager.default.removeItem(atPath: d) }
            do {
                try FileManager.default.createDirectory(atPath: d + "/Clips", withIntermediateDirectories: true); let A = d + "/Clips/a.mp4", B = d + "/Clips/b.mp4", C = d + "/Clips/c.mp4"
                try await film(URL(fileURLWithPath: A), 6, (0.8, 0.5, 0.3), loud: [(0, 2), (4, 6)]); try await film(URL(fileURLWithPath: B), 4, (0.3, 0.4, 0.9), loud: [(1, 3)]); try await film(URL(fileURLWithPath: C), 3, (0.2, 0.8, 0.2), loud: nil, size: (180, 320))
                let was = try Data(contentsOf: URL(fileURLWithPath: A)), k = Tools(); k.begin()
                func go(_ files: [String]?, _ e: [[String: Any]]) async -> (String, Bool) { var a: [String: Any] = ["edits": e]; if let files { a["files"] = files }; do { return (try await k.video(a), true) } catch { return (error.localizedDescription, false) } }
                func last() -> (Cut, String) { let p = Reel.load().all.last!; return (p.past.last!, p.files.last ?? "") }
                var r = await go([A], [["op": "quiet"]]); t("video: quiet \(r.0)", r.1 && abs(last().0.length - 4.24) < 0.15 && r.0.contains("1 quiet part"))
                let one = last().1; t("video: really that long", abs(((try? await Edits.length(one)) ?? 0) - last().0.length) < 0.1)
                r = await go(nil, [["op": "shape", "to": "9:16"], ["op": "title", "text": "Hi"], ["op": "fade"]]); let s = try await AVURLAsset(url: URL(fileURLWithPath: last().1)).loadTracks(withMediaType: .video)[0].load(.naturalSize)
                t("video: carries on \(r.0)", r.1 && s == CGSize(width: 1080, height: 1920) && abs(last().0.length - 4.24) < 0.15 && last().1 != one)
                r = await go(nil, [["op": "undo"]]); t("video: undo \(r.0)", r.1 && last().0.shape == nil && abs(last().0.length - 4.24) < 0.15)
                r = await go(nil, [["op": "undo"]]); t("video: undo to the original \(r.0)", r.1 && r.0.hasPrefix("Undone")); r = await go(nil, [["op": "undo"]]); t("video: nothing left to undo", !r.1)
                r = await go([A, B, C], [["op": "shorten", "seconds": 6], ["op": "match", "clip": 2, "like": 1], ["op": "music", "path": A]]); t("video: rough cut \(r.0)", r.1 && abs(last().0.length - 6) < 0.1 && Set(last().0.pieces.map(\.file)).count == 3)
                // Muted from 2 to 4: silent there from edge to edge, and as loud as before on both sides. Quieter is level too, also up to a fade.
                do { let D = d + "/tone.mp4", o = URL(fileURLWithPath: d + "/mute.mp4"); try await film(URL(fileURLWithPath: D), 6, (0.4, 0.4, 0.4), loud: [(0, 6)]); let sound = [D: try await Cut.levels(D)], was = sound[D]!
                    func made(_ v: Double, _ fade: Bool) async throws -> [Float] { var c = Cut(pieces: [.init(file: D, from: 0, to: 6)]); c.change(2, 4) { $0.volume = v }; c.fade = fade; try? FileManager.default.removeItem(at: o); _ = try await c.make(o, sound: sound, progress: { _ in }, stopped: { false }); return try await Cut.levels(o.path) }
                    func at(_ l: [Float], _ s: Double) -> Float { l[Int(s * Double(l.count) / 6)] }
                    let m = try await made(0, false), f = try await made(0.5, true), loud = at(was, 1); t("video: muted is silent \([0.25, 1.75, 2.25, 3, 3.75, 4.25, 5.75].map { at(m, $0) })", [0.25, 1, 1.75, 4.25, 5, 5.75].allSatisfy { abs(at(m, $0) - loud) < 1.5 } && [2.1, 2.5, 3, 3.5, 3.9].allSatisfy { at(m, $0) < loud - 40 })
                    t("video: half as loud is level \([1, 2.2, 3, 3.8, 4.5, 5.9].map { at(f, $0) })", [2.2, 3, 3.8].allSatisfy { abs(at(f, $0) - loud + 6) < 1.5 } && [1, 1.8, 4.3, 5].allSatisfy { abs(at(f, $0) - loud) < 1.5 } && at(f, 5.9) < loud - 6) }
                do { let o = URL(fileURLWithPath: d + "/same.mp4"), one = Cut(pieces: [.init(file: A, from: 0, to: 3)]); try? FileManager.default.removeItem(at: o); _ = try await one.make(o, sound: [A: try await Cut.levels(A)], progress: { _ in }, stopped: { false }); let x = try await Cut.look(.init(file: o.path, from: 0, to: 3)), y = try await Cut.look(.init(file: A, from: 0, to: 3)); t("video: an export keeps its colours \(x.mean) \(y.mean)", zip(x.mean, y.mean).allSatisfy { abs($0 - $1) < 0.02 }) } catch { t("video: an export keeps its colours \(error.localizedDescription)", false) }
                if r.1 { let x = try await Cut.look(.init(file: last().1, from: 2.2, to: 3.8)), y = try await Cut.look(.init(file: A, from: 0, to: 3)); t("video: colours match \(x.mean) \(y.mean)", zip(x.mean, y.mean).allSatisfy { abs($0 - $1) < 0.09 }) }
                r = await go([d + "/Clips"], [["op": "order", "order": [2, 1]]]); t("video: a wrong order says so", !r.1)
                r = await go([A], [["op": "cut", "from": "0:01", "to": "0:03"], ["op": "volume", "by": 0]]); t("video: cut and mute \(r.0)", r.1 && abs(last().0.length - 4) < 0.01)
                for (n, f, e) in [("too far", A, ["op": "cut", "from": 20, "to": 30]), ("all of it", A, ["op": "cut", "from": 0, "to": 6]), ("no sound", C, ["op": "quiet"]), ("captions without sound", C, ["op": "captions"]), ("unknown", A, ["op": "explode"]), ("missing", d + "/Clips/zz.mp4", ["op": "fade"]), ("not a video", "/etc/hosts", ["op": "fade"])] as [(String, String, [String: Any])] { r = await go([f], [e]); t("video: \(n): \(r.0)", !r.1) }
                r = await go(["B.mp4"], [["op": "music", "path": "a"]]); t("video: by name \(r.0)", r.1 && last().0.pieces[0].file.hasSuffix("/b.mp4") && last().0.music?.hasSuffix("/a.mp4") == true)
                r = await go(["clips"], [["op": "shorten", "seconds": 5]]); t("video: a folder by name \(r.0)", r.1 && abs(last().0.length - 5) < 0.1)
                try FileManager.default.createDirectory(atPath: d + "/Other", withIntermediateDirectories: true); try FileManager.default.copyItem(atPath: C, toPath: d + "/Other/c.mp4"); r = await go(["c"], [["op": "fade"]]); t("video: two of that name: \(r.0)", !r.1 && r.0.contains("Several"))
                k.halt(); r = await go([A], [["op": "fade"]]); t("video: Stop", !r.1); k.begin()
                t("video: the original is untouched", try Data(contentsOf: URL(fileURLWithPath: A)) == was); t("video: nothing left lying about", try FileManager.default.contentsOfDirectory(atPath: d + "/Clips").allSatisfy { !$0.hasPrefix(".") })
            } catch { t("video tests: \(error.localizedDescription)", false) }
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }
}
#endif
