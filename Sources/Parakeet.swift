import CoreML
import Foundation

/// A strong English listener that runs on this Mac, on its neural engine: NVIDIA's Parakeet TDT 0.6B v2, made ready for Macs by FluidInference (CC BY 4.0).
/// Sound goes in, and out come the words with how sure it is of them. Nothing leaves the Mac.
final class Parakeet: @unchecked Sendable {
    struct Said: Sendable { var words = "", least = 0.0, mean = 0.0 }
    private let ears: MLModel, mind: MLModel, last: MLModel, pick: MLModel, names: [Int: String]
    private let blank = 1024, long = 240_000, q = DispatchQueue(label: "parakeet", qos: .userInitiated)
    static let parts = ["Preprocessor", "Encoder", "Decoder", "JointDecision"]

    /// Slow the first time on a Mac, as macOS prepares it for its chip; a moment after that.
    init(_ dir: URL) throws {
        func load(_ n: String, _ u: MLComputeUnits) throws -> MLModel { let c = MLModelConfiguration(); c.computeUnits = u; return try MLModel(contentsOf: dir.appendingPathComponent(n + ".mlmodelc"), configuration: c) }
        ears = try load("Preprocessor", .cpuOnly); mind = try load("Encoder", .cpuAndNeuralEngine); last = try load("Decoder", .cpuOnly); pick = try load("JointDecision", .cpuOnly)
        let v = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("parakeet_vocab.json"))) as? [String: String] ?? [:]
        names = Dictionary(uniqueKeysWithValues: v.compactMap { k, w in Int(k).map { ($0, w) } }); guard names.count > 1000 else { throw CocoaError(.fileReadCorruptFile) }
    }
    /// `pcm`: 16 kHz, one channel, 16 bits.
    func hear(_ pcm: Data) async -> Said? {
        await withCheckedContinuation { c in q.async { c.resume(returning: try? self.all(pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) })) } }
    }
    /// It takes 15 seconds at a time. Anything longer is cut where it is quietest.
    private func all(_ s: [Int16]) throws -> Said {
        var rest = s[...], o: [Said] = []
        while !rest.isEmpty {
            var n = rest.count
            if n > long {
                var best = Float.infinity; n = long
                for i in stride(from: long * 2 / 3, to: long - 1600, by: 800) { var e: Float = 0; for k in 0..<1600 { let x = Float(rest[rest.startIndex + i + k]); e += x * x }; if e < best { best = e; n = i + 800 } }
            }
            o.append(try one(rest.prefix(n))); rest = rest.dropFirst(n)
        }
        let w = o.filter { !$0.words.isEmpty }; guard !w.isEmpty else { return Said() }
        return Said(words: w.map(\.words).joined(separator: " "), least: w.map(\.least).min()!, mean: w.map(\.mean).reduce(0, +) / Double(w.count))
    }
    private static func array(_ shape: [Int], _ t: MLMultiArrayDataType) throws -> MLMultiArray { let a = try MLMultiArray(shape: shape as [NSNumber], dataType: t); memset(a.dataPointer, 0, a.count * 4); return a }
    private static func number(_ n: Int) throws -> MLMultiArray { let a = try MLMultiArray(shape: [1], dataType: .int32); a[0] = n as NSNumber; return a }
    private func run(_ m: MLModel, _ i: [String: MLMultiArray]) throws -> (String) throws -> MLMultiArray {
        let o = try m.prediction(from: MLDictionaryFeatureProvider(dictionary: i))
        return { guard let a = o.featureValue(for: $0)?.multiArrayValue else { throw CocoaError(.coderValueNotFound) }; return a }
    }
    private func one(_ s: ArraySlice<Int16>) throws -> Said {
        guard s.count > 1600 else { return Said() }
        let sound = try Parakeet.array([1, long], .float32); let p = sound.dataPointer.assumingMemoryBound(to: Float.self); for (i, x) in s.enumerated() { p[i] = Float(x) / 32768 }
        let mel = try run(ears, ["audio_signal": sound, "audio_length": Parakeet.number(s.count)])
        let heard = try run(mind, ["mel": mel("mel"), "mel_length": mel("mel_length")]), e = try heard("encoder"), steps = min(try heard("encoder_length")[0].intValue, e.shape[2].intValue)
        let wide = e.strides[1].intValue, next = e.strides[2].intValue; guard e.dataType == .float32, e.shape[1].intValue == 1024 else { throw CocoaError(.coderInvalidValue) }
        let step = try Parakeet.array([1, 1024, 1], .float32), sp = step.dataPointer.assumingMemoryBound(to: Float.self), ep = e.dataPointer.assumingMemoryBound(to: Float.self)
        let token = try MLMultiArray(shape: [1, 1], dataType: .int32), length = try Parakeet.number(1)
        func after(_ t: Int, _ h: MLMultiArray, _ c: MLMultiArray) throws -> (MLMultiArray, MLMultiArray, MLMultiArray) { token[0] = t as NSNumber; let o = try run(last, ["targets": token, "target_length": length, "h_in": h, "c_in": c]); return (try o("decoder"), try o("h_out"), try o("c_out")) }
        var now = try after(blank, Parakeet.array([2, 1, 640], .float32), Parakeet.array([2, 1, 640], .float32)), t = 0, here = 0, text = "", sure: [Double] = []
        while t < steps {
            for k in 0..<1024 { sp[k] = ep[k * wide + t * next] }
            let o = try run(pick, ["encoder_step": step, "decoder_step": now.0]), w = try o("token_id")[0].intValue, d = try o("duration")[0].intValue
            if w == blank { t += max(1, d); here = 0; continue }
            text += names[w] ?? ""; sure.append(try o("token_prob")[0].doubleValue); now = try after(w, now.1, now.2); here = d == 0 ? here + 1 : 0
            t += d == 0 && here >= 10 ? 1 : d
        }
        return Said(words: text.replacingOccurrences(of: "\u{2581}", with: " ").trimmingCharacters(in: .whitespaces), least: sure.min() ?? 0, mean: sure.isEmpty ? 0 : sure.reduce(0, +) / Double(sure.count))
    }
}
