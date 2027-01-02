import Accelerate
import CoreML
import CryptoKit
import Foundation

/// Learns the owner's voice passively from confirmed commands and separates them from TV, calls and other people.
/// Uses an on-device Core ML speaker model (WeSpeaker ResNet34, 15 MB, downloaded once from FluidInference, CC BY 4.0)
/// with a pure-Accelerate acoustic fallback (MFCC + pitch) that works immediately with no download.
/// Always fails open until enough owner samples are learned or when confidence is low.
final class Speaker: @unchecked Sendable {
    static let shared = Speaker()

    /// Whether an utterance matches the owner's voice profile.
    enum Match: String, Sendable {
        case owner, uncertain, other
    }

    /// Result of front-end isolation on a 16 kHz mono Int16 recording.
    struct Result: Sendable {
        let pcm: Data
        let match: Match
        let score: Float
    }

    /// On-disk voiceprint. Stores only compact numeric centroids, never audio or words.
    struct Profile: Codable, Sendable {
        struct Slot: Codable, Sendable {
            var centroid: [Float] = []
            var count: Int = 0
        }
        var neural = Slot()
        var acoustic = Slot()
    }

    /// Minimum confirmed owner utterances before speaker filtering activates.
    static let minSamples = 3

    /// Cosine similarity thresholds: conservative so a hoarse/noisy owner lands in `.uncertain` (fails open).
    static let neuralOwner: Float = 0.48
    static let neuralOther: Float = 0.30
    static let acousticOwner: Float = 0.72
    static let acousticOther: Float = 0.48

    /// Core ML speaker embedding model (pyannote community-1 FBank + WeSpeaker ResNet34, CC BY 4.0).
    static let from = "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/7eab74f3463c736418d0eb10296261ae581146c9/"
    static let files: [(name: String, size: Int, sum: String)] = [
        ("FBank.mlmodelc/analytics/coremldata.bin", 243, "0e8bd3a8b82ac123580989f490e4d9245127c535857630b543311268accc3f0a"),
        ("FBank.mlmodelc/coremldata.bin", 853, "57ac436bb0671cbb5527a339134d695f752eb77f7a18966b93c6835335595759"),
        ("FBank.mlmodelc/metadata.json", 3409, "2623785f5d186893b82d01e84aa33a7704ef763c3309e02055f22dc9d871ce9a"),
        ("FBank.mlmodelc/model.mil", 15667, "27aaeb21569e81bdbe2eef87789f50a37cfea800039bd134448a9417de2f30ed"),
        ("FBank.mlmodelc/weights/weight.bin", 1776896, "9e83fdd3ea78064b078069e4d9141603c61c47a27fd19e7e3142ff7476f8db36"),
        ("Embedding.mlmodelc/analytics/coremldata.bin", 243, "8d6706436639b53830b4dbe8aaf9c9a843f7f582d63e16f3cb8bb7c6ccd58682"),
        ("Embedding.mlmodelc/coremldata.bin", 704, "4a705bac27d151d9642f37609296042a15602a42253039e0921dc9e75da7e004"),
        ("Embedding.mlmodelc/metadata.json", 2818, "1854371eb6b438fb8aeac96afb45c999af7902581c06afdfcd7ff3cb1ce66be5"),
        ("Embedding.mlmodelc/model.mil", 78432, "22fa958aef72a561c21f874a07cbdcd30fdf40ee961c0bc2fb67c119273b46d3"),
        ("Embedding.mlmodelc/weights/weight.bin", 13412288, "99356b2985b8d43880a657024d941d450b38820451ccff903f76ed4e52d1868b")
    ]
    static var size: Int { files.reduce(0) { $0 + $1.size } }

    let profileURL: URL
    let dir: URL
    private let lock = NSLock()
    private let q = DispatchQueue(label: "eve.speaker", qos: .userInitiated)
    private var profile: Profile
    private var neural: NeuralEmbedder?
    private var wanted = false, getting = false, turn = 0, idle = 0
    private var off: DispatchWorkItem?, job: Task<Void, Never>?

    init(profileURL: URL? = nil, modelDir: URL? = nil) {
        #if TESTING
        let env = ProcessInfo.processInfo.environment
        self.profileURL = profileURL ?? env["JARVIS_SPEAKER_PROFILE"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory() + "eve-speaker-\(getpid()).json")
        self.dir = modelDir ?? env["JARVIS_SPEAKER_MODEL"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory() + "eve-no-speaker-model")
        #else
        self.profileURL = profileURL ?? Brain.home.appendingPathComponent("speaker-profile.json")
        self.dir = modelDir ?? Brain.home.appendingPathComponent("listener/speaker-v1")
        #endif
        self.profile = Speaker.load(self.profileURL) ?? Profile()
    }

    private var mark: URL { dir.appendingPathComponent("ok") }
    var there: Bool { FileManager.default.fileExists(atPath: mark.path) }
    var neuralReady: Bool { lock.withLock { neural != nil } }

    /// True once at least `minSamples` confirmed owner utterances have been learned.
    var ready: Bool {
        lock.withLock {
            if neural != nil && profile.neural.count >= Speaker.minSamples { return true }
            return profile.acoustic.count >= Speaker.minSamples
        }
    }

    /// Number of confirmed owner utterances learned in the active profile slot.
    var sampleCount: Int {
        lock.withLock {
            if neural != nil && profile.neural.count > 0 { return profile.neural.count }
            return profile.acoustic.count
        }
    }

    /// Clears the learned owner voiceprint.
    func reset() {
        lock.withLock { profile = Profile() }
        try? FileManager.default.removeItem(at: profileURL)
    }

    // MARK: Passive enrollment & scoring

    /// Passively learns from a confirmed owner utterance (16 kHz mono Int16 PCM).
    /// Requires at least 0.45 s of audio and rejects outliers so another person cannot poison the profile.
    func learn(_ pcm: Data) {
        let samples = Speaker.floats(pcm)
        guard samples.count >= 7200 else { return }
        let ac = AcousticEmbedder.embed(samples)
        let m = lock.withLock { neural }
        let ne = m.flatMap { try? $0.embed(samples) }
        guard ac != nil || ne != nil else { return }
        let updated: Profile? = lock.withLock {
            var changed = false
            if let ac {
                changed = Speaker.update(&profile.acoustic, with: ac, floor: Speaker.acousticOther) || changed
            }
            if let ne {
                changed = Speaker.update(&profile.neural, with: ne, floor: Speaker.neuralOther) || changed
            }
            return changed ? profile : nil
        }
        if let updated { Speaker.save(updated, to: profileURL) }
    }

    /// Scores a 16 kHz mono Int16 recording against the learned owner profile.
    func score(_ pcm: Data) -> (match: Match, score: Float) {
        let samples = Speaker.floats(pcm)
        return scoreSamples(samples)
    }

    /// Front-end segment isolation before listeners run.
    /// Drops recordings that are clearly another voice, and attenuates non-owner segments in mixed recordings.
    /// Fails open with the original PCM whenever no profile is ready or confidence is low.
    func isolate(_ pcm: Data) -> Result {
        guard ready, pcm.count >= 6400 else { return Result(pcm: pcm, match: .uncertain, score: 0) }
        let samples = Speaker.floats(pcm)
        let segs = Speaker.segments(samples)
        guard segs.count > 1 else {
            let r = scoreSamples(samples)
            if r.match == .other { return Result(pcm: Data(), match: .other, score: r.score) }
            return Result(pcm: pcm, match: r.match, score: r.score)
        }

        // Multiple speech segments separated by pauses: score each segment and silence clearly non-owner ones.
        var verdicts: [(range: Range<Int>, match: Match, score: Float)] = []
        var anyKeep = false, anyOther = false, bestMatch: Match = .uncertain, bestScore: Float = -1
        for seg in segs {
            let len = seg.upperBound - seg.lowerBound
            let r: (match: Match, score: Float)
            if len >= 5600 {
                r = scoreSamples(Array(samples[seg]))
            } else {
                r = (.uncertain, 0)
            }
            verdicts.append((seg, r.match, r.score))
            if r.match == .other {
                anyOther = true
            } else {
                anyKeep = true
                if r.match == .owner { bestMatch = .owner }
                if r.score > bestScore { bestScore = r.score }
            }
        }
        if !anyKeep {
            let top = verdicts.map(\.score).max() ?? 0
            return Result(pcm: Data(), match: .other, score: top)
        }
        if !anyOther {
            return Result(pcm: pcm, match: bestMatch, score: max(0, bestScore))
        }

        // Attenuate only the non-owner segments with a 15 ms cosine fade so listeners hear clean owner speech.
        var ints = [Int16](repeating: 0, count: pcm.count / 2)
        let byteCount = ints.count * 2
        _ = ints.withUnsafeMutableBytes { pcm.copyBytes(to: $0, count: byteCount) }
        let fade = 240
        for v in verdicts where v.match == .other {
            let lo = max(0, v.range.lowerBound)
            let hi = min(ints.count, v.range.upperBound)
            guard hi > lo else { continue }
            for i in lo..<hi {
                let dStart = i - lo
                let dEnd = hi - 1 - i
                if dStart < fade {
                    let g = 0.5 * (1 + cos(Float.pi * Float(dStart) / Float(fade)))
                    ints[i] = Int16(Float(ints[i]) * g)
                } else if dEnd < fade {
                    let g = 0.5 * (1 + cos(Float.pi * Float(dEnd) / Float(fade)))
                    ints[i] = Int16(Float(ints[i]) * g)
                } else {
                    ints[i] = 0
                }
            }
        }
        let cleaned = ints.withUnsafeBytes { Data($0) }
        return Result(pcm: cleaned, match: bestMatch, score: max(0, bestScore))
    }

    private func scoreSamples(_ samples: [Float]) -> (match: Match, score: Float) {
        guard samples.count >= 5600 else { return (.uncertain, 0) }
        let snap = lock.withLock { (neural, profile.neural, profile.acoustic) }
        if let model = snap.0, snap.1.count >= Speaker.minSamples, !snap.1.centroid.isEmpty {
            if let emb = try? model.embed(samples) {
                let s = Speaker.cosine(emb, snap.1.centroid)
                let m: Match = s >= Speaker.neuralOwner ? .owner : s < Speaker.neuralOther ? .other : .uncertain
                return (m, s)
            }
        }
        if snap.2.count >= Speaker.minSamples, !snap.2.centroid.isEmpty {
            if let emb = AcousticEmbedder.embed(samples) {
                let s = Speaker.cosine(emb, snap.2.centroid)
                let m: Match = s >= Speaker.acousticOwner ? .owner : s < Speaker.acousticOther ? .other : .uncertain
                return (m, s)
            }
        }
        return (.uncertain, 0)
    }

    private static func update(_ slot: inout Profile.Slot, with emb: [Float], floor: Float) -> Bool {
        guard !emb.isEmpty else { return false }
        if slot.count == 0 || slot.centroid.count != emb.count {
            slot.centroid = emb
            slot.count = 1
            return true
        }
        let sim = cosine(slot.centroid, emb)
        if sim < floor { return false }
        let alpha: Float = slot.count < minSamples ? 1.0 / Float(slot.count + 1) : 0.08
        var next = [Float](repeating: 0, count: emb.count)
        let keep = 1 - alpha
        for i in 0..<emb.count { next[i] = slot.centroid[i] * keep + emb[i] * alpha }
        guard let norm = normalize(next) else { return false }
        slot.centroid = norm
        slot.count = min(slot.count + 1, 10_000)
        return true
    }

    // MARK: Core ML model lifecycle & one-time download

    func warm() {
        lock.withLock { off?.cancel(); off = nil; idle += 1; wanted = true }
        q.async { [self] in
            guard Strong.on, there, lock.withLock({ wanted && neural == nil }) else { return }
            do {
                let m = try NeuralEmbedder(dir)
                lock.withLock { if wanted { neural = m } }
            } catch {
                Log.add("speaker model didn't start")
                try? FileManager.default.removeItem(at: mark)
            }
        }
    }

    func prepare() {
        q.async { [self] in
            guard Strong.on, there, !neuralReady else { return }
            _ = try? NeuralEmbedder(dir)
        }
    }

    func rest() {
        let n = lock.withLock { () -> Int in idle += 1; return idle }
        let w = DispatchWorkItem { [weak self] in
            guard let s = self, s.lock.withLock({ s.idle == n }) else { return }
            s.close()
        }
        lock.withLock { off?.cancel(); off = w }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: w)
    }

    func close() {
        lock.withLock { off?.cancel(); off = nil; wanted = false; neural = nil }
    }

    func pause() {
        lock.withLock { if getting { job?.cancel() } }
    }

    func remove() {
        close()
        lock.withLock {
            turn += 1; getting = false
            let was = job; was?.cancel()
            job = Task.detached { [self] in
                await was?.value
                q.sync { try? FileManager.default.removeItem(at: dir) }
            }
        }
    }

    private static let net: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.allowsExpensiveNetworkAccess = false
        c.allowsConstrainedNetworkAccess = false
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 1800
        c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    /// Downloads the 15 MB Core ML speaker model once in the background, checking every file's SHA-256.
    func get(done: @escaping @Sendable (Bool) -> Void = { _ in }) {
        guard Strong.on else { return }
        lock.withLock {
            if getting { return }
            getting = true; turn += 1
            let n = turn, was = job
            job = Task.detached(priority: .utility) { [self] in
                await was?.value
                var ok = false
                defer { lock.withLock { if turn == n { getting = false } }; done(ok) }
                if there { ok = true; return }
                do {
                    let f = FileManager.default
                    try f.createDirectory(at: dir, withIntermediateDirectories: true)
                    guard Strong.room(dir) else { return }
                    for o in (try? f.contentsOfDirectory(atPath: dir.path)) ?? [] where o.hasPrefix("part-") {
                        if let p = Int32(o.dropFirst(5)), p != getpid(), kill(p, 0) != 0 {
                            try? f.removeItem(at: dir.appendingPathComponent(o))
                        }
                    }
                    for x in Speaker.files {
                        try Task.checkCancellation()
                        let to = dir.appendingPathComponent(x.name)
                        if Strong.good(to, x.size, x.sum) { continue }
                        let t = dir.appendingPathComponent("part-\(getpid())")
                        defer { try? f.removeItem(at: t) }
                        guard await SpeakerFetch(t, x.size).run(Speaker.net, URL(string: Speaker.from + x.name)!),
                              Strong.good(t, x.size, x.sum), Strong.on else {
                            Log.add("speaker model: a file wasn't right")
                            return
                        }
                        try f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? f.removeItem(at: to)
                        try f.moveItem(at: t, to: to)
                    }
                    let m = try NeuralEmbedder(dir)
                    guard Strong.on, !Task.isCancelled else { return }
                    try Data().write(to: mark)
                    ok = true
                    Log.add("speaker model ready")
                    lock.withLock { if wanted { neural = m } }
                } catch {
                    Log.add("speaker model not there yet")
                }
            }
        }
    }

    // MARK: Signal helpers

    static func floats(_ pcm: Data) -> [Float] {
        let n = pcm.count / 2
        guard n > 0 else { return [] }
        var s = [Int16](repeating: 0, count: n)
        _ = s.withUnsafeMutableBytes { pcm.copyBytes(to: $0, count: n * 2) }
        var x = [Float](repeating: 0, count: n)
        vDSP_vflt16(s, 1, &x, 1, vDSP_Length(n))
        vDSP.multiply(Float(1) / 32768, x, result: &x)
        return x
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(a.count))
        return dot.isFinite ? max(-1, min(1, dot)) : 0
    }

    static func normalize(_ v: [Float]) -> [Float]? {
        var sq: Float = 0
        vDSP_svesq(v, 1, &sq, vDSP_Length(v.count))
        let norm = sqrt(sq)
        guard norm.isFinite, norm > 1e-6 else { return nil }
        var out = [Float](repeating: 0, count: v.count)
        var inv = 1 / norm
        vDSP_vsmul(v, 1, &inv, &out, 1, vDSP_Length(v.count))
        return out
    }

    /// Splits a 16 kHz Float32 utterance into contiguous voiced segments separated by pauses >= 0.22 s.
    static func segments(_ x: [Float]) -> [Range<Int>] {
        let step = 320 // 20 ms
        let frames = x.count / step
        guard frames >= 10 else { return x.isEmpty ? [] : [0..<x.count] }
        var rms = [Float](repeating: 0, count: frames)
        var peak: Float = 0
        for i in 0..<frames {
            let r = vDSP.rootMeanSquare(x[(i * step)..<((i + 1) * step)])
            rms[i] = r
            if r > peak { peak = r }
        }
        let thr = max(Float(0.005), peak * 0.12)
        let gapLimit = 11 // 220 ms pause splits segments
        var segs: [Range<Int>] = []
        var start: Int? = nil, quiet = 0
        for i in 0..<frames {
            if rms[i] >= thr {
                if start == nil { start = i }
                quiet = 0
            } else if let s = start {
                quiet += 1
                if quiet >= gapLimit {
                    let end = i - quiet + 1
                    segs.append((s * step)..<min(x.count, end * step))
                    start = nil; quiet = 0
                }
            }
        }
        if let s = start {
            let end = frames - quiet
            if end > s { segs.append((s * step)..<min(x.count, end * step)) }
        }
        return segs
    }

    private static func load(_ u: URL) -> Profile? {
        guard let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Profile.self, from: d)
    }

    private static func save(_ p: Profile, to u: URL) {
        guard let d = try? JSONEncoder().encode(p) else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: u, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
    }

    // MARK: Tier 1 — Core ML WeSpeaker ResNet34 embedder

    private final class NeuralEmbedder: @unchecked Sendable {
        private let fbank: MLModel, embedding: MLModel
        private let windowSamples = 160_000
        private let weightFrames = 589

        init(_ dir: URL) throws {
            let fc = MLModelConfiguration(); fc.computeUnits = .cpuOnly
            fbank = try MLModel(contentsOf: dir.appendingPathComponent("FBank.mlmodelc"), configuration: fc)
            let ec = MLModelConfiguration(); ec.computeUnits = .cpuAndNeuralEngine
            embedding = try MLModel(contentsOf: dir.appendingPathComponent("Embedding.mlmodelc"), configuration: ec)
        }

        func embed(_ samples: [Float]) throws -> [Float]? {
            let slice: [Float] = samples.count > windowSamples ? Array(samples.suffix(windowSamples)) : samples
            let audio = try MLMultiArray(shape: [1, 1, NSNumber(value: windowSamples)], dataType: .float32)
            memset(audio.dataPointer, 0, audio.count * 4)
            let ap = audio.dataPointer.assumingMemoryBound(to: Float.self)
            for i in 0..<slice.count { ap[i] = slice[i] }

            let weights = try MLMultiArray(shape: [1, NSNumber(value: weightFrames)], dataType: .float32)
            memset(weights.dataPointer, 0, weights.count * 4)
            let wp = weights.dataPointer.assumingMemoryBound(to: Float.self)

            let perFrame = Float(windowSamples) / Float(weightFrames)
            var frameRMS = [Float](repeating: 0, count: weightFrames)
            var peak: Float = 0
            for f in 0..<weightFrames {
                let lo = Int(Float(f) * perFrame)
                if lo >= slice.count { break }
                let hi = min(slice.count, Int(Float(f + 1) * perFrame))
                if hi <= lo { continue }
                let r = vDSP.rootMeanSquare(slice[lo..<hi])
                frameRMS[f] = r
                if r > peak { peak = r }
            }
            let thr = max(Float(0.006), peak * 0.12)
            var active = 0
            for f in 0..<weightFrames {
                if frameRMS[f] >= thr { wp[f] = 1; active += 1 }
            }
            guard active >= 18 else { return nil }

            let fbOut = try fbank.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": audio]))
            guard let feats = fbOut.featureValue(for: "fbank_features")?.multiArrayValue else { return nil }
            let emOut = try embedding.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "fbank_features": feats,
                "weights": weights
            ]))
            guard let vec = emOut.featureValue(for: "embedding")?.multiArrayValue, vec.count >= 64 else { return nil }
            var out = [Float](repeating: 0, count: vec.count)
            for i in 0..<vec.count { out[i] = vec[i].floatValue }
            return Speaker.normalize(out)
        }
    }

    // MARK: Tier 2 — Pure-Accelerate acoustic embedder (MFCC + pitch, < 1 ms, zero download)

    enum AcousticEmbedder {
        private static let frameLen = 400      // 25 ms at 16 kHz
        private static let hop = 160           // 10 ms at 16 kHz
        private static let fftSize = 512
        private static let log2n = vDSP_Length(9)
        private static let halfFFT = 256
        private static let numMel = 24
        private static let numMFCC = 16        // C1..C16 (C0 dropped for loudness invariance)

        private static let hann: [Float] = {
            var w = [Float](repeating: 0, count: frameLen)
            vDSP_hann_window(&w, vDSP_Length(frameLen), Int32(vDSP_HANN_NORM))
            return w
        }()

        private static let melBank: [[(bin: Int, weight: Float)]] = {
            func hzToMel(_ f: Float) -> Float { 2595 * log10(1 + f / 700) }
            func melToHz(_ m: Float) -> Float { 700 * (pow(Float(10), m / 2595) - 1) }
            let lo = hzToMel(80), hi = hzToMel(7600)
            var pts = [Float](repeating: 0, count: numMel + 2)
            for i in 0..<(numMel + 2) { pts[i] = lo + (hi - lo) * Float(i) / Float(numMel + 1) }
            let bins = pts.map { Int(floor(Float(fftSize + 1) * melToHz($0) / 16000)) }
            var bank: [[(bin: Int, weight: Float)]] = []
            for m in 1...numMel {
                let left = bins[m - 1], center = bins[m], right = bins[m + 1]
                var taps: [(Int, Float)] = []
                if center > left {
                    for b in max(1, left)..<min(halfFFT, center) {
                        taps.append((b, Float(b - left) / Float(center - left)))
                    }
                }
                if right > center {
                    for b in max(1, center)..<min(halfFFT, right) {
                        taps.append((b, Float(right - b) / Float(right - center)))
                    }
                }
                bank.append(taps)
            }
            return bank
        }()

        private static let dct: [[Float]] = {
            let scale = sqrt(Float(2) / Float(numMel))
            var mat: [[Float]] = []
            for c in 1...numMFCC {
                var row = [Float](repeating: 0, count: numMel)
                for m in 0..<numMel {
                    row[m] = scale * cos(Float.pi * Float(c) * (Float(m) + 0.5) / Float(numMel))
                }
                mat.append(row)
            }
            return mat
        }()

        static func embed(_ samples: [Float]) -> [Float]? {
            guard samples.count >= frameLen + hop * 20 else { return nil }
            let numFrames = (samples.count - frameLen) / hop + 1
            var rms = [Float](repeating: 0, count: numFrames)
            var peak: Float = 0
            for f in 0..<numFrames {
                let lo = f * hop
                let r = vDSP.rootMeanSquare(samples[lo..<(lo + frameLen)])
                rms[f] = r
                if r > peak { peak = r }
            }
            let thr = max(Float(0.005), peak * 0.15)
            guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
            defer { vDSP_destroy_fftsetup(setup) }

            var frame = [Float](repeating: 0, count: fftSize)
            var real = [Float](repeating: 0, count: halfFFT)
            var imag = [Float](repeating: 0, count: halfFFT)
            var mag = [Float](repeating: 0, count: halfFFT)
            var logMel = [Float](repeating: 0, count: numMel)

            var mfccSum = [Float](repeating: 0, count: numMFCC)
            var mfccSq = [Float](repeating: 0, count: numMFCC)
            var pitchSum: Float = 0, pitchSq: Float = 0, pitchCount = 0
            var centSum: Float = 0, tiltSum: Float = 0, active = 0

            for f in 0..<numFrames where rms[f] >= thr {
                let lo = f * hop
                // Pre-emphasis + Hann window into zero-padded 512-sample buffer
                frame[0] = samples[lo] * hann[0]
                for i in 1..<frameLen {
                    frame[i] = (samples[lo + i] - 0.97 * samples[lo + i - 1]) * hann[i]
                }
                for i in frameLen..<fftSize { frame[i] = 0 }

                for i in 0..<halfFFT {
                    real[i] = frame[2 * i]
                    imag[i] = frame[2 * i + 1]
                }
                real.withUnsafeMutableBufferPointer { rp in
                    imag.withUnsafeMutableBufferPointer { ip in
                        var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                        vDSP_zvmags(&split, 1, &mag, 1, vDSP_Length(halfFFT))
                    }
                }
                mag[0] = real[0] * real[0]

                for m in 0..<numMel {
                    var e: Float = 1e-10
                    for tap in melBank[m] { e += mag[tap.bin] * tap.weight }
                    logMel[m] = log(e)
                }

                for c in 0..<numMFCC {
                    var v: Float = 0
                    vDSP_dotpr(dct[c], 1, logMel, 1, &v, vDSP_Length(numMel))
                    mfccSum[c] += v
                    mfccSq[c] += v * v
                }

                // Spectral centroid & tilt
                var weighted: Float = 0, total: Float = 1e-10, lowE: Float = 1e-10, highE: Float = 1e-10
                for b in 1..<halfFFT {
                    let p = mag[b]
                    total += p
                    weighted += Float(b) * p
                    if b < 32 { lowE += p } else { highE += p }
                }
                centSum += (weighted / total) / Float(halfFFT)
                tiltSum += log(lowE / highE) * 0.1

                // Pitch (F0) via autocorrelation on un-preemphasized windowed frame (70 Hz .. 420 Hz)
                if let f0 = estimateF0(samples, start: lo) {
                    let lp = log2(f0 / Float(100))
                    pitchSum += lp
                    pitchSq += lp * lp
                    pitchCount += 1
                }
                active += 1
            }

            guard active >= 20 else { return nil }
            let n = Float(active)
            var out = [Float](repeating: 0, count: numMFCC * 2 + 4)
            for c in 0..<numMFCC {
                let mean = mfccSum[c] / n
                let variance = max(0, mfccSq[c] / n - mean * mean)
                out[c] = mean
                out[numMFCC + c] = sqrt(variance) * 0.5
            }
            if pitchCount >= 5 {
                let pn = Float(pitchCount)
                let pMean = pitchSum / pn
                let pStd = sqrt(max(0, pitchSq / pn - pMean * pMean))
                out[numMFCC * 2] = pMean * 2.2
                out[numMFCC * 2 + 1] = pStd * 0.6
            }
            out[numMFCC * 2 + 2] = (centSum / n) * 2.0
            out[numMFCC * 2 + 3] = (tiltSum / n) * 0.8
            return Speaker.normalize(out)
        }

        private static func estimateF0(_ x: [Float], start: Int) -> Float? {
            let len = frameLen
            return x.withUnsafeBufferPointer { buf -> Float? in
                guard let base = buf.baseAddress else { return nil }
                let ptr = base + start
                var energy: Float = 0
                vDSP_svesq(ptr, 1, &energy, vDSP_Length(len))
                guard energy > 1e-5 else { return nil }
                var bestLag = 0, bestCorr: Float = 0
                // Lags 38..228 correspond to ~421 Hz down to ~70 Hz at 16 kHz.
                for lag in stride(from: 38, through: 228, by: 2) {
                    var c: Float = 0
                    let count = len - lag
                    vDSP_dotpr(ptr, 1, ptr + lag, 1, &c, vDSP_Length(count))
                    let norm = c / energy
                    if norm > bestCorr { bestCorr = norm; bestLag = lag }
                }
                guard bestCorr > 0.35, bestLag > 0 else { return nil }
                return Float(16000) / Float(bestLag)
            }
        }
    }
}

/// Downloads one file directly to disk without leaving partial copies in the temporary folder.
private final class SpeakerFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let to: URL, size: Int, l = NSLock()
    private var h: FileHandle?, n = 0, c: CheckedContinuation<Bool, Never>?, over: Bool?
    init(_ to: URL, _ size: Int) { self.to = to; self.size = size }
    func run(_ s: URLSession, _ u: URL) async -> Bool {
        guard FileManager.default.createFile(atPath: to.path, contents: nil),
              let f = try? FileHandle(forWritingTo: to) else { return false }
        h = f; defer { try? f.close() }
        let t = s.dataTask(with: u); t.delegate = self
        return await withTaskCancellationHandler {
            await withCheckedContinuation { k in
                if let o = l.withLock({ () -> Bool? in if over == nil { c = k }; return over }) {
                    k.resume(returning: o)
                } else {
                    t.resume()
                }
            }
        } onCancel: { t.cancel() }
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse, completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void) {
        go((r as? HTTPURLResponse)?.statusCode == 200 ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) {
        n += d.count; if n > size || (try? h?.write(contentsOf: d)) == nil { t.cancel() }
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        let ok = e == nil && n == size
        l.withLock { () -> CheckedContinuation<Bool, Never>? in over = ok; defer { c = nil }; return c }?.resume(returning: ok)
    }
}
