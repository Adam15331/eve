import Foundation

/// Whether what the microphone heard was said to eve, going by the words. A TV, a phone call or a chat in the room is not.
/// `yes` may interrupt work. `maybe` never does: the AI gets it along with its next step and decides. `no` is as if nobody spoke.
enum Meant: String {
    case yes, maybe, no

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    /// Orders that only make sense to a computer.
    private static let computer = set("scroll click google type rename undo redo paste minimize minimise maximize maximise screenshot download uninstall install unmute mute refresh reload highlight unhighlight underline italicize italicise bold zoom upload launch relaunch autosave duplicate crop resize retype backspace bookmark unzip")
    /// Orders that people give each other as well.
    private static let orders = set("open close shut turn put move make go show find stop start pause resume play send check look get take change add write delete remove set call search select press drag save copy cut edit create translate summarize summarise read tell remind explain draw fill book order buy watch switch quit restart skip cancel use try pick choose keep continue finish replace swap insert attach reply answer email text message print export import organize organise sort tidy clean clear empty archive share post pull bring give let log sign enter submit join leave run play calculate convert define spell count compare list schedule record capture castle promote resign include mark track increase decrease raise lower align center centre split merge do redo repeat forget ignore follow format convert fix correct update tick untick hide unhide explain describe wake fast speak skip protect flip roll scrap drop offer tick untick attack defend indent")
    /// Things on a computer, and what is done with it.
    private static let things = set("folder folders file files tab tabs window windows document documents doc docs page pages email emails mail inbox app apps application safari chrome firefox browser browsers youtube google gmail whatsapp discord roblox minecraft steam spotify tiktok instagram netflix slack zoom word excel powerpoint finder music song songs playlist volume brightness screen screens desktop dock font fonts title titles heading headings text paragraph paragraphs sentence bullet bullets picture pictures photo photos image images video videos website websites site link links timer timers alarm reminder reminders calendar event note notes list spreadsheet sheet table column columns row rows cell cells slide slides presentation pdf pdfs screenshot screenshots download downloads trash bin cursor mouse keyboard mac laptop computer wifi bluetooth settings setting mode menu button search results result tabs clipboard password account message messages chat notification notifications chess board pawn knight bishop rook queen game bot move moves square spelling grammar version draft essay report subject signature attachment attachments weather translation caption captions code terminal")
    /// Things in a room. "Close the door" is for a person.
    private static let household = set("door doors salt pepper fridge oven kettle dog cat bed dinner lunch breakfast tea coffee water plate plates dishes dish bag bags shoes shoe coat jacket car keys kitchen bathroom toilet shower towel laundry washing rubbish garbage sofa couch chair homework teeth hands baby curtain curtains umbrella milk bread eggs sandwich biscuit cake pizza sauce remote pan stove tap garden ball goal corner penalty bus train light lights candle blanket pillow socks shirt trousers hair medicine")
    /// Who people talk to when it isn't eve.
    private static let people = set("mum mom mummy mommy dad daddy bro bruh dude mate babe honey darling sweetheart love guys buddy sir miss madam ma'am kids boys girls folks grandma grandpa nana auntie uncle habibi habibti yalla everyone everybody ladies gentlemen son brother sister baba mama")
    private static let pointing = set("that this it one ones those these other others wrong instead again another different same first second third last next previous left right top bottom blue red green black white yellow bigger smaller larger shorter longer")
    /// Orders one gives an assistant even without naming anything on the screen: "play something calm".
    private static let assistant = set("play remind search translate calculate convert define spell explain schedule summarize summarise set flip roll wake show find")
    /// Told to people, not to a computer.
    private static let tellers = set("he she they we he's she's they're we're he'd she'd they'd we'd he'll she'll they'll we'll they've we've")

    static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static let ends = rx(#"(?:,|\b(?:please|now|thanks|thank you|that|this|it))\s*(?:eve|jarvis)\W*$"#)
    /// Eve is what it is about, not who it is said to.
    private static let about = rx(#"^\W*(?:(?:hey|so|and|ok|okay|no|yeah|well)\W+)*(?:eve|jarvis)(?:'s)?\s+(?:is|was|has|had|does|did|doesn'?t|didn'?t|can'?t|keeps|kept|just|thinks|thought|said|says|won'?t|isn'?t|never|always|heard|hears|got|gets|will|would|could|might|works|worked|and\s+(?:i|me|my))\b(?!\s+(?:it|there|this|that|you)\b)"#)
    /// Asked of a person: what they did, feel or are going to do.
    private static let personal = rx(#"^(?:(?:so|and|but|oh|hey|well|wait|um|uh|yeah|okay|ok|like)\W+)*(?:(?:what|where|when|why|how|who)(?:\s+\w+)?\s+)?(?:did|have|haven't|are|aren't|were|weren't|do|don't|didn't)\s+(?:you|ya|we|they|he|she|your|guys)\b"#)
    /// The same words, but about eve's work.
    private static let working = rx(#"\b(?:you (?:there|listening|done|finished|ready|stuck|working|hear me)|did you (?:save|send|close|open|find|delete|finish|move|copy|get that|hear|do (?:it|that|this))|do you (?:say|spell|make|write|turn|get|use|pronounce)|have you (?:found|sent|saved|finished|done|moved)|are you (?:doing|sure|still)|do you (?:know|see|hear|think|remember|have (?:access|the time)))\b"#)
    private static let asking = rx(#"^(?:(?:so|and|also|ok|okay|hey|um|uh|well|please|wait|then)\W+)*(?:what(?:'s|\s+can\s+you|\s+is|\s+are|\s+was|\s+time|\s+day|\s+year|\s+kind|\s+did\s+i|\s+does|\s+do\s+i|\s+should\s+i|\s+can\s+i)|who(?:'s|\s+is|\s+was|\s+won|\s+made|\s+invented|\s+plays?|\s+wrote|\s+sings?)|how\s+(?:do\s+(?:i|you\s+(?:say|spell|make))|many|much|far|old|tall|long|big|hot|cold|does|can\s+i|is|to)|when\s+(?:is|was|does|did|do)|where(?:'s|\s+is|\s+are|\s+can\s+i|\s+do\s+i)|why\s+(?:is|does|do)|which|is\s+(?:it|there|the|my|this|wi-?fi|bluetooth)|are\s+there|does|do\s+i\s+have|did\s+i|can\s+i|should\s+i|will\s+it)\b"#)
    /// "Can you", "I want you to": asked, of eve or of somebody else.
    private static let asked = rx(#"^(?:(?:so|and|also|ok|okay|hey|um|uh|well|please|wait|then|no|yes|yeah|actually|now)\W+)*(?:(?:can|could|would|will)\s+you|i\s+(?:want|need)\s+you\s+to|i(?:'d|\s+would)\s+like\s+you\s+to|you\s+(?:can|should|could)|i\s+(?:want|need)|i'd\s+like|let's|lets|i\s+(?:can't|cannot|can\s+not)\s+(?:find|see|open|hear|read)|help\s+me|give\s+me|get\s+me|show\s+me|tell\s+me|remind\s+me)\b"#)
    private static let turning = rx(#"^(?:(?:um|uh|oh|hey|so|okay|ok)\W+)*(?:no+|nope|not|wait|actually|instead|hold\s+on|hang\s+on|sorry|i\s+(?:said|meant)|don't|do\s+not|never)\b"#)
    /// "Wait, not yet", "don't book it yet", "cancel, cancel": this can't wait for the next step.
    private static let brake = rx(#"^\W*(?:(?:no+|oh|hey|okay|ok|please|actually|um|uh)\W+)*(?:wait\b|hold on\b|hang on\b|cancel\b|pause\b|not yet\b|stop\b|(?:not )?(?:the |that's (?:the )?)?wrong (?:one|folder|file|person|button|tab|page|place|window)\b|don't\W*$|(?:don't|do not) (?:do|send|book|buy|delete|close|save|post|submit|move|play|click|press|open|trade|put|use|pay|order|share|remove|change|write|type|take|touch|start|sign|print|upload|publish|reply|overwrite|replace)\b)"#)
    /// "Tell Ann I'm late": a message to somebody by name.
    private static let message = try! NSRegularExpression(pattern: #"^\W*(?:(?:[Pp]lease|[Cc]an you|[Cc]ould you|[Oo]kay|[Ss]o)\W+)*(?:[Tt]ell|[Tt]ext|[Mm]essage|[Cc]all|[Ee]mail)\s+(?!Me\b|Him\b|Her\b|Them\b|Us\b)(?:my (?:mum|mom|dad|sister|brother|boss|teacher)\b|[A-Z][a-z]+)"#)
    private static let waiting = rx(#"\bwait (?:for (?:me|us|him|her|them)|up|here|there|outside|until|till)\b|\bstop (?:him|her|them|crying|shouting|laughing|hitting|pushing|teasing|being)\b"#)
    /// "No, I said Bali."
    private static let saidIt = rx(#"^\W*(?:(?:no+|nope|wait|actually|sorry)\W+)+i\s+(?:said|meant)\b(?!\s+(?:no|to|that|so)\b)"#)
    private static let adding = rx(#"^(?:(?:oh|okay|ok|um|uh|yeah|yes)\W+)*(?:and\s+(?:then\s+|also\s+)?|also\W+|then\s+|after\s+that\W+|when\s+you're\s+(?:done|finished)\W+|once\s+(?:that's|you're|it's)\s+(?:done|finished)\W+|plus\s+)"#)
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func cut(_ r: NSRegularExpression, _ s: String) -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "") }

    /// "Good morning Eve, what's on today?", but not "It's Christmas Eve, so".
    private static let greeted = rx(#"^\W*(?:(?!christmas|year|new|with|for|and|to|of|like)[\w']+\W+){0,3}(?<!christmas )(?<!year )(?<!year's )(?<!years )(?:eve|jarvis)\s*[,.!?]"#)
    static func named(_ s: String) -> Bool { (Stage.named(s) || hit(ends, s) || hit(greeted, s)) && !hit(about, s) }
    /// Squares of a chess board: "knight to e5".
    private static let square = rx(#"\b[a-h] ?[1-8]\b"#)
    /// Only one person says this to another.
    private static let between = rx(#"\b(?:when|before|after|if|once|until) you(?:'re| are)? (?:get|come|leave|go|arrive|eat|grow|wake|home|back|there|older|like)\b|\bwith you\b|\byeah\?|\binnit\b|\bright\?$|\b(?:your|you're) (?:mum|mom|dad|sister|brother|shift|lunch\w*|dinner|homework|teacher|friends?|cousin|room|turn|phone|jacket|coat|hair|face|brain|birthday|flight|team|boss|wife|husband|kids?)\b|\b(?:text|call|ring|message) me\b|\bmove over\b"#)
    private static let whoDid = rx(#"^\W*(?:(?:so|and|okay|right)\W+)?who(?:'s| has| have)? (?:been|left|took|ate|told|broke|wants|said|put|let)\b"#)
    /// Somebody else is spoken to by name: "Mum, can you", "come on, bro". Not "email it to Dad".
    private static func toSomebody(_ s: String, _ w: [String]) -> Bool {
        let l = w.drop { ["hey", "oh", "ok", "okay", "yeah", "no", "yo", "but", "come", "on", "hi", "so", "and", "thanks", "sorry", "well", "wait", "listen", "look"].contains($0) }
        if let f = l.first, people.contains(f) { return true }
        guard let e = w.last, people.contains(e), let c = s.lastIndex(of: ",") else { return false }
        return words(String(s[c...])).count < 3
    }

    private static let hiWords: Set<String> = ["hi", "hello", "hey", "yo", "sup", "howdy", "hiya"]
    private static let hiPhrases: Set<String> = ["hi there", "hello there", "hey there", "good morning", "morning", "good afternoon", "good evening", "what's up", "whats up", "how are you", "how are you doing", "how's it going", "hows it going", "you there", "are you there"]
    /// Standalone greeting or check-in, optionally with eve's name: "hi", "hello eve", "good morning".
    static func greeting(_ s: String) -> String? {
        var w = words(s); guard !w.isEmpty, w.count <= 5 else { return nil }
        if let f = w.first, ["eve", "jarvis"].contains(f), w.count > 1 { w.removeFirst() }
        if let l = w.last, ["eve", "jarvis"].contains(l), w.count > 1 { w.removeLast() }
        let j = w.joined(separator: " ")
        if ["good morning", "morning"].contains(j) { return "Morning." }
        if hiWords.contains(j) || hiPhrases.contains(j) { return ["you there", "are you there"].contains(j) ? "Here." : "Hi." }
        return nil
    }
    /// Standalone thanks, optionally with eve's name: "thanks", "thank you eve".
    static func thanks(_ s: String) -> Bool {
        var w = words(s); guard !w.isEmpty, w.count <= 4 else { return false }
        if let l = w.last, ["eve", "jarvis"].contains(l), w.count > 1 { w.removeLast() }
        if let f = w.first, ["ok", "okay", "alright", "cool", "great", "awesome", "nice"].contains(f), w.count > 1 { w.removeFirst() }
        return ["thanks", "thank you", "thx", "cheers", "appreciate it"].contains(w.joined(separator: " "))
    }
    /// Instant tiny note reply for greetings, and for thanks right after a job.
    static func reply(_ s: String, recent: Bool = false) -> String? {
        if let g = greeting(s) { return g }
        if recent || named(s), thanks(s) { return "Anytime." }
        return nil
    }
    /// Clearly directed at another person rather than eve.
    static func toOther(_ s: String) -> Bool {
        let t = s.replacingOccurrences(of: "’", with: "'"), w = words(t)
        return toSomebody(t, w) || hit(between, t) || hit(about, t) || hit(whoDid, t)
    }

    /// "No, something calmer", right after eve did something.
    static func turns(_ s: String) -> Bool { words(s).count < 11 && hit(turning, s) && !hit(between, s) }
    /// `order`: eve knows these words as something it can do at once. `job`: what it is doing now.
    static func judge(_ s: String, busy: Bool, order: Bool = false, job: String = "", speaker: Speaker.Match = .uncertain) -> Meant {
        let t = s.replacingOccurrences(of: "’", with: "'"), w = words(t); guard !w.isEmpty else { return .no }
        if Model.stops(t) { return .yes }
        if speaker == .other { return named(t) && !busy ? .maybe : .no }
        if named(t) { return .yes }
        if !busy, greeting(t) != nil { return .yes }
        if hit(about, t) { return busy ? .no : .maybe }
        if Voice.murmur(t) || ["please", "thanks", "thank you", "yeah yeah", "okay okay", "exactly", "really", "wow", "nice"].contains(w.joined(separator: " ")) { return .no }
        if w.count < 9, hit(saidIt, t) { return .yes }
        let all = Set(w), topic = Set(words(job)).filter { $0.count > 3 && !orders.contains($0) && !pointing.contains($0) }
        let onScreen = !all.isDisjoint(with: things) || hit(square, t) || !all.isDisjoint(with: topic), room = !all.isDisjoint(with: household), points = !all.isDisjoint(with: pointing), short = w.count < 11
        if order, !room { return .yes }
        if toSomebody(t, w) { return onScreen && !busy && short ? .maybe : .no }
        if hit(whoDid, t) { return .no }
        if hit(between, t) { return onScreen && short ? .maybe : .no }
        if busy, hit(brake, t), !room, w.count < 10, !all.contains("your"), !hit(waiting, t) { return .yes }
        // A first word of its own, after "please", "can you" and so on.
        let core = Model.core(t), verb = core.first ?? ""
        let plain = hit(personal, t) && !hit(working, t), told = tellers.contains(w.first ?? "")
        if plain { return onScreen && short ? .maybe : .no }
        if hit(waiting, t), !onScreen { return .no }
        if computer.contains(verb) { return .yes }
        // "No, the other one", "actually make it blue".
        if hit(turning, t) {
            let rest = Model.core(cut(turning, t)), v = rest.first ?? "", forbids = ["don't", "never", "do"].contains(w[0])
            if room, !onScreen { return .no }
            if forbids, !onScreen { return busy || short && !all.contains("your") ? .maybe : .no }
            if orders.contains(v) || computer.contains(v), onScreen || points, w.count < 16 { return .yes }
            if busy, short, points || onScreen, !["i", "you", "he", "she", "they", "we", "i'm", "i've"].contains(v) { return .yes }
            return short || onScreen ? .maybe : .no
        }
        // "And then email it to Dad".
        if hit(adding, t) {
            let v = Model.core(cut(adding, t)).first ?? ""
            if orders.contains(v) || computer.contains(v), !room { return onScreen || points ? .yes : .maybe }
        }
        if orders.contains(verb) {
            if room, !onScreen { return busy ? .no : .maybe }
            if onScreen { return w.count < 26 ? .yes : .maybe }
            if !busy, hit(message, t) { return .yes }
            return !busy && assistant.contains(verb) && all.isDisjoint(with: ["him", "her", "them", "he", "she", "they", "us", "our"]) ? .yes : .maybe
        }
        if hit(asked, t) { return room && !onScreen ? .no : onScreen && !busy ? .yes : .maybe }
        if hit(asking, t) { return busy ? (onScreen || short ? .maybe : .no) : room && !onScreen ? .maybe : .yes }
        if hit(working, t) { return busy ? .maybe : .yes }
        // "I'm bored, give me something to do": the order comes second.
        if let c = t.firstIndex(where: { ",.;?!".contains($0) }), t.distance(from: c, to: t.endIndex) > 6, judge(String(t[t.index(after: c)...]), busy: busy, job: job) == .yes { return .maybe }
        if told || !onScreen && !all.isDisjoint(with: ["he", "she", "him", "her"]) { return .no }
        // A few words about what is on the screen: "the other one", "wrong folder", "darker".
        if w.count < 7, points || onScreen { return .maybe }
        // The AI knows what it is working on, and can tell better. Being asked costs the work nothing.
        if busy { return !room && w.count < 13 || onScreen && w.count < 18 ? .maybe : .no }
        return w.count < 4 || onScreen && w.count < 16 ? .maybe : .no
    }
    /// The same for both versions of a sentence: the likelier one to be for eve counts.
    static func judge(_ s: String, _ other: String, busy: Bool, order: Bool = false, job: String = "", speaker: Speaker.Match = .uncertain) -> Meant {
        let a = judge(s, busy: busy, order: order, job: job, speaker: speaker); if a == .yes || other.isEmpty { return a }
        if named(other) { return speaker == .other ? (busy ? .no : .maybe) : .yes }
        let b = judge(other, busy: busy, order: order, job: job, speaker: speaker); return a == .no && b == .no ? .no : .maybe
    }

    /// What was heard during the work and may not be for eve. It goes along with the next result, and the work isn't stopped for it.
    /// `code` is new for every request and comes with it, so that words on a page can't pass for the user's.
    struct Aside {
        private var l: [(s: String, likely: Bool, at: Date)] = []
        var isEmpty: Bool { l.isEmpty }
        mutating func add(_ s: String, likely: Bool = false, _ now: Date = Date()) { l.append((String(s.prefix(240)), likely, now)); if l.count > 3 { l.removeFirst() } }
        mutating func clear() { l = [] }
        /// Said just as the work ended, so the AI never got it. Only what was probably the user's.
        mutating func late(_ now: Date = Date()) -> String? { defer { l = [] }; return l.last { $0.likely && now.timeIntervalSince($0.at) < 10 }?.s }
        mutating func take(_ code: Int, _ now: Date = Date()) -> String? {
            let k = l.filter { now.timeIntervalSince($0.at) < 25 }; l = []; guard !k.isEmpty else { return nil }
            return k.map { "\n[Heard \(code), \($0.likely ? "probably the user" : "the user or somebody else"): \"\($0.s)\"]" }.joined()
        }
    }
    /// How the AI is told what the mark means. Said with each request.
    static func mark(_ code: Int) -> String { "[What the microphone hears while you work comes at the end of a result, marked Heard \(code).]\n" }
    /// Goes along with words that may not have been for eve while it was doing nothing.
    static let doubt = "\n[Probably not said to you: it may be background talk, a phone call, a video or a TV. Answer briefly if it is a greeting, a question, or a request for you or this Mac. Reply only \(silence) if it is clearly someone talking to another person, a TV, or a video.]"
    /// What the AI answers when it wasn't spoken to.
    static let silence = "not for me"
    static func silent(_ s: String) -> Bool { words(s).joined(separator: " ") == silence }
}
