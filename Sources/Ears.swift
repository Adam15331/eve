import Foundation

/// Whisper, running in a small helper on this Mac. Used for the final version of each sentence.
final class Ears {
    private var proc: Process?, input: FileHandle?, output: FileHandle?, off: Timer?
    private let q = DispatchQueue(label: "ears"); private let dir = NSHomeDirectory() + "/Library/Application Support/Eve/ears"
    func warm() {
        off?.invalidate()
        q.async { if self.proc?.isRunning != true { self.start() } }
    }
    /// Lets go of the memory a minute after listening stops.
    func rest() { off?.invalidate(); off = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.close() } }
    func close() { off?.invalidate(); proc?.terminate(); proc = nil }
    private func start() {
        let py = "/opt/homebrew/bin/python3"; guard FileManager.default.isExecutableFile(atPath: py), FileManager.default.fileExists(atPath: dir + "/ears.py") else { return }
        let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: py); p.arguments = ["-I", dir + "/ears.py"]
        p.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]; p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        proc = p; input = i.fileHandleForWriting; output = o.fileHandleForReading; fcntl(input!.fileDescriptor, F_SETNOSIGPIPE, 1)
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
        await withCheckedContinuation { c in q.async {
            if ask.off { return c.resume(returning: nil) }
            if self.proc?.isRunning != true { self.start() }
            guard self.proc?.isRunning == true, let i = self.input else { return c.resume(returning: nil) }
            var n = UInt32(pcm.count).littleEndian; var d = Data(bytes: &n, count: 4); d.append(pcm)
            guard (try? i.write(contentsOf: d)) != nil, let r = self.line(6) else { self.proc?.terminate(); self.proc = nil; return c.resume(returning: nil) }
            c.resume(returning: r["text"] as? String)
        } }
    }
}
