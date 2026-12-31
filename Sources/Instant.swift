import Foundation

/// Sums, dates, times, units and counting letters, worked out on the Mac at once. Nothing here is guessed, and nothing needs Claude.
enum Instant {
    static func answer(_ want: String) -> String? {
        let t = plain(want); guard t.count < 120, t.contains(where: \.isNumber) || t.contains(#/^(?:what|how|when|spell|split|share|time|half|double|convert)(?![a-z])/#) else { return nil }
        // "Add 5 and 6" may be meant for the document or the calculator that is open.
        if t.contains(#/^(?:add|take|subtract|multiply|divide|type|write|put|click|press|open|set)\b/#) { return nil }
        return clock(want) ?? span(want) ?? letters(want) ?? units(want) ?? sum(want) ?? share(want)
    }
    static func day(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE d MMMM yyyy"; return f.string(from: d) }
    // MARK: Worked out, not guessed
    static func plain(_ s: String) -> String {
        var t = s.lowercased().replacing("’", with: "'").replacing(#/\s+/#, with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        t = t.replacingOccurrences(of: "per cent", with: "percent")
        // Speech and quick typing leave out the little marks.
        for (a, b) in [("whats", "what's"), ("whos", "who's"), ("wheres", "where's"), ("hows", "how's"), ("whens", "when's"), ("im", "i'm"), ("ive", "i've"), ("dont", "don't"), ("cant", "can't"), ("thats", "that's"), ("isnt", "isn't")] { t = t.replacingOccurrences(of: "\\b\(a)\\b", with: b, options: .regularExpression) }
        t = t.replacing(#/^(?:(?:hey|hi|ok|okay|so|and|um|uh|eve|please|quick question|do you know|can you|could you|tell me|work out|calculate|just)[, ]+)+/#, with: "")
        while !Direct.belongs(t, search: false) { let n = t.replacing(#/[, ]+(?:please|eve|thanks|for me)$/#, with: ""); if n == t { break }; t = n }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
    }
    private static let small = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    /// "twenty five" is 25, "two and a half" is 2.5, "3 million" is 3000000.
    static func digits(_ s: String) -> String {
        var out: [String] = [], total = 0, part = 0, open = false
        func shut() { if open { out.append(String(total + part)); total = 0; part = 0; open = false } }
        let w = s.replacing(#/(\d),(\d{3})(?!\d)/#, with: { "\($0.1)\($0.2)" }).replacing(#/(\d),(\d{3})(?!\d)/#, with: { "\($0.1)\($0.2)" }).replacing(#/([a-z])-([a-z])/#, with: { "\($0.1) \($0.2)" }).split(separator: " ").map(String.init)
        for (i, x) in w.enumerated() {
            if let n = small[x] { if open, part % 100 != 0, !(part % 100 >= 20 && part % 10 == 0 && n < 10) { shut() }; part += n; open = true; continue }
            if open, x == "hundred" { part = max(part, 1) * 100; continue }
            if open, x == "thousand" || x == "million" { total += max(part, 1) * (x == "thousand" ? 1000 : 1_000_000); part = 0; continue }
            if open, x == "and", part % 100 == 0, part + total > 0, i + 1 < w.count, small[w[i + 1]] != nil, w[i - 1] == "hundred" || w[i - 1] == "thousand" { continue }
            shut()
            if x == "a", i + 1 < w.count, ["hundred", "thousand", "million"].contains(w[i + 1]) { part = 1; open = true; continue }
            if let l = out.last, let n = Decimal(string: l), l.allSatisfy({ $0.isNumber || $0 == "." }), let k = ["hundred": 100, "thousand": 1000, "million": 1_000_000, "billion": 1_000_000_000][x] { out[out.count - 1] = "\(n * Decimal(k))"; continue }
            out.append(x)
        }
        shut()
        return out.joined(separator: " ").replacing(#/\b(\d+)000 (\d)00(?: and)? (\d{1,2})\b/#, with: { "\($0.1)\((Int($0.2) ?? 0) * 100 + (Int($0.3) ?? 0))" }).replacing(#/\b(\d+) and a half\b/#, with: { "\($0.1).5" }).replacing(#/\b(\d+) and a quarter\b/#, with: { "\($0.1).25" })
    }
    /// Plain arithmetic, read by hand: numbers, + - * / ^ ( ), sqrt, cbrt and !. Anything else is nil.
    static func value(_ s: String) -> Decimal? {
        let c = Array(s.filter { $0 != " " }); var i = 0
        func at(_ x: Character) -> Bool { if i < c.count, c[i] == x { i += 1; return true }; return false }
        func add() -> Decimal? { guard var v = mul() else { return nil }; while true { if at("+") { guard let r = mul() else { return nil }; v += r } else if at("-") { guard let r = mul() else { return nil }; v -= r } else { return v } } }
        func mul() -> Decimal? { guard var v = neg() else { return nil }; while true { if at("*") { guard let r = neg() else { return nil }; v *= r } else if at("/") { guard let r = neg(), r != 0 else { return nil }; v /= r } else { return v } } }
        func neg() -> Decimal? { at("-") ? neg().map { -$0 } : pow() }
        func pow() -> Decimal? {
            guard var v = one() else { return nil }
            while at("!") { guard v >= 0, v <= 25, v == Decimal(NSDecimalNumber(decimal: v).intValue) else { return nil }; v = (0..<NSDecimalNumber(decimal: v).intValue).reduce(Decimal(1)) { $0 * Decimal($1 + 1) } }
            guard at("^") else { return v }; guard let e = neg() else { return nil }
            let n = NSDecimalNumber(decimal: e).doubleValue; if e == Decimal(Int(n.rounded())), n >= 0, n <= 120 { let r = Foundation.pow(v, Int(n)); return r.isNaN ? nil : r }
            return near(Foundation.pow(NSDecimalNumber(decimal: v).doubleValue, n))
        }
        func near(_ d: Double) -> Decimal? { d.isFinite && abs(d) < 1e30 ? Decimal(string: String(format: "%.12g", d)) ?? Decimal(d) : nil }
        func one() -> Decimal? {
            if at("(") { guard let v = add(), at(")") else { return nil }; return v }
            for (w, p) in [("sqrt", 0.5), ("cbrt", 1.0 / 3)] where i + 4 < c.count && String(c[i..<(i + 4)]) == w { i += 4; guard let v = one(), v >= 0 else { return nil }; return near(Foundation.pow(NSDecimalNumber(decimal: v).doubleValue, p)) }
            var n = ""; while i < c.count, c[i].isASCII, c[i].isNumber || c[i] == "." { n.append(c[i]); i += 1 }
            return n.first?.isNumber == true && n.filter { $0 == "." }.count < 2 ? Decimal(string: n) : n.count > 1 && n.first == "." ? Decimal(string: "0" + n) : nil
        }
        guard !c.isEmpty, c.count < 200, let v = add(), i == c.count, !v.isNaN else { return nil }
        return v
    }
    /// 1,234.5, or "about 0.3333" when it goes on for ever.
    static func said(_ v: Decimal, money: Bool = false) -> String {
        func round(_ n: Int) -> Decimal { var a = v, b = Decimal(); NSDecimalRound(&b, &a, n, .plain); return b }
        func double(_ d: Decimal) -> Double { NSDecimalNumber(decimal: d).doubleValue }
        let f = NumberFormatter(); f.locale = Locale(identifier: "en_US"); f.numberStyle = .decimal; f.maximumFractionDigits = 8
        if money { let r = round(2); f.minimumFractionDigits = r == round(0) ? 0 : 2; return f.string(from: r as NSDecimalNumber) ?? "" }
        let size = abs(double(v)); if size >= 1e30 { return "about " + String(format: "%.4g", double(v)) }
        let places = size >= 100 ? 2 : size >= 0.1 ? 4 : 8, fine = round(8), short = round(places)
        let exact = abs(double(v - fine)) < 1e-15 && fine == round(6)
        return (exact || short == v ? "" : "about ") + (f.string(from: (exact ? fine : short) as NSDecimalNumber) ?? "")
    }
    /// With the thing it counts: "$30", "31 eggs", "2.5 hours".
    static func said(_ v: Decimal, _ unit: String) -> String {
        let u = unit.trimmingCharacters(in: CharacterSet(charactersIn: " .=")).lowercased()
        for (w, s) in [("dollar", "$"), ("$", "$"), ("pound", "£"), ("£", "£"), ("euro", "€"), ("€", "€")] where u.hasPrefix(w) && !u.contains("weight") { return s + said(v, money: true) + (u.contains("each") || u.contains("per ") ? " each" : "") + "." }
        let n = said(v); if u.isEmpty || u.contains(where: \.isNumber) || u.count > 24 { return n + "." }
        if u == "hours", v > 1, v < 1000 { let m = NSDecimalNumber(decimal: v * 60).doubleValue, r = Int(m.rounded()); if r % 60 != 0 { return "\(r / 60) hour\(r / 60 == 1 ? "" : "s") and \(r % 60) minute\(r % 60 == 1 ? "" : "s")." } }
        return n + (u == "%" || u == "percent" ? "%" : " " + u) + "."
    }
    /// A sum said in words or signs: "15 percent of 80", "12 squared plus 5".
    static func sum(_ want: String) -> String? {
        var t = plain(want).replacing(#/^(?:what's|whats|what is|what are|how much is|how much are|what does|what do you get (?:if|when) you|if you|solve|the answer to|what)(?![a-z]) ?/#, with: "")
        let money = t.firstMatch(of: #/[$£€]/#).map { String($0.0) } ?? (t.contains("dollar") ? "$" : t.contains(#/\bpounds?\b/#) ? "£" : t.contains(#/\beuros?\b/#) ? "€" : "")
        if t.wholeMatch(of: #/(?:9\/11|7\/11|24\/7|50\/50|\d{1,2}\/\d{1,2}\/\d{2,4}|\d{3}-\d{4}|[\d-]{9,})/#) != nil { return nil }
        t = digits(t.replacing(#/[$£€]/#, with: "").replacing(#/\b(?:dollars?|pounds?|euros?|bucks|quid)\b/#, with: " ").replacing(#/(\d)%/#, with: { "\($0.1) percent" }).replacing(#/\s+/#, with: " "))
        if let m = t.wholeMatch(of: #/(?:the )?(?:average|mean) of ([\d., and]+)/#) {
            let n = m.1.split { !($0.isNumber || $0 == ".") }.compactMap { Decimal(string: String($0)) }; return n.count > 1 ? said(n.reduce(0, +) / Decimal(n.count), money) : nil }
        let n = #"(\d+(?:\.\d+)?)"#
        func sub(_ p: String, _ r: String) { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        sub(#"(?<![\d./])(\d+) (\d+)/(\d+)(?![\d./])"#, "($1 + $2 / $3)")        // 2 1/2 is two and a half
        sub("^(?:take|subtract|take away) \(n) (?:away )?from \(n)$", "$2 - $1"); sub("^add \(n) (?:and|to|plus) \(n)$", "$1 + $2"); sub("^(?:the )?(?:sum|total) of \(n) and \(n)$", "$1 + $2"); sub("^multiply \(n) (?:by|and|with) \(n)$", "$1 * $2"); sub("^divide \(n) by \(n)$", "$1 / $2"); sub("^(?:the )?product of \(n) and \(n)$", "$1 * $2")
        sub("\(n) ?percent off(?: of)? \(n)", "($2 * (1 - $1 / 100))"); sub("\(n) ?percent of \(n)", "($1 / 100 * $2)")
        sub("\\b(?:the )?square root of \(n)", "sqrt($1)"); sub("\\b(?:the )?cube root of \(n)", "cbrt($1)"); sub("\(n) squared", "$1 ^ 2"); sub("\(n) cubed", "$1 ^ 3"); sub("\(n) factorial", "$1!"); sub("\\b(?:raised )?to the (?:power(?: of)?) ?", "^")
        sub("\\b(?:a |one )?half(?: of)? \(n)", "($1 / 2)"); sub("\\b(?:a |one )?quarter of \(n)", "($1 / 4)"); sub("\\b(?:a |one )?third of \(n)", "($1 / 3)"); sub("\\bdouble \(n)", "($1 * 2)"); sub("\\btriple \(n)", "($1 * 3)")
        for (a, b) in [("multiplied by", "*"), ("divided by", "/"), ("to the power of", "^"), ("take away", "-"), ("times", "*"), ("over", "/"), ("plus", "+"), ("added to", "+"), ("minus", "-"), ("x", "*")] { sub("(?<![a-z])\(a)(?![a-z])", b) }
        sub("(?<=\\d)x(?=\\d)", "*"); t = t.replacing("×", with: "*").replacing("÷", with: "/").replacing("−", with: "-").replacing("**", with: "^"); sub("\\s*(?:equals?|=|is)?\\s*$", "")
        // "Nineteen ninety nine" is one number. "5 5" could be anything.
        if t.range(of: #"\d{3,} \d|\d \d{3,}|(?<!\d)\d \d(?!\d)|\d+ \d+ \d+"#, options: .regularExpression) != nil { return nil }
        guard t.wholeMatch(of: #/(?:[\d.+\-*\/^()! ]|sqrt|cbrt)+/#) != nil, t.firstMatch(of: #/\d ?[+\-*\/^!]|sqrt|cbrt/#) != nil, let v = value(t) else { return nil }
        return said(v, money)
    }
    /// "Split 86 pounds 40 between four people." "Share 3 photos with 2 friends" is something to do, not a sum.
    static func share(_ want: String) -> String? {
        let t = digits(plain(want).replacing(#/[$£€]/#, with: "")), money = want.contains("$") || want.contains("dollar") ? "$" : want.contains("€") || want.contains("euro") ? "€" : want.contains("£") || want.contains("pound") ? "£" : ""
        guard let m = t.firstMatch(of: #/\b(?:split|share|divide)(?:s|d)? (?:up |the |a |bill |of )*(\d+(?:\.\d+)?)(?: (?:pounds?|dollars?|euros?|quid|bucks))?(?: (?:and )?(\d{1,2}))?(?: (?:p|pence|cents?))?(?: \w+)? (?:between|by|among|amongst|into|with) (\d+)\b/#), let a = Decimal(string: String(m.1)), let n = Decimal(string: String(m.3)), n > 0,
              !(money.isEmpty && t.contains(#/^share\b.* with \d/#)) else { return nil }
        return said((a + (m.2.flatMap { Decimal(string: String($0)) } ?? 0) / 100) / n, money).replacing(#/\.$/#, with: "") + " each."
    }
    /// Days from one date to another, and the time so many minutes or hours later.
    static func span(_ want: String, now: Date = Date()) -> String? {
        let t = digits(plain(want)); var c = Calendar(identifier: .gregorian); c.timeZone = .current
        if let m = t.wholeMatch(of: #/how many (days|weeks)(?: are there| are| is it)? (?:from|between) (.+?) (?:to|and|until|till) (.+)/#), let a = date(String(m.2), now), var b = date(String(m.3), now) {
            if b < a { b = date(String(m.3), a) ?? b }; let n = c.dateComponents([.day], from: a, to: b).day ?? -1; if n < 0 { return nil }
            return m.1 == "weeks" ? "\(n / 7) weeks" + (n % 7 == 0 ? "." : " and \(n % 7) days.") : "\(n) days."
        }
        if t.contains(#/\btime (?:is|will|would|does) (?:it|that)\b/#), let m = t.firstMatch(of: #/(?:^|\b(?:it's|it is|its|from|if|when|at) )(\d{1,2})(?:[ :.](\d{2}))? ?(am|pm)?\b.*\b(?:in|after|plus) (\d+(?:\.5)?) (minutes?|mins?|hours?|hrs?)\b/#), let h = Int(m.1), h < 24, let k = Double(m.4) {
            let half = m.3 != nil || h > 12, start = (h % (m.3 == nil ? 24 : 12) + (m.3 == "pm" ? 12 : 0)) * 60 + (m.2.flatMap { Int($0) } ?? 0), e = (start + Int(k * (m.5.hasPrefix("h") ? 60 : 1))) % 1440
            _ = half; let hour = e / 60, mm = String(format: "%02d", e % 60)
            return h > 12 ? "\(hour):\(mm)." : "\(hour % 12 == 0 ? 12 : hour % 12):\(mm)" + (m.3 == nil ? "." : hour >= 12 ? " pm." : " am.")
        }
        return nil
    }
    /// Letters are counted, not guessed: an AI sees words, not letters.
    static func letters(_ want: String) -> String? {
        let t = plain(want), stands: Set<String> = ["it", "this", "that", "these", "those", "them", "me", "spell", "say", "word"]        // not the word itself
        if let m = t.wholeMatch(of: #/how many (?:letter )?([a-z])(?:'?s)? (?:are |is )?(?:there |in )*(?:the word )?"?([a-z]+)"?/#), let l = m.1.first, !["day", "week", "month", "year"].contains(String(m.2)), !stands.contains(String(m.2)), !(m.2.count < 4 && [String(m.1), String(m.2)].allSatisfy { x in measures.contains { x.range(of: "^(?:\($0.0))$", options: .regularExpression) != nil } }) { let n = m.2.filter { $0 == l }.count; return n == 0 ? "None." : "\(n)." }
        if let m = t.wholeMatch(of: #/how many letters (?:are |is )?(?:there |in )*(?:the word )?"?([a-z]+)"?/#), !["alphabet", "english"].contains(String(m.1)), !stands.contains(String(m.1)) { return "\(m.1.count)." }
        if let m = t.wholeMatch(of: #/(?:what(?:'s| is) |how do you )?(?:spell |say )?"?([a-z]+)"? (?:spelled |spelt )?backwards?/#), !stands.contains(String(m.1)) { return String(m.1.reversed()) + "." }
        return nil
    }
    private static let measures: [(String, String, Decimal, String)] = {
        let all: [(String, String, String, String)] = [("millimet(?:re|er)s?|mm", "l", "0.001", "mm"), ("centimet(?:re|er)s?|cms?", "l", "0.01", "cm"), ("kilomet(?:re|er)s?|kms?", "l", "1000", "km"), ("met(?:re|er)s?|m", "l", "1", "metres"), ("inch(?:es)?|in", "l", "0.0254", "inches"), ("foot|feet|ft", "l", "0.3048", "feet"), ("yards?", "l", "0.9144", "yards"), ("miles?", "l", "1609.344", "miles"),
         ("milligrams?|mg", "w", "0.001", "mg"), ("kilograms?|kilos?|kgs?", "w", "1000", "kg"), ("grams?|g", "w", "1", "grams"), ("pounds?|lbs?", "w", "453.59237", "pounds"), ("ounces?|oz", "w", "28.349523125", "ounces"), ("stones?|st", "w", "6350.29318", "stone"), ("tonnes?", "w", "1000000", "tonnes"),
         ("millilit(?:re|er)s?|mls?", "v", "0.001", "ml"), ("lit(?:re|er)s?", "v", "1", "litres"), ("gallons?", "v", "3.785411784", "gallons"), ("quarts?", "v", "0.946352946", "quarts"), ("pints?", "v", "0.473176473", "pints"), ("cups?", "v", "0.2365882365", "cups"), ("tablespoons?|tbsp", "v", "0.01478676478125", "tablespoons"), ("teaspoons?|tsp", "v", "0.00492892159375", "teaspoons"),
         ("milliseconds?", "t", "0.001", "milliseconds"), ("seconds?|secs?", "t", "1", "seconds"), ("minutes?|mins?", "t", "60", "minutes"), ("hours?|hrs?", "t", "3600", "hours"), ("days?", "t", "86400", "days"), ("weeks?", "t", "604800", "weeks"), ("fortnights?", "t", "1209600", "fortnights"), ("years?", "t", "31536000", "years"),
         ("mph|miles (?:per|an) hour", "s", "1.609344", "mph"), ("kph|kmh|km/h|kilomet(?:re|er)s (?:per|an) hour", "s", "1", "km/h"),
         ("kilobytes?|kb", "b", "0.001", "KB"), ("megabytes?|mb", "b", "1", "MB"), ("gigabytes?|gb|gigs?", "b", "1000", "GB"), ("terabytes?|tb", "b", "1000000", "TB"),
         ("(?:degrees? )?(?:celsius|centigrade|c)", "f", "0", "°C"), ("(?:degrees? )?(?:fahrenheit|f)", "f", "1", "°F")]
        return all.map { ($0.0, $0.1, Decimal(string: $0.2)!, $0.3) }
    }()
    /// "How many feet in 3 metres", "100 f in c", "convert 5 miles to km".
    static func units(_ want: String) -> String? {
        var t = digits(plain(want).replacing("°", with: " degrees ")).replacing(#/(\d)([a-z])/#, with: { "\($0.1) \($0.2)" }).replacing(#/\s+/#, with: " ")
        t = t.replacing(#/^(?:what's|whats|what is|how much is|how (?:long|far|heavy|hot|tall|fast) is|convert|turn|change) /#, with: "")
        var n = "", from = "", to = "", more: Substring = ""
        if let m = t.wholeMatch(of: #/how (?:many|much) ([a-z\/ ]+?) (?:are |is |do |does |make )?(?:there |in |make |you get )*(?:up )?(an?\b|one\b|half an?\b|-?[\d.]+)? ?([a-z\/ ]+?)(?: and ([\d.]+) (?:inches|inch|in))?(?: (?:have|has|is|are|make))?/#) { to = String(m.1); n = m.2.map(String.init) ?? "a"; from = String(m.3); more = m.4 ?? "" }
        else if let m = t.wholeMatch(of: #/(a|an|half an?|-?[\d.]+) ([a-z\/ ]+?)(?: (?:and )?([\d.]+)(?: (?:inches|inch|in))?)? (?:to|into|in|as|equals how many) ([a-z\/ ]+)/#) { n = String(m.1); from = String(m.2); more = m.3 ?? ""; to = String(m.4) }
        func find(_ s: String) -> (String, String, Decimal, String)? { measures.first { s.trimmingCharacters(in: .whitespaces).range(of: "^(?:the )?(?:\($0.0))$", options: .regularExpression) != nil } }
        guard let a = find(from), let b = find(to), a.1 == b.1, a.3 != b.3, var x = n.hasPrefix("half") ? Decimal(string: "0.5") : Decimal(string: n) ?? (n.hasPrefix("a") || n == "one" ? 1 : nil) else { return nil }
        if a.1 == "f" { let v = a.2 == 0 ? x * 9 / 5 + 32 : (x - 32) * 5 / 9; var o = Decimal(), i = v; NSDecimalRound(&o, &i, 1, .plain); return (o == v ? "" : "About ") + said(o) + b.3 + "." }
        if !more.isEmpty { guard a.3 == "feet", let e = Decimal(string: String(more)) else { return nil }; x += e / 12 }
        let v = said(x * a.2 / b.2), us = a.1 == "v" && [a.3, b.3].contains { ["gallons", "pints", "cups", "quarts"].contains($0) } && !["gallons", "pints", "cups", "quarts", "tablespoons", "teaspoons"].contains(b.3 == "litres" || b.3 == "ml" ? b.3 : a.3)
        return cap(v) + " " + (v == "1" ? ["feet": "foot", "inches": "inch"][b.3] ?? (b.3.hasSuffix("s") ? String(b.3.dropLast()) : b.3) : b.3) + (us ? ", in US measures." : ".")
    }
    static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private static let zones = ["japan": "Asia/Tokyo", "india": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "uk": "Europe/London", "the uk": "Europe/London", "england": "Europe/London", "scotland": "Europe/London", "britain": "Europe/London", "manchester": "Europe/London", "china": "Asia/Shanghai", "beijing": "Asia/Shanghai", "germany": "Europe/Berlin", "munich": "Europe/Berlin", "france": "Europe/Paris", "italy": "Europe/Rome", "milan": "Europe/Rome", "spain": "Europe/Madrid", "barcelona": "Europe/Madrid", "ireland": "Europe/Dublin", "greece": "Europe/Athens", "turkey": "Europe/Istanbul", "egypt": "Africa/Cairo", "pakistan": "Asia/Karachi", "south korea": "Asia/Seoul", "korea": "Asia/Seoul", "philippines": "Asia/Manila", "the philippines": "Asia/Manila", "uae": "Asia/Dubai", "the uae": "Asia/Dubai", "abu dhabi": "Asia/Dubai", "saudi arabia": "Asia/Riyadh", "new zealand": "Pacific/Auckland", "south africa": "Africa/Johannesburg", "cape town": "Africa/Johannesburg", "nigeria": "Africa/Lagos", "kenya": "Africa/Nairobi",
        "california": "America/Los_Angeles", "la": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "las vegas": "America/Los_Angeles", "san diego": "America/Los_Angeles", "texas": "America/Chicago", "dallas": "America/Chicago", "houston": "America/Chicago", "austin": "America/Chicago", "florida": "America/New_York", "miami": "America/New_York", "boston": "America/New_York", "nyc": "America/New_York", "washington dc": "America/New_York", "atlanta": "America/New_York", "philadelphia": "America/New_York", "hawaii": "Pacific/Honolulu", "montreal": "America/Toronto", "rio": "America/Sao_Paulo", "rio de janeiro": "America/Sao_Paulo"]
    /// "the uk" is written "the UK", and "new york" "New York".
    static func named(_ s: String) -> String {
        s.split(separator: " ").map { w in ["uk", "uae", "la", "nyc", "dc"].contains(w) ? w.uppercased() : ["the", "de", "of", "es"].contains(w) ? String(w) : cap(String(w)) }.joined(separator: " ")
    }
    static func zone(_ s: String) -> TimeZone? {
        let k = s.trimmingCharacters(in: .whitespaces); if let z = zones[k] { return TimeZone(identifier: z) }
        return TimeZone.knownTimeZoneIdentifiers.first { $0.contains("/") && $0.split(separator: "/").last!.lowercased().replacingOccurrences(of: "_", with: " ") == k }.flatMap(TimeZone.init(identifier:))
    }
    /// The next time a day comes round, or the exact day if a year was said.
    static func date(_ s: String, _ now: Date, past: Bool = false) -> Date? {
        var c = Calendar(identifier: .gregorian); c.timeZone = .current; let today = c.startOfDay(for: now), t = s.replacing(#/^(?:the |next |this )+/#, with: "").replacing(#/(\d)(?:st|nd|rd|th)\b/#, with: { String($0.1) })
        if let n = ["today": 0, "tomorrow": 1, "yesterday": -1, "day after tomorrow": 2][t] { return c.date(byAdding: .day, value: n, to: today) }
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let d = names.firstIndex(of: t) { return c.nextDate(after: today, matching: DateComponents(weekday: d + 1), matchingPolicy: .nextTime) }
        var m = 0, d = 0, y: Int?
        let fixed: [String: (Int, Int)] = ["christmas": (12, 25), "christmas day": (12, 25), "xmas": (12, 25), "christmas eve": (12, 24), "boxing day": (12, 26), "new year": (1, 1), "new year's": (1, 1), "new years": (1, 1), "new year's day": (1, 1), "new years day": (1, 1), "new year's eve": (12, 31), "new years eve": (12, 31), "halloween": (10, 31), "valentine's day": (2, 14), "valentines day": (2, 14), "valentine's": (2, 14), "st patrick's day": (3, 17), "april fools day": (4, 1), "april fools": (4, 1), "april fool's day": (4, 1), "leap day": (2, 29)]
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"], end = t.firstMatch(of: #/ ?,? ?(\d{4})$/#), body = end.map { String(t[..<$0.range.lowerBound]) } ?? t; y = end.flatMap { Int($0.1) }
        if let f = fixed[body] { (m, d) = f }
        else if let x = body.wholeMatch(of: #/(\d{1,2}) (?:of )?([a-z]+)/#), x.2.count > 2, let i = months.firstIndex(of: String(x.2.prefix(3))) { m = i + 1; d = Int(x.1) ?? 0 }
        else if let x = body.wholeMatch(of: #/([a-z]+) (?:the )?(\d{1,2})/#), x.1.count > 2, let i = months.firstIndex(of: String(x.1.prefix(3))) { m = i + 1; d = Int(x.2) ?? 0 }
        guard m > 0, (1...31).contains(d) else { return nil }
        if let y { guard let r = c.date(from: DateComponents(year: y, month: m, day: d)), c.component(.day, from: r) == d else { return nil }; return r }
        return c.nextDate(after: past ? today : today.addingTimeInterval(-1), matching: DateComponents(month: m, day: d), matchingPolicy: .strict, direction: past ? .backward : .forward)
    }
    /// The date and time, from the Mac's own clock.
    static func clock(_ want: String, now: Date = Date()) -> String? {
        let t = plain(want).replacing(#/ (?:right now|now|currently|at the moment)$/#, with: ""), f = DateFormatter(); f.locale = .current; f.timeStyle = .short
        var c = Calendar(identifier: .gregorian); c.timeZone = .current; let today = c.startOfDay(for: now)
        if t.wholeMatch(of: #/(?:what time is it|what(?:'s| is) the (?:current )?time|the time|time)(?: here)?/#) != nil { return "It's \(f.string(from: now))." }
        if let m = t.wholeMatch(of: #/(?:what time is it|what(?:'s| is) the (?:current )?time|what time it is|time) (?:in|over in|for) ([a-z .]+)/#), let z = zone(String(m.1)) {
            f.timeZone = z; var o = c; o.timeZone = z; let there = o.dateComponents([.year, .month, .day], from: now), here = c.dateComponents([.year, .month, .day], from: now)
            let g = DateFormatter(); g.locale = Locale(identifier: "en_GB"); g.timeZone = z; g.dateFormat = "EEEE"
            return "In \(named(String(m.1))) it's \(f.string(from: now))" + (there == here ? "" : " on \(g.string(from: now))") + "."        // the place first, in case it was misheard
        }
        if t.wholeMatch(of: #/(?:what(?:'s| is) )?(?:the |today's |todays )?(?:date|day)(?: is it| today| is today| of the week)*|what (?:date|day) is it(?: today)?|what day of the week is it(?: today)?|what is today/#) != nil { return "It's \(day(now))." }
        if t.wholeMatch(of: #/what(?:'s the| is the|) (?:current )?year(?: is it| are we in)?/#) != nil { return "It's \(c.component(.year, from: now))." }
        if t.wholeMatch(of: #/what(?:'s the| is the|) (?:current )?month(?: is it| are we in)?/#) != nil { return "It's \(day(now).split(separator: " ")[2])." }
        if let m = t.wholeMatch(of: #/(?:what (?:day|date)(?: of the week)? (?:is|was|will|does|did) (?:it be |it )?(?:on )?|when(?:'s| is) )(.+?)(?: (?:on|fall on|be|be on|this year))?/#), let d = date(String(m.1), now, past: t.contains("was") || t.contains("did")) { return "\(day(d))." }
        if let m = t.wholeMatch(of: #/how (?:many (days|weeks|sleeps)|long|far)(?: is it| are there| are left| left| to go)? (?:until|till|til|before|to|away is) (.+)/#), let d = date(String(m.2), now) {
            let n = c.dateComponents([.day], from: today, to: d).day ?? 0; if n < 0 { return nil }; if n == 0 { return "That's today!" }
            if m.1 == "weeks", n >= 7 { return "\(n / 7) week\(n < 14 ? "" : "s")" + (n % 7 == 0 ? "." : " and \(n % 7) day\(n % 7 == 1 ? "" : "s").") }
            return n == 1 ? "Just 1 day." : "\(n) days." }
        if let m = t.wholeMatch(of: #/how (?:many days|long)(?: is it| has it been| ago)? (?:since|was) (.+)/#), let d = date(String(m.1), now, past: true), let n = c.dateComponents([.day], from: d, to: today).day, n >= 0 { return "\(n) day\(n == 1 ? "" : "s")." }
        if let m = t.wholeMatch(of: #/how old (?:am i|is (?:someone|a person|he|she)|would i be|are you)(?: if)?(?: i was| i'm| they were| he was| she was| who was| was)? born (?:in|on) (?:(.+?)[ ,]+)?(\d{4})/#), let y = Int(m.2), y > 1900 {
            let n = c.component(.year, from: now) - y; if n < 0 { return nil }
            if let p = m.1, let d = date("\(p) \(y)", now) { return "\(c.dateComponents([.year], from: d, to: today).year ?? n)." }
            return "\(max(0, n - 1)) or \(n), depending on the birthday." }
        return nil
    }
}
