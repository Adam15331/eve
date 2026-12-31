import Foundation

/// Repairs the name of a place from what every listener heard: "weather in Bully" and "weather in Bali" is Bali.
/// It only looks where a place belongs in the sentence, and leaves a real place alone when nobody heard another one.
/// `sure` is false when it could be one of two places: ask before using it (the text can then even be what was heard).
enum Cities {
    static func fix(_ heard: String, others: [String]) -> (text: String, sure: Bool)? {
        guard let a = fix(heard, others, second: false) else { return nil }
        // Once Sharjah is known, "from Alin" is more surely a place too.
        if let b = fix(a.text, others, second: true) { return (b.text, a.sure && b.sure) }
        return a
    }
    private static func fix(_ heard: String, _ others: [String], second: Bool) -> (text: String, sure: Bool)? {
        guard heard.count < 300 else { return nil }
        var w = split(heard); let all = others.prefix(40).map(split).filter { !$0.isEmpty && $0.count < 60 }
        var f = frame(&w)
        // A whole sentence from another listener counts for more than a loose piece of an alternative.
        var whole: [(w: [Word], f: Frame)] = [], bits: [[Word]] = [], had = Set<String>(); let own = w.map(\.low).joined(separator: " ")
        for var o in all {
            // A listener often repeats its own best answer among its alternatives. That is one vote, not two.
            let t = o.map(\.low).joined(separator: " "); if t != own, !had.insert(t).inserted { continue }
            let g = frame(&o)
            if g != nil, Double(o.count) >= Double(w.count) * 0.65 || f == nil { whole.append((o, g!)) } else { bits.append(o); if let g { bits += g.slots.map { Array(o[$0.at]) } } }
        }
        if f?.kind == "full" { return nil }
        guard let was = f, !was.slots.isEmpty else { return second ? nil : instead(heard, w, f, whole) }
        // `old` keeps its length while `w` is being changed.
        let old = w; var changed = false, sure = true
        // From the back, so the earlier positions stay right.
        for (i, s) in was.slots.enumerated().reversed() {
            var said = Array(w[s.at]), at = s.at, land = 0
            if second, exact(said) != nil { continue }
            if said.first?.low == "the", said.count > 1, exact(Array(said.dropFirst())) != nil { continue }
            // "Bully, Indonesia": only the first part needs a look. "North London" and "London Ontario" are fine.
            if exact(said) == nil, said.count > 1 {
                if (1..<said.count).contains(where: { exact(Array(said[..<$0])) != nil }) { continue }
                if let k = (1..<said.count).first(where: { said[$0...].map(\.low).joined().count > 3 && exact(Array(said[$0...])) != nil }) {
                    if k > 1 || sides.contains(said[0].low) || !said[0].raw.hasSuffix(",") { continue }
                    land = said.count - 1; said = [said[0]]; at = at.lowerBound..<(at.lowerBound + 1)
                }
            }
            let twin = was.slots.indices.contains { $0 != i && exact(Array(old[was.slots[$0].at])) != nil }
            let full = whole.compactMap { o in o.f.kind == was.kind ? o.f.slots.first { $0.role == s.role }.map { Array(o.w[$0.at].dropLast(o.w[$0.at].count > land ? land : 0)) } : nil }
            let rest = was.slots.indices.filter { $0 != i }.map { sound(Array(old[was.slots[$0].at])) }
            guard let r = choose(said, full, bits, open: was.open && !twin, rest) else { continue }
            if !r.sure { sure = false }
            changed = true
            let tail = String(said.last!.raw.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()), own = said.last!.raw.lowercased().hasSuffix("'s" + tail) ? "'s" : ""
            w.replaceSubrange(at, with: [Word(raw: r.name + own + tail)])
        }
        f = nil
        return changed ? (w.map(\.raw).joined(separator: " "), sure) : nil
    }
    /// Optional: gets the list ready before the first request (a few milliseconds, any thread).
    static func ready() { _ = fix("find flights from bully to kero", others: ["weather in bali", "bari"]); _ = fix("weather in bully", others: ["weather in bari"]) }

    // MARK: What was said where

    private struct Word { var raw: String, low: String
        init(raw: String) { self.raw = raw; low = plain(raw) } }
    private struct Slot { var role: String, at: Range<Int> }
    /// `open`: other things than places are just as likely here ("directions to the bank"), so more proof is needed.
    private struct Frame { var kind: String, open: Bool, slots: [Slot] }
    private static func plain(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "\u{2019}", with: "'")
        while let c = t.last, !c.isLetter, !c.isNumber { t.removeLast() }
        if t.hasSuffix("'s") { t.removeLast(2) }
        return t.filter { $0.isLetter || $0.isNumber }
    }
    private static func split(_ s: String) -> [Word] { s.split(whereSeparator: \.isWhitespace).map { Word(raw: String($0)) }.filter { !$0.low.isEmpty } }
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let sky = set("weather temperature temperatures forecast rain raining rainy snow snowing snowy sunny hot cold warm cool chilly humid humidity windy cloudy foggy climate degrees storm stormy sunrise sunset")
    private static let air = set("flight flights fly flying airfare plane planes")
    private static let road = set("ticket tickets train trains bus buses drive driving travel trip distance far directions direction route navigate road miles kilometers")
    private static let near = set("hotel hotels hostel hostels restaurants beaches museums airport airports population capital currency mayor holidays news")
    private static let ends = set("today tomorrow tonight now right this next on at please during for like in over after before until till later currently when and or by if with versus vs compared weekend monday tuesday wednesday thursday friday saturday sunday is are was will be it to from eve jarvis near around than because so but then also using via through as of")
    private static let sides = set("north south east west northern southern eastern western central downtown upper lower greater old inner outer")
    /// Said in the same spot, but never a place to repair.
    private static let never = set("the my your our his her their its that these those some any every another here there me you us them one two three four five six seven eight nine ten general january february march april may june july august september october november december spring summer autumn fall winter morning afternoon evening night midday noon midnight minutes hours days weeks months years minute hour day week month year celsius fahrenheit centigrade detail details short full home work school space hell heaven bed town mars earth moon venus jupiter saturn sun mordor narnia hogwarts atlantis english arabic military local both all everything everywhere anywhere somewhere where what which who how not yes no")
    private static let free = set("play song type write dictate say send text message email rename")
    private static let little = set("a an the in from to at for on of is it he and")

    private static func frame(_ w: inout [Word]) -> Frame? {
        let l = w.map(\.low), n = l.count
        func slot(_ role: String, _ a: Int, stop: Set<String> = []) -> Slot? {
            guard a < n, !ends.contains(l[a]) else { return nil }
            var b = a; while b < n, !ends.contains(l[b]), !stop.contains(l[b]), b - a < 5 { b += 1; if ".?!".contains(w[b - 1].raw.last!), !(w[b - 1].raw.count < 5 && w[b - 1].raw.contains(".") && b < n) { break } }
            guard b > a else { return nil }
            // "Trinidad and Tobago" is one place.
            if b + 1 < n, l[b] == "and", exact(Array(w[a...(b + 1)])) != nil { b += 2 }
            return Slot(role: role, at: a..<b)
        }
        // "from Amman to Cairo", in either order, and "between Amman and Cairo".
        func pair(_ k: Int) -> [Slot] {
            if let b = l[k...].firstIndex(of: "between"), let x = slot("from", b + 1), x.at.upperBound < n, l[x.at.upperBound] == "and", let y = slot("to", x.at.upperBound + 1) { return [x, y] }
            var o: [Slot] = []; for i in k..<n where l[i] == "from" || l[i] == "to" { if let s = slot(l[i], i + 1), !o.contains(where: { $0.role == s.role }) { o.append(s) } }
            return o
        }
        // A song or words to write down are used as they were heard.
        if l.prefix(5).contains(where: free.contains) { return nil }
        let clock = l.indices.first { l[$0] == "time" && $0 + 1 < n && (["in", "now"].contains(l[$0 + 1]) || $0 + 2 < n && (["is it", "it is"].contains(l[$0 + 1] + " " + l[$0 + 2]) || l[$0 + 1] == "is" && l[$0 + 2].hasPrefix("in"))) }
        if let k = l.firstIndex(where: sky.contains) ?? clock {
            var full = false
            for i in (k + 1)..<max(k + 1, n) where ["in", "at", "for", "around", "near"].contains(l[i]) {
                guard clock == nil || l[i] == "in", let s = slot("in", i + 1) else { continue }
                // "in the morning in Bali" goes on; "in autumn" is complete.
                if never.contains(l[s.at.lowerBound]), s.at.count == 1, l[s.at.lowerBound].count > 5 { full = true; continue }
                return Frame(kind: "in", open: false, slots: [s])
            }
            if full { return Frame(kind: "full", open: true, slots: []) }
            // "is it Induha": the little word was heard as part of the name.
            if let i = l.indices.first(where: { $0 > k && l[$0].hasPrefix("in") && l[$0].count > 5 && exact([w[$0]]) == nil && !ordinary(l[$0]) }) {
                let r = String(w[i].raw.dropFirst(2)); w.replaceSubrange(i...i, with: [Word(raw: "in"), Word(raw: r.prefix(1).uppercased() + r.dropFirst())])
                return Frame(kind: "in", open: false, slots: [Slot(role: "in", at: (i + 1)..<(i + 2))])
            }
            return Frame(kind: "in", open: false, slots: [])
        }
        if let k = l.firstIndex(where: { air.contains($0) || road.contains($0) }) {
            // "from Amantu Cairo": the "to" was heard as part of the first name.
            if !l.contains("to"), let i = l.firstIndex(of: "from"), i > k, i + 2 < n, l[i + 1].count > 4, !ends.contains(l[i + 2]), exact([w[i + 1]]) == nil, ["to", "tu", "ta", "do", "du", "too"].contains(where: { l[i + 1].hasSuffix($0) }) {
                let r = w[i + 1].raw.trimmingCharacters(in: .punctuationCharacters); w.replaceSubrange((i + 1)...(i + 1), with: [Word(raw: String(r.dropLast(l[i + 1].hasSuffix("too") ? 3 : 2))), Word(raw: "to")])
                return frame(&w)
            }
            var s = pair(k), open = !l.contains(where: air.contains)
            if l[k] == "far", let i = l[k...].firstIndex(where: { $0 == "is" || $0 == "are" }), let x = slot("of", i + 1, stop: ["away"]), !["we", "i", "you"].contains(l[x.at.lowerBound]) { s.append(x) }
            if let i = l[k...].firstIndex(of: "in"), s.isEmpty, let x = slot("in", i + 1) { s = [x]; open = true }
            return Frame(kind: "go", open: open, slots: s.sorted { $0.at.lowerBound < $1.at.lowerBound })
        }
        // "show me Phuket on the map", "where is Phuket on the map"
        if let m = l.lastIndex(where: { $0 == "map" || $0 == "maps" }), m > 1, let o = l[..<m].lastIndex(where: { $0 == "on" || $0 == "in" }), m - o < 4, let a = l[..<o].lastIndex(where: { ["me", "show", "find", "is", "where", "locate", "open", "see", "up", "at"].contains($0) }), a + 1 < o, o - a < 6 {
            return Frame(kind: "map", open: true, slots: [Slot(role: "in", at: (a + 1)..<o)])
        }
        if let k = l.firstIndex(where: near.contains), let i = l[k...].firstIndex(where: { ["in", "of", "from", "near"].contains($0) }), let s = slot("in", i + 1) { return Frame(kind: "near", open: true, slots: [s]) }
        return nil
    }

    // MARK: Choosing

    private static func choose(_ said: [Word], _ full: [[Word]], _ bits: [[Word]], open: Bool, _ rest: [[UInt8]]) -> (name: String, sure: Bool)? {
        let mine = exact(said), first = said[0].low, key = sound(said)
        if never.contains(first), said.count == 1, first.count > 5 || !["the", "that", "these", "those", "its", "his"].contains(first) { return nil }
        guard !key.isEmpty, key.count < 24 else { return nil }
        let theirs = full.compactMap(exact)
        if let mine {
            // A real place. Only another real place, heard by a whole other listener, can raise a doubt.
            let not = theirs.filter { !same($0, mine) && book[$0].keys[0] != book[mine].keys[0] }; guard let q = Dictionary(grouping: not, by: { $0 }).max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) else { return nil }
            let me = 1 + theirs.count - not.count; if q.value.count < me { return nil }
            return (book[q.key].name, q.value.count >= me + 2)
        }
        // Everything heard in this spot, with how much it counts.
        var seen: [(key: [UInt8], weight: Float)] = [(key, 1)], hits: [Int: Float] = [:]
        for x in full { let k = sound(x); if !k.isEmpty, k.count < 24 { seen.append((k, 1)) } }
        for t in theirs { hits[t] = 0.16 }
        for b in bits {
            var x = b[...]; while let f = x.first, x.count > 1, little.contains(f.low), exact(Array(x)) == nil { x.removeFirst() }; while let e = x.last, x.count > 1, little.contains(e.low) { x.removeLast() }
            guard x.count < 5, let f = x.first, !(x.count == 1 && (little.contains(f.low) || ends.contains(f.low) || never.contains(f.low))) else { continue }
            var y = Array(x)
            // One word of a longer name: "Lumpur" for the second half of "Kuala Lobo".
            if y.count < said.count, exact(y) == nil {
                let k = sound(y); guard let i = (0...(said.count - y.count)).min(by: { far(k, sound(Array(said[$0..<($0 + y.count)]))) < far(k, sound(Array(said[$1..<($1 + y.count)]))) }), far(k, sound(Array(said[i..<(i + y.count)]))) < 0.4 else { continue }
                y = Array(said[..<i]) + y + Array(said[(i + y.count)...])
            }
            let k = sound(y), d = far(k, key), e = exact(y); guard !k.isEmpty, k.count < 24, d < (e != nil ? 0.42 : 0.28), !rest.contains(where: { far(k, $0) < d }) else { continue }
            seen.append((k, 0.25)); if let e { hits[e] = max(hits[e] ?? 0, 0.09) }
        }
        let total = seen.reduce(0) { $0 + $1.weight }
        var top: [(i: Int, d: Float)] = []
        for (i, p) in book.enumerated() where !p.quiet {
            let hit = hits[i] ?? 0; if hit == 0, abs(p.keys[0].count - key.count) > 3 { continue }
            var sum: Float = 0; for s in seen { var d: Float = 0.5; for k in p.keys { d = min(d, far(k, s.key, d)) }; sum += d * s.weight; if (sum / total) - hit > 0.3 { break } }
            let d = sum / total - hit + (p.big ? 0 : 0.03); if d < 0.3 { top.append((i, d)) }
        }
        top.sort { $0.d < $1.d }
        guard let a = top.first else { return nil }
        let b = top.dropFirst().first { !same($0.i, a.i) }, gap = (b?.d ?? 1) - a.d, hit = hits[a.i] ?? 0
        let usual = said.allSatisfy { ordinary($0.low) || little.contains($0.low) || never.contains($0.low) }, agreed = full.contains { sound($0) == key && exact($0) == nil }
        if debug { print("   ", said.map(\.raw), "->", top.prefix(4).map { "\(book[$0.i].name) \($0.d)" }, "hit", hit, usual ? "usual" : "", agreed ? "agreed" : "", open ? "open" : "") }
        // "the hall", "my place": only when a listener really heard the name.
        if hit == 0, never.contains(first) || first == "a" && open { return nil }
        func away(_ i: Int) -> Float { book[i].keys.map { far($0, key) }.min() ?? 1 }
        // Another place that sounds clearly more like what was handed over (Iman: Amman, although someone heard Iran) is a doubt too.
        let off = away(a.i), rival = top.dropFirst().prefix(8).contains { !same($0.i, a.i) && away($0.i) < off - 0.05 }
        if hit >= 0.16, off > 0.28, theirs.filter({ $0 == a.i }).count < 2 { return off < 0.5 && a.d < 0.16 && !(open && usual) ? (book[a.i].name, false) : nil }
        if hit >= 0.16 { return a.d < 0.16 ? (book[a.i].name, gap >= 0.05 && !rival && !(usual && open && theirs.count < 2 && a.d > 0.04)) : nil }
        if hit > 0 { return a.d < 0.08 ? (book[a.i].name, gap >= 0.05 && !agreed && !usual && !rival) : a.d < 0.12 && (!open || off < 0.2) ? (book[a.i].name, false) : nil }
        // The very same sound, only spelled differently: "Sidney", "Aman".
        if a.d < 0.02, book[a.i].big, gap >= 0.03, !(open && usual) { return (book[a.i].name, !open) }
        // Nobody heard the name itself, so it has to sound very much like it.
        if open && usual { return nil }
        if agreed { return a.d < 0.06 && !(open && usual) ? (book[a.i].name, false) : nil }
        if a.d < 0.07, gap >= 0.05, !usual, book[a.i].big { return (book[a.i].name, true) }
        return a.d < (open ? 0.095 : 0.125) ? (book[a.i].name, false) : nil
    }
    /// The one that was handed over has no place in it, or stops before it ("weather in the"). Another listener that heard nearly the same, with a real place, is used instead.
    private static func instead(_ heard: String, _ w: [Word], _ f: Frame?, _ whole: [(w: [Word], f: Frame)]) -> (text: String, sure: Bool)? {
        let good = whole.filter { o in !o.f.slots.isEmpty && !o.f.open && o.f.slots.allSatisfy { exact(Array(o.w[$0.at])) != nil } }
        guard w.count > 2, let o = good.first else { return nil }
        let a = Array(sound(w).prefix(90)), b = Array(sound(o.w).prefix(90)), d = far(a, b), text = o.w.map(\.raw).joined(separator: " ")
        if debug { print("    instead", d, text) }
        let one = Set(good.map { g in g.f.slots.map { exact(Array(g.w[$0.at])) ?? -1 } }).count == 1
        if f != nil {
            // It knew what was asked, only not where. A finished sentence may well be right, so that is asked.
            let cut = ["in", "at", "for", "from", "to", "the"].contains(w.last!.low), same = zip(w, o.w).prefix(max(2, w.count - 2)).allSatisfy { $0.low == $1.low }
            return same && o.w.count >= w.count ? (text, cut && one) : nil
        }
        return d < 0.2 && one ? (text, true) : d < 0.27 ? (text, false) : nil
    }
    #if TESTING
    static var debug = false
    #else
    private static let debug = false
    #endif

    // MARK: How it sounds

    /// Letters to rough sounds. Long and short vowels are the same; A is "eye", S sh, C ch, J j, T th, N ng, R an r that many people don't say.
    private static func sound(_ w: [Word]) -> [UInt8] {
        var s = ""; for x in w {
            // "LN" is said as letters.
            let caps = x.raw.filter(\.isLetter); if caps.count < 4, caps.count > 1, caps == caps.uppercased() { for c in x.low { s += letters[c] ?? String(c) } } else { s += tidy(x.low == "st" ? "saint" : x.low) }
        }
        return sound(s)
    }
    private static let letters: [Character: String] = ["a": "ey", "b": "bi", "c": "si", "d": "di", "e": "i", "f": "ef", "g": "ji", "h": "eich", "i": "ay", "j": "jey", "k": "key", "l": "el", "m": "em", "n": "en", "o": "o", "p": "pi", "q": "kyu", "r": "ar", "s": "es", "t": "ti", "u": "yu", "v": "vi", "w": "dabelyu", "x": "eks", "y": "way", "z": "zi"]
    /// A silent e at the end of a word changes the vowel before it.
    private static func tidy(_ s: String) -> String {
        guard s.count > 2, s.hasSuffix("e") else { return s }
        var c = Array(s); c.removeLast(); let v = Set("aeiouy"); guard !v.contains(c.last!), c.contains(where: v.contains) else { return s }
        if c.count > 1, c[c.count - 2] == "i" { c[c.count - 2] = "y"; c.insert("a", at: c.count - 2) } else if c.last == "c" { c[c.count - 1] = "s" } else if c.last == "g" { c[c.count - 1] = "j" }
        return String(c)
    }
    private static func sound(_ s: String) -> [UInt8] {
        let c = s.utf8.filter { $0 < 128 }, n = c.count; var o: [UInt8] = [], i = 0
        func at(_ k: Int) -> UInt8 { k >= 0 && k < n ? c[k] : 0 }
        func isV(_ x: UInt8) -> Bool { x == 97 || x == 101 || x == 105 || x == 111 || x == 117 }
        func put(_ x: Character) { let b = x.asciiValue!; if o.last != b { o.append(b) } }
        while i < n {
            let x = Character(UnicodeScalar(c[i])), y = at(i + 1), z = Character(UnicodeScalar(y == 0 ? 32 : y)); var step = 1
            switch x {
            case "a": if z == "i" || z == "y" { put("A"); step = 2 } else if z == "u" || z == "w" { put("o"); step = 2 } else { put("a") }
            case "e": if z == "i" || z == "y" { put(i + 2 == n && z == "y" ? "i" : "A"); step = 2 } else if z == "e" || z == "a" { put("i"); step = 2 } else if z == "u" || z == "w" { put("u"); step = 2 } else { put("e") }
            case "i": if z == "e" { put("i"); step = 2 } else if z == "g", at(i + 2) == 110, i + 3 == n || !isV(at(i + 3)) { put("A"); step = 2 } else { put("i") }
            case "o": if z == "o" || z == "u" { put("u"); step = 2 } else if z == "a" || z == "w" || z == "e" { put("o"); step = 2 } else { put("o") }
            case "u": put("u"); if z == "e" || z == "i" { step = 2 }
            case "y": if isV(y) { put("y") } else { put("i") }
            case "c": if z == "h" { put("C"); step = 2 } else if z == "k" { put("k"); step = 2 } else if z == "e" || z == "i" || z == "y" { put("s") } else { put("k") }
            case "s": if z == "h" { put("S"); step = 2 } else if z == "c", at(i + 2) == 104 { put("S"); step = 3 } else { put("s") }
            case "t": if z == "h" { put("T"); step = 2 } else if z == "c", at(i + 2) == 104 { put("C"); step = 3 } else if z == "z" { put("s"); step = 2 } else { put("t") }
            case "p": if z == "h" { put("f"); step = 2 } else { put("p") }
            case "g":
                // Silent in "daughter" and "right", said in "Baghdad".
                let two = isV(at(i - 1)) && isV(at(i - 2)), right = at(i - 1) == 105 && at(i + 2) == 116
                if z == "h", two || right { step = 2 } else if z == "h" { put("g"); step = 2 } else if z == "e" || z == "i" { put("J") } else { put("g") }
            case "k", "d", "b": put(x); if z == "h" { step = 2 }
            case "z": if z == "h" { put("J"); step = 2 } else { put("z") }
            case "j": put("J")
            case "q": put("k"); if z == "u", isV(at(i + 2)) { put("w"); step = 2 }
            case "x": if i == 0 { put("z") } else { put("k"); put("s") }
            case "n": if z == "g", !isV(at(i + 2)) { put("N"); step = 2 } else { put("n") }
            case "h": if isV(y) || y == 121 { put("h") }
            case "r": put(isV(y) || y == 121 || y == 114 ? "r" : "R")
            case "w": if isV(y) || y == 104 || y == 121 { put("w") }
            default: if x.isLetter { put(x) }
            }
            i += step
        }
        return o
    }
    /// What it costs to hear one sound as another, from the usual mix-ups between accents. Row and column 0: a sound left out or added.
    private static let costs: [Float] = {
        var t = [Float](repeating: 1, count: 128 * 128); func to(_ a: Character, _ b: Character, _ v: Float) { let x = Int(a.asciiValue!), y = Int(b.asciiValue!); t[x * 128 + y] = v; t[y * 128 + x] = v }
        let vowels = "aeiouA"; for a in vowels { for b in vowels { to(a, b, a == b ? 0 : 0.35) } }
        for p in "ae ei ou ao Aa Ae Ai".split(separator: " ") { to(p.first!, p.last!, 0.2) }
        for (v, l) in [(Float(0.1), "rR iy"), (0.2, "vw nN"), (0.3, "bp dt gk sz fv CJ kh td TD"), (0.35, "bv Tt Ts Td Tz sS SC mn Jy uw"), (0.45, "bw pf rl Rl dr JS zJ gJ kC ln gh Tf SJ zS td tC dJ")] { for p in l.split(separator: " ") where t[Int(p.first!.asciiValue!) * 128 + Int(p.last!.asciiValue!)] > v { to(p.first!, p.last!, v) } }
        for x in 1..<128 { t[x * 129] = 0; t[x] = 0.75; t[x * 128] = 0.75 }
        for (v, l) in [(Float(0.35), "aeiouA"), (0.25, "R"), (0.35, "h"), (0.45, "wyrn")] { for c in l { let x = Int(c.asciiValue!); t[x] = v; t[x * 128] = v } }
        return t
    }()
    /// 0 is the same sound; from about 0.3 on they are different names. Gives up early once it is past `cap`.
    private static func far(_ a: [UInt8], _ b: [UInt8], _ cap: Float = 9) -> Float {
        let n = a.count, m = b.count; if n == 0 || m == 0 { return 1 }
        let size = max(3, Float(n + m) / 2), stop = cap * size
        return withUnsafeTemporaryAllocation(of: Float.self, capacity: m + 1) { r in costs.withUnsafeBufferPointer { t in a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            r[0] = 0; for j in 0..<m { r[j + 1] = r[j] + t[Int(b[j])] }
            for i in 0..<n {
                let x = Int(a[i]) * 128, gone = i == n - 1 ? min(t[x], 0.45) : t[x]; var d = r[0]; r[0] += gone; var low = r[0]
                for j in 0..<m {
                    let y = Int(b[j]), up = r[j + 1]
                    // A wrong first sound weighs more: that is the one people say most clearly.
                    var v = d + t[x + y] * (i == 0 && j == 0 ? 1.25 : 1); v = min(v, up + gone, r[j] + (j == m - 1 ? min(t[y], 0.45) : t[y])); d = up; r[j + 1] = v; low = min(low, v)
                }
                if low > stop { return 1 }
            }
            return r[m] / size
        } } } }
    }

    // MARK: The list

    /// `quiet`: known, so it is left alone, but nothing is ever turned into it.
    private struct Place { var name: String, keys: [[UInt8]], big: Bool, quiet: Bool }
    private static func exact(_ w: [Word]) -> Int? { w.count > 6 ? nil : index[(w.first?.low == "st" && w.count > 1 ? "saint" + w.dropFirst().map(\.low).joined() : w.map(\.low).joined())] ?? (w.count > 1 && w[0].low == "the" ? index[w.dropFirst().map(\.low).joined()] : nil) }
    private static func same(_ a: Int, _ b: Int) -> Bool { a == b || book[a].keys[0] == book[b].keys[0] && book[a].name.lowercased() == book[b].name.lowercased() }
    private static let book: [Place] = {
        var o: [Place] = []
        for (list, big, quiet) in [(large, true, false), (small, false, false), (known, false, true)] {
            for e in list.split(whereSeparator: { $0 == "," || $0 == "\n" }) {
                let p = e.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }; guard let name = p.first, !name.isEmpty else { continue }
                // After the colon: how it is really said, when the spelling doesn't show it.
                var k = [sound(split(name))]; if p.count > 1 { k.append(sound(p[1])) }
                o.append(Place(name: name, keys: k, big: big, quiet: quiet))
            }
        }
        return o
    }()
    private static let index: [String: Int] = { var d: [String: Int] = [:]; for (i, p) in book.enumerated() { let k = split(p.name).map(\.low).joined(); if d[k] == nil { d[k] = i } }; return d }()
    /// The Mac's own list of English words, looked up on disk. Without it every word counts as ordinary, so less is repaired.
    private static let words = try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .alwaysMapped)
    private static func ordinary(_ s: String) -> Bool {
        if listed(s) { return true }
        for (e, r) in [("ies", "y"), ("es", ""), ("s", ""), ("ing", ""), ("ing", "e"), ("ed", ""), ("ed", "e")] where s.count > e.count + 2 && s.hasSuffix(e) && listed(s.dropLast(e.count) + r) { return true }
        return false
    }
    private static func listed(_ s: String) -> Bool {
        guard let d = words else { return true }
        let q = Array(s.utf8)
        return d.withUnsafeBytes { p in
            var a = 0, b = p.count
            while a < b {
                var m = (a + b) / 2; while m > a, p[m - 1] != 10 { m -= 1 }
                var e = m; while e < p.count, p[e] != 10 { e += 1 }
                // Names in that list have a capital, and are not ordinary words.
                var c = 0, k = 0; while c == 0, k < q.count || m + k < e { let x = k < q.count ? q[k] : 0, y = m + k < e ? p[m + k] | 32 : 0; c = Int(x) - Int(y); k += 1 }
                if c == 0 { return p[m] > 96 || (m > 1 && twin(p, m, q)) || (e + 1 < p.count && p[e + 1] > 96 && twin(p, e + 1 + q.count + 1, q)) }
                if c < 0 { b = m } else { a = e + 1 }
            }
            return false
        }
    }
    /// The line that ends just before `m` is this word, without a capital.
    private static func twin(_ p: UnsafeRawBufferPointer, _ m: Int, _ q: [UInt8]) -> Bool {
        let a = m - 1 - q.count; guard a >= 0, m <= p.count, a == 0 || p[a - 1] == 10, p[m - 1] == 10 else { return false }
        return !q.indices.contains { p[a + $0] != q[$0] }
    }

    private static let large = """
    Dubai,Abu Dhabi:abu zabi,Sharjah,Ajman,Fujairah,Ras Al Khaimah,Al Ain,Doha,Muscat:maskat,Salalah,Manama,Bahrain,Kuwait,Kuwait City,Riyadh,Jeddah,Mecca,Medina,Dammam,Khobar,Taif,Tabuk,Abha,Amman,Aqaba,Petra,Beirut:beyrut,Tripoli,Damascus,Aleppo,Baghdad,Basra,Erbil,Mosul,Tehran,Isfahan,Shiraz,Mashhad,Tabriz,Jerusalem,Tel Aviv,Haifa,Gaza,Ramallah,Cairo:kahira,Alexandria,Giza,Luxor,Aswan,Hurghada,Sharm El Sheikh:sharm el shake,Khartoum,Sanaa,Aden,Tunis,Algiers,Oran,Casablanca,Marrakesh:marrakesh,Rabat,Fez,Tangier,Agadir
    Istanbul,Ankara,Izmir,Antalya,Bodrum,Cappadocia,Bursa,Trabzon,Mumbai,Delhi,New Delhi,Bangalore,Bengaluru,Chennai,Hyderabad,Kolkata,Pune:poona,Ahmedabad,Jaipur,Goa,Kochi,Kerala,Lucknow,Surat,Agra,Varanasi,Chandigarh,Amritsar,Nagpur,Indore,Bhopal,Patna,Srinagar,Mysore,Udaipur,Karachi,Lahore,Islamabad,Rawalpindi,Peshawar,Quetta,Multan,Faisalabad,Sialkot,Dhaka,Chittagong,Sylhet,Colombo,Kandy,Galle:gol,Kathmandu,Pokhara,Thimphu:timpu,Kabul,Kandahar,Male:mahley,Maldives,Tashkent,Samarkand,Almaty,Astana,Bishkek,Baku,Tbilisi,Yerevan
    Singapore,Kuala Lumpur,Penang,Langkawi,Johor Bahru,Malacca,Kota Kinabalu,Kuching,Jakarta,Bali,Denpasar,Bandung,Surabaya,Yogyakarta:jogjakarta,Medan,Lombok,Bangkok,Phuket:pooket,Pattaya,Chiang Mai,Krabi,Koh Samui:ko samui,Hanoi,Ho Chi Minh City:ho chi min siti,Saigon,Da Nang,Hoi An,Nha Trang,Phnom Penh:panom pen,Siem Reap:siem reep,Vientiane,Luang Prabang,Yangon,Manila,Cebu,Davao,Boracay,Palawan,Hong Kong,Macau,Taipei,Kaohsiung:gaoshung,Beijing,Shanghai,Guangzhou:gwangjo,Shenzhen:shenjen,Chengdu,Chongqing:chongching,Wuhan,Xi'an:shian,Hangzhou:hangjo,Nanjing,Tianjin:tienjin,Qingdao:chingdao,Harbin,Lhasa,Seoul:sole,Busan,Incheon,Jeju,Tokyo,Osaka,Kyoto,Nagoya,Sapporo,Hiroshima,Fukuoka,Okinawa,Yokohama,Kobe:kobey,Nara,Pyongyang,Ulaanbaatar
    London,Manchester,Birmingham:birmingam,Liverpool,Leeds,Glasgow,Edinburgh:edinbra,Bristol,Cardiff,Belfast,Newcastle,Sheffield,Nottingham:nottingam,Leicester:lester,Oxford,Cambridge:keymbrij,Brighton:braiton,Southampton,Aberdeen,York,Dublin,Cork,Galway,Limerick,Paris,Lyon,Marseille:marsey,Nice:nees,Bordeaux:bordo,Toulouse:toolooz,Strasbourg,Lille:leel,Cannes:kan,Monaco,Berlin,Munich:myunik,Hamburg,Frankfurt,Cologne:kolon,Stuttgart,Dusseldorf,Leipzig,Dresden,Vienna:vyena,Salzburg,Innsbruck,Zurich:zurik,Geneva,Basel,Bern,Lucerne,Lausanne:lozan,Interlaken,Amsterdam,Rotterdam,The Hague:the hayg,Brussels,Antwerp,Bruges:broozh,Luxembourg,Rome,Milan,Venice,Florence,Naples:neypels,Turin,Bologna,Verona,Pisa,Bari,Palermo,Catania,Genoa,Sicily,Sardinia,Capri,Madrid,Barcelona,Seville,Valencia,Malaga,Granada,Bilbao,Ibiza:ibitha,Mallorca:mayorka,Majorca,Tenerife:tenereef,Lisbon,Porto,Faro,Madeira,Athens,Santorini,Mykonos,Crete,Rhodes,Corfu,Thessaloniki,Nicosia,Limassol,Paphos,Larnaca,Malta,Valletta
    Copenhagen,Stockholm,Gothenburg,Oslo,Bergen,Helsinki,Reykjavik:reykyavik,Tallinn,Riga,Vilnius,Warsaw,Krakow,Gdansk,Prague:prahg,Budapest,Bratislava,Ljubljana:lyublyana,Zagreb,Split,Dubrovnik,Belgrade,Sarajevo:sarayevo,Skopje:skopye,Tirana,Sofia,Bucharest,Chisinau,Kyiv:keev,Kiev,Lviv,Odesa,Kharkiv,Minsk,Moscow,Saint Petersburg,Sochi,Kazan,Novosibirsk,Vladivostok
    New York,Los Angeles,Chicago:shikago,Houston:hyuston,Phoenix:feenix,Philadelphia,San Antonio,San Diego,Dallas,San Jose:san hozey,Austin,San Francisco,Seattle,Denver,Boston,Washington,Las Vegas,Miami,Orlando,Tampa,Atlanta,Detroit,Minneapolis,Portland,Nashville,Memphis,New Orleans,Charlotte,Baltimore,Pittsburgh,Cleveland,Columbus,Cincinnati,Indianapolis,Milwaukee,Kansas City,Salt Lake City,Sacramento,Honolulu,Hawaii,Maui,Anchorage,Oakland,Tucson:tooson,Albuquerque:albukerky,El Paso,Raleigh:rali,Buffalo,Toronto,Vancouver,Montreal,Calgary,Ottawa,Edmonton,Winnipeg,Quebec City,Halifax,Banff,Mexico City,Cancun,Guadalajara:gwadalahara,Tijuana:tihwana,Tulum,Havana,Kingston,Nassau,Punta Cana,Santo Domingo,San Juan,Panama City,Guatemala City
    Rio de Janeiro,Sao Paulo,Brasilia,Salvador,Buenos Aires:bweynos ayres,Santiago,Lima,Cusco,Bogota,Medellin:medeyin,Cartagena:kartahena,Quito:kito,Caracas,Montevideo,La Paz,Asuncion,Sydney,Melbourne,Brisbane,Perth,Adelaide,Canberra,Darwin,Hobart,Cairns,Gold Coast,Auckland,Wellington,Christchurch,Queenstown,Fiji,Suva,Tahiti,Bora Bora
    Lagos,Abuja,Kano,Port Harcourt,Accra,Kumasi,Dakar,Abidjan,Bamako,Addis Ababa,Asmara,Mogadishu,Djibouti:jibooti,Nairobi,Mombasa,Kampala,Entebbe,Kigali,Dar es Salaam,Zanzibar,Arusha,Lusaka,Harare,Maputo,Johannesburg,Cape Town,Durban,Pretoria,Gaborone,Windhoek,Luanda,Kinshasa,Antananarivo,Mauritius,Seychelles:seyshels
    India,Pakistan,Bangladesh,Sri Lanka,Nepal,China,Japan,South Korea,North Korea,Taiwan,Thailand:tailand,Vietnam,Cambodia,Laos,Myanmar,Malaysia,Indonesia,Philippines,Brunei,Egypt,Jordan,Lebanon,Syria,Iraq,Iran,Oman,Yemen,Qatar,Saudi Arabia,United Arab Emirates,Israel,Palestine,Turkey,Morocco,Algeria,Tunisia,Libya,Sudan,Ethiopia,Somalia,Kenya,Uganda,Tanzania,Rwanda,Nigeria,Ghana,Senegal,South Africa,Zimbabwe,Zambia,Angola,Namibia,Botswana,Mozambique,Madagascar,England,Scotland,Wales,Ireland,Northern Ireland,Great Britain,United Kingdom,France,Germany,Italy,Spain,Portugal,Greece,Cyprus,Switzerland,Austria,Belgium,Netherlands,Denmark,Sweden,Norway,Finland,Iceland,Poland,Czech Republic,Slovakia,Slovenia,Hungary,Romania,Bulgaria,Serbia,Croatia,Bosnia,Albania,Ukraine,Belarus,Russia,Georgia,Armenia,Azerbaijan,Kazakhstan,Uzbekistan,Afghanistan,Canada,Mexico,Cuba,Jamaica,Bahamas,Panama,Costa Rica,Colombia,Venezuela,Ecuador,Peru,Bolivia,Chile:chili,Argentina,Brazil,Uruguay,Paraguay,Australia,New Zealand,United States,America,California,Texas,Florida,Alaska,Europe,Asia,Africa,Antarctica
    """
    private static let small = """
    Umm Al Quwain,Khor Fakkan,Hatta,Dibba,Liwa,Nizwa,Sohar,Sur,Lusail,Al Wakrah,Hail,Buraidah,Yanbu,Jizan,Najran,Al Ula,Jubail,Neom,Irbid,Zarqa,Jerash,Madaba,Sidon,Tyre,Byblos,Baalbek,Homs,Latakia,Hama,Kirkuk,Najaf,Karbala,Sulaymaniyah,Qom,Ahvaz,Kish,Nablus,Hebron,Bethlehem,Eilat,Jaffa,Port Said,Suez,Ismailia,Dahab,Mansoura,Omdurman,Port Sudan,Benghazi,Sousse:soos,Djerba,Constantine,Annaba,Chefchaouen:shefshawen,Essaouira:esaweera,Meknes,Adana,Konya,Gaziantep,Fethiye,Marmaris,Pamukkale,Alanya
    Thiruvananthapuram,Trivandrum,Coimbatore:koimbator,Madurai,Vadodara,Rajkot,Kanpur,Noida,Gurgaon,Gurugram,Faridabad,Dehradun,Rishikesh,Shimla,Manali,Darjeeling,Gangtok,Guwahati,Shillong,Ranchi,Raipur,Bhubaneswar,Visakhapatnam,Vijayawada,Tirupati,Mangalore,Hubli,Ooty,Puducherry,Pondicherry,Jodhpur,Jaisalmer,Kota,Ajmer,Allahabad,Prayagraj,Ludhiana,Jalandhar,Jammu,Leh,Ladakh,Kashmir,Punjab,Gujarat,Rajasthan,Bihar,Assam,Tamil Nadu,Karnataka,Maharashtra,Telangana,Nashik,Aurangabad,Kozhikode,Calicut,Thrissur,Alleppey,Munnar,Hunza,Skardu,Murree,Gilgit,Abbottabad,Hyderabad Sindh,Sukkur,Gujranwala,Bahawalpur,Sargodha,Gwadar,Cox's Bazar,Khulna,Rajshahi,Jaffna,Negombo,Ella,Trincomalee,Lumbini,Herat,Mazar-i-Sharif,Jalalabad
    Ipoh,Shah Alam,Petaling Jaya,Putrajaya,George Town,Cameron Highlands,Miri,Sandakan,Semarang,Makassar,Palembang,Batam,Ubud,Solo,Malang,Manado,Balikpapan,Padang,Hua Hin,Ayutthaya,Chiang Rai,Udon Thani,Hat Yai,Phuc Quoc:foo kwok,Phu Quoc:foo kwok,Hue:hway,Da Lat,Hai Phong,Sapa,Can Tho,Mandalay,Bagan,Quezon City,Makati,Baguio,Iloilo,Zamboanga,Angeles City,Tagaytay,Siargao,Taichung,Tainan,Suzhou:soojo,Xiamen:shiamen,Guilin:gweylin,Kunming,Dalian,Shenyang,Sanya,Zhuhai,Dongguan,Ningbo,Changsha,Zhengzhou,Urumqi,Daegu,Daejeon,Gwangju,Sendai,Nagasaki,Kanazawa,Nikko,Hakone,Kagoshima,Kumamoto,Naha
    Bradford,Hull,Coventry,Plymouth,Portsmouth,Bournemouth,Exeter,Norwich:norij,Ipswich,Derby:darby,Stoke,Wolverhampton,Sunderland,Middlesbrough,Blackpool,Bolton,Preston,Swansea,Newport,Dundee,Inverness,Stirling,Perthshire,Derry,Canterbury,Dover,Hastings,Swindon,Gloucester:gloster,Worcester:wooster,Cheltenham,Luton,Milton Keynes,Peterborough,Northampton,Lincoln,Chester,Lancaster,Cornwall,Devon,Kent,Essex,Surrey,Sussex,Yorkshire,Waterford,Kilkenny,Killarney,Montpellier,Nantes:nont,Rennes:ren,Grenoble,Annecy,Avignon:avinyon,Dijon,Reims:rans,Versailles:versai,Biarritz,Chamonix:shamoni,Normandy,Brittany,Provence,Saint-Tropez:santropey,Corsica,Hanover,Nuremberg,Bremen,Dortmund,Essen,Bonn,Heidelberg,Freiburg,Potsdam,Graz,Linz,Hallstatt,Zermatt,Lugano,Davos,Montreux,Utrecht,Eindhoven,Groningen,Maastricht,Ghent,Liege
    Trieste,Padua,Rimini,Siena,Pompeii,Sorrento,Positano,Amalfi,Perugia,Lecce:lechey,Brindisi,Cagliari,Taormina,Syracuse,Como,Bergamo,Parma,Modena,Ravenna,Tuscany,Lombardy,Puglia:poolya,Zaragoza,Cordoba,Toledo,Salamanca,Alicante,Murcia,San Sebastian,Santander,Pamplona,Marbella:marbeya,Menorca,Gran Canaria,Lanzarote,Fuerteventura,Canary Islands,Coimbra,Braga,Sintra,Lagos Portugal,Azores,Patras,Heraklion,Chania,Kos,Zakynthos,Naxos,Paros,Milos,Delphi,Meteora,Aarhus,Odense,Aalborg,Malmo,Uppsala,Kiruna,Trondheim,Stavanger,Tromso,Lofoten,Turku,Tampere,Rovaniemi,Lapland,Tartu,Kaunas,Wroclaw:vrotslav,Poznan,Lodz,Zakopane,Brno,Ostrava,Debrecen,Kosice,Bled,Maribor,Zadar,Hvar,Pula,Rijeka,Novi Sad,Nis,Mostar,Podgorica,Kotor,Budva,Pristina,Ohrid,Saranda,Varna,Burgas,Plovdiv,Constanta,Brasov,Cluj,Timisoara,Dnipro,Yekaterinburg,Samara,Omsk,Irkutsk,Rostov,Murmansk,Batumi,Gyumri,Shymkent,Bukhara,Dushanbe,Ashgabat
    Boise,Spokane,Tacoma,Eugene,Fresno,Bakersfield,Long Beach,Santa Monica,Santa Barbara,Santa Cruz,Santa Fe,Palo Alto,Berkeley,Malibu,Pasadena,Anaheim,Palm Springs,Napa,Monterey,Lake Tahoe,Reno,Sedona,Flagstaff,Scottsdale,Boulder,Aspen,Vail,Colorado Springs,Fort Worth,Galveston,Corpus Christi,Laredo,Lubbock,Amarillo,Tulsa,Oklahoma City,Wichita,Omaha,Des Moines:de moin,Saint Louis,Saint Paul,Little Rock,Baton Rouge,Mobile Alabama,Huntsville,Montgomery,Jackson,Knoxville,Chattanooga,Louisville:looivil,Lexington,Savannah,Charleston,Greensboro,Durham,Asheville,Richmond,Norfolk,Virginia Beach,Annapolis,Wilmington,Atlantic City,Newark,Jersey City,Hoboken,Brooklyn,Manhattan,Queens,Bronx,Staten Island,Long Island,Albany,Rochester,Ithaca,Hartford,New Haven,Providence,Cape Cod,Salem,Burlington,Concord,Bangor,Akron,Dayton,Toledo Ohio,Grand Rapids,Ann Arbor,Lansing,Green Bay,Duluth,Fargo,Sioux Falls,Bismarck,Billings,Bozeman,Missoula,Cheyenne,Jacksonville,Fort Lauderdale,West Palm Beach,Key West,Sarasota,Naples Florida,Saint Augustine,Pensacola,Tallahassee,Fairbanks,Juneau,Waikiki,Kauai,Oahu,Yellowstone,Yosemite,Niagara Falls
    Alabama,Arizona,Arkansas:arkansaw,Colorado,Connecticut:kanetikat,Delaware,Idaho,Illinois:ilinoy,Indiana,Iowa,Kansas,Kentucky,Louisiana,Maine,Maryland,Massachusetts,Michigan,Minnesota,Mississippi,Missouri,Montana,Nebraska,Nevada,New Hampshire,New Jersey,New Mexico,North Carolina,South Carolina,North Dakota,South Dakota,Ohio,Oklahoma,Oregon,Pennsylvania,Rhode Island,Tennessee,Utah,Vermont,Virginia,West Virginia,Wisconsin,Wyoming,Ontario,Quebec,Alberta,British Columbia,Manitoba,Saskatchewan,Nova Scotia,Newfoundland,Mississauga,Brampton,Hamilton,Kitchener,London Ontario,Sudbury,Thunder Bay,Regina,Saskatoon,Kelowna,Whistler,Jasper,Fredericton,Moncton,Yellowknife,Whitehorse,Puebla,Merida,Oaxaca:wahaka,Monterrey,Acapulco,Puerto Vallarta:pwerto vayarta,Cabo San Lucas,Playa del Carmen,Cozumel,Varadero,Montego Bay,Ocho Rios,Bridgetown,Barbados,Trinidad,Port of Spain,Trinidad and Tobago,Antigua,Saint Lucia,Aruba,Curacao,Bermuda,Cayman Islands,Martinique,Guadeloupe,Grenada,Haiti,Port-au-Prince,Dominican Republic,Puerto Rico,Belize,Honduras,Nicaragua,Managua,El Salvador,Guatemala,Tegucigalpa,San Salvador,Guyana,Georgetown,Suriname
    Fortaleza,Recife,Curitiba,Porto Alegre,Manaus,Belo Horizonte,Florianopolis,Iguazu,Mendoza,Cordoba Argentina,Rosario,Bariloche,Ushuaia,Patagonia,Valparaiso,Atacama,Arequipa,Machu Picchu,Guayaquil,Galapagos,Cali,Barranquilla,Santa Marta,Maracaibo,Sucre,Newcastle Australia,Geelong,Townsville,Byron Bay,Alice Springs,Wollongong,Launceston,Tasmania,Queensland,Dunedin,Rotorua,Hamilton New Zealand,Samoa,Tonga,Papua New Guinea,Port Moresby,Vanuatu,Guam
    Ibadan,Kaduna,Enugu,Benin City,Calabar,Jos,Freetown,Monrovia,Conakry,Bissau,Banjul,Gambia,Niamey,Ouagadougou,Lome,Cotonou,Douala,Yaounde,Libreville,Brazzaville,Bangui,Malabo,Hargeisa,Kisumu,Nakuru,Eldoret,Jinja,Dodoma,Kilimanjaro,Serengeti,Bujumbura,Lilongwe,Blantyre,Livingstone,Bulawayo,Victoria Falls,Beira,Port Elizabeth,Bloemfontein,Stellenbosch,Soweto,Maseru,Mbabane,Juba,Benin,Burkina Faso,Burundi,Cameroon,Cape Verde,Chad,Congo,Comoros,Eritrea,Eswatini,Gabon,Guinea,Ivory Coast,Lesotho,Liberia,Malawi,Mali,Mauritania,Nouakchott,Niger,Sierra Leone,South Sudan,Togo,Andorra,Bhutan,Estonia,Kosovo,Kyrgyzstan,Latvia,Liechtenstein,Lithuania,Moldova,Mongolia,Montenegro,North Macedonia,San Marino,Tajikistan,Turkmenistan,Vatican City,Greenland,Faroe Islands,Siberia,Crimea,Tibet,Borneo,Sumatra,Java,Scandinavia,Middle East
    """
    /// Short names, nicknames, and places that are also everyday words.
    private static let known = """
    LA,L A,NYC,DC,Washington DC,UK,US,USA,UAE,KL,KSA,EU,SF,Philly,Vegas,Frisco,New York City,NY,Saudi,Arabia,Emirates,Korea,Britain,Holland,Reading,Bath,Mobile,Orange,Sandwich,Battle,Rugby,Deal,Ware,Wells,Rye,Bury,Ely,Eye,Poole,Slough,Crewe,Hove,Leigh,Barking,Hell,Hope,Paradise,Normal,Surprise,Boring,Independence,Enterprise,Plains,Aurora,Phoenix Arizona,Page,Flint,Gary,Troy,Rome Georgia,Athens Georgia,Paris Texas,Dallas Texas,Austin Texas,Bend,Hood River,Provo,Ogden,Moab,Lodi,Chico,Davis,Irvine,Burbank,Compton,Oxnard,Ventura,San Mateo,San Bernardino,Riverside,Modesto,Stockton,Cupertino,Mountain View,Sunnyvale,Fremont,Santa Clara,Santa Rosa,Santa Ana,Glendale,Mesa,Tempe,Chandler,Gilbert,Henderson,Yuma,Plano,Arlington,Irving,Garland,McKinney,Waco,Odessa,Midland,Tyler,Beaumont,Brownsville,McAllen,Katy,Norman,Topeka,Lawrence,Olathe,Lincoln Nebraska,Sioux City,Cedar Rapids,Davenport,Dubuque,Madison,Racine,Kenosha,Peoria,Springfield,Naperville,Joliet,Rockford,Champaign,Evanston,Gainesville,Ocala,Daytona,Daytona Beach,Clearwater,Saint Petersburg Florida,Boca Raton,Hialeah,Macon,Augusta,Marietta,Birmingham Alabama,Tuscaloosa,Biloxi,Shreveport,Lafayette,Fayetteville,Bentonville,Branson,Winston-Salem,Cary,Columbia,Greenville,Myrtle Beach,Roanoke,Chesapeake,Alexandria Virginia,Bethesda,Rockville,Frederick,Dover Delaware,Trenton,Princeton,Camden,Paterson,Yonkers,White Plains,Utica,Binghamton,Erie,Scranton,Allentown,Lancaster Pennsylvania,Hershey,Stamford,Greenwich,Bridgeport,Newport Rhode Island,Worcester Massachusetts,Lowell,Lynn,Quincy,Plymouth Massachusetts,Nantucket,Portland Maine,Portland Oregon,Manchester New Hampshire,Flushing,Harlem,Canton,Youngstown,Kalamazoo,Dearborn,Saginaw,Fort Wayne,Bloomington,South Bend,Evansville,Gettysburg,Hampton,Everett,Bellevue,Redmond,Olympia,Yakima,Walla Walla,Kirkland,Medford,Bellingham,Surrey British Columbia,Burnaby,Richmond British Columbia,Nanaimo,Victoria,Kamloops,Red Deer,Lethbridge,Medicine Hat,Oshawa,Markham,Vaughan,Guelph,Windsor,Waterloo,Laval,Gatineau,Sherbrooke,Charlottetown,Saint Johns,Saint Ives,Saint Albans,Saint Andrews,Barrie,Wien,Roma,Milano,Firenze,Napoli,Bombay,Calcutta,Madras,Makkah,Madinah,Peking,Wembley,Tyrone,Marsa Alam,Al Khobar,Jeddah Airport,Kingston upon Hull,Stratford,Kensington,Notting Hill
    Croydon,Wimbledon,Greenwich London,Soho,Chelsea,Camden Town,Hackney,Islington,Brixton,Ealing,Watford,Guildford,Woking,Crawley,Maidstone,Dartford,Basildon,Southend,Chelmsford,Colchester,Harlow,Stevenage,Bedford,Basingstoke,Winchester,Salisbury,Torquay,Truro,Falmouth,Penzance,Newquay,Weymouth,Dorset,Somerset,Wiltshire,Norfolk England,Suffolk,Cumbria,Durham England,Carlisle,Darlington,Hartlepool,Harrogate,Wakefield,Huddersfield,Halifax England,Doncaster,Rotherham,Barnsley,Grimsby,Scunthorpe,Skegness,Whitby,Scarborough,Oldham,Rochdale,Stockport,Wigan,Warrington,Salford,Burnley,Blackburn,Southport,Telford,Shrewsbury,Hereford,Stafford,Burton,Mansfield,Loughborough,Kettering,Corby,Rutland,Wrexham,Bangor Wales,Aberystwyth,Tenby,Paisley,Ayr,Falkirk,Fife,Oban,Skye,Isle of Skye,Isle of Man,Isle of Wight,Jersey,Guernsey,Orkney,Shetland,Lisburn,Newry,Sligo,Donegal,Mayo,Kerry,Tralee,Dingle,Wexford,Wicklow,Dundalk,Drogheda,Athlone,Clare,Mumbles,Tring,Bow,Barnet,Harrow,Luton Airport,Heathrow,Gatwick,JFK,Bay of Bengal,Dead Sea,Red Sea,Black Sea,Bondi,Bondi Beach,Parramatta,Manly,Ballarat,Bendigo,Mackay,Rockhampton,Broome,Kalgoorlie,Fremantle,Bunbury,Albury,Wagga Wagga,Dubbo,Orange New South Wales,Victoria Australia,Napier,Nelson,Tauranga,Taupo,Wanaka,Invercargill,Palmerston North,Tours,Metz,Nancy,Angers,Brest,Le Mans,Caen,Rouen,Calais,Amiens,Arles,Antibes,Menton,Lourdes,Pau,Bath England,Kiel,Mainz,Ulm,Trier,Aachen,Mannheim,Karlsruhe,Augsburg,Wurzburg,Regensburg,Chur,Sion,Vevey,Delft,Leiden,Haarlem,Breda,Arnhem,Nijmegen,Mons,Namur,Leuven,Vigo,Leon,Burgos,Cadiz,Jerez,Ronda,Girona,Tarragona,Sitges,Benidorm,Almeria,Nerja,Tarifa,Ceuta,Melilla,Gibraltar,Evora,Cascais,Aveiro,Nazare,Ostia,Udine,Pavia,Lucca,Pescara,Ancona,Salerno,Matera,Bolzano,Trento,Ischia,Elba,Cork City,Nis Serbia,Perm,Tula,Ufa,Nome,Ada,Kent Washington,Cali Colombia,Sale,Asir,Arar,Muharraq,Mirdif,Deira,Jumeirah,Marina,Dubai Marina,Yas Island,Saadiyat,Karama,Zabeel,Hamra,Salmiya,Jahra,Hawally,Fahaheel,Seeb,Ruwais,Mussafah,Al Barsha,Bandra,Andheri,Juhu,Thane,Connaught Place,Clifton,Gulberg,Gulshan,Banani,Kota Bharu,Bukit Bintang,Orchard Road,Sentosa,Changi,Shibuya,Shinjuku,Akihabara,Ginza,Gangnam,Itaewon,Kowloon,Lantau,Bay Area,Silicon Valley,Midwest,Hamptons,Catskills,Poconos,Ozarks,Alps,Swiss Alps,Himalayas,Andes,Everest,Mount Everest,Mount Fuji,Kruger,Sahara,Amazon,Death Valley,Grand Canyon,Mount Rushmore,Disneyland,Disney World,Times Square,Central Park,Hollywood,Beverly Hills,Venice Beach,Silverlake,Santorini Greece,Bali Indonesia
    """
}
