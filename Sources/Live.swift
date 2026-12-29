import AppKit
import ScreenCaptureKit
import VideoToolbox

/// An up-to-date view of the screen, kept in memory only while Eve is open. It is never saved.
/// A picture leaves this Mac only as part of a request. Password managers and Eve itself are left out of it.
final class Live: NSObject, SCStreamOutput, SCStreamDelegate {
    private let lock = NSLock(), line = DispatchQueue(label: "live", qos: .userInitiated)
    private var stream: SCStream?, frame: CVPixelBuffer?, grid: [UInt8] = [], movedAt = Date(), shown: CGDirectDisplayID = 0, hidden: Set<pid_t> = []
    // Main thread only.
    private var want = false, refused = false, quick = false, turn = 0, tries = 0, target: CGDirectDisplayID = 0, seen: [NSObjectProtocol] = []
    private(set) var frames = 0, drawnAt = Date()

    static func size(_ d: SCDisplay) -> (Int, Int) { let k = max(1, CGFloat(max(d.width, d.height)) / Screen.side); return (Int(CGFloat(d.width) / k), Int(CGFloat(d.height) / k)) }
    static var vaults: Set<pid_t> { Set(NSWorkspace.shared.runningApplications.filter { Safety.vaults.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier)) }

    /// What may be seen of a display.
    static func view(_ id: CGDirectDisplayID) async throws -> (filter: SCContentFilter, display: SCDisplay, hidden: Set<pid_t>) {
        #if TESTING
        if Screen.practice {        // only this test's own windows
            let c: SCShareableContent = try await withCheckedThrowingContinuation { k in SCShareableContent.getCurrentProcessShareableContent { c, e in if let c { k.resume(returning: c) } else { k.resume(throwing: e!) } } }
            guard let d = c.displays.first(where: { $0.displayID == id }) ?? c.displays.first else { throw Fail("No screen found.") }
            return (SCContentFilter(display: d, including: c.windows.filter { $0.title == "Practice" }), d, vaults)
        }
        #endif
        guard Screen.sight else { throw Fail(Tools.blind) }        // or macOS would ask the user every time
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let d = c.displays.first(where: { $0.displayID == id }) ?? c.displays.first else { throw Fail("No screen found.") }
        let hide = c.applications.filter { $0.processID == getpid() || Safety.vaults.contains($0.bundleIdentifier) }
        return (SCContentFilter(display: d, excludingApplications: hide, exceptingWindows: []), d, Set(hide.map(\.processID)))
    }

    // MARK: On and off
    /// Safe to call from anywhere; at once when already on the main thread.
    private func main(_ f: @escaping @MainActor () -> Void) { if Thread.isMainThread { MainActor.assumeIsolated(f) } else { DispatchQueue.main.async { MainActor.assumeIsolated(f) } } }
    func start() { main { self.begin() } }
    func stop() { main { self.finish() } }
    func pace(_ fast: Bool) { main { self.speed(fast) } }
    func follow(_ id: CGDirectDisplayID) { main { if id != self.target { self.target = id; self.open() } } }
    @MainActor private func begin() {
        want = true; refused = false; tries = 0
        if seen.isEmpty {
            let n = NSWorkspace.shared.notificationCenter
            seen = [n.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] x in
                let a = x.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if Safety.vaults.contains(a?.bundleIdentifier ?? "") { MainActor.assumeIsolated { self?.open() } }
            }, n.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.look() }
            }, NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.open() } }]
        }
        if target == 0 { target = CGMainDisplayID() }
        if stream == nil { open() }; look()
    }
    @MainActor private func finish() { want = false; turn += 1; if let s = drop() { Log.add("live view off"); Task { try? await s.stopCapture() } } }

    /// Watches the display the front window is on.
    private func look() { DispatchQueue.global(qos: .utility).async { self.follow(Screen.home()) } }

    /// Looks more often while Eve is working.
    @MainActor private func speed(_ fast: Bool) {
        guard fast != quick else { return }; quick = fast
        guard let s = lock.withLock({ stream }), let (w, h) = last else { return }
        Task { try? await s.updateConfiguration(self.setup(w, h)) }
    }
    private var last: (Int, Int)?
    private var whole = CGRect.zero
    private func setup(_ w: Int, _ h: Int) -> SCStreamConfiguration {
        let c = SCStreamConfiguration(); c.sourceRect = whole; c.width = w; c.height = h; c.showsCursor = true; c.pixelFormat = kCVPixelFormatType_32BGRA; c.queueDepth = 4
        c.minimumFrameInterval = CMTime(value: 1, timescale: quick ? 15 : 4); return c
    }
    @discardableResult private func drop() -> SCStream? { lock.withLock { let s = stream; stream = nil; frame = nil; grid = []; return s } }

    @MainActor private func open() {
        turn += 1; let mine = turn, old = drop(), id = target
        guard want, !refused, Screen.sight else { if let old { Task { try? await old.stopCapture() } }; return }
        Task { @MainActor in
            if let old { try? await old.stopCapture() }
            do {
                let v = try await Live.view(id); guard mine == turn else { return }
                let (w, h) = Live.size(v.display); whole = CGRect(x: 0, y: 0, width: v.display.width, height: v.display.height)
                let s = SCStream(filter: v.filter, configuration: setup(w, h), delegate: self); last = (w, h)
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: line)
                lock.withLock { stream = s; shown = v.display.displayID; hidden = v.hidden; movedAt = Date() }
                try await s.startCapture()
                guard mine == turn else { try? await s.stopCapture(); return }
                tries = 0; Log.add("live view on")
            } catch { if mine == turn { failed(error) } }
        }
    }
    @MainActor private func failed(_ e: Error) {
        drop(); Log.add("live view lost")
        if (e as? SCStreamError)?.code == .userStopped { refused = true; return }        // stopped from the menu bar: off until Eve is opened again
        tries += 1; let mine = turn
        if want, tries <= 5 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(tries) * 2) { if mine == self.turn { self.open() } } }
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { if self.lock.withLock({ self.stream === s }) { self.failed(e) } } }

    // MARK: Each picture
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, let p = CMSampleBufferGetImageBuffer(b) else { return }      // unchanged screens send no picture
        let g = Live.grey(p)
        lock.withLock {
            guard stream === s else { return }
            if Screen.differ(grid, g) >= 0.4 { movedAt = Date() }
            // Eve's own windows aren't in the picture. One that comes only because they moved is not a change.
            let same = (info[.dirtyRects] as? [Any])?.isEmpty == true && grid == g
            frame = p; grid = g; frames += 1; if !same { drawnAt = Date() }
        }
    }
    /// 64 by 40 brightness values, only for noticing movement.
    static func grey(_ p: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        guard let a = CVPixelBufferGetBaseAddress(p)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let w = CVPixelBufferGetWidth(p), h = CVPixelBufferGetHeight(p), row = CVPixelBufferGetBytesPerRow(p); guard w >= 256, h >= 160 else { return [] }
        var out = [UInt8](repeating: 0, count: 64 * 40)
        for y in 0..<40 { for x in 0..<64 {
            var sum = 0
            for j in 0..<4 { for i in 0..<4 { let q = ((y * 4 + j) * h / 160) * row + ((x * 4 + i) * w / 256) * 4; sum += Int(a[q]) + 2 * Int(a[q + 1]) + Int(a[q + 2]) } }
            out[y * 64 + x] = UInt8(sum / 64)
        } }
        return out
    }

    // MARK: Using it
    /// The screen right now, or nil if a fresh picture has to be taken instead.
    func picture(_ id: CGDirectDisplayID) -> CGImage? {
        if Back.here != nil { return nil }        // what the user is doing in front says nothing about the job behind it
        guard Live.vaults.isSubset(of: lock.withLock { hidden }), let p = lock.withLock({ stream != nil && shown == id ? frame : nil }) else { return nil }
        var i: CGImage?; VTCreateCGImageFromCVPixelBuffer(p, options: nil, imageOut: &i); return i
    }
    /// When the screen last visibly moved. Nil when nothing is being watched.
    func moved(_ id: CGDirectDisplayID) -> Date? {
        if Back.here != nil { return nil }
        #if TESTING
        if let fakeMoved { return fakeMoved() }
        #endif
        return lock.withLock { stream != nil && shown == id && frame != nil ? movedAt : nil } }
    /// When anything at all was last drawn, however small. Screens where nothing changes send no pictures.
    func drawn(_ id: CGDirectDisplayID) -> Date? {
        if Back.here != nil { return nil }
        #if TESTING
        if fakeMoved != nil { return fakeDrawn?() }
        #endif
        return lock.withLock { stream != nil && shown == id && frame != nil ? drawnAt : nil }
    }
    #if TESTING
    var fakeMoved: (() -> Date?)?, fakeDrawn: (() -> Date?)?
    #endif
}
