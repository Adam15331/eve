import Foundation

/// Reading back what eve saved, so that a damaged file or a newer eve never costs the user everything.
/// Every save is written twice, with the same words in both. A file that can't be read whole is set aside, never written over, and what is still whole in it is kept.
enum Saved {
    static func spare(_ u: URL) -> URL { u.appendingPathExtension("copy") }
    static func damaged(_ u: URL) -> URL { u.appendingPathExtension("damaged") }
    /// `whole` reads the file as it should be; `rest` finds what it can in a broken one. The second answer is true if something had to be put right.
    static func load<T>(_ u: URL, whole: (Data) -> T?, rest: (Data) -> T?) -> (T?, Bool) {
        let fm = FileManager.default; var st = stat(); let there = lstat(u.path, &st) == 0, d = try? Data(contentsOf: u)
        if let d, let t = whole(d) { return (t, false) }
        let copy = try? Data(contentsOf: spare(u))
        guard there else { return copy.flatMap(whole).map { ($0, true) } ?? (nil, false) }
        try? fm.removeItem(at: damaged(u)); try? fm.moveItem(at: u, to: damaged(u)); chmod(damaged(u).path, 0o600)
        if let copy, let t = whole(copy) { return (t, true) }
        return ((d.flatMap(rest)) ?? copy.flatMap(rest), true)
    }
    /// Only the user can read the file, from the moment it exists. The old one stays until the new one is complete.
    @discardableResult static func write(_ d: Data, _ u: URL) -> Bool { let ok = put(d, u); if ok { _ = put(d, spare(u)) }; return ok }
    private static func put(_ d: Data, _ u: URL) -> Bool {
        let t = u.path + ".new"; unlink(t); let fd = open(t, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600); guard fd >= 0 else { return false }
        let ok = (try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: d)) != nil; close(fd)
        guard ok, rename(t, u.path) == 0 else { unlink(t); return false }; return true
    }
    static func wipe(_ u: URL) { for p in [u, spare(u), damaged(u)] { unlink(p.path); unlink(p.path + ".new") } }

    /// Every complete { ... } in a broken list that reads as a T. One bad job then costs only itself.
    static func each<T: Decodable>(_ type: T.Type, in d: Data) -> [T] {
        let b = [UInt8](d); var out: [T] = [], n = 0
        while n < b.count {
            guard b[n] == 0x7B else { n += 1; continue }
            if let e = end(b, n), let t = try? JSONDecoder().decode(T.self, from: Data(b[n...e])) { out.append(t); n = e + 1 } else { n += 1 }
        }
        return out
    }
    private static func end(_ b: [UInt8], _ from: Int) -> Int? {
        var deep = 0, quoted = false, skip = false
        for n in from..<min(b.count, from + 400_000) {
            if skip { skip = false; continue }
            if quoted { if b[n] == 0x5C { skip = true } else if b[n] == 0x22 { quoted = false }; continue }
            if b[n] == 0x22 { quoted = true } else if b[n] == 0x7B { deep += 1 } else if b[n] == 0x7D { deep -= 1; if deep == 0 { return n } }
        }
        return nil
    }
}

/// A part that an older eve didn't save has its usual value, so adding one never makes older files unreadable. What a job can't do without is still required.
extension KeyedDecodingContainer {
    func or<T: Decodable>(_ k: Key, _ usual: T) throws -> T { try decodeIfPresent(T.self, forKey: k) ?? usual }
}
extension Taught.Step {
    private enum Part: String, CodingKey { case kind, name, label, role, app, text, x, y, count, right, path, clear, blank }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Part.self); self.init(kind: try c.decode(String.self, forKey: .kind))
        name = try c.or(.name, ""); label = try c.or(.label, ""); role = try c.or(.role, ""); app = try c.or(.app, ""); text = try c.or(.text, "")
        x = try c.or(.x, 0); y = try c.or(.y, 0); count = try c.or(.count, 1); right = try c.or(.right, false); path = try c.or(.path, []); clear = try c.or(.clear, false); blank = try c.or(.blank, false)
    }
}
extension Taught.Job {
    private enum Part: String, CodingKey { case name, steps, made }
    init(from d: Decoder) throws { let c = try d.container(keyedBy: Part.self); self.init(name: try c.decode(String.self, forKey: .name), steps: try c.decode([Taught.Step].self, forKey: .steps), made: try c.or(.made, Date())) }
}
extension Memory.Step {
    private enum Part: String, CodingKey { case kind, name, print, role, app, from, count }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Part.self); self.init(kind: try c.decode(String.self, forKey: .kind))
        name = try c.or(.name, ""); print = try c.or(.print, ""); role = try c.or(.role, ""); app = try c.or(.app, ""); from = try c.or(.from, 0); count = try c.or(.count, 0)
    }
}
extension Memory.Job {
    private enum Part: String, CodingKey { case key, steps, end, used, misses }
    init(from d: Decoder) throws { let c = try d.container(keyedBy: Part.self); self.init(key: try c.decode(String.self, forKey: .key), steps: try c.decode([Memory.Step].self, forKey: .steps), end: try c.or(.end, []), used: try c.or(.used, Date()), misses: try c.or(.misses, 0)) }
}
