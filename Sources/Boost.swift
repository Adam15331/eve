import Accelerate
import Foundation

/// Makes a quiet recording as loud as somebody close to the microphone. Apple's dictation hears people across the room clearly better that way; the speech recogniser doesn't mind.
enum Boost {
    /// 16 kHz mono Int16 in and out, the same length. Sound that is loud enough, or silence, comes back as it was.
    static func ready(_ pcm: Data) -> Data {
        let n = pcm.count / 2, step = 320; guard n >= step * 10 else { return pcm }
        var s = [Int16](repeating: 0, count: n), x = [Float](repeating: 0, count: n)
        _ = s.withUnsafeMutableBytes { pcm.copyBytes(to: $0, count: n * 2) }
        vDSP_vflt16(s, 1, &x, 1, vDSP_Length(n)); vDSP.multiply(1 / 32768, x, result: &x)
        // How loud the voice is: the louder parts, leaving out stretches that were wiped to nothing.
        let e = stride(from: 0, to: n - step, by: step).map { vDSP.rootMeanSquare(x[$0..<$0 + step]) }.filter { $0 > 0.0003 }.sorted()
        guard e.count >= 10 else { return pcm }
        let gain = min(most, loud / e[e.count * 4 / 5]); guard gain > 1.1 else { return pcm }
        // The few peaks that would go over the top are rounded off instead of cut.
        for i in 0..<n { let y = x[i] * gain, a = abs(y); s[i] = Int16((a < 0.7 ? y : (y < 0 ? -1 : 1) * (0.7 + 0.29 * tanh((a - 0.7) / 0.29))) * 32767) }
        return s.withUnsafeBytes { Data($0) }
    }
    static let loud: Float = 0.16, most: Float = 30
}
