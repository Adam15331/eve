import AppKit

/// Everyday requests that need no thinking, done without asking Claude. Only whole, plain sentences count; anything else goes to Claude.
enum Direct {
    typealias Q = Model.Quick
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static func take(_ r: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    private static let front = rx(#"^(?:(?:hey|hi|hello|ok|okay|so|um|uh|eve|jarvis|please|just|can you|could you|will you|would you|i want you to|i need you to|i want to|go ahead and|let'?s|now)[, ]+)+"#)
    private static let back = rx(#"[, ]+(?:please|for me|right now|now|real(?:ly)? quick(?:ly)?|quick(?:ly)?|thanks|thank you|eve|jarvis)$"#)
    private static let seeks = rx(#"^(?:search|google|look up|look for|find)\b"#)
    /// "Christmas Eve" and "Apocalypse Now" end in words that are otherwise only said to eve.
    private static let titled = rx(#"\b(?:christmas|xmas|new ?year'?s?|years|hallow\w*|easter|midsummer|holiday|wedding|all about|wall[- ]?e|and|&|of|for|about|named|called|saint|st) eve$|\b(?:apocalypse|here and|don'?t look|until|till) now$"#)
    private static let last = rx(#"\b(?:eve|now)$"#), spoken = rx(#"(?:,\s*(?:right )?|\b(?:please|thanks|thank you|for me|quick|quickly) )(?:eve|now)$"#)
    /// Whether the last word belongs to what they are talking about. After a comma it never does; in a search it always might.
    static func belongs(_ s: String, search: Bool? = nil) -> Bool {
        guard hits(last, s), !hits(spoken, s) else { return false }
        return search ?? hits(seeks, s) || hits(titled, s)
    }
    static func trim(_ s: String) -> String {
        func cut(_ r: NSRegularExpression, _ t: String) -> String { r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
        let ends = CharacterSet(charactersIn: " .,!?\n")
        let t = s.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: ends)
        guard t.utf16.count < 1000 else { return t }        // no order is that long, and a pasted page would take seconds
        var o = cut(front, t)
        while !belongs(o) { let n = cut(back, o); if n == o { break }; o = n }
        return o.trimmingCharacters(in: ends)
    }

    private static let places: [(String, String)] = [("youtube", "https://www.youtube.com/results?search_query="), ("google maps", "https://www.google.com/maps/search/"), ("maps", "https://www.google.com/maps/search/"), ("google images", "https://www.google.com/search?tbm=isch&q="),
        ("google", "https://www.google.com/search?q="), ("amazon", "https://www.amazon.com/s?k="), ("tiktok", "https://www.tiktok.com/search?q="), ("reddit", "https://www.reddit.com/search/?q="), ("wikipedia", "https://en.wikipedia.org/w/index.php?search="), ("ebay", "https://www.ebay.com/sch/i.html?_nkw=")]
    private static let search = rx(#"^(?:search(?: up)?|look up|look for|find|google)(?: for)? (.+?) (?:on|in) (youtube|google maps|maps|google images|google|amazon|tik ?tok|reddit|wikipedia|ebay)$"#)
    private static let searchIn = rx(#"^search (youtube|google maps|google|amazon|tik ?tok|reddit|wikipedia|ebay) for (.+)$"#)
    private static let google = rx(#"^google (?!chrome\b|docs?\b|(?:sheet|slide)\b|(?:is|isn'?t|was|won'?t|keeps|has|doesn'?t) (?:down|broken|slow|not|work|working|load|loading|open|opening|stuck|frozen|crashing|gone|being)\b|drive\b|maps\b|play\b|slides\b|sheets\b|classroom\b|meet\b|translate\b|earth\b|photos\b|calendar\b|images\b|it\b|that\b|this\b)(.+)$"#)
    private static let page = rx(#"^(?:go to|open(?: up)?|visit|take me to|pull up|go on(?: to)?) ((?:[a-z0-9-]+\.)+(?:com|org|net|io|gg|co|uk|ae|edu|gov|tv|me|app|dev|ai|xyz)(?:/[a-z0-9/_-]*)?)$"#)
    /// Two requests in one, or a follow-up to something else.
    private static let more: NSRegularExpression = {
        let always = "then|click|open|play|press|type|send|tell|show|find|go|make|write|put|copy|save|subscribe", acts = "watch|like|add|buy|order|sort|filter|pick|choose|select|get|give|read|download|install|follow|join|share|post|message|text|email|call|turn|set|start|pause|stop|close|check|compare|see|look|search|scroll|book|ask|delete|remove|summari[sz]e|explain|translate|tap|skip|take|bring|use|try"
        // "Law and order" is one thing to look for; "and order one" is something to do.
        let what = "it|them|one|this|that|these|those|the|me|my|some|any|a|an|to|by|for|on|up|down|all|each|whatever|which|two|three"
        return rx("\\b(?:and (?:(?:\(always))|(?:\(acts)) (?:\(what)))|then|after that|instead|but (?:don'?t|do not|only|not|no|skip|just))\\b|[,.;:] (?:and |then |please )*(?:(?:\(always))|(?:\(acts)) (?:\(what)))\\b")
    }()
    /// "This song", "my last order", "what this error means": something on the screen or their own, not words to look up. Only the AI can tell what is meant.
    private static let points = rx(#"^(?:this|that|these|those|his|her|their)\b(?! (?:is|was)\b)|\b(?:this|that|these|those)$|\b(?:this|that|these|those) (?:error|message|word|thing|song|game|page|guy|girl|man|woman|person|code|problem|picture|image|photo|video|book|one|means?)\b|^(?:it|him|them|me|us)$"#)
    /// After "find" and "look for", these are places on the page.
    private static let theirs = rx(#"^(?:my|our)\b|^the .*\b(?:buttons?|settings?|menu|link|tab|icon|options?|comments?|one|ones)$"#)
    /// Google Maps would take the whole of it for the name of a place.
    private static let route = rx(#"\b(?:from|via|avoiding|without)\b|\b(?:by|on) (?:bus|train|car|bike|foot|tube|metro|subway|taxi|plane|boat|public transport)\b|^(?:my|our|his|her|their|your|there|here|it|that|this)\b"#)
    /// Changed their mind in the same breath: "open Chrome, no wait, Safari". Doing the first half would be wrong.
    private static let corrects = rx(#"\b(?:no,? wait|wait,? no|actually|scratch that|i mean|i meant|just kidding|on second thoughts?)\b|(?:[,;!?]\s*|\.\s+)(?:no|not|wait|sorry|oops|cancel|stop|don'?t|do not|forget (?:it|that))\b|\bnever ?mind[ .!]*$"#)
    static func corrected(_ s: String) -> Bool { hits(corrects, s.replacingOccurrences(of: "’", with: "'")) }
    private static let click = rx(#"^(?:click|press|tap|hit)(?: on)?(?: the)? (.+?)(?: (?:button|link|tab|icon|option))?$"#)
    private static let vague = rx(#"\b(?:first|second|third|fourth|fifth|last|next|previous|other|top|bottom|left|right|middle|big|small|red|blue|green|it|this|that|these|those|one|here|there|everything|all|random|any|my|his|her|their|times|twice|until|where|which)\b|\d+ times"#)
    private static let way = rx(#"^(?:(?:get|show|give) me )?(?:the )?directions (?:to|for(?! \w+ing\b)) (?:the )?(.+)$"#)
    private static let quit = rx(#"^(?:close|quit|exit|shut)(?: (?:out of|down))? (?:the )?(.+?)(?: app| application)?$"#)
    private static let setVolume = rx(#"^(?:set|put|turn)(?: the| my)? volume (?:to|at) (\d{1,3})(?: ?%| percent)?$"#)
    private static let looks = rx(#"^(?:(?:turn|switch|put) on |(?:switch|change|go|turn|set)(?: my mac| the mac| my computer| it)? (?:in)?to |use |enable |put (?:my mac|the mac|my computer) (?:in|on|into) )?(dark|light) mode(?: on)?(?: on my (?:mac|computer|laptop))?$"#), unlooks = rx(#"^(?:(?:turn|switch) off (dark|light) mode|(?:turn|switch) (dark|light) mode off|(?:disable|exit|leave|get out of) (dark|light) mode)(?: on my (?:mac|computer|laptop))?$"#), turnOn = rx(#"^(?:turn|switch) (dark|light) mode on$"#)
    private static let keys: [String: String] = ["enter": "return", "return": "return", "escape": "escape", "esc": "escape", "space": "space", "spacebar": "space", "space bar": "space", "tab": "tab", "backspace": "delete", "up arrow": "up", "down arrow": "down", "left arrow": "left", "right arrow": "right"]
    /// Works in any app.
    private static let anywhere: [String: (String, String)] = {
        var o: [String: (String, String)] = [:]
        func put(_ k: String, _ d: String, _ w: String...) { for x in w { o[x] = (k, d) } }
        put("cmd+z", "pressed Undo", "undo", "undo that", "undo it", "undo this"); put("cmd+shift+z", "pressed Redo", "redo")
        put("cmd+s", "pressed Save", "save", "save it", "save this", "save that", "save the document", "save the file", "save this document", "save my document", "save my work")
        put("cmd+a", "selected everything", "select all", "select everything", "select all of it"); put("cmd+c", "pressed Copy", "copy", "copy that", "copy it", "copy this")
        put("cmd+m", "minimized the window", "minimize", "minimize it", "minimize this", "minimize the window", "minimize this window"); put("ctrl+cmd+f", "switched full screen", "full screen", "go full screen", "make it full screen", "make this full screen", "exit full screen", "leave full screen", "get out of full screen")
        put("cmd+h", "hid the app", "hide", "hide this", "hide the app", "hide this app"); put("cmd+tab", "switched apps", "switch app", "switch apps", "last app", "previous app", "go back to the last app")
        return o
    }()
    private static let browsing: [String: (String, String)] = {
        var o: [String: (String, String)] = [:]
        func put(_ k: String, _ d: String, _ w: String...) { for x in w { o[x] = (k, d) } }
        put("cmd+t", "opened a new tab", "new tab", "open a new tab", "open new tab", "make a new tab", "open another tab"); put("cmd+w", "closed the tab", "close tab", "close the tab", "close this tab")
        put("cmd+r", "refreshed the page", "refresh", "refresh the page", "refresh this", "refresh this page", "refresh it", "reload", "reload the page", "reload this page"); put("cmd+shift+t", "reopened the tab", "reopen the tab", "reopen that tab", "reopen the last tab", "open the last tab again", "reopen closed tab")
        put("ctrl+tab", "went to the next tab", "next tab", "go to the next tab", "switch tab", "switch tabs"); put("ctrl+shift+tab", "went to the previous tab", "previous tab", "go to the previous tab")
        put("cmd+]", "went forward a page", "go forward", "go forward a page"); put("cmd+=", "zoomed in", "zoom in"); put("cmd+-", "zoomed out", "zoom out"); put("cmd+0", "reset the zoom", "reset zoom", "actual size", "normal size", "default zoom")
        put("cmd+n", "opened a new window", "new window", "open a new window", "open new window"); put("cmd+f", "opened Find", "find on page", "search on page", "find on this page", "search on this page")
        return o
    }()
    private static let louder: Set<String> = ["volume up", "turn up the volume", "turn the volume up", "turn it up", "louder", "make it louder", "increase the volume", "raise the volume"], quieter: Set<String> = ["volume down", "turn down the volume", "turn the volume down", "turn it down", "quieter", "make it quieter", "lower the volume", "decrease the volume"]

    static func read(_ s: String, known: [String: String], front: String) -> Q? {
        let raw = trim(s), t = raw.lowercased(); guard !t.isEmpty, t.count < 140 else { return nil }
        func web(_ base: String, _ q: String, _ n: String) -> Q? {
            var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-_.~")
            guard !hits(more, q), !hits(points, q), let e = q.addingPercentEncoding(withAllowedCharacters: ok) else { return nil }
            return .act("open_url", ["url": base + e, "look": "no"], "Searching \(n)", "searched \(n) for \(q)", open: true)
        }
        if let m = take(searchIn, raw), let p = place(m[1]) { return web(p.1, m[2], p.0) }
        if let m = take(search, raw), let p = place(m[2]), m[1].lowercased() != "her", !((t.hasPrefix("find") || t.hasPrefix("look for")) && hits(theirs, m[1])) { return web(p.1, m[1], p.0) }
        if let m = take(google, raw) { return web("https://www.google.com/search?q=", m[1], "Google") }
        if let m = take(page, raw.replacingOccurrences(of: " dot ", with: ".", options: .caseInsensitive)) {
            // Capitals don't matter in the site's name. After it they can mean another page.
            let host = m[1].prefix { $0 != "/" }, u = host.lowercased() + m[1].dropFirst(host.count)
            return .act("open_url", ["url": "https://" + u, "look": "no"], "Opening \(u)", "opened \(u)")
        }
        func key(_ k: (String, String)) -> Q { .act("press_key", ["keys": k.0], "Working", k.1) }
        let browser = Safety.isBrowser(front)
        if browser, let k = browsing[t] { return key(k) }
        // "Copy that" is also what people say for "understood", and to each other. Only with something picked out is it surely meant for the Mac.
        if t == "copy that", Screen.trusted, let no = Picked.missing(Picked.now()) { return .answer("=" + no) }
        // On a website, Save and full screen belong to the page. Word's Redo is Command-Y.
        if let k = anywhere[t], !(browser && ["cmd+s", "ctrl+cmd+f"].contains(k.0)) { return key(k.0 == "cmd+shift+z" && front.hasPrefix("com.microsoft.") ? ("cmd+y", k.1) : k) }
        if Screen.sight, t.wholeMatch(of: #/(?:take|get|grab|make)? ?(?:a |me a )?(?:quick )?(?:screenshot|screen shot|picture of my screen)(?: (?:this|now|my screen|the screen|of my screen|of the screen|of this))?/#) != nil { return .act("snap", [:], "Taking a screenshot", "took a screenshot") }
        if let n = Glow.level, let w = Glow.want(t, now: n) { return .act("glow", ["to": "\(w)"], "Changing the brightness", "changed the screen brightness") }
        if louder.contains(t) { return .act("volume", ["by": "12"], "Turning it up", "turned the volume up") }
        if quieter.contains(t) { return .act("volume", ["by": "-12"], "Turning it down", "turned the volume down") }
        // In a call, "mute" means the microphone.
        let call = browser || ["zoom", "discord", "teams", "facetime", "slack", "webex", "skype", "whatsapp"].contains { front.lowercased().contains($0) }
        if !call || t.contains("volume") || t.contains("sound") || t.contains("my mac"), ["mute", "mute it", "mute the volume", "mute the sound", "mute my mac", "unmute", "unmute it", "unmute the sound", "unmute the volume", "unmute my mac"].contains(t) { return .act("volume", ["mute": t.hasPrefix("un") ? "no" : "yes"], "Working", t.hasPrefix("un") ? "unmuted the sound" : "muted the sound") }
        if ["max volume", "full volume", "volume to max", "turn volume to max", "turn the volume to max", "volume all the way up"].contains(t) { return .act("volume", ["to": "100"], "Setting the volume", "set the volume to 100") }
        if ["half volume", "volume to half"].contains(t) { return .act("volume", ["to": "50"], "Setting the volume", "set the volume to 50") }
        if let m = take(setVolume, t), let n = Int(m[1]), n <= 100 { return .act("volume", ["to": "\(n)"], "Setting the volume", "set the volume to \(n)") }
        if let m = take(looks, t) ?? take(turnOn, t) { return .act("appearance", ["to": m[1]], "Switching to \(m[1]) mode", "switched the Mac to \(m[1]) mode") }
        if let m = take(unlooks, t) { let d = m.dropFirst().contains("dark") ? "light" : "dark"; return .act("appearance", ["to": d], "Switching to \(d) mode", "switched the Mac to \(d) mode") }
        if let m = take(quit, t), let a = known[Model.plain(m[1])], a != "Finder", !hasPart(t, m[1], front) { return .act("quit_app", ["name": a], "Closing \(a)", "closed \(a)") }
        if ["what time is it", "what's the time", "what is the time", "tell me the time"].contains(t) { return .answer("time") }
        if ["what day is it", "what's the date", "what is the date", "what's today's date", "what day is it today", "what is today's date", "what's the date today"].contains(t) { return .answer("date") }
        if let m = Songs.read(raw, known: known, front: front), !hits(more, Songs.tidy(raw)) || m["look"] != nil || m["text"] == nil {
            let o = m["op"] ?? "", go = o == "play" || o == "shuffle"
            return .act("music", m, go ? "Starting your music" : "Working", ["pause": "paused the music", "next": "skipped the song", "previous": "went back a song", "again": "started the song again", "what": "said what is playing", "resume": "carried on with the music"][o] ?? "played " + (m["text"] ?? "music"), open: go)
        }
        if let m = take(way, raw), !hits(more, m[1]), !hits(route, m[1]) { return web("https://www.google.com/maps/dir/?api=1&destination=", m[1], "Google Maps") }
        if let k = Timers.key(raw) { return .answer(k) }
        if let a = Facts.answer(raw) ?? Instant.answer(raw) { return .answer("=" + a) }
        if let m = take(click, raw) {
            let l = m[1]; if !t.hasPrefix("click"), !t.hasPrefix("tap"), let k = keys[l.lowercased()] { return key((k, "pressed \(l)")) }
            guard l.split(separator: " ").count <= 4, !hits(vague, l), !hits(more, l), !l.contains("+"), !l.contains(","), l.rangeOfCharacter(from: .letters) != nil, !l.lowercased().hasSuffix(" key"), !l.lowercased().contains(" and ") else { return nil }
            return .act("click", ["label": l, "what": "Click \(l)", "patience": "0.1"], "Clicking", "clicked \(l)", open: true)
        }
        return nil
    }
    /// "Close messages" on a website, or "close settings" in a game, is about something in there. "Quit" and "the Messages app" always mean the app.
    private static func hasPart(_ t: String, _ name: String, _ front: String) -> Bool {
        guard !t.hasPrefix("quit"), !t.hasSuffix(" app"), !t.hasSuffix(" application"), !Places.desk.contains(front), Safety.isBrowser(front) || !front.hasPrefix("com.apple.") else { return false }
        if Model.plain(name) == "music", !Safety.isBrowser(front), Songs.open { return false }
        return Model.common.contains(Model.plain(name)) || Model.plain(name) == "preview"
    }
    private static let joint = rx(#"(?:\s*,\s*(?:and\s+)?(?:then\s+)?|\s+and\s+(?:then\s+)?|\s+then\s+|\s*\.\s+(?:then\s+)?)"#)
    private static let verb = rx(#"^(?:open|launch|start|go to|go on|pull up|bring up|take me to|show me|visit|search|look up|google|find|load|run|fire up|switch to|get|make|create|new|play|put on|shuffle)\b"#)
    private static let lookFor = rx(#"^(?:search(?: it)?(?: up| for)?|look up|look for|find)(?: me)? (.+)$"#)
    /// "Open Discord and Spotify", "open Word, then go to YouTube". When every part is simple, nothing needs thinking.
    /// Only for opening things, and only if every single part is understood. Otherwise Claude gets the whole request.
    static func several(_ s: String, one: (String) -> Q?) -> Q? {
        let raw = trim(s); guard raw.count < 200, hits(verb, raw) else { return nil }
        var parts: [String] = [], at = raw.startIndex
        for m in joint.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) { guard let r = Range(m.range, in: raw) else { continue }; parts.append(String(raw[at..<r.lowerBound])); at = r.upperBound }
        parts.append(String(raw[at...])); parts = parts.map(trim)
        guard (2...5).contains(parts.count), !parts.contains("") else { return nil }
        // "Open YouTube and search for cats" is one search there.
        if parts.count == 2, case .site(let n, _)? = one(parts[0]), place(n) != nil, let m = take(lookFor, parts[1]), !["it", "that", "this", "him", "her", "them", "something", "one", "some"].contains(m[1].lowercased().split(separator: " ").first.map(String.init) ?? "") { return one("search \(n) for \(m[1])") }
        var o: [Q] = []
        for (i, p) in parts.enumerated() {
            guard let q = one(hits(verb, p) ? p : "open " + p) else { return nil }
            switch q {
            case .app, .site: break
            case .act(let t, _, _, _, _) where t == "open_url" || t == "open_place": break
            // "Open YouTube and play a song" means there, not in the Music app.
            case .act("music", _, _, _, _) where !o.contains(where: { if case .app(let a) = $0 { return ["Safari", "Google Chrome", "Firefox", "Spotify", "Arc", "Microsoft Edge", "Brave Browser"].contains(a) }; return true }): break
            case .fresh where i == parts.count - 1: break
            default: return nil
            }
            if !o.contains(q) { o.append(q) }
        }
        return o.count > 1 ? .several(o) : nil
    }
    private static func hits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func place(_ s: String) -> (String, String)? {
        let k = s.lowercased().replacingOccurrences(of: "tik tok", with: "tiktok"); guard let p = places.first(where: { $0.0 == k }) else { return nil }
        return (["youtube": "YouTube", "tiktok": "TikTok", "ebay": "eBay", "maps": "Google Maps"][k] ?? k.capitalized, p.1)
    }
    static func answer(_ k: String) -> String {
        if k.hasPrefix("=") { return String(k.dropFirst()) }; if k.hasPrefix("timer") { return Timers.shared.act(k) }
        let f = DateFormatter(); if k == "time" { f.timeStyle = .short } else { f.dateFormat = "EEEE, d MMMM yyyy" }
        return k == "time" ? "It's \(f.string(from: Date()))." : "It's \(f.string(from: Date()))."
    }
}

/// Whether something in the front app is selected: words, files, a picture.
enum Picked {
    #if TESTING
    static var fake: Bool??
    #endif
    static func missing(_ p: Bool?) -> String? { p == true ? nil : p == false ? "Nothing is selected." : "I can't see anything selected. Say “copy this” to copy anyway." }
    /// Nil if the app doesn't let that be known.
    static func now() -> Bool? {
        #if TESTING
        if let fake { return fake }
        #endif
        // The app itself is asked, and not the whole Mac: the keyboard may be in eve's own bar.
        guard let a = Screen.frontApp, a.processIdentifier != getpid() else { return nil }
        return look(AXUIElementCreateApplication(a.processIdentifier), loose: Safety.isBrowser(a.bundleIdentifier ?? "") || a.bundleURL.map { FileManager.default.fileExists(atPath: $0.path + "/Contents/Frameworks/Electron Framework.framework") } ?? false)
    }
    /// `loose`: an app that never greys out its Copy, so that says nothing.
    static func look(_ app: AXUIElement, loose: Bool, at: AXUIElement? = nil) -> Bool? {
        let end = Date().addingTimeInterval(0.4); var e = at ?? AX.el(app, kAXFocusedUIElementAttribute), box = false
        for n in 0..<12 {
            guard let x = e, Date() < end else { break }; let role = AX.str(x, kAXRoleAttribute); if AX.isSecure(x) { return false }
            var r = CFRange(location: 0, length: 0); if let v = AX.get(x, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cfRange, &r); if n == 0, Safety.textual.contains(role) { box = true } }
            if r.length > 0 || !AX.str(x, kAXSelectedTextAttribute).isEmpty { return true }
            // Words on a web page are marked in a way of their own.
            if role == "AXWebArea" { if let m = AX.get(x, "AXSelectedTextMarkerRange") { var s: CFTypeRef?; if AX.hop(x, { AXUIElementCopyParameterizedAttributeValue(x, "AXStringForTextMarkerRange" as CFString, m, &s) }) == .success, (s as? String)?.isEmpty == false { return true } }; break }
            if n < 3, !AX.kids(x, kAXSelectedRowsAttribute, max: 1).isEmpty || !AX.kids(x, kAXSelectedChildrenAttribute, max: 1).isEmpty, ["AXTable", "AXOutline", "AXList", "AXBrowser", "AXGrid", "AXLayoutArea"].contains(role) { return true }
            e = AX.el(x, kAXParentAttribute)
        }
        if box { return false }        // the cursor is in a text box, with nothing marked
        // The app greys out its own Copy when there is nothing to copy.
        guard Date() < end, let c = Native.menus(app, only: "edit").first(where: { Native.plain($0.title) == "copy" }) else { return nil }
        return !c.enabled ? false : loose ? nil : true
    }
}
