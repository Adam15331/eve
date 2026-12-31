import CryptoKit
import Foundation

/// Gets the strong listener onto this Mac, once, and keeps it ready while eve listens. Until it is there, Apple's two listeners do it alone.
/// It is 465 MB, too big for the app itself. It comes from Hugging Face, always the same version, and every file is checked before it is used. Only the files travel: nothing that is said ever leaves the Mac for this.
final class Strong: @unchecked Sendable {
    static let shared = Strong()
    static let from = "https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml/resolve/ee09c569f73759e6d44c9bd16766f477b2b36d39/"
    /// Name, size and SHA-256 of each file.
    static let files: [(name: String, size: Int, sum: String)] = [
        ("Preprocessor.mlmodelc/analytics/coremldata.bin", 243, "03ab3c1327a054c54c07a40325db967ec574f2c91dcc8192bfa44aa561bcf2d8"),
        ("Preprocessor.mlmodelc/coremldata.bin", 494, "d88ea1fc349459c9e100d6a96688c5b29a1f0d865f544be103001724b986b6d6"),
        ("Preprocessor.mlmodelc/metadata.json", 2974, "fb16c581ff5e1b962e7cb2181ed892cd32f9f84c12b6e80ff3e089f28e35bcbb"),
        ("Preprocessor.mlmodelc/model.mil", 27166, "3e06d16fd061294c8a75be68c43a3b1ed1f593d4a9c35249e9cdbccadc59721e"),
        ("Preprocessor.mlmodelc/weights/weight.bin", 298880, "a5f7df6c7f47147ae9486fe18cc7792f9a44d093ec3c6a11e91ef2dc363c48dc"),
        ("Encoder.mlmodelc/analytics/coremldata.bin", 243, "42e638870d73f26b332918a3496ce36793fbb413a81cbd3d16ba01328637a105"),
        ("Encoder.mlmodelc/coremldata.bin", 485, "4def7aa848599ad0e17a8b9a982edcdbf33cf92e1f4b798de32e2ca0bc74b030"),
        ("Encoder.mlmodelc/metadata.json", 2926, "58222fbc48c13c49d9715567803cd50cb9c23e4360462e0f8ffcea59a2c73c63"),
        ("Encoder.mlmodelc/model.mil", 959769, "ed7b19156ca29fa7dfd6891deb9fda4b0e8893f68597c985d135736546a43808"),
        ("Encoder.mlmodelc/weights/weight.bin", 445187200, "4adc7ad44f9d05e1bffeb2b06d3bb02861a5c7602dff63a6b494aed3bf8a6c3e"),
        ("Decoder.mlmodelc/analytics/coremldata.bin", 243, "46de1a6fe2e49d19a2125bc91acf020df7f2aea84ba821532aade8427a440b05"),
        ("Decoder.mlmodelc/coremldata.bin", 554, "d200ca07694a347f6d02a3886a062ae839831e094e443222f2e48a14945966a8"),
        ("Decoder.mlmodelc/metadata.json", 3427, "90a279b822496316458febc0ce761ab05954fadd9d66aa97bea077a35fc8f2b2"),
        ("Decoder.mlmodelc/model.mil", 13106, "7b95a5a6b672c652000348a67b6d4d92bb8e176b978c6666fe73c28a4d7ec579"),
        ("Decoder.mlmodelc/weights/weight.bin", 14429952, "27d26890221d82322c1092fd99d7b40578e435d5cf4b83c887c42603caf97aba"),
        ("JointDecision.mlmodelc/analytics/coremldata.bin", 243, "f1183ba213bb94a918c8d2cad19ab045320618f97f6ca662245b3936d7b090f7"),
        ("JointDecision.mlmodelc/coremldata.bin", 534, "e2c6752f1c8cf2d3f6f26ec93195c9bfa759ad59edf9f806696a138154f96f11"),
        ("JointDecision.mlmodelc/metadata.json", 2936, "ba8d309417b9acd4a175fdb15687de6a941db2f5b06666a60e7cf3cc8e2d3c3c"),
        ("JointDecision.mlmodelc/model.mil", 9722, "93bf82042235127cb81ab537dcae47a1c2e7e242ce4ffdaf772981b45eedc4f0"),
        ("JointDecision.mlmodelc/weights/weight.bin", 3453388, "ca22a65903a05e64137677da608077578a8606090a598abf4875fa6199aaa19d"),
        ("parakeet_vocab.json", 18762, "57019fe3c745772ca83a1b048a4bb951cd51329504ea33d4d83316b96e279a97")
    ]
    static var size: Int { files.reduce(0) { $0 + $1.size } }
    private let l = NSLock(), q = DispatchQueue(label: "strong"); private var p: Parakeet?, wanted = false, getting = false, off: DispatchWorkItem?, turn = 0, idle = 0, late = 0, job: Task<Void, Never>?
    /// Where it lives, and an "ok" beside it once everything was checked and it has run.
    let dir: URL
    init(_ d: URL? = nil) {
        #if TESTING
        dir = d ?? ProcessInfo.processInfo.environment["JARVIS_PARAKEET"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory() + "eve-no-listener")
        #else
        dir = d ?? Brain.home.appendingPathComponent("listener/parakeet-v2")
        #endif
    }
    private var mark: URL { dir.appendingPathComponent("ok") }
    var there: Bool { FileManager.default.fileExists(atPath: mark.path) }
    /// Loaded, so it can answer at once.
    var ready: Bool { l.withLock { p != nil } }
    static var on: Bool { get { UserDefaults.standard.object(forKey: "strongListener") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "strongListener") } }

    /// Called when listening starts. Takes a moment; nobody waits for it.
    func warm() {
        l.withLock { off?.cancel(); off = nil; idle += 1; wanted = true }
        q.async { [self] in guard Strong.on, there, l.withLock({ wanted && p == nil }) else { return }; do { let n = try Parakeet(dir); l.withLock { if wanted { p = n } } } catch { Log.add("strong listener didn't start"); try? FileManager.default.removeItem(at: mark) } }
    }
    /// Each new version of eve makes macOS prepare the listener again, for some 12 seconds. Done at the start, so that nobody waits for it later. After that it takes a moment.
    func prepare() { q.async { [self] in guard Strong.on, there, !ready else { return }; _ = try? Parakeet(dir) } }
    /// Lets go of its memory a minute after listening stops.
    func rest() { let n = l.withLock { () -> Int in idle += 1; return idle }, w = DispatchWorkItem { [weak self] in guard let s = self, s.l.withLock({ s.idle == n }) else { return }; s.close() }; l.withLock { off?.cancel(); off = w }; DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: w) }
    func close() { l.withLock { off?.cancel(); off = nil; wanted = false; p = nil } }
    func hear(_ pcm: Data) async -> Parakeet.Said? { guard let m = l.withLock({ p }) else { return nil }; return await m.hear(pcm) }
    /// No answer in time, three times in a row: Apple's two go on alone, so that nobody waits for it at every sentence.
    func answered(_ yes: Bool) { if l.withLock({ () -> Bool in late = yes ? 0 : late + 1; return late >= 3 }) { l.withLock { late = 0 }; close(); Log.add("strong listener too slow") } }
    func remove() {
        close(); l.withLock { turn += 1; getting = false; let was = job; was?.cancel(); job = Task.detached { [self] in await was?.value; q.sync { try? FileManager.default.removeItem(at: dir) } } }
    }
    /// Stage mode came on: what is being fetched stops, and is tried again later.
    func pause() { l.withLock { if getting { job?.cancel() } } }

    // MARK: Getting it
    /// Not over a phone's connection or in Low Data Mode, not on a full disk, not in stage mode, and never twice at once.
    private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.allowsExpensiveNetworkAccess = false; c.allowsConstrainedNetworkAccess = false; c.timeoutIntervalForRequest = 60; c.timeoutIntervalForResource = 4 * 3600; c.httpCookieStorage = nil; return URLSession(configuration: c) }()
    static func room(_ d: URL) -> Bool { let v = try? d.deletingLastPathComponent().deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]); return (v?.volumeAvailableCapacityForImportantUsage ?? 0) > 3_000_000_000 }
    /// Whether a file is all there and unchanged.
    static func good(_ f: URL, _ size: Int, _ sum: String) -> Bool {
        guard (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == size, let h = try? FileHandle(forReadingFrom: f) else { return false }; defer { try? h.close() }
        var s = SHA256(); while let d = try? h.read(upToCount: 4 << 20), !d.isEmpty { s.update(data: d) }; return s.finalize().map { String(format: "%02x", $0) }.joined() == sum
    }
    /// `began` is called only if there is something to download, `done` once it can be used.
    func get(began: @escaping @Sendable () -> Void = {}, done: @escaping @Sendable (Bool) -> Void = { _ in }) {
        guard Strong.on else { return }
        l.withLock { if getting { return }; getting = true; turn += 1; let n = turn, was = job; job = Task.detached(priority: .utility) { [self] in
            await was?.value        // being taken away comes first
            var ok = false; defer { l.withLock { if turn == n { getting = false } }; done(ok) }; if there { ok = true; return }
            do {
                let f = FileManager.default; try f.createDirectory(at: dir, withIntermediateDirectories: true); guard Strong.room(dir) else { Log.add("no room for the strong listener"); return }
                for o in (try? f.contentsOfDirectory(atPath: dir.path)) ?? [] where o.hasPrefix("part-") { if let p = Int32(o.dropFirst(5)), p != getpid(), kill(p, 0) != 0 { try? f.removeItem(at: dir.appendingPathComponent(o)) } }        // from an eve that was quit halfway
                var told = false
                for x in Strong.files {
                    try Task.checkCancellation()
                    let to = dir.appendingPathComponent(x.name); if Strong.good(to, x.size, x.sum) { continue }
                    if !told { told = true; Log.add("getting the strong listener"); began() }
                    let t = dir.appendingPathComponent("part-\(getpid())"); defer { try? f.removeItem(at: t) }
                    guard await Fetch(t, x.size).run(Strong.net, URL(string: Strong.from + x.name)!), Strong.good(t, x.size, x.sum), Strong.on else { Log.add("strong listener: a file wasn't right"); return }
                    try f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try? f.removeItem(at: to); try f.moveItem(at: t, to: to)
                }
                // The first start takes macOS some seconds. Done now, so it never happens while somebody waits for an answer.
                let m = try Parakeet(dir); guard await m.hear(Data(count: 32_000)) != nil, Strong.on, !Task.isCancelled else { Log.add("strong listener didn't start"); return }
                try Data().write(to: mark); ok = true; Log.add("strong listener ready"); l.withLock { if wanted { p = m } }
            } catch { Log.add("strong listener not there yet") }
        } }
    }
}

/// Brings one file straight to its own place. macOS's own way leaves the half it had in the temporary folder each time a download breaks off.
private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let to: URL, size: Int, l = NSLock(); private var h: FileHandle?, n = 0, c: CheckedContinuation<Bool, Never>?, over: Bool?
    init(_ to: URL, _ size: Int) { self.to = to; self.size = size }
    func run(_ s: URLSession, _ u: URL) async -> Bool {
        guard FileManager.default.createFile(atPath: to.path, contents: nil), let f = try? FileHandle(forWritingTo: to) else { return false }; h = f; defer { try? f.close() }
        let t = s.dataTask(with: u); t.delegate = self
        return await withTaskCancellationHandler { await withCheckedContinuation { k in if let o = l.withLock({ () -> Bool? in if over == nil { c = k }; return over }) { k.resume(returning: o) } else { t.resume() } } } onCancel: { t.cancel() }
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse, completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void) { go((r as? HTTPURLResponse)?.statusCode == 200 ? .allow : .cancel) }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) { n += d.count; if n > size || (try? h?.write(contentsOf: d)) == nil { t.cancel() } }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) { let ok = e == nil && n == size; l.withLock { () -> CheckedContinuation<Bool, Never>? in over = ok; defer { c = nil }; return c }?.resume(returning: ok) }        // it can be over before anybody waits
}
