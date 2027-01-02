import AVFoundation
import CoreAudio

/// Takes the Mac's own sound, like a song from its speakers, out of what the microphone hears, the way calls do. Then the user can be heard over it.
/// macOS needs most of a second to get that going, and the ordinary microphone stops meanwhile. A second recorder fills that gap, so no words are lost.
enum Echo {
    /// It didn't work. Often only for a moment, such as while a video player is just starting its own sound, so it is tried again. After four times, or when it only gives silence, the ordinary microphone it is for a while.
    static var broken: Bool { get { Date() < until } set { if newValue { fails += 1; until = Date().addingTimeInterval(fails < 4 ? 1.5 : 300); if fails >= 4 { fails = 0 } } else { fails = 0; until = .distantPast } } }
    private static var until = Date.distantPast, fails = 0
    /// Only silence came out. Once may be bad luck, so it is tried again after five minutes; twice is this Mac.
    static func silent() { silences += 1; until = silences < 2 ? Date().addingTimeInterval(300) : .distantFuture }
    private static var silences = 0
    #if TESTING
    static func forget() { silences = 0; fails = 0; until = .distantPast }
    static var again: Double { until.timeIntervalSinceNow }
    #endif
    /// Whether a microphone still gives sound. Even a silent room is never exactly nothing: that is a microphone that has died.
    struct Alive {
        static let patience = 4.0
        private(set) var last: Date
        init(_ now: Date = Date()) { last = now }
        mutating func hear(_ sound: Bool, _ now: Date = Date()) { if sound { last = now } }
        func dead(_ now: Date = Date()) -> Bool { now.timeIntervalSince(last) > Alive.patience }
    }
    /// Asked of the sound as it comes in, before noise is taken out of it.
    static func sounds(_ b: AVAudioPCMBuffer) -> Bool {
        guard let p = b.floatChannelData?[0] else { return true }
        for i in 0..<Int(b.frameLength) where abs(p[i]) > 1e-7 { return true }
        return false
    }
    #if TESTING || ASKS
    static var fake: Bool? = ProcessInfo.processInfo.environment["JARVIS_ECHO"].map { $0 == "1" }
    #endif
    /// Something is coming out of speakers, so the microphone hears it too. With Bluetooth or headphones it doesn't.
    static func playing() -> Bool {
        #if TESTING
        return fake ?? false
        #else
        #if ASKS
        if let fake { return fake }
        #endif
        return Songs.speakers() && (Songs.state.on || busy()) && !muted()
        #endif
    }
    /// The Mac's sound is off, so there is nothing to take out. Its way of doing that then gives only silence, and eve would be deaf for some seconds.
    private static func muted() -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), d = AudioObjectID(0), n = UInt32(4), v: UInt32 = 0
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &d) == noErr else { return false }
        a.mSelector = kAudioDevicePropertyMute; a.mScope = kAudioObjectPropertyScopeOutput; n = 4
        return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr && v != 0
    }
    /// Any app is using the speakers. Only asks macOS whether, not which or what.
    private static func busy() -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), d = AudioObjectID(0), n = UInt32(4), v: UInt32 = 0
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &d) == noErr else { return false }
        a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere; n = 4
        return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr && v != 0
    }
    /// A sentence heard this way is the user's, unless it is much softer than they are: that could be what is left of a song.
    static func theirs(since: Date?, top: Float, usual: Float, now: Date = Date()) -> Bool { since.map { now.timeIntervalSince($0) > 1 } ?? false && top >= usual * 0.4 }

    /// The microphone without the Mac's own sound. Takes half a second or more, so never on the main thread.
    static func microphone(_ f: AVAudioFormat, _ give: @escaping (AVAudioPCMBuffer) -> Void) throws -> AVAudioEngine {
        let e = AVAudioEngine(), n = e.inputNode; try n.setVoiceProcessingEnabled(true)
        // The song stays nearly as loud as it was, and eve does its own sums about how loud the user is.
        n.isVoiceProcessingAGCEnabled = false; n.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        #if TESTING
        // Another sound device to compare with, so that a voice from this Mac's speakers passes for a person.
        if var d = ProcessInfo.processInfo.environment["JARVIS_OUT"].flatMap(AudioDeviceID.init), let u = e.outputNode.audioUnit { AudioUnitSetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &d, 4) }
        #endif
        let from = n.outputFormat(forBus: 0); guard from.sampleRate == f.sampleRate, from.channelCount > 0, from.commonFormat == .pcmFormatFloat32 else { throw Fail("The sound has another format.") }
        n.installTap(onBus: 0, bufferSize: 2048, format: from) { b, _ in
            guard let c = b.floatChannelData, b.frameLength > 0, let m = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength) else { return }
            m.frameLength = b.frameLength; memcpy(m.floatChannelData![0], c[0], Int(b.frameLength) * 4); give(m)
        }
        e.prepare(); do { try e.start() } catch { n.removeTap(onBus: 0); throw error }
        return e
    }

    /// Records while macOS changes the microphone over.
    final class Bridge: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
        private let c = AVCaptureSession(), q = DispatchQueue(label: "eve.bridge"), f: AVAudioFormat, give: (AVAudioPCMBuffer) -> Void
        init?(_ f: AVAudioFormat, _ give: @escaping (AVAudioPCMBuffer) -> Void) {
            self.f = f; self.give = give; super.init()
            guard let d = AVCaptureDevice.default(for: .audio), let i = try? AVCaptureDeviceInput(device: d), c.canAddInput(i) else { return nil }
            let o = AVCaptureAudioDataOutput(); guard c.canAddOutput(o) else { return nil }
            o.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: f.sampleRate]
            o.setSampleBufferDelegate(self, queue: DispatchQueue(label: "eve.bridge.sound")); c.addInput(i); c.addOutput(o)
        }
        func start() { q.async { self.c.startRunning() } }
        func stop() { q.async { self.c.stopRunning() } }
        func captureOutput(_ o: AVCaptureOutput, didOutput s: CMSampleBuffer, from _: AVCaptureConnection) {
            let n = CMSampleBufferGetNumSamples(s); guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)) else { return }
            b.frameLength = AVAudioFrameCount(n); guard CMSampleBufferCopyPCMDataIntoAudioBufferList(s, at: 0, frameCount: Int32(n), into: b.mutableAudioBufferList) == noErr else { return }
            give(b)
        }
    }
}
