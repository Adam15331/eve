import Foundation

/// How sure eve is that a sentence is over and nothing more is coming, from 0 to 1. The surer it is, the sooner Claude starts on it, and the less silence eve waits for.
enum Ahead {
    /// Sure enough to start, and sure enough to stop waiting for more.
    static let start = 0.6, over = 0.85
    private static let asks: Set<String> = ["what", "what's", "whats", "who", "who's", "whose", "where", "where's", "when", "when's", "why", "how", "how's", "which", "is", "are", "was", "were", "do", "does", "did", "can", "could", "will", "would", "should", "has", "have", "tell", "explain"]
    /// Said before the real request.
    private static let polite: Set<String> = ["hey", "hi", "ok", "okay", "eve", "jarvis", "please", "now", "and", "then"]
    /// A question that is often followed by where or when: people stop there to think.
    private static let open = try! NSRegularExpression(pattern: #"\b(?:weather|time is it|traffic|temperature|score|flights?|tickets?|directions|recipe)[.?!]*$"#, options: .caseInsensitive)

    /// `w`: the sentence as the second listener wrote it, with its full stop. `apple`: what the live listener has.
    static func sure(_ w: String, _ apple: String) -> Double {
        let t = w.trimmingCharacters(in: .whitespaces); guard let end = t.last, !Voice.unfinished(t) else { return 0 }
        var l = words(t); while let f = l.first, polite.contains(f), l.count > 1 { l.removeFirst() }
        let whole = ".?!".contains(end) && !t.hasSuffix(".."); guard whole, let first = l.first else { return 0.3 }
        if ["so", "um", "uh", "like", "well", "basically", "i", "i'm", "because", "if"].contains(first) { return 0.4 }        // still telling the story
        var s = 0.5; let asking = asks.contains(first), order = Model.commands(l.joined(separator: " "))
        if asking && end == "?" { s += 0.3 } else if asking || order { s += 0.2 }
        if (3...12).contains(l.count) { s += 0.1 } else if l.count > 12 { s -= 0.2 }
        if same(t, apple) { s += 0.1 }        // both listeners heard the same
        if open.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil { s -= 0.2 }
        return min(1, max(0, s))
    }
    /// The silence to wait for when it is this sure, or nil for the usual time. Whatever is said just after still joins the same request.
    static func wait(_ w: String, _ apple: String) -> Double? { sure(w, apple) >= over ? w.hasSuffix("?") ? 0.6 : 0.7 : nil }
    private static func words(_ s: String) -> [String] {
        let t = s.lowercased().replacingOccurrences(of: "’", with: "'"), l = t.split { (c: Character) -> Bool in !(c.isLetter || c.isNumber || c == "'") }; return l.map { String($0) }
    }

    private static let long: [String: [String]] = ["what's": ["what", "is"], "whats": ["what", "is"], "who's": ["who", "is"], "where's": ["where", "is"], "how's": ["how", "is"], "when's": ["when", "is"], "that's": ["that", "is"], "it's": ["it", "is"], "i'm": ["i", "am"], "i'll": ["i", "will"], "i'd": ["i", "would"], "i've": ["i", "have"], "you're": ["you", "are"], "we're": ["we", "are"], "they're": ["they", "are"], "let's": ["let", "us"], "gonna": ["going", "to"], "wanna": ["want", "to"], "okay": ["ok"],
        "don't": ["do", "not"], "doesn't": ["does", "not"], "didn't": ["did", "not"], "can't": ["can", "not"], "cannot": ["can", "not"], "won't": ["will", "not"], "isn't": ["is", "not"]]
    private static let numbers = Dictionary(uniqueKeysWithValues: ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"].enumerated().map { ($1, "\($0)") })
    /// Only sounds and politeness: leaving one out changes nothing about what was asked.
    private static let nothing: Set<String> = ["um", "uh", "er", "hmm", "please"]
    /// Eve's name counts for nothing only at the start: "Christmas Eve" is another day than Christmas.
    private static let called: Set<String> = ["hey", "hi", "ok", "eve", "jarvis"]
    /// The same request, however the two listeners wrote it: "What's 5 plus 5" and "what is five plus five?". Any other word makes it another request, "the" and "not" too. A decimal point or a minus sign counts as well.
    static func same(_ a: String, _ b: String) -> Bool {
        func f(_ s: String) -> [String] {
            var t = s.lowercased().replacingOccurrences(of: "’", with: "'"); t = t.replacingOccurrences(of: #"(\d)[.,:](?=\d)"#, with: "$1_", options: .regularExpression); t = t.replacingOccurrences(of: #"(^|\s)-(?=\d)"#, with: "$1minus ", options: .regularExpression)
            t = t.replacingOccurrences(of: "%", with: " percent ").replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "+", with: " plus ").replacingOccurrences(of: "$", with: " dollar ").replacingOccurrences(of: "€", with: " euro ").replacingOccurrences(of: "£", with: " pound ")
            let raw = t.split { (c: Character) -> Bool in !(c.isLetter || c.isNumber || c == "'" || c == "_") }
            var l: [String] = []
            for x in raw { let w = String(x); if let two = long[w] { l += two } else { l.append(numbers[w] ?? w) } }
            l.removeAll { nothing.contains($0) }
            while let w = l.first, called.contains(w), l.count > 1 { l.removeFirst() }; return l
        }
        let x: [String] = f(a), y: [String] = f(b); if x.isEmpty { return false }; if x == y { return true }
        let j: String = x.joined(); return j == y.joined() && !j.contains(where: \.isNumber)
    }
}
