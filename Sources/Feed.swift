import Foundation

/// The steps of one plan, handed over one by one while Claude is still writing them.
final class Feed: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [UInt8] = [], at = 0, depth = 0, from = 0, inText = false, escaped = false
    private var list: [[String: Any]] = [], ended = false
    private(set) var broken = false        // the connection dropped before the plan was finished

    init() {}
    #if ASKS
    var whole: String { lock.withLock { String(decoding: raw, as: UTF8.self) } }
    #endif
    private var closes = false
    init(_ l: [[String: Any]], done: Bool = false) { list = l; ended = true; closes = done }

    func add(_ s: String) {
        lock.withLock {
            raw += Array(s.utf8)
            while at < raw.count {
                let c = raw[at]
                if inText { if escaped { escaped = false } else if c == 92 { escaped = true } else if c == 34 { inText = false } }
                else if c == 34 { inText = true }
                else if c == 123 { depth += 1; if depth == 2 { from = at } }
                else if c == 125 {
                    if depth == 2, let o = try? JSONSerialization.jsonObject(with: Data(raw[from...at])) as? [String: Any] { list.append(o) }
                    depth -= 1
                }
                at += 1
            }
        }
    }
    func end(broken b: Bool = false) { lock.withLock { if !ended { ended = true; broken = b } } }

    /// Text still being written, as far as whole words go. A number is held back until it is clear what it is.
    static func words(_ s: String) -> String? {
        guard let r = s.range(of: #"^\{\s*"do"\s*:\s*"type"\s*,\s*"text"\s*:\s*""#, options: .regularExpression) else { return nil }
        var body = String(s[r.upperBound...]); guard let cut = body.lastIndex(of: " ") else { return nil }
        body = String(body[..<cut])
        while let l = body.last, l.isNumber || l == " " || l == "-" || l == "." { body.removeLast() }
        guard let d = "\"\(body)\"".data(using: .utf8), let t = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) as? String else { return nil }
        return t.isEmpty ? nil : t
    }
    private var writing: String? { depth == 2 ? Feed.words(String(decoding: raw[from..<raw.count], as: UTF8.self)) : nil }

    /// Step n as soon as it can be started. Nil at the end of the plan.
    func next(_ n: Int, stop: () -> Bool) async -> [String: Any]? {
        let end = Date().addingTimeInterval(30)
        while !stop(), Date() < end {
            let (s, over): ([String: Any]?, Bool) = lock.withLock {
                if n < list.count { return (list[n], false) }
                if ended { return (nil, true) }
                if n == list.count, let w = writing, w.count >= 20 { return (["do": "type", "text": w, "_feed": self, "_n": n], false) }
                return (nil, false)
            }
            if s != nil || over { return s }
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
        return nil
    }
    /// The text of step n so far, and whether that is all of it.
    func text(_ n: Int) -> (String, Bool) { lock.withLock { n < list.count ? (list[n]["text"] as? String ?? "", true) : (writing ?? "", ended) } }
    func kind(_ n: Int) -> String? { lock.withLock { n < list.count ? list[n]["do"] as? String : nil } }
    /// Step n if it has been written already.
    func peek(_ n: Int) -> [String: Any]? { lock.withLock { n < list.count ? list[n] : nil } }
    /// Whether there is a step n. Waits until that is known.
    func has(_ n: Int, stop: () -> Bool) async -> Bool {
        while !stop() { if let b: Bool = lock.withLock({ n < list.count || (n == list.count && depth == 2) ? true : ended ? false : nil }) { return b }; try? await Task.sleep(nanoseconds: 12_000_000) }
        return false
    }
    /// Whether step n is the last one, and the job is done with it. No as long as that isn't known.
    func closes(_ n: Int) -> Bool {
        lock.withLock {
            guard ended, !broken, n == list.count - 1 else { return false }
            return closes || String(decoding: raw, as: UTF8.self).range(of: #"\]\s*,\s*"then"\s*:\s*"done"\s*\}\s*$|^\s*\{\s*"then"\s*:\s*"done"\s*,"#, options: .regularExpression) != nil
        }
    }
    func total(stop: () -> Bool) async -> Int {
        let end = Date().addingTimeInterval(10)
        while !stop(), Date() < end, !lock.withLock({ ended }) { try? await Task.sleep(nanoseconds: 12_000_000) }
        return lock.withLock { list.count }
    }
}
