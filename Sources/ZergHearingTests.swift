#if TESTING
import AVFoundation
/// How a sentence's start is kept, and how loud is loud enough. Call: ZergHearingTests.run { name, ok in ... }
enum ZergHearingTests {
    static func run(_ t: (String, Bool) -> Void) {
        let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false)!
        func play(_ levels: [Float], usual: Float = 0, gain: Float = 1) -> (sent: [Float], talk: [Bool], late: Int) {
            var n = Near(usual: usual), h = Voice.Held(), sent: [Float] = [], talk: [Bool] = [], late = 0; n.sure = usual > 0
            func make(_ x: Float) -> AVAudioPCMBuffer { let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 2048)!; b.frameLength = 2048; for i in 0..<2048 { b.floatChannelData![0][i] = x }; return b }
            for l in levels { let x = l * gain, g = n.take(make(x), x), o = h.take(make(x), g.talking).map { $0.floatChannelData![0][0] }; talk.append(g.talking); sent += o; if g.talking, o.last != x { late += 1 } }
            return (sent, talk, late)
        }
        let quiet = [Float](repeating: 0.0002, count: 20), soft: [Float] = [0.001, 0.0015, 0.002, 0.003, 0.0035, 0.0032], word = [Float](repeating: 0.05, count: 12)        // six soft bits are a quarter of a second
        var r = play(quiet + soft + word); t("hearing: the soft start goes along", soft.allSatisfy { r.sent.contains($0) }); t("hearing: nothing waits while they talk", r.late == 0)
        t("hearing: in the right order", Array(r.sent.suffix(18)) == soft + word)
        r = play([Float](repeating: 0.02, count: 60), usual: 0.2); t("hearing: a quiet TV is silence", !r.talk.contains(true) && r.sent.allSatisfy { $0 == 0 } && r.sent.count == 60)
        r = play(word.map { $0 * 4 } + [Float](repeating: 0.02, count: 60), usual: 0.2); t("hearing: the TV after them", r.sent.suffix(45).allSatisfy { $0 == 0 })
        t("hearing: neutral microphone", Voice.boost(0) == 1 && Voice.boost(12) == 1); t("hearing: turned down", abs(Voice.boost(-5.41) - 1.864) < 0.01); t("hearing: never more than four times", Voice.boost(-60) == 4 && Voice.boost(-.infinity) == 1)
        let low = pow(10, Float(-5.41) / 20), g = Voice.boost(-5.41)
        t("hearing: the same distance with the microphone at 27 %", [0.003, 0.0045, 0.01, 0.03].allSatisfy { play([Float](repeating: $0 * low, count: 5), gain: g).talk == play([Float](repeating: $0, count: 5)).talk })
        t("hearing: a TV stays a TV at 27 %", !play([Float](repeating: 0.02 * low, count: 40), usual: 0.2, gain: g).talk.contains(true))
        t("hearing: a breath before the artist", Voice.tidy("Play one dance. By Drake.") == "Play one dance by Drake." && Voice.tidy("Hey Eve, play One Dance... by Drake") == "Hey Eve, play One Dance by Drake" && Songs.named(Voice.tidy("Play one dance. By Drake.")))
        t("hearing: other full stops stay", ["Open Safari. By the way, close it.", "Play one dance. Then stop.", "Play one dance. Bye."].allSatisfy { Voice.tidy($0) == $0 })
    }
}
#endif
