import Foundation

/// "No, I said Bali", "I said fifteen, not fifty": the request just before is done again with the right word, whatever word it was. And "Bali or Bari?" when two are equally likely.
/// Never for anything that sends, deletes, buys or changes a setting: that goes the usual way, to the AI and the safety rules.
/// Nothing here decides what was asked for: it hands back a request, which is read like any other.
enum Misheard {
    // MARK: Words
    /// A word of a request, where it stands in it, and only its letters and digits.
    struct Word { let at: Range<String.Index>, key: String, big: Bool, ends: Bool }
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased().filter { $0.isLetter || $0.isNumber } }
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    static func words(_ s: String) -> [Word] {
        s.split(whereSeparator: \.isWhitespace).compactMap { p in
            // The mark after a word, and the 's of "Boston's", stay where they are when the word is changed.
            var a = p.startIndex, b = p.endIndex; while a < b, !p[a].isLetter, !p[a].isNumber { a = p.index(after: a) }; while a < b, !p[p.index(before: b)].isLetter, !p[p.index(before: b)].isNumber { b = p.index(before: b) }
            let ends = b < p.endIndex; let t = p[a..<b]; for x in ["'s", "’s"] where t.lowercased().hasSuffix(x) && t.count > 3 { if !asks.contains(plain(String(t))) { b = p.index(b, offsetBy: -2) } }
            return a < b ? Word(at: a..<b, key: plain(String(p[a..<b])), big: p[a].isUppercase && !["i", "im", "ill", "id", "ive"].contains(plain(String(p[a..<b]))), ends: ends) : nil
        }
    }
    private static let asks = set("whats wheres whos hows whens thats its lets heres theres what where who how when that it let here there")
    /// Said or not, they change nothing about what is asked.
    private static let light = set("hey eve jarvis please can could you just me the a an is s um uh")
    private static let before = set("in at to for of from about near by called on around into between")
    private static let after = set("today tomorrow tonight now right this next on at in to for from by and or please like during yesterday near with of")
    private static let verbs = set("open play search google find launch visit show")
    /// These are answers, orders or pointing, never a name that was misheard.
    private static let never = set("yes yeah yep yup no nope nah ok okay sure stop wait cancel thanks thank please it that this these those them one ones first second third last next other same again more less now today tomorrow tonight yesterday here there up down left right back nothing something everything never not all both either neither what why how who when where hello hi hey eve jarvis go do dont and or but so too also louder quieter problem worries way idea need")
    /// With more words after them, these begin an order.
    private static let orders = set("call text email message write make create take set remind turn add buy delete order book tell ask send set close click press type put move start stop pause skip scroll remove read translate save download install quit check use i we he she they you my")
    /// Numbers are never remembered: fifteen isn't always fifty.
    private static let numbers = set("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand million half quarter")
    /// Said alone these are only a remark. After "I said" they can be a name: Nice is a city.
    private static let remarks = set("good great cool nice wow fine perfect awesome weird funny bad brilliant beautiful lovely interesting amazing excellent really seriously alright sweet incredible fantastic wonderful terrible bye goodbye damn gosh true exactly right correct")

    // MARK: Sound
    /// How much two words sound alike, from 0 to 1. Vowels, and pairs that accents mix up (b and v, l and r, s and z), count for little.
    static func alike(_ a: String, _ b: String) -> Double {
        let x = sounds(a), y = sounds(b); guard !x.isEmpty, !y.isEmpty else { return 0 }
        var row = [0.0]; for c in y { row.append(row.last! + alone(c)) }
        for (n, c) in x.enumerated() {
            var new = [row[0] + alone(c)]
            for (m, d) in y.enumerated() { new.append(min(row[m] + swap(c, d) * (n == 0 && m == 0 ? 1.3 : 1), row[m + 1] + alone(c), new[m] + alone(d))) }
            row = new
        }
        let most = max(x.reduce(0) { $0 + heavy($1) }, y.reduce(0) { $0 + heavy($1) }); return max(0, 1 - row.last! / most)
    }
    private static let vowels = Set("aeiou"), groups: [Set<Character>] = [Set("bpvf"), Set("lrw"), Set("dtT"), Set("szSTJ"), Set("kgh"), Set("mn"), Set("SJ")]
    private static func heavy(_ c: Character) -> Double { vowels.contains(c) ? 0.5 : 1 }
    private static func alone(_ c: Character) -> Double { vowels.contains(c) || c == "h" || c == "r" ? 0.35 : 0.7 }
    private static func swap(_ a: Character, _ b: Character) -> Double {
        if a == b { return 0 }; let v = vowels.contains(a); if v != vowels.contains(b) { return 1 }
        return v ? 0.25 : groups.contains { $0.contains(a) && $0.contains(b) } ? 0.35 : 1
    }
    private static let spelled: [(String, String)] = [("tch", "J"), ("sch", "S"), ("ph", "f"), ("th", "T"), ("sh", "S"), ("ch", "J"), ("ck", "k"), ("gh", "g"), ("wh", "w"), ("kn", "n"), ("wr", "r"), ("qu", "kw"), ("ce", "se"), ("ci", "si"), ("cy", "si"), ("ge", "Je"), ("gi", "Ji"), ("ee", "i"), ("ea", "i"), ("oo", "u"), ("ou", "u"), ("ey", "i"), ("ay", "e"), ("ai", "e"), ("x", "ks"), ("c", "k"), ("q", "k"), ("j", "J"), ("y", "i")]
    private static let speller: NumberFormatter = { let f = NumberFormatter(); f.locale = Locale(identifier: "en_US"); f.numberStyle = .spellOut; return f }()
    /// "50" sounds like "fifty".
    static func aloud(_ s: String) -> String {
        guard s.contains(where: \.isNumber) else { return s }
        return s.split(separator: " ").map { w in Int(w.filter { $0 != "," }).flatMap { speller.string(from: NSNumber(value: $0)) } ?? String(w) }.joined(separator: " ")
    }
    private static let lock = NSLock(); nonisolated(unsafe) private static var known: [String: [Character]] = [:]
    static func sounds(_ s: String) -> [Character] {
        if let k = lock.withLock({ known[s] }) { return k }
        let o = work(s); lock.withLock { if known.count > 500 { known = [:] }; known[s] = o }; return o
    }
    private static func work(_ s: String) -> [Character] {
        let s = aloud(s); var t = plain(s); let end = t.hasSuffix("ai"); for (a, b) in spelled { t = t.replacingOccurrences(of: a, with: b) }
        if end, t.hasSuffix("e") { t = t.dropLast() + "ai" } else if t.count > 3, t.hasSuffix("e"), !s.lowercased().hasSuffix("ay") { t.removeLast() }        // "Dubai" ends in two sounds, "Rome" in one
        var o: [Character] = []; for c in t where o.last != c { o.append(c) }; return o
    }

    // MARK: Where the wrong word is
    /// The parts of a request that can hold a name: after "in", after "open", or written with a capital.
    static func places(_ s: String, _ w: [Word]) -> [Range<Int>] {
        var out: [Range<Int>] = [], n = 0
        while n < w.count {
            let named = n > 0 && w[n].big && !never.contains(w[n].key) && !before.contains(w[n].key), led = n > 0 && (before.contains(w[n - 1].key) && !w[n - 1].ends || verbs.contains(w[n - 1].key))
            guard named || led, !light.contains(w[n].key), !after.contains(w[n].key) else { n += 1; continue }
            var e = n + 1; while e < w.count, e - n < 4, !w[e - 1].ends, !after.contains(w[e].key), !named || w[e].big { e += 1 }
            out.append(n..<e); n = e
        }
        return out
    }
    /// Every run of words within one of those.
    private static func parts(_ p: Range<Int>) -> [Range<Int>] { p.flatMap { a in ((a + 1)...p.upperBound).map { a..<$0 } } }
    /// Any run of up to four words that could be what was misheard.
    private static func runs(_ w: [Word]) -> [Range<Int>] {
        func plain(_ i: Int) -> Bool { let k = w[i].key; return light.contains(k) || asks.contains(k) || before.contains(k) }
        var o: [Range<Int>] = []
        for a in w.indices { for e in (a + 1)...min(w.count, a + 4) { if plain(a) || plain(e - 1) { continue }; if w[a..<(e - 1)].contains(where: { $0.ends }) { continue }; o.append(a..<e) } }
        return o
    }
    private static func text(_ s: String, _ w: [Word], _ r: Range<Int>) -> String { String(s[w[r.lowerBound].at.lowerBound..<w[r.upperBound - 1].at.upperBound]) }
    static func put(_ x: String, in s: String, _ w: [Word], _ r: Range<Int>) -> String { s.replacingCharacters(in: w[r.lowerBound].at.lowerBound..<w[r.upperBound - 1].at.upperBound, with: x) }
    /// The words of the last request that `x` should replace, or nil if that isn't clear.
    /// `sure`: they said it was wrong, so any word may be it. `told`: and "I said" or "I meant" came first, so a name that sounds quite different counts too.
    static func spot(_ x: String, in s: String, sure: Bool, told: Bool) -> Range<Int>? {
        let w = words(s), all = places(s, w); var found: [(r: Range<Int>, v: Double)] = []
        // A name on its own, after a request with one name in it, can only be about that one.
        let one = all.count == 1 && words(x).allSatisfy(\.big) && w[all[0]].allSatisfy(\.big)
        for p in all { for r in parts(p) { let k = alike(x, text(s, w, r)); if k >= (told || one ? 0.3 : 0.5) { found.append((r, k + (r == p ? 0.2 : 0) + (all.count == 1 ? 0.05 : 0))) } } }
        if sure { for r in runs(w) where !found.contains(where: { $0.r == r }) { let k = alike(x, text(s, w, r)); if k >= (words(x).allSatisfy(\.big) && !w[r].contains(where: \.big) ? 0.7 : 0.55) { found.append((r, k)) } } }
        // A number can only stand for a number, and leaves "minutes" where it is.
        func count(_ w: ArraySlice<Word>) -> Bool { w.allSatisfy { $0.key.first?.isNumber == true || numbers.contains($0.key) } }
        if count(words(x)[...]) { found = found.filter { count(w[$0.r]) } }
        guard let o = found.max(by: { $0.v < $1.v }), plain(x) != plain(text(s, w, o.r)) else { return nil }
        // Two different parts that would do as well: the AI can tell which.
        return found.contains { !$0.r.overlaps(o.r) && o.v - $0.v < 0.05 } ? nil : o.r
    }
    /// The same request with one part different. `was` and `now` say where, in each; both are empty if nothing is.
    static func differs(_ a: String, _ b: String) -> (was: Range<Int>, now: Range<Int>, wa: [Word], wb: [Word])? {
        func bare(_ w: [Word]) -> [Word] { w.filter { !light.contains($0.key) } }; func k(_ w: Word) -> String { ["whats": "what", "wheres": "where", "whos": "who", "hows": "how"][w.key] ?? w.key }
        let x = bare(words(a)), y = bare(words(b)); guard !x.isEmpty, !y.isEmpty else { return nil }
        var h = 0, t = 0; while h < min(x.count, y.count), k(x[h]) == k(y[h]) { h += 1 }; while t < min(x.count, y.count) - h, k(x[x.count - 1 - t]) == k(y[y.count - 1 - t]) { t += 1 }
        let r = h..<(x.count - t), q = h..<(y.count - t); if r.isEmpty, q.isEmpty { return (r, q, x, y) }
        guard !r.isEmpty, !q.isEmpty, r.count <= 3, q.count <= 3, h + t > 0 else { return nil }; return (r, q, x, y)
    }

    // MARK: What they said about it
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let opening = rx(#"^(?:(?:no|nope|nah|wait|sorry|hey|eve|oh|um|uh|actually|wrong|that'?s wrong|that'?s not (?:it|right|what i said))\b[\s,.!?;:-]*)+"#)
    private static let said = rx(#"^(?:but )?(?:i (?:said|say|meant|mean|asked (?:for|about)|was asking (?:for|about)|was talking about))\b[\s,:]+"#)
    /// Only after a no: "it's raining" corrects nothing.
    private static let rather = rx(#"^(?:it'?s|it was|i wanted)\b[\s,:]+"#), denies = rx(#"\b(?:no|nope|nah|wait|sorry|actually|wrong|not)\b"#)
    private static let tail = rx(#"[\s,]*\b(?:please|eve|instead|actually|though)\s*[.!?]*$"#), lead = rx(#"^(?:in|to|for|at|from|about|of|the)\s+"#)
    private static func cut(_ r: NSRegularExpression, _ s: String) -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The right word, and the wrong one if they named it. `sure`: they plainly said it was wrong.
    struct Fix: Equatable { var right: String, wrong: String?, sure: Bool, told = false }
    static func read(_ heard: String, last: String) -> Fix? {
        let s = heard.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines); guard s.count < 160 else { return nil }
        func tidy(_ x: String) -> String {
            var t = cut(tail, x).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)); let l = cut(lead, t); if !l.isEmpty { t = l }
            // Spelled out: "B A L I" or "B-A-L-I".
            let one = t.split { !$0.isLetter }; if one.count > 2, one.allSatisfy({ $0.count == 1 }) { return one.joined().lowercased().capitalized }
            return t
        }
        var t = cut(opening, s); let head = String(s.dropLast(t.count)), no = denies.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)) != nil; if no { t = cut(rather, t) }; let u = cut(said, t), told = u != t; t = u; guard !t.isEmpty else { return nil }
        let w = words(last), v = words(t)
        // "Not Boston, Bali", "Bali, not Boston". What follows "not" has to be in the last request, or it means something else.
        func close(_ r: Range<Int>) -> Double { let x = text(t, v, r); return runs(w).map { alike(x, text(last, w, $0)) }.max() ?? 0 }
        if let n = v.firstIndex(where: { $0.key == "not" }), n + 1 < v.count {
            if n == 0 {
                guard v.count > 2, let e = (2...min(4, v.count - 1)).map({ ($0, close(1..<$0)) }).filter({ $0.1 >= 0.7 }).max(by: { $0.1 < $1.1 })?.0 else { return nil }
                var r = String(t[v[e].at.lowerBound...]); r = cut(rx(#"^(?:but|rather)\s+"#), r); r = cut(said, r); return Fix(right: tidy(r), wrong: text(t, v, 1..<e), sure: true, told: true)
            }
            guard close(n + 1..<v.count) >= 0.7 else { return nil }
            return Fix(right: tidy(String(t[..<v[n].at.lowerBound])), wrong: text(t, v, n + 1..<v.count), sure: true, told: true)
        }
        return Fix(right: tidy(t), wrong: nil, sure: no || told, told: told)
    }
    /// Short enough to be a name, and not an answer or an order.
    static func name(_ x: String) -> Bool { let w = words(x); return (1...5).contains(w.count) && x.count <= 50 && !w.contains { never.contains($0.key) } && (w.count == 1 || !verbs.contains(w[0].key) && !orders.contains(w[0].key) && !asks.contains(w[0].key) && !Model.commands(x)) && !x.contains(where: \.isNewline) && (plain(x).count > 1 || plain(x).allSatisfy(\.isNumber)) }

    /// The last request with what they corrected put right. nil: this isn't a correction, or it isn't clear of what.
    static func apply(_ heard: String, other: String = "", last: String, not wrong: Set<String> = []) -> (text: String, was: String, now: String, sure: Bool)? {
        for h in [heard, other] where !h.isEmpty {
            guard let f = read(h, last: last), !f.right.isEmpty else { continue }
            // "No, I said what's the weather in Bali": the whole request again.
            if f.sure, let d = differs(last, f.right), !d.now.isEmpty, d.wa.count > d.was.count + 1 || words(f.right).count > 3 {
                let now = text(f.right, d.wb, d.now); if wrong.contains(plain(now)) { continue }; return (f.right, text(last, d.wa, d.was), now, true)
            }
            guard name(f.right), !wrong.contains(plain(f.right)), let r = f.wrong.flatMap({ spot($0, exact: true, in: last) }) ?? (f.wrong == nil ? spot(f.right, in: last, sure: f.sure, told: f.told) : nil) else { continue }
            let w = words(last), was = text(last, w, r); guard plain(was) != plain(f.right) else { continue }
            return (put(f.right, in: last, w, r), was, f.right, f.sure)
        }
        return nil
    }
    private static func spot(_ y: String, exact: Bool, in s: String) -> Range<Int>? {
        let w = words(s); return runs(w).map { ($0, alike(y, text(s, w, $0))) }.filter { $0.1 >= 0.7 }.max { $0.1 < $1.1 }?.0
    }

    // MARK: Two that are as likely
    /// "Bali or Bari?", from the same request heard in two ways. nil if they differ in more than one name.
    static func choice(_ a: String, _ b: String) -> (ask: String, a: String, b: String)? {
        guard let d = differs(a, b), !d.was.isEmpty else { return nil }; let x = text(a, d.wa, d.was), y = text(b, d.wb, d.now)
        return name(x) && name(y) && plain(x) != plain(y) ? ("\(x) or \(y)?", x, y) : nil
    }
    enum Pick: Equatable { case first, second, neither, again, name(String), other }
    /// What an answer to "Bali or Bari?" means.
    static func pick(_ heard: String, _ other: String = "", _ a: String, _ b: String) -> Pick {
        var near = false
        for h in [heard, other] where !h.isEmpty {
            let s = cut(opening, h.replacingOccurrences(of: "’", with: "'")), w = words(s).map(\.key).filter { !light.contains($0) }, no = plain(h).hasPrefix("no"), k = w.joined(separator: " ")
            if w.isEmpty || ["no", "none", "neither", "neither one", "neither of them", "none of them", "none of those", "not either"].contains(k) { if no || k.hasPrefix("n") { return .neither }; continue }
            if ["first", "first one", "number one", "one", "1", "former"].contains(k) { return .first }; if ["second", "second one", "number two", "two", "2", "last one", "latter", "other one"].contains(k) { return .second }
            if ["yes", "yeah", "yep", "either", "both", "what", "huh", "sorry"].contains(k) { return .again }
            guard w.count <= 6, let f = read(h, last: ""), !f.right.isEmpty else { continue }
            if plain(f.right) == plain(a) { return .first }; if plain(f.right) == plain(b) { return .second }
            guard name(f.right), words(f.right).count <= 3 else { continue }
            let x = alike(f.right, a), y = alike(f.right, b)
            // Heard as something new, but plainly closer to one of the two. Too close to call is asked again.
            if max(x, y) >= 0.75 { if abs(x - y) >= 0.12 { return x > y ? .first : .second }; near = true; continue }
            if no || f.sure { return .name(f.right) }
        }
        return near ? .again : .other
    }

    // MARK: Remembered
    /// Which word was heard and which was meant, on this Mac only. Two short names and a count: never the request they were in.
    final class Book {
        struct Pair: Codable, Equatable { var heard: String, meant: String, times = 1, used = Date() }
        static let most = 60
        let url: URL; private let lock = NSLock(); private var pairs: [Pair]
        init(_ u: URL) { url = u; pairs = Saved.load(u, whole: { try? JSONDecoder().decode([Pair].self, from: $0) }, rest: { Saved.each(Pair.self, in: $0) }).0 ?? [] }
        private func save() { if pairs.isEmpty { Saved.wipe(url) } else if let d = try? JSONEncoder().encode(pairs) { Saved.write(d, url) } }
        /// Only names of letters: a number could be a code, and is never the same twice.
        static func fits(_ s: String) -> Bool { s.count <= 30 && s.split(separator: " ").count <= 3 && plain(s).count > 1 && s.allSatisfy { $0.isLetter || " '’-".contains($0) } && numbers.isDisjoint(with: words(s).map(\.key)) }
        func add(_ heard: String, _ meant: String) {
            guard Book.fits(heard), Book.fits(meant), plain(heard) != plain(meant), alike(heard, meant) >= 0.3 else { return }
            lock.withLock {
                // Meant the other way round this time: then neither is a rule.
                if let n = pairs.firstIndex(where: { plain($0.heard) == plain(meant) && plain($0.meant) == plain(heard) }) { pairs.remove(at: n); save(); return }
                if let n = pairs.firstIndex(where: { plain($0.heard) == plain(heard) }) { if plain(pairs[n].meant) == plain(meant) { pairs[n].times += 1; pairs[n].used = Date() } else { pairs[n] = Pair(heard: heard, meant: meant) } } else { pairs.append(Pair(heard: heard, meant: meant)) }
                pairs = Array(pairs.sorted { $0.used < $1.used }.suffix(Book.most)); save()
            }
        }
        func drop(_ heard: String, _ meant: String) { lock.withLock { let n = pairs.count; pairs.removeAll { plain($0.heard) == plain(heard) && plain($0.meant) == plain(meant) }; if pairs.count != n { save() } } }
        func wipe() { lock.withLock { pairs = []; Saved.wipe(url) } }
        var all: [Pair] { lock.withLock { pairs } }
        /// A word in `s` that was misheard before. An ordinary word only counts if the second listener heard the other one. `sure`: the second listener heard the right one, or it has happened twice and the two sound alike.
        func fix(_ s: String, other: String) -> (text: String, was: String, now: String, sure: Bool)? {
            let mine = all; guard !mine.isEmpty else { return nil }; let w = words(s), o = words(other).map(\.key).joined()
            for r in runs(w) {
                let x = text(s, w, r); guard let q = mine.first(where: { plain($0.heard) == plain(x) }) else { continue }; let close = alike(q.heard, q.meant) >= 0.6 && w[r].allSatisfy(\.big), both = o.contains(plain(q.meant))
                guard close || both else { continue }; return (put(q.meant, in: s, w, r), x, q.meant, both || q.times > 1)
            }
            return nil
        }
    }
    /// A request that made something: done again, the wrong one has to be put right as well.
    static func leaves(_ s: String) -> Bool { !harmless(s) }
    /// The timer that was set with the wrong length goes when the right one is set. Only the newest, and only if it is that one.
    static func unset(_ was: String, for t: String) -> Bool {
        guard let k = Timers.key(was), k.hasPrefix("timer:"), Timers.key(t)?.hasPrefix("timer:") == true else { return false }
        let p = k.split(separator: ":", omittingEmptySubsequences: false).map(String.init); guard p.count == 3, let n = Int(p[1]) else { return true }
        let name = Timers.said(n, one: true) + (p[2].isEmpty ? "" : " " + p[2]); if Timers.shared.all.last?.name == name + " timer" { _ = Timers.shared.act("timer-:" + name) }; return true
    }
    static let book = Book(file)
    static var file: URL {
        #if TESTING
        return URL(fileURLWithPath: NSTemporaryDirectory() + "eve-misheard-\(getpid()).json")
        #else
        return Brain.home.appendingPathComponent("misheard.json")
        #endif
    }

    // MARK: From one request to the next
    enum Out: Equatable {
        case go                         // nothing to do with this: carry on as always
        case redo(String, String)       // drop the last request and do this one. The second is what the AI is told
        case instead(String)            // a new request, with a word put right
        case ask(String)
    }
    /// What was asked a moment ago, which words of it were wrong, and a question that is waiting.
    final class Ear {
        private var last = "", second = "", at = Date.distantPast, wrong: Set<String> = [], learned: (heard: String, meant: String)?
        private var open: (a: String, b: String, x: String, y: String, at: Date, tries: Int)?
        private let book: Book; init(_ b: Book = Misheard.book) { book = b }
        /// Seconds in which "no, I said" is about the last request, a bare name is, and the same words again mean it went wrong.
        static let long = 90.0, short = 30.0
        var waiting: Bool { open != nil }
        /// Names that were just said to be wrong, so that whoever picks between listeners leaves them out.
        func out(_ now: Date = Date()) -> Set<String> { now.timeIntervalSince(at) < Ear.long ? wrong : [] }
        /// A whole answer to the question, so there is no need to wait for more words.
        func brisk(_ s: String) -> Bool { guard let o = open else { return false }; return [.first, .second, .neither].contains(pick(s, "", o.x, o.y)) }
        /// Probably an answer or a correction, so the AI needn't begin on it as if it were a request.
        func expects(_ s: String, now: Date = Date()) -> Bool { open != nil || now.timeIntervalSince(at) < Ear.long && !last.isEmpty && read(s, last: last)?.sure == true }
        /// The question is off the table: stopped, or something was typed instead.
        func hush() { open = nil }
        func forget() { last = ""; second = ""; wrong = []; open = nil; learned = nil }
        /// A spoken request is about to be done.
        func began(_ s: String, _ other: String = "", now: Date = Date()) {
            if differs(last, s)?.was.isEmpty != true || now.timeIntervalSince(at) >= Ear.long { wrong = [] }        // another place asked about is no sign that the first was misheard
            last = s; second = other; at = now; open = nil
        }
        /// The question for two equally likely ways to hear the same request, or nil if it isn't one to ask about.
        func ask(_ a: String, _ b: String, now: Date = Date()) -> String? {
            guard gentle(a), gentle(b), let c = choice(a, b) else { return nil }
            // One of them was just said to be wrong, so there is nothing to ask.
            let no = out(now); guard !no.contains(plain(c.a)), !no.contains(plain(c.b)) else { return nil }
            open = (a, b, c.a, c.b, now, 0); return c.ask
        }
        private func redo(_ s: String, _ was: String, _ now: String, _ other: String, _ t: Date) -> Out {
            let gone = wrong; began(s, "", now: t); wrong = gone.union([plain(was)]); wrong.remove(plain(now))
            return .redo(s, "[The request before was misheard: \"\(was)\" was really \"\(now)\". Only do it with \"\(now)\".]\n")
        }
        /// `busy`: the last request is still being done. `order`: words that eve would act on by themselves.
        func hear(_ s: String, _ other: String = "", busy: Bool = false, order: Bool = false, now: Date = Date()) -> Out {
            if let o = open {
                open = nil
                if now.timeIntervalSince(o.at) < 60 {
                    func took(_ t: String, _ x: String, not y: String...) -> Out { began(t, "", now: now); wrong = Set(y.map(plain)); return .instead(t) }
                    let only = plain(o.x) == plain(o.y)        // they were asked to spell it
                    if only, ["yes", "yeah", "yep", "yesidid", "thatsright", "correct"].contains(plain(s)) || pick(s, other, o.x, o.y) == .first { began(o.a, "", now: now); wrong = []; return .instead(o.a) }
                    switch o.tries == 2 && pick(s, other, o.x, o.y) != .neither ? .other : pick(s, other, o.x, o.y) {
                    case .first: book.drop(o.x, o.y); return took(o.a, o.x, not: o.y)
                    case .second: book.add(o.x, o.y); return took(o.b, o.y, not: o.x)
                    case .name(let n): if let d = differs(o.a, o.b) { return took(put(n, in: o.a, d.wa, d.was), n, not: o.x, o.y) }
                    case .neither: open = (o.a, o.b, o.x, o.y, now, 2); return .ask("Which one, then? You can spell it.")
                    case .again: if o.tries < 1 { open = (o.a, o.b, o.x, o.y, now, 1); return .ask("\(o.x) or \(o.y)? Say first or second.") }
                    case .other:
                        // Asked for a name after "neither", so a name alone is the answer.
                        if o.tries == 2, let f = read(s, last: ""), name(f.right), !order, let d = differs(o.a, o.b) { return took(put(f.right, in: o.a, d.wa, d.was), f.right, not: o.x, o.y) }
                    }
                }
            }
            let gone = now.timeIntervalSince(at)
            if !last.isEmpty, gone < Ear.long, gentle(last) {
                let calm = harmless(last)
                let f = read(s, last: last)
                // The same request again.
                if calm, let d = differs(last, s), d.wa.count > d.was.count + 1 {
                    if d.was.isEmpty {
                        // Word for word the same. Only a question that has been answered is worth hearing in another way.
                        if !busy, gone < Ear.short, Terse.question(last) {
                            for t in [other, second] { if let e = differs(s, t), !e.now.isEmpty { let x = text(s, e.wa, e.was), y = text(t, e.wb, e.now); if name(y), !wrong.contains(plain(y)), alike(x, y) >= 0.4, safe(t) { return redo(t, x, y, other, now) } } }
                        }
                        return .go
                    }
                    let x = text(last, d.wa, d.was), y = text(s, d.wb, d.now)
                    if wrong.contains(plain(y)) {        // the wrong one again: what they put right still holds, or the other listener has it
                        if let e = differs(last, other), !e.was.isEmpty { let z = text(other, e.wb, e.now); if name(z), !wrong.contains(plain(z)), alike(z, y) > alike(x, y), safe(other) { return redo(other, x, z, "", now) } }
                        return busy ? .go : redo(last, y, x, "", now)
                    }
                    if busy, name(y), alike(x, y) >= 0.6, safe(s) { return redo(s, x, y, other, now) }
                    return learnt(s, other, now)
                }
                if let f, f.sure || calm && gone < Ear.short && !order && name(f.right) && !remarks.contains(plain(f.right)) && (Hints.places + Hints.names).contains(where: { plain($0) == plain(f.right) }), let c = apply(s, other: f.sure ? other : "", last: last, not: wrong), gentle(c.text) {
                    if c.sure {        // the correction before this one was itself misheard
                        if let l = learned, plain(l.meant) == plain(c.was) { book.drop(l.heard, l.meant); book.add(l.heard, c.now); learned = (l.heard, c.now) } else { book.add(c.was, c.now); learned = (c.was, c.now) }
                    }
                    return redo(c.text, c.was, c.now, "", now)
                }
                // "No, I said Boston", when Boston is what was wrong: hearing it again won't help, but letters will.
                if let f, f.sure, name(f.right), let r = runs(words(last)).first(where: { plain(text(last, words(last), $0)) == plain(f.right) }) ?? spotWrong(f.right) {
                    let w = words(last), x = text(last, w, r); open = (last, put("Xx", in: last, w, r), x, x, now, 2); return .ask("I keep hearing \(f.right). Can you spell it?")
                }
            }
            return learnt(s, other, now)
        }
        private func spotWrong(_ x: String) -> Range<Int>? { wrong.contains(plain(x)) ? spot(x, in: last, sure: true, told: true) : nil }
        private func safe(_ t: String) -> Bool { harmless(t) }
        private func learnt(_ s: String, _ other: String, _ now: Date) -> Out {
            guard let f = book.fix(s, other: other), !wrong.contains(plain(f.now)), gentle(s), gentle(f.text) else { return .go }
            if f.sure { return .instead(f.text) }; return ask(s, f.text, now: now).map(Out.ask) ?? .go
        }
    }
    /// Questions, searches, and opening or playing something. Never anything that sends, deletes, buys or changes a setting.
    static func harmless(_ s: String) -> Bool {
        guard calm(s), costs.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil, let f = Model.core(s).first else { return false }; return verbs.contains(f) || ["go", "look", "take"].contains(f) || Terse.question(s)
    }
    /// Small things such as a timer or a new folder count here too. They are done again only after a plain "no, I said".
    static func gentle(_ s: String) -> Bool {
        if harmless(s) || Timers.key(s)?.hasPrefix("timer:") == true { return true }
        return calm(s) && makes.contains(Model.core(s).first ?? "") && costs.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil
    }
    private static let makes = set("make create draw translate convert calculate count describe explain summarize summarise spell define")
    private static let costs = rx(#"\b(?:payment|purchase|order|booking|reservation|appointment|donation|deposit|transfer|bid|offer|deal|account|call|post|public|permanent\w*|money|savings|checkout)\b"#)
    private static func calm(_ s: String) -> Bool {
        guard s.count < 200, !s.contains(where: \.isNewline) else { return false }; let i = Intent(s)
        return i.wanted.isSubset(of: Memory.calm) && i.maybe.isSubset(of: Memory.calm) && !i.pays && !i.plans && !Intent.refuses(s) && !Safety.hasCardNumber(s)
    }
}
