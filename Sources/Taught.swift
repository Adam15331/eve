import AppKit

/// Jobs the user has shown Eve, by name. Unlike Memory, the labels and words are kept as they are, so that a job can be repeated and explained.
/// They stay in one file on this Mac. Passwords, codes, card numbers and anything pasted never get this far: see Lesson.
final class Taught {
    struct Step: Codable, Equatable {
        var kind: String                                // app, url, click, menu, type, key, or gap: a part the user does themselves
        var name = ""                                   // an app, a web address, keys, or what the user does
        var label = "", role = "", app = "", text = ""
        var x = 0.0, y = 0.0                            // where in the window, from 0 to 1. Only used if the label isn't enough
        var count = 1, right = false, path: [String] = []
        var clear = false, blank = false                // typed over what was there; the box was empty
    }
    struct Job: Codable, Equatable { var name: String, steps: [Step], made = Date() }

    #if TESTING
    static let shared = Taught(URL(fileURLWithPath: NSTemporaryDirectory() + "eve-taught-\(getpid()).json"))
    #else
    static let shared = Taught(Brain.home.appendingPathComponent("taught.json"))
    #endif
    private let url: URL, lock = NSLock(); private var jobs: [Job]
    init(_ u: URL) { url = u; jobs = (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode([Job].self, from: $0) } ?? [] }
    /// Only the user can read the file, from the moment it exists.
    private func save() -> Bool {
        guard let d = try? JSONEncoder().encode(jobs) else { return false }
        let t = url.path + ".new"; unlink(t); let fd = open(t, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600); guard fd >= 0 else { return false }
        let ok = (try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: d)) != nil; close(fd)
        guard ok, rename(t, url.path) == 0 else { unlink(t); return false }; return true
    }
    var names: [String] { lock.withLock { jobs.map(\.name) } }
    @discardableResult func keep(_ j: Job) -> Bool { lock.withLock { jobs.removeAll { Taught.squash($0.name) == Taught.squash(j.name) }; jobs.append(j); return save() } }
    @discardableResult func forget(_ name: String) -> Bool { lock.withLock { jobs.removeAll { $0.name == name }; return save() } }
    func wipe() { lock.withLock { jobs = []; unlink(url.path); unlink(url.path + ".new") } }

    // Names. Speech is often misheard: "home work set up" is "homework setup".
    private static let filler: Set<String> = ["the", "my", "a", "an", "please", "job", "task", "routine"]
    static func squash(_ s: String) -> String {
        let w = Match.plain(s).split(separator: " ").map(String.init), k = w.filter { !filler.contains($0) }; return (k.joined().count < 2 ? w : k).joined()        // "job 1" needs its "job"
    }
    func exact(_ s: String) -> Job? { let w = Taught.squash(s); return w.isEmpty ? nil : lock.withLock { jobs.first { Taught.squash($0.name) == w } } }
    /// A name that sounds nearly the same, if there is no doubt which. One slip is allowed in every `slack` letters.
    func nearly(_ s: String, slack: Int) -> Job? {
        let w = Taught.squash(s); guard w.count >= 5 else { return nil }
        func digits(_ x: String) -> String { x.filter(\.isNumber) }
        let near = lock.withLock { jobs }.map { ($0, Tools.distance(w, Taught.squash($0.name))) }.filter { $0.1 <= w.count / slack && digits(Taught.squash($0.0.name)) == digits(w) }.sorted { $0.1 < $1.1 }
        guard let f = near.first, near.count == 1 || near[1].1 > f.1 else { return nil }; return f.0
    }
    private static let doing = try! NSRegularExpression(pattern: #"^(?:do|run)(?: the| my)? (.+?)(?: (?:again|now))?$"#, options: .caseInsensitive)
    private static let starting = try! NSRegularExpression(pattern: #"^(?:start|begin|play|repeat|perform|redo|launch|open)(?: the| my)? (.+?)(?: again)?$"#, options: .caseInsensitive)
    static func take(_ r: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    /// The job these words ask for. `builtIn`: whether they already mean something Eve does at once. That wins, unless they said "do" or "run".
    func asked(_ raw: String, builtIn: () -> Bool) -> Job? {
        let s = Direct.trim(raw); guard !s.isEmpty, s.count < 80, !names.isEmpty else { return nil }
        let run = Taught.take(Taught.doing, s)?[1]
        if let run, let j = exact(run) { return j }
        if builtIn() { return nil }
        if let run, let j = nearly(run, slack: 4) { return j }
        if let j = exact(s) { return j }
        if let n = Taught.take(Taught.starting, s)?[1], let j = exact(n) { return j }
        // Without "do" in front, an order such as "open Word" is never taken for a name that only sounds like it.
        return Model.commands(s) ? nil : nearly(s, slack: 8)
    }

    /// A step in plain words.
    static func plain(_ s: Step) -> String {
        let l = s.label.isEmpty ? "the place shown (it has no name)" : "\"\(s.label)\""
        switch s.kind {
        case "app": return "Open \(s.name)"
        case "url": return "Go to \(s.name)"
        case "click": return (s.right ? "Right-click " : s.count == 2 ? "Double-click " : "Click ") + l
        case "menu": return "Choose " + s.path.joined(separator: " > ") + " in the menu bar"
        case "type": return "Type \"\(s.text)\"" + (s.label.isEmpty ? "" : " in \(l)") + (s.clear ? ", replacing what is there" : "")
        case "key": return "Press \(s.name)" + (s.count > 1 ? " \(s.count) times" : "")
        default: return "THE USER DOES THIS PART: \(s.name). Stop there, ask them to, and wait until they say they are done"
        }
    }
    /// The steps that are left, for Claude to finish.
    static func told(_ j: Job, from n: Int, why: String = "") -> String {
        let left = j.steps[min(n, j.steps.count)...].enumerated().map { "\($0.offset + 1). \(plain($0.element))" }
        return "[The user taught eve this job, \"\(j.name)\", by doing it once." + (why.isEmpty ? "" : " Repeating it got stuck: \(Safety.short(why, 160))") + " Do the steps that are left, in order, and nothing else. Things may look a little different now. The names in quotes are only labels.\n" + left.joined(separator: "\n") + "]"
    }
}

/// What must never be written down.
enum Secret {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let pass = rx(#"pass[ _-]?(?:word|code|phrase|wd)|\bpass ?keys?\b|\bpwd\b|\bpin(?: (?:code|number))?\b|\bmaster key\b|passwor[td]|kennwort|contrase[nñ]a|mot de passe|\bsenha\b|парол|كلمة (?:المرور|السر)|密码|密碼|パスワード|비밀번호"#)
    private static let code = rx(#"\b(?:(?:verification|security|confirmation|authentication|auth|access|sms|login|log-?in|sign-?in|backup|recovery|one.?time|\d.?digit)\s?(?:code|pin|key|phrase)s?|enter (?:the |your )?code|otp|2fa|mfa|two.?(?:step|factor)|2.?step|authenticator)\b|^\s*(?:code|digit \d|character \d)\s*$"#)
    private static let card = rx(#"\b(?:(?:card|account|routing) ?(?:number|no\b|details|security)|cvv2?|cvc2?|csc|expir(?:y|ation|es)|exp\.? ?date|mm ?/ ?yy|iban|sort code)\b"#)
    private static let papers = rx(#"\b(?:ssn|social security|national insurance|emirates id|passport|driver'?s licen[cs]e|tax id|api key|secret|token|private key|seed phrase|recovery phrase|maiden name|memorable word|security (?:question|answer))\b"#)
    private static let says = rx(#"\b(?:pass ?(?:word|code)|pin|pwd)\b.{0,12}(?:\bis\b|[:=])\s*\S"#)
    /// Why this text is the user's to type, or nil if it may be kept.
    static func why(_ text: String, label: String, title: String = "", bundle: String = "") -> String? {
        if pass.hits(label) || says.hits(text) { return "type your password" }
        if code.hits(label) { return "type the code" }
        if card.hits(label) || Safety.hasCardNumber(text) { return "type the card or account details" }
        if papers.hits(label) { return "fill in \"\(Safety.short(label, 40))\"" }
        let bare = text.filter { !" -".contains($0) }
        if (4...8).contains(bare.count), bare.allSatisfy(\.isNumber), code.hits(title) || !Safety.undoable.contains(bundle) && !Memory.seeks(label) { return "type the code" }
        if (4...10).contains(bare.count), code.hits(title), bare.contains(where: \.isNumber) { return "type the code" }
        // A key or token: one long run of letters and digits.
        if text.split(whereSeparator: { $0.isWhitespace || "/.@".contains($0) }).contains(where: { $0.count >= 20 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) }) { return "type that yourself" }
        return nil
    }
    /// A label on a button can hold a code or a card number too.
    static func label(_ s: String) -> String {
        let t = Safety.short(s, 120); return Safety.hasCardNumber(t) || (code.hits(t) || pass.hits(t)) && t.filter(\.isNumber).count >= 4 ? "" : t
    }
    private static let touchy = rx(#"token|code|key|sess|sid|auth|pass|pwd|sig|secret|state|otp|access|ticket|nonce|hash|login|email|user"#)
    private static let magic = rx(#"/(?:reset|verify|verification|magic|activate|confirm|oauth2?|callback|login|signin|sign-in|sso|token|invite|join)\b"#)
    /// A page's address without anything that could let someone in. Nil if it isn't an ordinary page.
    static func address(_ s: String) -> String? {
        guard var u = URLComponents(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host, !h.isEmpty, u.user == nil, u.password == nil else { return nil }
        u.fragment = nil; if magic.hits(u.path) { u.path = "/"; u.queryItems = nil }
        let google = h.hasSuffix("google.com") && u.path == "/search"
        let q = (u.queryItems ?? []).filter { i in let v = i.value ?? ""; return !touchy.hits(i.name) && v.count <= 100 && why(v, label: "search") == nil && (!google || ["q", "tbm", "udm"].contains(i.name)) }
        u.queryItems = q.isEmpty ? nil : q; guard let o = u.string, o.count < 900 else { return nil }; return o
    }
}
