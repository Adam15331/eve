import AVFoundation

/// Takes fans, music and other noise out of the microphone's sound, with the voice filter that is part of macOS. If it isn't there, the sound stays as it was.
final class Cleaner {
    private let unit: AUAudioUnit, render: AURenderBlock, fmt: AVAudioFormat, most: AVAudioFrameCount = 8192
    private var at: Double = 0
    init?(_ f: AVAudioFormat) {
        let d = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let u = try? AUAudioUnit(componentDescription: d), u.inputBusses.count > 0, u.outputBusses.count > 0, (try? u.inputBusses[0].setFormat(f)) != nil, (try? u.outputBusses[0].setFormat(f)) != nil else { return nil }
        u.maximumFramesToRender = most; u.inputBusses[0].isEnabled = true
        for (k, v) in [(kAUSoundIsolationParam_WetDryMixPercent, 100), (kAUSoundIsolationParam_SoundToIsolate, Int(kAUSoundIsolationSoundType_Voice))] { u.parameterTree?.parameter(withAddress: AUParameterAddress(k))?.value = AUValue(v) }
        guard (try? u.allocateRenderResources()) != nil else { return nil }
        unit = u; render = u.renderBlock; fmt = f
    }
    deinit { unit.deallocateRenderResources() }
    func clean(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard b.frameLength > 0, b.frameLength <= most, let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: b.frameLength) else { return b }
        o.frameLength = b.frameLength; var flags = AudioUnitRenderActionFlags(), t = AudioTimeStamp(); t.mSampleTime = at; t.mFlags = .sampleTimeValid; at += Double(b.frameLength)
        let ok = render(&flags, &t, b.frameLength, 0, o.mutableAudioBufferList) { _, _, n, _, list in
            let l = UnsafeMutableAudioBufferListPointer(list), bytes = Int(n) * 4; guard n <= b.frameLength, l.count > 0 else { return kAudioUnitErr_TooManyFramesToProcess }
            if l[0].mData == nil { l[0].mData = UnsafeMutableRawPointer(b.floatChannelData![0]) } else { memcpy(l[0].mData!, b.floatChannelData![0], bytes) }
            l[0].mDataByteSize = UInt32(bytes); return noErr
        }
        guard ok == noErr, let p = o.floatChannelData?[0], (0..<Int(o.frameLength)).allSatisfy({ p[$0].isFinite }) else { return b }
        return o
    }
}

/// Follows the person at the Mac: sound far quieter than they usually are is somebody else, and is turned into silence, also halfway through their sentence.
/// Everything comes out a little late, so that the soft start of a word isn't lost.
struct Near {
    /// How loudly the user talks. 0 as long as that isn't known.
    var usual: Float = 0
    /// Until the user has been heard once since the microphone went on, they get more room: they may sit further away than last time.
    var sure = false
    /// The faintest sound that counts before anybody is known. Higher when the microphone's sound is made louder, or a TV across the room would do.
    var least: Float = 0.004
    #if TESTING
    static let near: Float = ProcessInfo.processInfo.environment["JARVIS_NEAR"].flatMap(Float.init) ?? 4, first: Float = ProcessInfo.processInfo.environment["JARVIS_FIRST"].flatMap(Float.init) ?? 5
    #else
    static let near: Float = 4, first: Float = 5
    #endif
    static let late = 0.13, hang = 0.4
    /// Seconds of sound that was taken for somebody else.
    private(set) var others = 0.0
    /// Seconds since that last was.
    private(set) var calm = 0.0
    private var line: [(b: AVAudioPCMBuffer, v: Float, secs: Double)] = [], top: Float = 0, open = 0.0
    init(usual: Float = 0) { self.usual = usual }
    private func reaches(_ v: Float) -> Bool { let r = max(sure ? usual : usual * Near.near / Near.first, top); return v >= max(usual > 0 ? 0.004 : least, r / Near.near) }
    /// A new sentence: how loud the last one was no longer counts.
    mutating func next() { top = 0 }
    /// Gives back the sound that is ready, and whether what has just come in is the user talking.
    mutating func take(_ b: AVAudioPCMBuffer, _ v: Float) -> (out: [AVAudioPCMBuffer], talking: Bool) {
        let secs = Double(b.frameLength) / b.format.sampleRate; top = max(v, top * 0.998); let talking = reaches(v); calm += secs; if !talking, v > 0.008 { others += secs; calm = 0 }
        line.append((b, v, secs)); open = talking ? Near.hang + Near.late : max(0, open - secs)
        var out: [AVAudioPCMBuffer] = [], held = line.reduce(0) { $0 + $1.secs }
        while let f = line.first, held - f.secs >= Near.late {
            if open <= 0, let p = f.b.floatChannelData { memset(p[0], 0, Int(f.b.frameLength) * 4) }
            out.append(f.b); held -= f.secs; line.removeFirst()
        }
        return (out, talking)
    }
}
