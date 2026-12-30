import Foundation
import Speech

/// Whisper, running in a small helper on this Mac. Used for the final version of each sentence.
final class Ears {
    private var proc: Process?, input: FileHandle?, output: FileHandle?, off: Timer?
    private let q = DispatchQueue(label: "ears"); private let dir = NSHomeDirectory() + "/Library/Application Support/Eve/ears"
    /// The helper is an extra that most Macs don't have. Without it, Apple's own recogniser listens to short sentences a second time.
    var there: Bool {
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_NOEARS"] != nil { return false }
        #endif
        return FileManager.default.isExecutableFile(atPath: Ears.python) && FileManager.default.fileExists(atPath: dir + "/ears.py")
    }
    private static let python = "/opt/homebrew/bin/python3"
    /// While someone talks, the recogniser guesses fast, and makes "Back" out of "next". Given the whole recording at once it is right far more often, in about a tenth of a second.
    static func again(_ pcm: Data) async -> String? {
        guard pcm.count > 3200, pcm.count <= 320_000, let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return nil }
        let t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [], attributeOptions: []), a = SpeechAnalyzer(modules: [t])
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]), f.sampleRate == 16000, f.commonFormat == .pcmFormatInt16, f.channelCount == 1, let b = Voice.buffer(Data(count: 8000) + pcm + Data(count: 48_000)) else { return nil }        // a word needs quiet around it
        #if TESTING
        if let d = ProcessInfo.processInfo.environment["JARVIS_KEEP"] { try? pcm.write(to: URL(fileURLWithPath: d + "/\(ProcessInfo.processInfo.processIdentifier)-\(Int(Date().timeIntervalSince1970 * 1000)).pcm")) }
        #endif
        let (s, c) = AsyncStream<AnalyzerInput>.makeStream(), words = Task { var o = ""; for try await r in t.results { o += String(r.text.characters) }; return o }
        do { try await a.start(inputSequence: s); c.yield(AnalyzerInput(buffer: b)); c.finish(); try await a.finalizeAndFinishThroughEndOfInput(); return lone(try await words.value) } catch { words.cancel(); return nil }
    }
    /// Words it keeps mistaking when they are said alone. Nobody says these to eve by themselves.
    static func lone(_ s: String) -> String {
        ["cause": "Pause", "paws": "Pause", "muse": "Mute", "mude": "Mute", "moot": "Mute", "on mute": "Unmute"][s.lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)] ?? s
    }
    func warm() {
        off?.invalidate(); guard there else { return }
        q.async { if self.proc?.isRunning != true { self.start() } }
    }
    /// Lets go of the memory a minute after listening stops.
    func rest() { off?.invalidate(); off = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.close() } }
    func close() { off?.invalidate(); proc?.terminate(); proc = nil }
    private func start() {
        let py = Ears.python; guard there else { return }
        let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: py); p.arguments = ["-I", dir + "/ears.py"]
        p.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]; p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        proc = p; input = i.fileHandleForWriting; output = o.fileHandleForReading; _ = fcntl(input!.fileDescriptor, F_SETNOSIGPIPE, 1)
        if line(20) == nil { p.terminate(); proc = nil }
    }
    private func line(_ secs: Double) -> [String: Any]? {
        guard let o = output else { return nil }
        var d = Data(); let end = Date().addingTimeInterval(secs)
        while Date() < end {
            var f = pollfd(fd: o.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&f, 1, 100) > 0 else { continue }
            var b = [UInt8](repeating: 0, count: 4096); let n = read(o.fileDescriptor, &b, 4096); if n <= 0 { return nil }
            d.append(contentsOf: b[0..<n]); if d.last == 10 { return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
        }
        return nil
    }
    /// 16 kHz mono sound in, words out. Nil if the helper isn't there or is too slow.
    /// One question to Whisper. Switched off when the user talks on, so old questions don't hold up the next.
    final class Ask: @unchecked Sendable { private let l = NSLock(); private var o = false; var off: Bool { get { l.withLock { o } } set { l.withLock { o = newValue } } } }
    func words(_ pcm: Data, _ ask: Ask = Ask()) async -> String? {
        if !there { return ask.off ? nil : await Ears.again(pcm) }
        return await withCheckedContinuation { c in q.async {
            if ask.off { return c.resume(returning: nil) }
            if self.proc?.isRunning != true { self.start() }
            guard self.proc?.isRunning == true, let i = self.input else { return c.resume(returning: nil) }
            var n = UInt32(pcm.count).littleEndian; var d = Data(bytes: &n, count: 4); d.append(pcm)
            guard (try? i.write(contentsOf: d)) != nil, let r = self.line(6) else { self.proc?.terminate(); self.proc = nil; return c.resume(returning: nil) }
            c.resume(returning: r["text"] as? String)
        } }
    }
}
