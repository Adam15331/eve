#if TESTING
import AVFoundation
import Foundation

enum SpeakerTests {
    /// Synthesizes a 16 kHz mono Int16 voiced speech-like signal with a given pitch (F0) and 3 formant frequencies.
    private static func synth(f0: Float, formants: [Float], seconds: Double, amp: Float = 0.45, wobble: Float = 0) -> Data {
        let sr: Float = 16000
        let n = Int(Double(sr) * seconds)
        var ints = [Int16](repeating: 0, count: n)
        let twoPi = 2 * Float.pi
        for i in 0..<n {
            let t = Float(i) / sr
            let pitch = f0 * (1 + wobble * sin(twoPi * 2.5 * t))
            // Sum harmonics 1..28 weighted by resonant formant peaks (Lorentzian envelope).
            var y: Float = 0
            for h in 1...28 {
                let freq = pitch * Float(h)
                if freq >= 7400 { break }
                var weight: Float = 0.08 / Float(h)
                for (idx, cf) in formants.enumerated() {
                    let bw: Float = idx == 0 ? 90 : idx == 1 ? 130 : 180
                    let d = (freq - cf) / bw
                    weight += 1.0 / (1 + d * d)
                }
                y += weight * sin(twoPi * freq * t)
            }
            // Gentle syllable-like amplitude modulation so it resembles continuous speech.
            let env: Float = 0.7 + 0.3 * sin(twoPi * 3.2 * t)
            let scaled = max(-0.98, min(0.98, y * env * amp * 0.14))
            ints[i] = Int16(scaled * 32767)
        }
        return ints.withUnsafeBytes { Data($0) }
    }

    private static func silence(seconds: Double) -> Data {
        Data(count: Int(16000 * seconds) * 2)
    }

    static func run(_ t: (String, Bool) -> Void) {
        let profileURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-speaker-test-\(getpid()).json")
        let noModelDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-no-speaker-test-\(getpid())")
        defer { try? FileManager.default.removeItem(at: profileURL) }
        try? FileManager.default.removeItem(at: profileURL)

        let spk = Speaker(profileURL: profileURL, modelDir: noModelDir)

        // Two distinct synthetic voices: owner (lower pitch + deeper formants) vs stranger/TV (higher pitch + brighter formants).
        let owner1 = synth(f0: 115, formants: [500, 1450, 2450], seconds: 1.0, wobble: 0.03)
        let owner2 = synth(f0: 120, formants: [520, 1480, 2500], seconds: 1.0, wobble: 0.04)
        let owner3 = synth(f0: 112, formants: [490, 1420, 2420], seconds: 1.0, wobble: 0.02)
        let ownerTest = synth(f0: 118, formants: [510, 1460, 2470], seconds: 1.0, wobble: 0.03)
        let ownerQuiet = synth(f0: 118, formants: [510, 1460, 2470], seconds: 1.0, amp: 0.12, wobble: 0.03)
        let other = synth(f0: 255, formants: [880, 2350, 3400], seconds: 1.0, wobble: 0.04)

        // 1. Fails open with no profile yet.
        t("fails open: not ready initially", !spk.ready && spk.sampleCount == 0)
        let coldScore = spk.score(other)
        t("fails open: cold score is uncertain", coldScore.match == .uncertain)
        let coldIso = spk.isolate(other)
        t("fails open: cold isolate keeps pcm untouched", coldIso.match == .uncertain && coldIso.pcm == other)

        // 2. Passive enrollment requires minSamples (3) before filtering activates.
        spk.learn(owner1)
        t("bootstrap: 1 sample still fails open", !spk.ready && spk.sampleCount == 1)
        spk.learn(owner2)
        t("bootstrap: 2 samples still fails open", !spk.ready && spk.sampleCount == 2)
        spk.learn(owner3)
        t("bootstrap: 3 samples activates profile", spk.ready && spk.sampleCount == 3)

        // 3. Persistence: reloads cleanly from disk.
        let reloaded = Speaker(profileURL: profileURL, modelDir: noModelDir)
        t("persists profile across restarts", reloaded.ready && reloaded.sampleCount == 3)

        // 4. Owner voice passes scoring and isolation.
        let ownerRes = reloaded.score(ownerTest)
        t("owner voice scores owner (score \(String(format: "%.2f", ownerRes.score)))", ownerRes.match == .owner)
        let ownerIso = reloaded.isolate(ownerTest)
        t("owner voice passes isolate untouched", ownerIso.match == .owner && ownerIso.pcm == ownerTest)

        // 5. Loudness invariance: quieter owner voice still scores owner.
        let quietRes = reloaded.score(ownerQuiet)
        t("quiet owner voice still scores owner (score \(String(format: "%.2f", quietRes.score)))", quietRes.match == .owner)

        // 6. Different voice is scored .other and dropped before listeners.
        let otherRes = reloaded.score(other)
        t("other voice scores other (score \(String(format: "%.2f", otherRes.score)))", otherRes.match == .other)
        let otherIso = reloaded.isolate(other)
        t("other voice dropped by isolate", otherIso.match == .other && otherIso.pcm.isEmpty)

        // 7. Mixed-turn segment isolation: other voice + pause + owner voice -> only other segment attenuated.
        let mixed = other + silence(seconds: 0.35) + ownerTest
        let mixedIso = reloaded.isolate(mixed)
        let mixedFloats = Speaker.floats(mixedIso.pcm)
        let firstHalf = mixedFloats.count >= 16000 ? Array(mixedFloats[2000..<12000]) : []
        let secondHalf = mixedFloats.count >= 35000 ? Array(mixedFloats[24000..<34000]) : []
        let firstEnergy = firstHalf.reduce(Float(0)) { $0 + abs($1) } / Float(max(1, firstHalf.count))
        let secondEnergy = secondHalf.reduce(Float(0)) { $0 + abs($1) } / Float(max(1, secondHalf.count))
        t("mixed turn isolates owner segment (other \(String(format: "%.4f", firstEnergy)) vs owner \(String(format: "%.4f", secondEnergy)))",
          mixedIso.match == .owner && firstEnergy < 0.002 && secondEnergy > 0.02)

        // 8. Short audio (< 0.35 s) fails open as uncertain.
        let tiny = synth(f0: 255, formants: [880, 2350, 3400], seconds: 0.15)
        let tinyIso = reloaded.isolate(tiny)
        t("short clip fails open", tinyIso.match == .uncertain && tinyIso.pcm == tiny)

        // 9. Profile poisoning resistance: learning from another voice does not corrupt the profile.
        let beforeCount = reloaded.sampleCount
        reloaded.learn(other)
        t("stranger rejected from learn", reloaded.sampleCount == beforeCount && reloaded.score(ownerTest).match == .owner)

        // 10. Meant.judge uses speaker verdict without breaking existing behaviour.
        t("meant: background voice 'Actually, make it two sugars' ignored while busy",
          Meant.judge("Actually, make it two sugars", busy: true, speaker: .other) == .no)
        t("meant: background voice command ignored when idle",
          Meant.judge("open Safari", busy: false, order: true, speaker: .other) == .no)
        t("meant: background voice 'scroll down' ignored while busy",
          Meant.judge("scroll down", busy: true, speaker: .other) == .no)
        t("meant: TV saying 'Hey Eve' cannot interrupt busy work",
          Meant.judge("Hey Eve, open Safari", busy: true, speaker: .other) == .no)
        t("meant: 'Hey Eve' by other voice when idle is only maybe",
          Meant.judge("Hey Eve, open Safari", busy: false, speaker: .other) == .maybe)
        t("meant: 'stop' still works regardless of speaker",
          Meant.judge("stop", busy: true, speaker: .other) == .yes)
        t("meant: owner command stays yes",
          Meant.judge("open Safari", busy: false, order: true, speaker: .owner) == .yes)
        t("meant: owner talking to family stays no",
          Meant.judge("Did you do your homework?", busy: false, speaker: .owner) == .no)
        t("meant: uncertain speaker fails open to existing behaviour",
          Meant.judge("open Safari", busy: false, order: true, speaker: .uncertain) == .yes)
        t("meant: two-version overload respects other speaker",
          Meant.judge("leave make a note", "Eve, make a note", busy: true, speaker: .other) == .no)

        // 11. Echo filter untouched (unreleased Section 9 fix).
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var alive = Echo.Alive(t0)
        t("echo alive: fresh is not dead", !alive.dead(t0.addingTimeInterval(3.5)))
        t("echo alive: dead after 4s patience", alive.dead(t0.addingTimeInterval(4.5)))
        alive.hear(true, t0.addingTimeInterval(4.0))
        t("echo alive: sound resets timer", !alive.dead(t0.addingTimeInterval(6.0)))
        if let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false),
           let zero = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 256),
           let loud = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 256) {
            zero.frameLength = 256; memset(zero.floatChannelData![0], 0, 256 * 4)
            loud.frameLength = 256; loud.floatChannelData![0][0] = 0.01
            t("echo sounds: detects silence vs audio", !Echo.sounds(zero) && Echo.sounds(loud))
        }
        Echo.forget()
        Echo.silent()
        t("echo silent: 5 min retry intact", Echo.again > 250 && Echo.again <= 305)
        Echo.forget()

        // 12. Speed check: acoustic embedding of 2 s audio stays fast.
        let twoSec = synth(f0: 118, formants: [510, 1460, 2470], seconds: 2.0)
        let samples = Speaker.floats(twoSec)
        let started = Date()
        _ = Speaker.AcousticEmbedder.embed(samples)
        let elapsed = Date().timeIntervalSince(started)
        t("acoustic embedding fast (\(String(format: "%.1f", elapsed * 1000)) ms)", elapsed < 0.05)
    }
}
#endif
