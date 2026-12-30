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
        split(a); split(b); let was = pieces; var at = 0.0
        for i in pieces.indices { let l = pieces[i].length; if at >= a - 0.04, at + l <= b + 0.04 { f(&pieces[i]) }; at += l }
        // Words on screen stay with what they were on when it gets faster or slower.
        func m(_ x: Double) -> Double { var o = 0.0, n = 0.0; for (p, q) in zip(was, pieces) { if x <= o + p.length { return n + (x - o) * q.length / p.length }; o += p.length; n += q.length }; return n }
        titles = titles.map { Title(text: $0.text, from: m($0.from), to: m($0.to)) }
    }
    /// Puts the pieces in a new order. `of` says which clip each piece belongs to, and words on screen go along with the clip they were on.
    mutating func order(_ o: [Int], of clip: [Int]) {
        var starts: [Double] = [], at = 0.0; for p in pieces { starts.append(at); at += p.length }
        var new = starts; at = 0; for i in o { new[i] = at; at += pieces[i].length }
        var out: [Title] = []
        for t in titles {
            // The part of it over each piece, side by side in the new order. Parts that still touch are one again.
            var runs: [(from: Double, to: Double, over: [Int: Double])] = []
            for i in o {
                let a = max(t.from, starts[i]), b = min(t.to, starts[i] + pieces[i].length); guard b - a > 0.001 else { continue }; let x = new[i] + a - starts[i]
                if let r = runs.last, abs(r.to - x) < 0.01 { runs[runs.count - 1].to = x + b - a; runs[runs.count - 1].over[clip[i], default: 0] += b - a } else { runs.append((x, x + b - a, [clip[i]: b - a])) }
            }
            // One over several whole clips stays on each of them. One that only ran a little into the next clip stays on its own.
            func whole(_ c: Int) -> Double { pieces.indices.reduce(0) { $0 + (clip[$1] == c ? pieces[$1].length : 0) } }
            let most = runs.map { $0.to - $0.from }.max() ?? 0, keep = runs.filter { r in r.to - r.from > most - 0.001 || r.over.contains { $0.value > whole($0.key) - 0.05 } }
            out += keep.map { Title(text: t.text, from: $0.from, to: $0.to) }
        }
        titles = out; pieces = o.map { pieces[$0] }
    }

    // MARK: Listening

    /// The sound tracks of a file that are heard together: some screen recorders put the microphone in a second one. The same sound again, in another language or format, is left out.
    static func voices(_ s: AVURLAsset) async throws -> [AVAssetTrack] {
        let all = try await s.loadTracks(withMediaType: .audio); guard all.count > 1 else { return all }
        var on: [CMPersistentTrackID: Bool] = [:], kind: [CMPersistentTrackID: String] = [:]
        for t in all { let (e, l, f) = try await t.load(.isEnabled, .languageCode, .formatDescriptions); on[t.trackID] = e; kind[t.trackID] = "\(l ?? "und") \(f.first.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0)" }
        // A file can say "play only one of these". ffmpeg says so of every second track, so that alone means nothing.
        let sets = try await s.load(.trackGroups).map { g in all.filter { t in g.trackIDs.contains { $0.int32Value == t.trackID } } }
        return all.filter { t in guard let g = sets.first(where: { $0.contains { $0.trackID == t.trackID } }), let main = g.first(where: { on[$0.trackID] == true }) ?? g.first else { return true }; return main.trackID == t.trackID || kind[main.trackID] == kind[t.trackID] }
    }

    /// How loud each fiftieth of a second is, in dB.
    static func levels(_ file: String) async throws -> [Float] {
        let a = AVURLAsset(url: URL(fileURLWithPath: file)); let ts = try await voices(a); guard !ts.isEmpty else { return [] }
        let form: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        let r = try AVAssetReader(asset: a), o = ts.count == 1 ? AVAssetReaderTrackOutput(track: ts[0], outputSettings: form) : AVAssetReaderAudioMixOutput(audioTracks: ts, audioSettings: form)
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
        let s = l.sorted(); guard s.count > 25 else { return nil }; let low = s[s.count / 20]; var high = s[s.count * 9 / 10]
        // When nearly all of it is silent, look only at what stands out for three fiftieths or longer: a click is not talking.
        let floor = max(-55, low + 10), out = (1..<l.count - 1).map { min(l[$0 - 1], l[$0], l[$0 + 1]) }.filter { $0 > floor }.sorted()
        if out.count >= 5, out.count < l.count / 5 { high = max(high, out[out.count * 9 / 10]) }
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
        guard length > want + 0.05, want > 0.5 else { return }; let was = self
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
            guard z.length > s + 0.001 else { return z }
            let l = Cut(pieces: [z]).heard(sound), w = max(1, Int(s / 0.02)), bar = Cut.bar(l) ?? -40; var best = 0, top = -Float.infinity
            var sums: [Float] = [0]; for v in l { sums.append(sums.last! + max(-60, v)) }
            for i in stride(from: 0, through: max(-1, l.count - w), by: 5) {
                // Starting where someone starts to talk beats starting mid-word.
                let fresh = i > 5 && l[i..<min(i + 5, l.count)].max()! > bar && l[(i - 5)..<i].max()! < bar
                let v = (sums[i + w] - sums[i]) / Float(w) + (fresh ? 2 : 0) - (i == 0 ? 0.5 : 0); if v > top { top = v; best = i } }
            var p = z; p.from = min(z.from + Double(best) * 0.02 * z.speed, z.to - s * z.speed); p.to = p.from + s * z.speed; return p
        }
        // Words on screen go where their part went. If that part is gone, they keep their place in the order.
        titles = titles.map { t in
            let long = min(t.to - t.from, length); var from = t.from * length / was.length, at = 0.0, now = 0.0
            if let p = was.pieces.first(where: { at += $0.length; return t.from < at }) { let s = p.from + (t.from - at + p.length) * p.speed
                for q in pieces { if q.file == p.file, s >= q.from, s < q.to { from = now + (s - q.from) / q.speed; break }; now += q.length } }
            from = max(0, min(from, length - long)); return Title(text: t.text, from: from, to: from + long)
        }
        // Two that weren't up together before aren't now. One that no longer fits goes.
        let order = was.titles.indices.sorted { was.titles[$0].from < was.titles[$1].from }; var last = 0.0, end = 0.0, kept: [Title] = []
        for i in order {
            var t = titles[i]; let o = was.titles[i]; if o.from >= last - 0.01, t.from < end { let long = t.to - t.from; t.from = end; t.to = min(length, end + long) }
            last = max(last, o.to); if t.to - t.from > 0.4 { kept.append(t); end = max(end, t.to) }
        }
        titles = kept
    }
    private func zipped(_ a: [Piece], _ b: [Double]) -> [(Piece, Double)] { Array(zip(a, b)) }

    // MARK: Colour

    /// The average and the spread of red, green and blue over a piece, as it looks with its own colour change.
    static func look(_ p: Piece) async throws -> (mean: [Double], spread: [Double]) {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: p.file))); g.maximumSize = CGSize(width: 96, height: 96); g.requestedTimeToleranceBefore = .init(seconds: 0.5, preferredTimescale: 600); g.requestedTimeToleranceAfter = g.requestedTimeToleranceBefore
        var s = [0.0, 0, 0], q = [0.0, 0, 0], n = 0.0
        for k in 0..<6 {
            guard let i = try? await g.image(at: CMTime(seconds: p.from + (p.to - p.from) * (Double(k) + 0.5) / 6, preferredTimescale: 600)).image else { continue }
            var b = [UInt8](repeating: 0, count: 64 * 64 * 4)
            guard let c = CGContext(data: &b, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            c.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 64))
            for j in 0..<4096 { for h in 0..<3 { var v = Double(b[j * 4 + h]) / 255; if let c = p.tint, c.count == 6 { v = min(1, max(0, v * c[h] + c[h + 3])) }; s[h] += v; q[h] += v * v } }; n += 4096
        }
        guard n > 0 else { throw Fail("That clip's picture couldn't be read.") }
        let m = s.map { $0 / n }; return (m, (0..<3).map { max(0.02, (q[$0] / n - m[$0] * m[$0]).squareRoot()) })
    }
    static func tint(_ a: (mean: [Double], spread: [Double]), like b: (mean: [Double], spread: [Double])) -> [Double] {
        var g: [Double] = [], shift: [Double] = []
        for h in 0..<3 { let k: Double = b.spread[h] / a.spread[h], gain: Double = min(1.7, max(0.6, k)), d: Double = b.mean[h] - a.mean[h] * gain; g.append(gain); shift.append(min(0.35, max(-0.35, d))) }
        return g + shift
    }
    /// Where the faces are, from 0 at the left or bottom to 1 at the right or top, so that a crop keeps them in.
    static func faces(_ p: Piece, up: Bool = false) async -> Double? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: p.file))); g.maximumSize = CGSize(width: 640, height: 640); g.appliesPreferredTrackTransform = true; var x: [Double] = []
        for k in 0..<4 {
            guard let i = try? await g.image(at: CMTime(seconds: p.from + (p.to - p.from) * (Double(k) + 0.5) / 4, preferredTimescale: 600)).image else { continue }
            let r = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: i).perform([r])
            if let f = r.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) { x.append(up ? f.boundingBox.midY : f.boundingBox.midX) }
        }
        return x.isEmpty ? nil : x.sorted()[x.count / 2]
    }

    // MARK: Words

    /// What is said, a few words at a time, with times. All of it happens on this Mac.
    /// `hush`: the muted stretches. A word that was only guessed there is left out.
    static func listen(_ file: URL, hush: [(Double, Double)] = []) async throws -> [Title] { group(spoken(try await words(file), hush: hush)) }
    static func words(_ file: URL) async throws -> [(String, Double, Double)] {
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
        return try await read.value
    }
    /// The words that can be heard: not those said in a muted stretch. When a word ends is sure, but after a pause its start is put too early, so a word that goes on after the stretch was said after it, and is shown from there.
    static func spoken(_ words: [(String, Double, Double)], hush: [(Double, Double)]) -> [(String, Double, Double)] {
        var h: [(Double, Double)] = []; for x in hush { if let l = h.last, x.0 - l.1 < 0.02 { h[h.count - 1].1 = max(l.1, x.1) } else { h.append(x) } }
        return words.compactMap { w in
            guard let q = h.first(where: { min(w.2, $0.1) - max(w.1, $0.0) >= (w.2 - w.1) * 0.5 }) else { return w }
            return w.2 <= q.1 + 0.12 ? nil : (w.0, max(w.1, q.1), w.2)
        }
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

    /// The sound of a stretch of a file, faster or slower at the same pitch, as a file of its own. Apple's exporter can do this too, but now and then it stops for good: a 2 s clip made 3 times as fast did it nearly every time.
    private static func paced(_ s: AVURLAsset, _ ts: [AVAssetTrack], _ r: CMTimeRange, speed: Double, volume: Double, long: Double, to u: URL, stopped: () -> Bool) throws {
        let rd = try AVAssetReader(asset: s), o = AVAssetReaderAudioMixOutput(audioTracks: ts, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]); rd.timeRange = r; rd.add(o)
        guard rd.startReading() else { throw Fail("The sound couldn't be read.") }; defer { rd.cancelReading() }
        let form = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!, eng = AVAudioEngine(), pace = AVAudioUnitTimePitch(); pace.rate = Float(speed); var x: [Float] = [], i = 0, seen = 0, over = false
        let src = AVAudioSourceNode(format: form) { _, _, n, list in
            let b = UnsafeMutableAudioBufferListPointer(list), left = b[0].mData!.assumingMemoryBound(to: Float.self), right = b[1].mData!.assumingMemoryBound(to: Float.self)
            for k in 0..<Int(n) {
                while i >= x.count, !over {
                    guard let sb = o.copyNextSampleBuffer() else { over = true; break }; guard let d = CMSampleBufferGetDataBuffer(sb) else { continue }
                    // Sound that starts late stays late.
                    let gap = max(0, Int(((CMSampleBufferGetPresentationTimeStamp(sb) - r.start).seconds * 48000).rounded()) - seen) * 2, c = CMBlockBufferGetDataLength(d) / 4; x = [Float](repeating: 0, count: gap + c); i = 0; seen += x.count / 2
                    x.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: c * 4, destination: $0.baseAddress! + gap * 4) }
                }
                if i < x.count { left[k] = x[i]; right[k] = x[i + 1]; i += 2 } else { left[k] = 0; right[k] = 0 }
            }
            return noErr
        }
        eng.attach(src); eng.attach(pace); eng.connect(src, to: pace, format: form); eng.connect(pace, to: eng.mainMixerNode, format: form)
        try eng.enableManualRenderingMode(.offline, format: form, maximumFrameCount: 4096); try eng.start(); defer { eng.stop() }
        let f = try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false], commonFormat: .pcmFormatFloat32, interleaved: false), b = AVAudioPCMBuffer(pcmFormat: form, frameCapacity: 4096)!
        var need = Int((long * 48000).rounded())
        while need > 0 {
            if stopped() { throw Fail("Stopped.") }; guard try eng.renderOffline(AVAudioFrameCount(min(4096, need)), to: b) == .success, b.frameLength > 0 else { throw Fail("The speed of the sound couldn't be changed.") }
            // The loudness goes in here: a volume set in the exporter slides instead of jumping in this kind of file.
            for c in 0..<2 { let q = b.floatChannelData![c]; for k in 0..<Int(b.frameLength) { q[k] = max(-1, min(1, q[k] * Float(volume))) } }
            try f.write(from: b); need -= Int(b.frameLength)
        }
    }

    struct Made { var length: Double, size: CGSize, captions: [Title], sound: Bool }

    /// Writes the video, then opens the result to check that it is what was asked for.
    func make(_ out: URL, sound: [String: [Float]], progress: @escaping (Double) -> Void, stopped: @escaping () -> Bool) async throws -> Made {
        guard length > 0.099 else { throw Fail("Nothing would be left of the video.") }
        let c = AVMutableComposition(), v = c.addMutableTrack(withMediaType: .video, preferredTrackID: 1)!
        func t(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 60000) }
        var at = CMTime.zero, shots: [Shot] = [], used: [(piece: Piece, size: CGSize)] = [], size: CGSize?, fps: Float = 24, voice = false, spans: [(from: Double, to: Double, volume: Float)] = []
        // A track is only good while its file is held on to.
        var temps: [URL] = [], kept: [AVURLAsset] = []; defer { withExtendedLifetime(kept) {}; for u in temps { try? FileManager.default.removeItem(at: u) } }
        // One track for each kind of sound: a track with two kinds in it can slip out of step. A second sound of the same clip has its own too.
        var lanes: [(kind: String, track: AVMutableCompositionTrack)] = []
        func lane(_ k: String) -> AVMutableCompositionTrack { if let l = lanes.first(where: { $0.kind == k }) { return l.track }; let n = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!; lanes.append((k, n)); return n }
        for p in pieces {
            let s = AVURLAsset(url: URL(fileURLWithPath: p.file)); guard let sv = try await s.loadTracks(withMediaType: .video).first else { throw Fail("\"\((p.file as NSString).lastPathComponent)\" has no picture.") }
            let (n, turn, rate, whole) = try await sv.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange), r = CMTimeRange(start: t(p.from), end: t(p.to)).intersection(whole); guard r.duration.seconds > 0.02 else { continue }
            let b = CGRect(origin: .zero, size: n).applying(turn), own = CGSize(width: abs(b.width), height: abs(b.height)); if size == nil { size = own }
            fps = max(fps, rate > 1 ? min(60, rate) : 30)        // as smooth as the smoothest clip: a still screen recording can say 3
            try v.insertTimeRange(r, of: sv, at: at); let long = t(r.duration.seconds / p.speed)
            if p.speed != 1 { v.scaleTimeRange(CMTimeRange(start: at, duration: r.duration), toDuration: long) }
            var voices = try await Cut.voices(s), part = r, start = at
            if p.speed != 1, !voices.isEmpty {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("eve-pace-\(UUID().uuidString).caf"); temps.append(u)
                do { try Cut.paced(s, voices, r, speed: p.speed, volume: p.volume, long: long.seconds, to: u, stopped: stopped) } catch { throw error as? Fail ?? Fail("The speed of the sound couldn't be changed.") }
                let x = AVURLAsset(url: u); kept.append(x); voices = try await x.loadTracks(withMediaType: .audio); part = CMTimeRange(start: .zero, duration: long)
            }
            for (i, sa) in voices.enumerated() {
                let (span, form) = try await sa.load(.timeRange, .formatDescriptions), ar = part.intersection(span); guard ar.duration.seconds > 0.02 else { continue }
                let kind = p.speed != 1 ? "paced" : "\(i) " + form.map { f in f.audioStreamBasicDescription.map { "\($0.mFormatID) \($0.mSampleRate) \($0.mChannelsPerFrame) \($0.mFormatFlags) \($0.mBitsPerChannel)" } ?? "?" }.joined(separator: ",")
                start = at + (ar.start - part.start); try lane(kind).insertTimeRange(ar, of: sa, at: start); voice = voice || p.volume > 0
            }
            let end = at + long; spans.append((at.seconds, end.seconds, Float(p.volume))); shots.append(Shot(end: end.seconds, turn: turn, tint: p.tint, centre: nil)); used.append((p, own)); at = end
        }
        guard let size, !shots.isEmpty else { throw Fail("Nothing would be left of the video.") }; let total = at.seconds
        let box = shape.flatMap { Cut.shapes[$0] } ?? CGSize(width: (size.width / 2).rounded() * 2, height: (size.height / 2).rounded() * 2)
        // Every clip has its own shape: a wide one loses its sides, a tall one its top and bottom.
        for (i, u) in used.enumerated() {
            let have = u.size.width / u.size.height, want = box.width / box.height; if abs(have - want) <= 0.05 { continue }; if stopped() { throw Fail("Stopped.") }
            if have > want { shots[i].centre = await Cut.faces(u.piece) } else { shots[i].high = await Cut.faces(u.piece, up: true) }
        }
        var said: [Title] = []
        if captions {
            guard voice else { throw Fail("There is no sound in it, so there is nothing to caption.") }
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("eve-words-\(UUID().uuidString).m4a"); defer { try? FileManager.default.removeItem(at: f) }
            guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetAppleM4A) else { throw Fail("The sound couldn't be read.") }
            // It listens to what will be heard: every track of a clip together, and nothing of a muted stretch, so that a name taken out of the sound doesn't turn up in the captions. Parts made only quieter are heard in full here.
            // Sound that was paced has its loudness in it already.
            let hush = spans.filter { $0.volume < 0.02 }.map { ($0.from, $0.to) }, am = AVMutableAudioMix()
            am.inputParameters = lanes.map { l in let m = AVMutableAudioMixInputParameters(track: l.track); for s in spans where s.to - s.from > 0.001 { let k: Float = s.volume < 0.02 ? 0 : 1; m.setVolumeRamp(fromStartVolume: k, toEndVolume: k, timeRange: CMTimeRange(start: t(s.from), end: t(s.to))) }; return m }; e.audioMix = am
            try await e.export(to: f, as: .m4a); said = try await Cut.listen(f, hush: hush); if stopped() { throw Fail("Stopped.") }
            if said.isEmpty { throw Fail("No words were heard in it, so there is nothing to caption.") }
        }
        let mixes = lanes.map { AVMutableAudioMixInputParameters(track: $0.track) }; var inputs = mixes
        if let music {
            let s = AVURLAsset(url: URL(fileURLWithPath: music)); guard let sm = try await s.loadTracks(withMediaType: .audio).first else { throw Fail("That music file has no sound.") }
            let m = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!, r = try await sm.load(.timeRange); guard r.duration.seconds > 0.5 else { throw Fail("That music is too short.") }
            var x = CMTime.zero; while x < at { let d = min(r.duration, at - x); try m.insertTimeRange(CMTimeRange(start: r.start, duration: d), of: sm, at: x); x = x + d }
            // Under talking it stays in the background.
            let l = heard(sound), talks = voice && Cut.bar(l) != nil, vol = Float(musicVolume ?? (talks ? 0.16 : voice ? 0.35 : 0.8)), q = AVMutableAudioMixInputParameters(track: m), end = min(1.5, total / 4)
            q.setVolume(vol, at: .zero); q.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0, timeRange: CMTimeRange(start: t(total - end), duration: t(end))); inputs.append(q)
        }
        // The fade may run over several short pieces, each with its own loudness. Setting a volume in the middle of a ramp stops the whole app.
        let e = fade ? min(0.6, total / 5) : 0
        // Sound that was paced here has its loudness in it already, and only needs the fade.
        for (l, mix) in zip(lanes, mixes) { for var s in spans {
            if l.kind == "paced" { s.volume = 1 }
            // A volume set at one moment glides to the next one, so a muted part could still be heard. A ramp from and to the same loudness holds it level.
            let a = max(s.from, total - e), level = min(s.to, e > 0 ? total - e : s.to); if level - s.from > 0.001 { mix.setVolumeRamp(fromStartVolume: s.volume, toEndVolume: s.volume, timeRange: CMTimeRange(start: t(s.from), end: t(level))) }
            if e > 0, s.to - a > 0.001 { func v(_ x: Double) -> Float { s.volume * Float(max(0, min(1, (total - x) / e))) }; mix.setVolumeRamp(fromStartVolume: v(a), toEndVolume: v(s.to), timeRange: CMTimeRange(start: t(a), end: t(s.to))) }
        } }
        let sheet = Sheet(range: CMTimeRange(start: .zero, duration: c.duration), shots: shots, box: box, said: said, titles: titles, fade: fade ? min(0.6, total / 5) : 0, total: total)
        let vc = AVMutableVideoComposition(); vc.customVideoCompositorClass = Painter.self; vc.renderSize = box; vc.frameDuration = CMTime(value: 1000, timescale: CMTimeScale((fps * 1000).rounded())); vc.instructions = [sheet]
        vc.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; vc.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; vc.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetHighestQuality) else { throw Fail("This Mac can't write that video.") }
        e.videoComposition = vc; e.timeRange = CMTimeRange(start: .zero, duration: at); if !inputs.isEmpty { let am = AVMutableAudioMix(); am.inputParameters = inputs; e.audioMix = am }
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
struct Shot { var end: Double, turn: CGAffineTransform, tint: [Double]?, centre: Double?, high: Double? = nil }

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
        var y: CGFloat = spare / 2
        if let c = s.high { let want: CGFloat = i.extent.height * CGFloat(c) - box.height / 2; y = min(max(want, 0), max(spare, 0)) }
        i = i.transformed(by: CGAffineTransform(translationX: -x, y: -y))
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
