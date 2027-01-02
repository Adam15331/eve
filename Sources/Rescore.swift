import Foundation

/// Several listeners heard the same sentence. This picks the version that makes most sense as something said to a Mac.
/// It only chooses between words that were really heard, and when in doubt it keeps the first version.
enum Rescore {
    typealias Heard = (words: String, from: String)
    /// The best version, or nil to keep the first one. `apps`: names of apps that exist, in small letters.
    static func best(_ all: [Heard]) -> String? { best(all, apps: installed) }
    static func best(_ all: [Heard], apps: Set<String>) -> String? {
        var seen = Set<String>(), list: [Version] = []
        for h in all { let v = Version(h.words, h.from); if !v.w.isEmpty, seen.insert(v.ear + "|" + v.key).inserted { list.append(v) } }
        guard let first = list.first, first.key == Version(all[0].words, "").key, first.w.count <= 40, Set(list.map(\.key)).count > 1 else { return nil }
        // What each listener is surest of. Its other guesses are only candidates, they don't vote.
        var mains: [Version] = []; for v in list where !v.alt && !mains.contains(where: { $0.ear == v.ear }) { mains.append(v) }
        // Live and the second listen are the same model: one vote, and the second listen, which heard the whole sentence, casts it.
        if let s = list.first(where: { $0.from == "speech" }), let i = mains.firstIndex(where: { $0.ear == s.ear }) { mains[i] = s }
        var tries: [Version] = [], had = Set<String>(); for v in list where had.insert(v.key).inserted { tries.append(v) }
        for a in mains { for b in list where b.key != a.key && tries.count < 60 { for m in mixed(a, b) where had.insert(m.key).inserted { tries.append(m) } } }
        let start = weigh(first, first, mains, list, apps); var top: (Version, Double)?
        for v in tries where v.key != first.key && allowed(v, first, mains) {
            let t = weigh(v, first, mains, list, apps); if t > start + margin, t > (top?.1 ?? -99) + 0.001 { top = (v, t) }
        }
        #if TESTING
        if let d = dump { for v in tries { d(v.text, v.from, v.key == first.key || allowed(v, first, mains), marks(v, first, mains, list, apps)) } }
        #endif
        return top?.0.text
    }
    #if TESTING
    nonisolated(unsafe) static var dump: ((String, String, Bool, [Double]) -> Void)?
    #endif
    /// How much each sign counts. Found by tune.py on recordings of some of the voices.
    private static let weights: [Double] = [3.86, 1.84, 1, 2.82, -2.8, 1.44, -1.79, -4.9, 1.5], margin = 0.8
    /// The signs that a version is right: a request it could be, agreement, everyday English, nothing missing, heard by the other guesses, and who heard it.
    static func marks(_ v: Version, _ first: Version, _ mains: [Version], _ all: [Version], _ apps: Set<String>) -> [Double] {
        var words = 0; for m in mains { words += m.w.count }
        let n: Double = Double(words) / Double(max(1, mains.count))
        var back: Double = 0
        for x in v.w { let k: Int = all.filter { $0.w.contains(x) }.count; back += Double(k) / Double(all.count) }
        back /= Double(max(1, v.w.count))
        // With three listeners, every word that two of them heard counts for it, and every other word against it.
        var votes: Double = 0
        if mains.count > 2 { for x in v.w { let k: Int = mains.filter { $0.w.contains(x) }.count; votes += k * 2 > mains.count ? 1 : -1 } }
        let short: Double = min(0, Double(v.w.count) - n), ear: Double = v.ear == "dictation" ? 1 : 0, alt: Double = v.alt ? 1 : 0, mix: Double = v.from == "mix" ? 1 : 0
        return [sense(v, apps), agree(v, mains), english(v), short, back, ear, alt, mix, votes]
    }
    private static func weigh(_ v: Version, _ first: Version, _ mains: [Version], _ all: [Version], _ apps: Set<String>) -> Double { zip(marks(v, first, mains, all, apps), weights).map(*).reduce(0, +) }

    // MARK: Is it everyday English?
    private static let common: [String: Int] = { var o: [String: Int] = [:]; for (i, w) in RescoreWords.common.split(whereSeparator: \.isWhitespace).enumerated() where o[String(w)] == nil { o[String(w)] = i }; return o }()
    private static let follows: [String: Set<String>] = {
        var o: [String: Set<String>] = [:]
        for p in RescoreWords.pairs.split(separator: ";") { let w = p.split(whereSeparator: \.isWhitespace).map(String.init); if let a = w.first { o[a] = Set(w.dropFirst()) } }
        return o
    }()
    /// Word by word: pairs people really say count for it, strange words and little words that never meet count against it.
    static func english(_ v: Version) -> Double {
        var was = "^", o = 0.0
        for x in v.w + ["$"] {
            let w = Double(x) == nil ? x : "#"
            if follows[was]?.contains(w) == true { o += 0.5 }
            else if w == "$" { o -= loose.contains(was) ? 1 : 0 }
            else if w != "#", common[w] == nil { o -= v.caps.contains(w) ? 0.2 : 0.7 }
            else if (common[was] ?? 999) < 110, (common[w] ?? 999) < 110 { o -= 0.4 }
            was = w
        }
        return o
    }

    /// Puts the version to start from in front. Dictation knows more names and commands, but often loses part of a longer sentence: then speech leads.
    static func lead(_ all: [Heard]) -> [Heard] {
        guard let d = all.firstIndex(where: { $0.from == "dictation" }), let s = all.firstIndex(where: { $0.from == "speech" }) ?? all.firstIndex(where: { $0.from == "live" }), d != s else { return all }
        let whole = plain(all[d].words).count >= plain(all[s].words).count, i = whole ? d : s
        return [all[i]] + all[..<i] + all[(i + 1)...]
    }
    /// Whole sentences from a listener's pieces, each with its other guesses: one guess swapped in at a time.
    static func versions(_ pieces: [[String]], most: Int = 6) -> [String] {
        let top = pieces.compactMap(\.first); guard top.count == pieces.count, !top.isEmpty else { return [] }
        var o: [String] = [], seen: Set<String> = [plain(top.joined()).joined(separator: " ")]
        for (i, p) in pieces.enumerated() { for x in p.dropFirst() where o.count < most * 2 { let s = (top[..<i] + [x] + top[(i + 1)...]).joined(); if seen.insert(plain(s).joined(separator: " ")).inserted { o.append(s) } } }
        return o
    }

    // MARK: One version, taken apart
    struct Version {
        let text: String, from: String, w: [String], caps: Set<String>, said: [String], bare: [String]
        var key: String { w.joined(separator: " ") }
        var alt: Bool { from.hasSuffix("-alt") }
        /// Which listener it is. Live and speech are one and the same.
        var ear: String { let e = from.replacingOccurrences(of: "-alt", with: ""); return e == "live" ? "speech" : e }
        init(_ s: String, _ f: String) {
            text = s.trimmingCharacters(in: .whitespacesAndNewlines); from = f; w = Rescore.plain(s)
            // A capital in the middle of a sentence: the listener took it for a name.
            said = Rescore.split(text); bare = said.map { Rescore.plain($0).joined(separator: " ") }
            caps = Set(zip(said, bare).dropFirst().filter { $0.0.first?.isUppercase == true }.flatMap { Rescore.split($0.1) })
        }
    }
    private static let short = ["what's": "what is", "whats": "what is", "how's": "how is", "where's": "where is", "who's": "who is", "when's": "when is", "it's": "it is", "that's": "that is", "i'm": "i am", "let's": "lets", "don't": "do not", "dont": "do not", "can't": "can not", "won't": "will not", "youtube's": "youtube"]
    private static let ones = split("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen"), tens = split("twenty thirty forty fifty sixty seventy eighty ninety")
    private static func split(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func hits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let marks = [(rx(#"(\d),(?=\d{3})"#), "$1"), (rx(#"[$]\s?([\d.]+)"#), "$1 dollars"), (rx(#"£\s?([\d.]+)"#), "$1 pounds"), (rx(#"€\s?([\d.]+)"#), "$1 euros")]
    /// Small letters, no marks, numbers as digits: "What's fifteen percent" and "what is 15%" are the same.
    static func plain(_ s: String) -> [String] {
        var t = s.lowercased().replacingOccurrences(of: "’", with: "'")
        if t.contains(where: \.isNumber) { for (a, b) in marks { t = a.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: b) } }
        t = t.replacingOccurrences(of: "%", with: " percent ").replacingOccurrences(of: "per cent", with: "percent").replacingOccurrences(of: "you tube", with: "youtube").replacingOccurrences(of: "whats app", with: "whatsapp").replacingOccurrences(of: "screen shot", with: "screenshot").replacingOccurrences(of: "-", with: " ")
        let raw = t.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"()…'")) }.filter { !$0.isEmpty }.flatMap { split(short[$0] ?? $0) }
        var out: [String] = [], sum = 0, part = 0, open = false
        func shut() { if open { out.append(String(sum + part)); sum = 0; part = 0; open = false } }
        for (i, x) in raw.enumerated() {
            let next = i + 1 < raw.count ? raw[i + 1] : ""
            if let n = ones.firstIndex(of: x) { if open, part % 10 != 0 || part % 100 == 10 || (part % 100 != 0 && n > 9) { shut() }; part += n; open = true }
            else if let n = tens.firstIndex(of: x) { if open, part % 100 != 0 { shut() }; part += (n + 2) * 10; open = true }
            else if x == "hundred", open { part = max(1, part) * 100 } else if x == "thousand", open { sum += max(1, part) * 1000; part = 0 }
            else if x == "a", next == "hundred" || next == "thousand" { shut(); part = 1; open = true }
            else if x == "and", open, part % 100 == 0, sum + part >= 100, ones.contains(next) || tens.contains(next) { continue }
            else { shut(); out.append(x) }
        }
        shut(); return out
    }

    // MARK: Does it make sense?
    /// Kinds of request, one a line. APP: an app, site or folder. NAME: a person or place. NUM: a number. ANY: anything. WHEN: a day or time. A line with ~ says little by itself.
    private static let table = #"""
    (?:open|launch|start|play|switch to|go to|bring up|show me|close|quit|hide|exit)(?: up| a game of)?(?: my| the)? APP(?: and(?: my| the)? APP)?(?: app)?
    scroll (?:up|down|left|right)(?: a bit| a little| more| a lot)?
    go (?:back|forward)(?: a page| one page)?
    (?:new|open a new|close|next|previous|reopen)(?: the| this| a)? (?:tab|window)
    (?:zoom (?:in|out)|reset zoom|page (?:up|down)|refresh(?: the page)?|reload(?: the page)?)
    (?:mute|unmute|pause|resume|undo|redo|copy|save|minimize)(?: it| that| this| the volume| the sound)?
    (?:open|show|show me|go to|find)(?: my| the)? APP folder
    ~(?:open|show|show me|find|read|read me|check)(?: my| the| all my) (?:last |latest |new |unread )?(?:notes?|e?mails?|messages?|files?|documents?|photos?|pictures?|homework|reminders?)(?: (?:about|from|called|named|with|for) NAME)?
    (?:make|create|start|open|add)(?: me)?(?: a| an| another)? (?:new )?(?:folder|note|document|file|tab|window|event|reminder|spreadsheet|presentation|playlist|list)(?: (?:called|named|about|for|in|on) ANY)?
    (?:turn|switch) (?:on|off)(?: the| my)? (?:dark mode|light mode|wi ?fi|bluetooth|do not disturb|night shift|airplane mode|captions|subtitles|music|sound|volume|low power mode)
    (?:turn|switch)(?: the| my)? (?:dark mode|light mode|wi ?fi|bluetooth|do not disturb|night shift|captions|subtitles|music|sound|volume) (?:on|off)
    (?:turn|put|bring)(?: the| my)? (?:volume|sound|music|brightness|screen|it) (?:up|down)(?: a bit| a little| a lot| all the way)?
    (?:turn|bring) (?:up|down)(?: the| my)? (?:volume|sound|music|brightness)
    (?:raise|lower|increase|decrease)(?: the| my)? (?:volume|sound|brightness)
    (?:set|put|turn)(?: the| my)? (?:volume|brightness|sound) (?:to|at) NUM(?: percent)?
    (?:set|start|make|give me|put on)(?: a| the| another)? timer (?:for|to) NUM(?: and a half)? (?:seconds?|minutes?|hours?)(?: and NUM (?:seconds?|minutes?))?
    (?:set|start)(?: a| the)? NUM (?:second|minute|hour) timer
    (?:stop|pause|cancel|start)(?: the| my) (?:timer|stopwatch|alarm)
    (?:set(?: an| the| my)? alarm (?:for|at)|wake me(?: up)? (?:at|in)) WHEN
    remind me(?: WHEN)? to ANY
    remind me about ANY
    add ANY to(?: my| the) (?:calendar|list|to do list|shopping list|reminders|notes|playlist)
    (?:what is|how is|tell me|check|show me) the (?:weather|temperature|forecast)(?: like| going to be)?(?: (?:in|at|for) NAME)?(?: WHEN)?
    how (?:hot|cold|warm|windy|humid) (?:is|will) it(?: be)?(?: (?:in|at) NAME)?(?: WHEN)?
    (?:will|is) it (?:going to )?(?:be )?(?:rain|raining|snow|snowing|sunny|hot|cold|windy|cloudy)(?: (?:in|at) NAME)?(?: WHEN)?
    what (?:time is it|is the time|is the date|day is it)(?: (?:in|at) NAME)?(?: WHEN)?
    how far is(?: it)?(?: from)? NAME (?:from|to) NAME
    how far is NAME
    how long (?:does|will|would) it take to ANY
    (?:find|show|show me|get|get me|book|look for|search for)(?: me)?(?: a| the| some)?(?: cheap| cheapest)? (?:flights?|trains?|hotels?|bus|buses|tickets)(?: from NAME)?(?: (?:to|in) NAME)?(?: WHEN)?
    (?:get|get me|give me|show me)?(?: ?the)? ?directions (?:to|from) NAME
    (?:show|show me|find|open|put) NAME (?:on|in)(?: the| a)?(?: google| apple)? maps?
    ~(?:where is|who is|who was|tell me about) NAME
    what is NUM percent (?:of|off) NUM(?: \w+)?
    what is NUM (?:plus|minus|times|multiplied by|divided by|over) NUM
    (?:how much|how many \w+|what) (?:is|are)(?: in)? NUM \w+(?: \w+)? (?:in|to|into) \w+(?: \w+)?
    convert NUM \w+(?: \w+)? (?:to|into) \w+(?: \w+)?
    what is (?:on|in) my (?:calendar|schedule|screen|list|clipboard|agenda|diary)(?: WHEN)?
    what (?:do i have|have i got|am i doing)(?: on)? WHEN
    scroll(?: back)?(?: all the way)? (?:up|down|left|right|to the top|to the bottom)(?: a bit| a little| more| a lot)?
    go (?:back|forward|home|up|down|to the (?:top|bottom|next page|next tab|previous tab|last page))
    (?:zoom (?:in|out)|undo|redo|undo that|copy that|copy this|paste|paste it|paste that|save|save it|save this|select all|mute|unmute|full screen|refresh|reload|refresh the page|lock my mac|lock the screen|stop|pause|play|next|skip)
    (?:next|previous|last|switch|new) (?:tab|page|song|track|window|video|slide)
    (?:close|minimi[sz]e|maximi[sz]e|hide|move|save|print|refresh|share|copy|open|read)(?: me)? (?:this|that|the|all|my|all the) (?:windows?|tabs?|pages?|files?|documents?|screen|apps?|e?mail|articles?|links?|text)
    (?:take|get|grab)(?: me)?(?: a| another)?(?: quick)? screenshot(?: of ANY)?
    ~(?:click|click on|tap|press|hit|type|write) ANY
    search(?: on| in)? (?:google|youtube|amazon|wikipedia|spotify|reddit|the web|the internet|google maps|netflix|ebay|my files|my mac) for ANY
    search for ANY (?:on|in) (?:google|youtube|amazon|wikipedia|spotify|reddit|netflix|ebay|the web|the internet)
    ~(?:search|search for|google|look up|look for|find|find me|find my) ANY
    ~play ANY
    play ANY (?:on|in|from) (?:spotify|youtube|apple music|music|netflix|soundcloud)
    (?:pause|stop|resume|skip|play|restart)(?: the| this| that| my)? (?:music|song|video|track|playlist|podcast|movie)
    (?:send|write|draft)(?: an?| the)? (?:message|e ?mail|text|text message|reply) to NAME(?: (?:about|saying|that|and say|on \w+) ANY)?
    ~(?:text|message|email|call|ring|phone|facetime) NAME(?: (?:about|saying|that|on|at|and say|and tell \w+) ANY)?
    (?:empty|open|show|clear) the (?:trash|bin)
    (?:shut down|restart|sleep|turn off|log out of)(?: the| my) (?:mac|computer|laptop)
    ~(?:delete|move|rename|copy|download|print|share|summari[sz]e|translate|explain|fix|check) (?:this|that|the|my) ANY
    (?:translate|say) ANY (?:to|into|in) (?:english|spanish|french|german|arabic|hindi|urdu|italian|chinese|japanese|korean|russian|turkish|portuguese)
    how do (?:you|i) say ANY in \w+
    ~(?:how do i|how do you|how to|how many|how much|how old|how tall|what is|what are|what does|when is|when does|why is|why do|why does|can you|could you) ANY
    """#
    private static let shapes: [(rx: NSRegularExpression, slots: [String], weak: Bool)] = table.split(separator: "\n").compactMap { line in
        var p = line.trimmingCharacters(in: .whitespaces); let weak = p.hasPrefix("~"); if weak { p.removeFirst() }
        let slots = p.matches(of: #/APP|NAME|NUM|ANY|WHEN/#).map { String($0.0) }
        let part = #"(?:today|tonight|now|tomorrow(?: morning| afternoon| evening| night)?|this \w+|next \w+|(?:on |this |next )?(?:mon|tues|wednes|thurs|fri|satur|sun)day(?: morning| afternoon| evening| night)?|(?:at |in |for )?\d[\d:]*(?: \d+)?(?: ?[ap]\.?m\.??| minutes?| hours?| days?| o'clock)?|at noon|at midnight|noon|midnight|later|right now|in the (?:morning|afternoon|evening))"#
        for (a, b) in [("APP", "(.+?)"), ("NAME", "(.+?)"), ("NUM", #"(\d[\d.]*)"#), ("ANY", "(.+)"), ("WHEN", "(\(part)(?: \(part))*)")] { p = p.replacingOccurrences(of: a, with: b) }
        return (try? NSRegularExpression(pattern: "^(?:(?:please|hey|ok|okay|eve|can you|could you) )*(?:\(p))(?: (?:please|for me|eve|now|thanks))*$")).map { ($0, slots, weak) }
    }
    private static let openers = Set(split("open close play show find search set turn take make create send write call text email remind what what's how when where who why is will can could do does tell add go scroll read check start stop pause click press type put get give look google"))
    /// A sentence doesn't end in these: it was cut short.
    private static let loose = Set(split("to for the a an of in and is my with from about at called or i"))
    private static let hollow = Set(split("the a an to of and is are it you i we he she they this that my your his her their me us him them for in on at with what how do does was be not so but if oh um uh yeah"))
    static func sense(_ v: Version, _ apps: Set<String>) -> Double {
        let s = v.key, r = NSRange(s.startIndex..., in: s); var best = openers.contains(v.w.first ?? "") ? 0.5 : 0
        for x in shapes {
            guard let m = x.rx.firstMatch(in: s, range: r) else { continue }
            var n = x.weak ? 1.5 : 3
            for (i, k) in x.slots.enumerated() {
                guard let q = Range(m.range(at: i + 1), in: s) else { continue }; let t = String(s[q]), w = split(t)
                if k == "APP" { n += known(t, apps) ? 0.7 : w.count > 3 ? -2.5 : hollow.contains(w[0]) ? -2 : -1.2 }
                else if k == "NAME" {
                    if w.count > 4 { n -= 1.5 } else if w.contains(where: hollow.contains) { n -= 1 } else if !w.contains(where: v.caps.contains) { n -= 0.6 }
                }
            }
            best = max(best, n)
        }
        if loose.contains(v.w.last ?? "") { best -= 1 }
        for (a, b) in zip(v.w, v.w.dropFirst()) where a == b && Int(a) == nil { best -= 0.5 }        // "you you you"
        return best
    }

    // MARK: Apps
    /// Known to everybody, whether or not they are on this Mac: most of them are opened as websites.
    private static let famous = Set("youtube|spotify|whatsapp|netflix|gmail|google|google chrome|chrome|google docs|google drive|google maps|google sheets|google classroom|google translate|safari|firefox|instagram|facebook|twitter|tiktok|snapchat|reddit|discord|telegram|slack|zoom|teams|microsoft teams|word|excel|powerpoint|outlook|onenote|notion|figma|canva|amazon|ebay|wikipedia|linkedin|pinterest|twitch|steam|roblox|minecraft|fortnite|chatgpt|claude|dropbox|photoshop|vs code|finder|settings|system settings|trash|downloads|documents|desktop|pictures|movies|music|applications|home|icloud drive|calendar|mail|messages|notes|photos|camera|terminal|activity monitor|soundcloud|disney plus|duolingo|github".split(separator: "|").map(String.init))
    /// Read from the application folders, which needs no permission.
    static let installed: Set<String> = {
        var o = Set<String>(); let f = FileManager.default
        for d in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            for n in (try? f.contentsOfDirectory(atPath: d)) ?? [] where n.hasSuffix(".app") { o.insert(plain(String(n.dropLast(4))).joined(separator: " ")) }
        }
        return o
    }()
    private static let site = rx(#"^[a-z0-9]+\.(?:com|org|net|co|io)$"#)
    private static func known(_ t: String, _ apps: Set<String>) -> Bool {
        let l = split(t), n = l.count > 1 && ["app", "folder", "website", "site"].contains(l.last!) ? l.dropLast().joined(separator: " ") : t, j = n.replacingOccurrences(of: " ", with: "")
        return famous.contains(n) || apps.contains(n) || apps.contains("microsoft " + n) || famous.contains(j) || apps.contains(where: { $0.replacingOccurrences(of: " ", with: "") == j }) || hits(site, n)
    }

    // MARK: Do the listeners agree?
    /// 0 to 1: how much of it, word for word and in order, the listeners heard too.
    private static func agree(_ v: Version, _ mains: [Version]) -> Double {
        guard !mains.isEmpty else { return 0 }
        var sum: Double = 0
        for m in mains { let same: Int = pairs(v.w, m.w).count, all: Int = v.w.count + m.w.count; sum += Double(2 * same) / Double(all) }
        return sum / Double(mains.count)
    }
    /// The words two versions share, in order.
    private static func pairs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        var t = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) { for j in stride(from: b.count - 1, through: 0, by: -1) { t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1]) } }
        var o: [(Int, Int)] = [], i = 0, j = 0
        while i < a.count, j < b.count { if a[i] == b[j] { o.append((i, j)); i += 1; j += 1 } else if t[i + 1][j] >= t[i][j + 1] { i += 1 } else { j += 1 } }
        return o
    }
    /// One stretch of up to three words from b, put in a's place for it. Both must have heard something there.
    private static func mixed(_ a: Version, _ b: Version) -> [Version] {
        let x = a.said, y = b.said, p = pairs(a.bare, b.bare); guard p.count > 0 else { return [] }
        var o: [Version] = [], i = 0, j = 0
        for (m, n) in p + [(x.count, y.count)] {
            if m - i > 0, n - j > 0, m - i <= 3, n - j <= 3 { o.append(Version((x[..<i] + y[j..<n] + x[m...]).joined(separator: " "), "mix")) }
            i = m + 1; j = n + 1
        }
        return o
    }

    // MARK: Never
    /// Words that can cost something. They may stay, but are never put in unless most listeners heard them.
    private static let danger = split("delet eras remov trash empty wip format uninstall send sent buy bought purchas order pay paid transfer donat quit shut restart reboot logout sign post publish submit subscrib unsubscrib cancel kill discard overwrit replac forward repl")
    private static let harsh = Set(split("delet eras remov trash empty wip format uninstall buy bought purchas pay paid transfer donat quit shut restart reboot order"))
    private static let off = rx(#" (?:turn|switch|power|log|sign)(?: \w+)?(?: \w+)? (?:off|out|down)(?: of)?(?: the| my)? (?:mac|computer|laptop) | (?:turn|switch|power|log) (?:my |the )?(?:mac|computer|laptop|me) (?:off|out|down) "#)
    static func risks(_ w: [String]) -> Set<String> {
        var o = Set(w.compactMap { x in danger.first { d in x == d || (x.hasPrefix(d) && ["e", "es", "ed", "ing", "s", "y", "ies", "ied", "ting", "ment", "ping", "er", "ers", "e's"].contains(String(x.dropFirst(d.count)))) } })
        if hits(off, " " + w.joined(separator: " ") + " ") { o.insert("off") }
        return o
    }
    private static let nots = Set(split("not never no without cancel stop"))
    private static func allowed(_ v: Version, _ first: Version, _ mains: [Version]) -> Bool {
        let backed = mains.count > 2 && mains.filter { $0.key == v.key }.count * 2 > mains.count
        func most(_ f: (Version) -> Bool) -> Bool { mains.filter(f).count * 2 > mains.count }
        let r = risks(v.w), old = risks(first.w)
        for d in r where !old.contains(d) { if mains.count < 2 || !most({ risks($0.w).contains(d) }) { return false } }
        // "Don't delete it" must not lose its "don't", and what gets deleted or bought must not change on one listener's word.
        if !r.isEmpty, (mains + [first]).contains(where: { !nots.isDisjoint(with: $0.w) }), nots.isDisjoint(with: v.w) { return false }
        if !r.isDisjoint(with: harsh.union(["off"])) { for x in Set(v.w).subtracting(first.w) where !hollow.contains(x) { if !most({ $0.w.contains(x) }) { return false } } }
        // Half a sentence can look like a tidy command ("full screen"). At most two words may go, and only from a longer one.
        if v.w.count < first.w.count - (first.w.count > 5 ? 2 : 1) { return false }
        // A number only changes to one that most listeners heard.
        let n = v.w.filter { Double($0) != nil }, was = first.w.filter { Double($0) != nil }
        if !was.isEmpty, n != was, !most({ $0.w.filter { Double($0) != nil } == n }) { return false }
        // Nothing made up: at most two words that no other listener has anything like, and it must sound like what was heard first.
        if !backed {
            let others = mains.filter { $0.ear != v.ear }, a = letters(v.w), b = letters(first.w)
            if v.w.count > (([first] + others).map(\.w.count).max() ?? 0) + 2 { return false }
            if alike(a, b) < 0.4 { return false }
        }
        return true
    }
    /// The consonants, near ones as one: accents change vowels most.
    private static func letters(_ w: [String]) -> [Character] {
        var o: [Character] = []
        for c in w.joined() { let k: Character; switch c { case "a", "e", "i", "o", "u", "y", "h", "w", "'": continue; case "b", "p": k = "p"; case "d", "t": k = "t"; case "g", "k", "c", "q": k = "k"; case "v", "f": k = "f"; case "z", "s", "x", "j": k = "s"; case "l", "r": k = "r"; case "m", "n": k = "n"; default: k = c }; if o.last != k { o.append(k) } }
        return o
    }
    private static func alike(_ a: [Character], _ b: [Character]) -> Double { a.isEmpty || b.isEmpty ? 0 : 2 * Double(pairs(a.map(String.init), b.map(String.init)).count) / Double(a.count + b.count) }
}
