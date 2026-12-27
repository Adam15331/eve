import AppKit
import AVFoundation
import CoreImage
import Speech
import Vision

/// A video being edited: which parts of which files, in order, and what goes on top. The files themselves are never changed.
struct Cut: Codable, Equatable {
    struct Piece: Codable, Equatable {
        var file: String, from: Double, to: Double, speed = 1.0, volume = 1.0
        /// Colour: a gain and an offset for red, green and blue.
        var tint: [Double]?
        var length: Double { (to - from) / speed }
    }
    struct Title: Codable, Equatable { var text: String, from: Double, to: Double }
    var pieces: [Piece] = [], music: String?, musicVolume: Double?, captions = false, shape: String?, titles: [Title] = [], fade = false
    var length: Double { pieces.reduce(0) { $0 + $1.length } }

    static func clock(_ s: Double) -> String { let t = max(0, s); return t < 60 ? String(format: "%.1f s", t) : String(format: "%d:%02d", Int(t.rounded()) / 60, Int(t.rounded()) % 60) }

    // MARK: Changing the list

    /// Takes a stretch of the finished video out, and closes the gap.
    mutating func cut(_ a: Double, _ b: Double) {
        let a = max(0, a), b = min(length, b); guard b - a > 0.001 else { return }
        var out: [Piece] = [], at = 0.0
        for p in pieces {
            let s = at, e = at + p.length; at = e
            if e <= a || s >= b { out.append(p); continue }
            if s < a - 0.001 { var x = p; x.to = p.from + (a - s) * p.speed; out.append(x) }
            if e > b + 0.001 { var x = p; x.from = p.from + (b - s) * p.speed; out.append(x) }
        }
        pieces = out.filter { $0.length > 0.03 }
        // Words on screen move along with what they were on.
        titles = titles.compactMap { t in func m(_ x: Double) -> Double { x <= a ? x : x >= b ? x - (b - a) : a }; let r = Title(text: t.text, from: m(t.from), to: m(t.to)); return r.to - r.from > 0.1 ? r : nil }
    }
    mutating func keep(_ a: Double, _ b: Double) { cut(b, length); cut(0, a) }
    /// Splits so that `t` is a border between pieces.
    mutating func split(_ t: Double) {
        var at = 0.0
        for (i, p) in pieces.enumerated() { if t > at + 0.03, t < at + p.length - 0.03 { var x = p, y = p; x.to = p.from + (t - at) * p.speed; y.from = x.to; pieces.replaceSubrange(i...i, with: [x, y]); return }; at += p.length }
    }
    mutating func change(_ a: Double, _ b: Double, _ f: (inout Piece) -> Void) {
        split(a); split(b); var at = 0.0
        for i in pieces.indices { let l = pieces[i].length; if at >= a - 0.04, at + l <= b + 0.04 { f(&pieces[i]) }; at += l }
    }

    // MARK: Listening

    /// How loud each fiftieth of a second is, in dB.
    static func levels(_ file: String) async throws -> [Float] {
        let a = AVURLAsset(url: URL(fileURLWithPath: file)); guard let t = try await a.loadTracks(withMediaType: .audio).first else { return [] }
        let r = try AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: t, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        r.add(o); guard r.startReading() else { return [] }
        var out: [Float] = [], sum: Float = 0, n = 0
        while let b = o.copyNextSampleBuffer() {
            guard let d = CMSampleBufferGetDataBuffer(b) else { continue }; let c = CMBlockBufferGetDataLength(d) / 4; var x = [Float](repeating: 0, count: c)
            CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: c * 4, destination: &x)
            for v in x { sum += v * v; n += 1; if n == 320 { out.append(10 * log10(max(sum / 320, 1e-9))); sum = 0; n = 0 } }
        }
        return out
    }
    /// The same for the video as it is cut now.
    func heard(_ of: [String: [Float]]) -> [Float] {
        var o: [Float] = []; let n = Int(length / 0.02); var at = 0.0, i = 0
        for k in 0..<n { let t = Double(k) * 0.02; while i < pieces.count - 1, t >= at + pieces[i].length { at += pieces[i].length; i += 1 }
            let p = pieces[i], l = of[p.file] ?? [], j = Int((p.from + (t - at) * p.speed) / 0.02); o.append(p.volume == 0 ? -90 : j >= 0 && j < l.count ? l[j] : -90) }
        return o
    }
    /// The loudness that parts talking from the quiet between. Nil if the sound never really drops, or there is none.
    static func bar(_ l: [Float]) -> Float? {
        let s = l.sorted(); guard s.count > 25 else { return nil }; let low = s[s.count / 20], high = s[s.count * 9 / 10]
        guard high > -55, high - low > 10 else { return nil }; return min(max(low + (high - low) * 0.35, high - 32), high - 8)
    }
    /// Quiet stretches of at least `least` seconds, leaving a breath on each side.
    static func quiet(_ l: [Float], from: Double = 0, to: Double = .infinity, least: Double = 0.6, pad: Double = 0.12) -> [(Double, Double)] {
        guard let bar = bar(l) else { return [] }; var o: [(Double, Double)] = [], start: Int?, loud = 0
        for i in 0...l.count {
            if i < l.count, l[i] < bar { if start == nil { start = i }; loud = 0; continue }
            // A click of a fiftieth or two in the middle doesn't end a silence.
            loud += 1; if i < l.count, loud < 3 { continue }
            if let s = start { let e = i == l.count ? i : i - loud + 1, a = max(Double(s) * 0.02, from), b = min(Double(e) * 0.02, to)
                if b - a >= least { o.append((a + (s == 0 ? 0 : pad), b - (i == l.count ? 0 : pad))) } }
            start = nil; loud = 0
        }
        return o.filter { $0.1 - $0.0 > 0.1 }
    }
    /// A rough cut: the liveliest parts, in order, adding up to `want` seconds. Every clip gets a turn.
    mutating func shorten(_ want: Double, _ sound: [String: [Float]]) {
        guard length > want + 0.05, want > 0.5 else { return }
        var zones: [Piece] = pieces
        if zones.count < 3, want >= 12 {        // one long video: look for the best bit in each stretch of it
            let k = max(2, Int((want / 6).rounded())), step = length / Double(k); var c = self; for i in 1..<k { c.split(Double(i) * step) }; zones = c.pieces
        }
        // More clips than seconds: spread evenly over them.
        let most = max(1, Int(want / 0.8)); if zones.count > most { let all = zones; zones = (0..<most).map { all[$0 * all.count / most] } }
        // Short clips are used whole, and the others share what is left.
        var share = [Double](repeating: 0, count: zones.count), left = want, open = Array(zones.indices)
        while !open.isEmpty { let q = left / Double(open.count), small = open.filter { zones[$0].length <= q }; if small.isEmpty { for i in open { share[i] = q }; break }; for i in small { share[i] = zones[i].length; left -= share[i] }; open.removeAll { small.contains($0) } }
        pieces = zipped(zones, share).map { z, s in
            guard z.length > s + 0.05 else { return z }
            let l = Cut(pieces: [z]).heard(sound), w = max(1, Int(s / 0.02)), bar = Cut.bar(l) ?? -40; var best = 0, top = -Float.infinity
            guard l.count > w else { return z }
            var sums: [Float] = [0]; for v in l { sums.append(sums.last! + max(-60, v)) }
            for i in stride(from: 0, through: l.count - w, by: 5) {
                // Starting where someone starts to talk beats starting mid-word.
                let fresh = i > 5 && l[i..<min(i + 5, l.count)].max()! > bar && l[(i - 5)..<i].max()! < bar
                let v = (sums[i + w] - sums[i]) / Float(w) + (fresh ? 2 : 0) - (i == 0 ? 0.5 : 0); if v > top { top = v; best = i } }
            var p = z; p.from = z.from + Double(best) * 0.02 * z.speed; p.to = p.from + s * z.speed; return p
        }
        titles = []
    }
    private func zipped(_ a: [Piece], _ b: [Double]) -> [(Piece, Double)] { Array(zip(a, b)) }

    // MARK: Colour

    /// The average and the spread of red, green and blue over a piece.
    static func look(_ p: Piece) async throws -> (mean: [Double], spread: [Double]) {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: p.file))); g.maximumSize = CGSize(width: 96, height: 96); g.requestedTimeToleranceBefore = .init(seconds: 0.5, preferredTimescale: 600); g.requestedTimeToleranceAfter = g.requestedTimeToleranceBefore
        var s = [0.0, 0, 0], q = [0.0, 0, 0], n = 0.0
        for k in 0..<6 {
            guard let i = try? await g.image(at: CMTime(seconds: p.from + (p.to - p.from) * (Double(k) + 0.5) / 6, preferredTimescale: 600)).image else { continue }
            var b = [UInt8](repeating: 0, count: 64 * 64 * 4)
            guard let c = CGContext(data: &b, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            c.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 64))
            for j in 0..<4096 { for h in 0..<3 { let v = Double(b[j * 4 + h]) / 255; s[h] += v; q[h] += v * v } }; n += 4096
        }
        guard n > 0 else { throw Fail("That clip's picture couldn't be read.") }
        let m = s.map { $0 / n }; return (m, (0..<3).map { max(0.02, (q[$0] / n - m[$0] * m[$0]).squareRoot()) })
    }
    static func tint(_ a: (mean: [Double], spread: [Double]), like b: (mean: [Double], spread: [Double])) -> [Double] {
        var g: [Double] = [], shift: [Double] = []
        for h in 0..<3 { let k: Double = b.spread[h] / a.spread[h], gain: Double = min(1.7, max(0.6, k)), d: Double = b.mean[h] - a.mean[h] * gain; g.append(gain); shift.append(min(0.35, max(-0.35, d))) }
        return g + shift
    }
    /// Where the faces are, from 0 at the left to 1 at the right, so that a tall crop keeps them in.
    static func faces(_ p: Piece) async -> Double? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: p.file))); g.maximumSize = CGSize(width: 640, height: 640); g.appliesPreferredTrackTransform = true; var x: [Double] = []
        for k in 0..<4 {
            guard let i = try? await g.image(at: CMTime(seconds: p.from + (p.to - p.from) * (Double(k) + 0.5) / 4, preferredTimescale: 600)).image else { continue }
            let r = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: i).perform([r])
            if let f = r.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) { x.append(f.boundingBox.midX) }
        }
        return x.isEmpty ? nil : x.sorted()[x.count / 2]
    }

    // MARK: Words

    /// What is said, a few words at a time, with times. All of it happens on this Mac.
    static func listen(_ file: URL) async throws -> [Title] {
        guard SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { throw Fail("Captions aren't available on this Mac.") }
        let t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let get = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await get.downloadAndInstall() }
        let a = SpeechAnalyzer(modules: [t]), sound = try AVAudioFile(forReading: file)
        let read = Task { () -> [(String, Double, Double)] in
            var w: [(String, Double, Double)] = []
            for try await r in t.results { for run in r.text.runs { guard let at = run.audioTimeRange else { continue }; let s = String(r.text[run.range].characters); if !s.trimmingCharacters(in: .whitespaces).isEmpty { w.append((s, at.start.seconds, at.end.seconds)) } } }
            return w
        }
        if let last = try await a.analyzeSequence(from: sound) { try await a.finalizeAndFinish(through: last) } else { await a.cancelAndFinishNow() }
        return group(try await read.value)
    }
    static func group(_ words: [(String, Double, Double)]) -> [Title] {
        var o: [Title] = []
        for (s, a, b) in words {
            let w = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !w.isEmpty else { continue }
            if let l = o.last, l.text.count + w.count < 26, l.text.split(separator: " ").count < 5, a - l.to < 0.45, !(l.text.last.map { ".?!".contains($0) } ?? false) { let glue = w.first.map { ",.?!'’".contains($0) } == true; o[o.count - 1].text += (glue ? "" : " ") + w; o[o.count - 1].to = b }
            else { o.append(Title(text: w, from: a, to: b)) }
        }
        // A last word on its own joins the words before it.
        var i = 1; while i < o.count { let p = o[i - 1], w = o[i]; if !w.text.contains(" "), w.from - p.to < 0.45, p.text.count + w.text.count < 34, !(p.text.last.map { ".?!".contains($0) } ?? false) { o[i - 1].text += " " + w.text; o[i - 1].to = w.to; o.remove(at: i) } else { i += 1 } }
        // Each stays up until the next, unless there is a real gap.
        for i in o.indices { let next = i + 1 < o.count ? o[i + 1].from : .infinity; o[i].to = min(next, max(o[i].to + 0.25, o[i].from + 0.6)) }
        return o
    }

    // MARK: Making the file

    static let shapes: [String: CGSize] = ["9:16": .init(width: 1080, height: 1920), "16:9": .init(width: 1920, height: 1080), "1:1": .init(width: 1080, height: 1080), "4:5": .init(width: 1080, height: 1350)]

    struct Made { var length: Double, size: CGSize, captions: [Title], sound: Bool }

    /// Writes the video, then opens the result to check that it is what was asked for.
    func make(_ out: URL, sound: [String: [Float]], progress: @escaping (Double) -> Void, stopped: @escaping () -> Bool) async throws -> Made {
        guard length > 0.1 else { throw Fail("Nothing would be left of the video.") }
        let c = AVMutableComposition(), v = c.addMutableTrack(withMediaType: .video, preferredTrackID: 1)!, a = c.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)!
        func t(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 60000) }
        var at = CMTime.zero, shots: [Shot] = [], size: CGSize?, fps: Float = 30, voice = false; let mix = AVMutableAudioMixInputParameters(track: a)
        for p in pieces {
            let s = AVURLAsset(url: URL(fileURLWithPath: p.file)); guard let sv = try await s.loadTracks(withMediaType: .video).first else { throw Fail("\"\((p.file as NSString).lastPathComponent)\" has no picture.") }
            let (n, turn, rate, whole) = try await sv.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange), r = CMTimeRange(start: t(p.from), end: t(p.to)).intersection(whole); guard r.duration.seconds > 0.02 else { continue }
            if size == nil { let b = CGRect(origin: .zero, size: n).applying(turn); size = CGSize(width: abs(b.width), height: abs(b.height)); fps = rate > 1 ? min(60, rate) : 30 }
            try v.insertTimeRange(r, of: sv, at: at); let long = t(r.duration.seconds / p.speed)
            mix.setVolume(Float(p.volume), at: at)
            if let sa = try await s.loadTracks(withMediaType: .audio).first { let ar = r.intersection(try await sa.load(.timeRange)); if ar.duration.seconds > 0.02 { try a.insertTimeRange(ar, of: sa, at: at + (ar.start - r.start)); voice = voice || p.volume > 0 } }
            if p.speed != 1 { v.scaleTimeRange(CMTimeRange(start: at, duration: r.duration), toDuration: long); a.scaleTimeRange(CMTimeRange(start: at, duration: r.duration), toDuration: long) }
            let end = at + long; shots.append(Shot(end: end.seconds, turn: turn, tint: p.tint, centre: nil)); at = end
        }
        guard let size, !shots.isEmpty else { throw Fail("Nothing would be left of the video.") }; let total = at.seconds
        let box = shape.flatMap { Cut.shapes[$0] } ?? CGSize(width: (size.width / 2).rounded() * 2, height: (size.height / 2).rounded() * 2)
        if box.width / box.height < size.width / size.height - 0.05 { for (i, p) in pieces.enumerated() where i < shots.count { if stopped() { throw Fail("Stopped.") }; shots[i].centre = await Cut.faces(p) } }
        var said: [Title] = []
        if captions {
            guard voice else { throw Fail("There is no sound in it, so there is nothing to caption.") }
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("eve-words-\(UUID().uuidString).m4a"); defer { try? FileManager.default.removeItem(at: f) }
            guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetAppleM4A) else { throw Fail("The sound couldn't be read.") }; e.audioTimePitchAlgorithm = .spectral
            try await e.export(to: f, as: .m4a); said = try await Cut.listen(f); if stopped() { throw Fail("Stopped.") }
            if said.isEmpty { throw Fail("No words were heard in it, so there is nothing to caption.") }
        }
        var inputs = [mix]
        if let music {
            let s = AVURLAsset(url: URL(fileURLWithPath: music)); guard let sm = try await s.loadTracks(withMediaType: .audio).first else { throw Fail("That music file has no sound.") }
            let m = c.addMutableTrack(withMediaType: .audio, preferredTrackID: 3)!, r = try await sm.load(.timeRange); guard r.duration.seconds > 0.5 else { throw Fail("That music is too short.") }
            var x = CMTime.zero; while x < at { let d = min(r.duration, at - x); try m.insertTimeRange(CMTimeRange(start: r.start, duration: d), of: sm, at: x); x = x + d }
            // Under talking it stays in the background.
            let l = heard(sound), talks = voice && Cut.bar(l) != nil, vol = Float(musicVolume ?? (talks ? 0.16 : voice ? 0.35 : 0.8)), q = AVMutableAudioMixInputParameters(track: m), end = min(1.5, total / 4)
            q.setVolume(vol, at: .zero); q.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0, timeRange: CMTimeRange(start: t(total - end), duration: t(end))); inputs.append(q)
        }
        if fade { let e = min(0.6, total / 5); if let p = pieces.last { mix.setVolumeRamp(fromStartVolume: Float(p.volume), toEndVolume: 0, timeRange: CMTimeRange(start: t(total - e), duration: t(e))) } }
        if a.segments.isEmpty { c.removeTrack(a); inputs.removeFirst() }
        let sheet = Sheet(range: CMTimeRange(start: .zero, duration: c.duration), shots: shots, box: box, said: said, titles: titles, fade: fade ? min(0.6, total / 5) : 0, total: total)
        let vc = AVMutableVideoComposition(); vc.customVideoCompositorClass = Painter.self; vc.renderSize = box; vc.frameDuration = CMTime(value: 1000, timescale: CMTimeScale((fps * 1000).rounded())); vc.instructions = [sheet]
        vc.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; vc.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; vc.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetHighestQuality) else { throw Fail("This Mac can't write that video.") }
        e.videoComposition = vc; e.audioTimePitchAlgorithm = .spectral; if !inputs.isEmpty { let am = AVMutableAudioMix(); am.inputParameters = inputs; e.audioMix = am }
        let mp4 = out.deletingLastPathComponent().appendingPathComponent(".eve-\(UUID().uuidString.prefix(8)).mp4"); defer { try? FileManager.default.removeItem(at: mp4) }
        let job = Task { try await e.export(to: mp4, as: .mp4) }, watch = Task { for await s in e.states(updateInterval: 0.25) { if case .exporting(let p) = s { progress(p.fractionCompleted) }; if stopped() { job.cancel(); return } } }
        do { try await job.value } catch { watch.cancel(); throw stopped() ? Fail("Stopped.") : Fail("Writing the video failed: \(error.localizedDescription)") }; watch.cancel()
        // The check: open what was written and compare.
        let got = AVURLAsset(url: mp4), d = try await got.load(.duration).seconds, gv = try await got.loadTracks(withMediaType: .video).first, ga = try await got.loadTracks(withMediaType: .audio).first
        guard let gv, abs(d - total) < 0.35 else { throw Fail("The finished video came out wrong (\(Cut.clock(d)) instead of \(Cut.clock(total))), so it wasn't kept.") }
        if voice || music != nil, ga == nil { throw Fail("The finished video came out without sound, so it wasn't kept.") }
        try FileManager.default.moveItem(at: mp4, to: out); return Made(length: d, size: try await gv.load(.naturalSize), captions: said, sound: ga != nil)
    }
}

/// One piece of film as the painter needs it.
struct Shot { var end: Double, turn: CGAffineTransform, tint: [Double]?, centre: Double? }

final class Sheet: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange, enablePostProcessing = false, containsTweening = true, requiredSourceTrackIDs: [NSValue]? = [NSNumber(value: 1)], passthroughTrackID = kCMPersistentTrackID_Invalid
    let shots: [Shot], box: CGSize, said: [Cut.Title], titles: [Cut.Title], fade: Double, total: Double
    private let lock = NSLock(); private var drawn: [String: CIImage] = [:]
    init(range: CMTimeRange, shots: [Shot], box: CGSize, said: [Cut.Title], titles: [Cut.Title], fade: Double, total: Double) { timeRange = range; self.shots = shots; self.box = box; self.said = said; self.titles = titles; self.fade = fade; self.total = total }

    /// White letters with a black edge, readable on anything.
    func words(_ s: String, big: Bool) -> CIImage? {
        let key = (big ? "T" : "C") + s; if let i = lock.withLock({ drawn[key] }) { return i }
        let short = min(box.width, box.height), size = short * (big ? 0.085 : 0.062), par = NSMutableParagraphStyle(); par.alignment = .center
        let base = NSFont.systemFont(ofSize: size, weight: .heavy), font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base, wide = box.width * 0.86
        let fill = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: par]), edge = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.black, .strokeColor: NSColor.black, .strokeWidth: 22, .paragraphStyle: par])
        let r = fill.boundingRect(with: CGSize(width: wide, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading]), pad = size * 0.3, w = Int(wide + pad * 2), h = Int(r.height + pad * 2)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); c.setLineJoin(.round)
        let at = CGRect(x: pad, y: pad, width: wide, height: r.height); edge.draw(with: at, options: [.usesLineFragmentOrigin, .usesFontLeading]); fill.draw(with: at, options: [.usesLineFragmentOrigin, .usesFontLeading]); NSGraphicsContext.restoreGraphicsState()
        guard let g = c.makeImage() else { return nil }
        let y = big ? (box.height - CGFloat(h)) / 2 : box.height * (box.height > box.width ? 0.2 : 0.07), i = CIImage(cgImage: g).transformed(by: .init(translationX: (box.width - CGFloat(w)) / 2, y: y)); lock.withLock { drawn[key] = i }; return i
    }
    func paint(_ film: CIImage, at t: Double) -> CIImage {
        let s = shots.first { t < $0.end - 0.0005 } ?? shots[shots.count - 1], flip = CGAffineTransform(scaleX: 1, y: -1)
        var i = film.transformed(by: flip.concatenating(s.turn).concatenating(flip)); i = i.transformed(by: .init(translationX: -i.extent.minX, y: -i.extent.minY))
        let e = i.extent.size, k = max(box.width / e.width, box.height / e.height); i = i.transformed(by: .init(scaleX: k, y: k), highQualityDownsample: true)
        // In small steps with their types written out: older Swift 6.2 compilers can't work this out in one line.
        let over: CGFloat = i.extent.width - box.width, spare: CGFloat = i.extent.height - box.height
        var x: CGFloat = over / 2
        if let c = s.centre { let want: CGFloat = i.extent.width * CGFloat(c) - box.width / 2; x = min(max(want, 0), max(over, 0)) }
        i = i.transformed(by: CGAffineTransform(translationX: -x, y: -spare / 2))
        if let c = s.tint, c.count == 6 {
            // Worked out in everyday colour values, so it is applied to those too.
            i = i.applyingFilter("CILinearToSRGBToneCurve").applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: c[0], y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: c[1], z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: c[2], w: 0), "inputBiasVector": CIVector(x: c[3], y: c[4], z: c[5], w: 0)]).applyingFilter("CIColorClamp").applyingFilter("CISRGBToneCurveToLinear")
        }
        if let w = said.last(where: { t >= $0.from && t < $0.to }), let p = words(w.text, big: false) { i = p.composited(over: i) }
        for w in titles where t >= w.from && t < w.to { if let p = words(w.text, big: true) { i = p.composited(over: i) } }
        if fade > 0 { let f = min(1, max(0, min(t / fade, (total - t) / fade))); if f < 1 { i = i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: f, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: f, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: f, w: 0)]) } }
        return i.composited(over: CIImage(color: .black)).cropped(to: CGRect(origin: .zero, size: box))
    }
}

final class Painter: NSObject, AVVideoCompositing, @unchecked Sendable {
    let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA], requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    private let ctx = CIContext(options: [.cacheIntermediates: false]), space = CGColorSpace(name: CGColorSpace.coreMedia709)!        // the same one videos are read with: plain itur_709 comes out washed out
    func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}
    func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
        guard let s = r.videoCompositionInstruction as? Sheet, let out = r.renderContext.newPixelBuffer() else { r.finish(with: Fail("No picture.")); return }
        guard let b = r.sourceFrame(byTrackID: 1) else { ctx.render(CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: s.box)), to: out, bounds: CGRect(origin: .zero, size: s.box), colorSpace: space); r.finish(withComposedVideoFrame: out); return }
        ctx.render(s.paint(CIImage(cvPixelBuffer: b), at: r.compositionTime.seconds), to: out, bounds: CGRect(origin: .zero, size: s.box), colorSpace: space); r.finish(withComposedVideoFrame: out)
    }
}
