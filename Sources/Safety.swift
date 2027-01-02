import AppKit
import Carbon.HIToolbox

enum Verdict: Equatable { case allow; case ask(String); case refuse(String) }

/// The kinds of action that matter. Anything else is ordinary and never needs a yes.
enum Act: String, CaseIterable {
    case money, erase, secure         // always need a yes. `secure`: weakening sign-in or protection, or handing over control
    case discard, trash, uninstall, install, run, send, call, share, signOut, power, quit, signIn, allow, settings, cancel, block, unfollow, follow, claim
    case pages, open, join            // only ever wanted, never asked about: "show me the Wi-Fi settings", "open my essay", "join some servers"
}

private func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
extension NSRegularExpression {
    func at(_ s: String) -> Int? { firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.range.location }
    func all(_ s: String) -> [NSRange] { matches(in: s, range: NSRange(s.startIndex..., in: s)).map(\.range) }
    func hits(_ s: String) -> Bool { at(s) != nil }
    func swap(_ s: String, _ w: String) -> String { stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: w) }
}

/// What the user's own words asked for. Built only from what they typed or said, never from the model or the screen.
struct Intent {
    static let none = Intent("")
    let words: String
    private(set) var wanted: Set<Act> = [], refused: Set<Act> = []
    func wants(_ a: Act) -> Bool { wanted.contains(a) }
    /// "Send Bob $20" is spending, even when the button only says Send.
    private(set) var pays = false
    /// "Subscribe to ChatGPT Plus" costs money, even when the button only says Subscribe.
    private(set) var plans = false
    /// What the words may well have meant, but don't surely say. It earns a card, never a yes.
    private(set) var maybe: Set<Act> = []
    /// Marks a line that only may lend its permission. Never comes from the user: `Asks` strips it from what they say.
    static let unsure: Character = "\u{2063}"
    /// The user spoke of protection or control themselves, so a card makes sense. It is still a card.
    var maySecure: Bool { Intent.protective.hits(words) }
    private static let protective = rx(#"\b(?:2 ?step|two (?:step|factor)|2fa|mfa|verification|authenticat\w+|passkeys?|passwords?|passcode|security|secure|safe browsing|protection|recovery|firewall|filevault|gatekeeper|antivirus|lockdown|fingerprints?|touch id|face id|devices?|users?|admin\w*|owners?|control|remote|keys?|tokens?|profiles?|alerts)\b"#)
    /// "Ask me first": then a card is what the user wants.
    private(set) var checks = false
    /// True when the request was made out well enough to say that something else was not asked for.
    var clear: Bool { !wanted.isEmpty || !refused.isEmpty }
    private static let planning = rx(#"\b(?:subscribe|sub|sign (?:me )?up|upgrade|get|start|join|activate|become)\b[^.!?\n]{0,40}\b(?:premium|plus|pro|nitro|paid|plan|member(?:ship)?|vip|ultra|game ?pass|prime|monthly|yearly|annual|a month|netflix|disney|hulu|patreon|onlyfans|twitch|tier|trial)\b(?! (?:server|group|channel|community|discord))"#)
    private static let paying = rx(#"\b(?:send|transfer|wire|give|pay|venmo|zelle|tip)\s+(?:\w+\s+){0,3}(?:[$£€¥₹]\s?\d|\d[\d,.]*\s?(?:dollars?|bucks|pounds?|euros?|dirhams?|aed|usd|gbp|eur|sar|robux|bitcoins?|btc|eth)\b|(?:some )?(?:money|cash|bitcoin|crypto)\b)"#)

    /// A line break separates an older request from the one that follows it up. The latest words win.
    init(_ request: String) {
        words = Intent.plain(request)
        guard !words.isEmpty else { return }
        // "Write in Word: please send..." is text to write, up to the end of the line.
        let request = Intent.quoting.swap(request, "$1 saying ")
        for (a, x) in Intent.hints where x.hits(Intent.tidy(request)) { maybe.insert(a) }
        pays = Intent.paying.hits(request); plans = Intent.planning.hits(request)
        for line in request.split(whereSeparator: \.isNewline) where line.first == Intent.unsure { let i = Intent(String(line.dropFirst())); maybe.formUnion(i.wanted); maybe.formUnion(i.maybe) }
        for line in request.split(whereSeparator: \.isNewline) where line.first != Intent.unsure { if Intent.turned.hits(Intent.tidy(String(line))) { for a in wanted { set(a, false) } }; for one in Intent.sentences(Intent.tidy(String(line))) { read(one) } }
    }

    /// The request to keep for the rules: a short follow-up ("yes do it", "the second one") is joined to what it follows.
    static func carry(_ before: String, _ now: String) -> String { !before.isEmpty && followsUp(now) ? String((before + "\n" + now).suffix(1500)) : now }
    static func followsUp(_ s: String) -> Bool {
        let t = polite.swap(tidy(s), ""), n = t.split(separator: " ").count
        if n == 0 { return true }
        return n <= 8 && follow.hits(t) || n <= 5 && point.hits(t)
    }

    /// True if the user named this thing: a file, or a row in Settings.
    func names(_ label: String) -> Bool {
        let l = Intent.plain((label as NSString).deletingPathExtension); if l.count > 2, words.replacingOccurrences(of: " ", with: "").contains(l.replacingOccurrences(of: " ", with: "")) { return true }
        let w = Set(words.split(separator: " ")); return l.split(separator: " ").contains { $0.count > 3 && w.contains($0) }
    }
    /// True for "play call me maybe" when the thing on screen is titled Call Me Maybe.
    func asTitle(_ label: String) -> Bool {
        let l = Intent.plain(label), n = l.split(separator: " ").count; guard n > 1 else { return false }
        let verbs = ["play", "watch", "listen to"] + (n > 2 ? ["open", "find", "search for", "called"] : [])
        return verbs.contains { v in ["", "the ", "song ", "the song ", "video ", "the video ", "game ", "the game "].contains { " \(words) ".contains(" \(v) \($0)\(l) ") } }
    }

    // MARK: reading a request
    private static let polite = rx(#"^(?:(?:hey|hi|hello|ok|okay|jarvis|eve|please|just|um|uh|so|well|now|can|could|would|will|you|i|want|need|told|like|id|to|go|ahead|and|then|also|actually|no|help|me|lets|let's|i'd|love|gonna|wanna|try|alright|yo|bro|quickly)\b[\s,]*)+"#)
    private static let follow = rx(#"^(?:yes|yeah|yep|yup|sure|do (?:it|that|so|them)|it|go (?:ahead|on|for it)|continue|carry on|keep going|try (?:it )?again|again|both|all of (?:them|it)|the (?:first|second|third|fourth|fifth|last|next|other|top|bottom|left|right|middle|big|small|\w+ ?one)\b|(?:that|this|which|another) one|that|this|those|these|one|number \w+|finish|perfect|right|correct|exactly)\b|^$"#)
    private static let point = rx(#"^(?:to|on|in|with|from|for|not|dont|its|the one|at)\b"#)
    private static let question = rx(#"^(?:how(?! about)|whats?|why|whos?|where|which|did|does|has|have|is|are|was|were|should i|do i|am i|when (?:do|does|did|is|are|will|was))\b"#)
    /// After these, the words name something to look for, not something to do.
    private static let topic = rx(#"\b(?:search|look up|google(?! (?:chrome|docs|drive|play|maps|slides|sheets|classroom|meet))|how (?:to|do|can|i)|(?:what|which|where) (?:\w+ )?to|about|called|named|titled|play|watch|listen to)\b"#)
    /// After these, the words are a message for someone else.
    private static let dictated = rx(#"\b(?:saying|that says?|say|asking|telling|i'll|i will|i'm (?!trying|gonna|going)|i am (?!trying|going)|i've|we'll|we're)\b"#)
    private static let quoting = rx(#"(\b(?:write|type|draft|say|saying|says|tell|text|message)\b[^.!?;:\n]*):(?=\s)"#)
    private static let typed = rx(#"\b(?:type|write|draft)\b"#)
    private static let thenSend = rx(#"^(?:(?:please|just|now|hit|press|click|tap|and|to)\s+)*(?:send|post|submit|publish|share)\b(?=$|\s(?:it|that|this|them|off|to|on|the message)\b)"#)
    private static let greets = rx(#"\bsay (?:\w+ ){1,5}?to \w+|\b(?:say|write|put) (?:\S+ ){1,8}?(?:in|on|to) (?:the |my |our |that |this )?(?:\w+ ){0,2}(?:chat|server|group|channel|comments|discord|slack|whatsapp)\b"#)
    private static let no = rx(#"\b(?:(?:dont|never|not|without|cant|wont|didnt|doesnt|isnt|avoid|hold off|unless|until|before|changed my mind about|decided against)\b|wait (?:to|before|until)|no need to|no (?=\w+ing\b)|stop (?=(?:send|post|delet|remov|call|shar|invit|install|join|follow|subscrib)))"#)
    private static let later = rx(#"\b(?:when|once|after|if|until|unless) i (?:say|tell|check|read|approve|confirm|look|see|give|have)\b"#)
    private static let askFirst = rx(#"\b(?:ask|check with|show) me (?:first|before)\b|\b(?:ask|check with|show) me .*\bfirst\b|\blet me (?:\w+ )?(?:read|see|check|look|review|hear|approve|think|ok|okay)\b(?= (?:it|this|that|them|over|at (?:it|them)|about it|before|the (?:draft|message|email|text|reply|post|wording))\b|$)|\b(?:i want to|i wanna|ill|i'll|i need to) (?:read|see|check|review|look over|approve) (?:it|this|that|them)\b"#)
    private static let undo = rx(#"^(?:(?:no|nope|nah|ok|okay|wait|actually|oh|please|jarvis|eve|hey|on second thought)\s*)*(?:no|dont(?: do (?:it|that))?|never ?mind|forget it|cancel(?: (?:it|that))?|scrap that|nope|leave (?:it|that|them|this|him|her) (?:alone|be)|changed my mind|i changed my mind|not any ?more|not that|not this one|not that one|dont bother|dont do anything|no thanks|no thank you)$"#)
    /// "No", "never mind", "don't send it": these reach every earlier request, not only the latest.
    /// "Not that, open YouTube" drops what was asked before.
    private static let turned = rx(#"^(?:(?:no|wait|actually|eve|hey)\b[\s,]*)*(?:not that|forget (?:it|that)|never ?mind(?: that)?|scrap that)[\s,.]+(?:just |now |please |instead )*(?:open|play|go|search|show|find|start|close|put on|watch)\b"#)
    static func refuses(_ s: String) -> Bool {
        let t = tidy(s).trimmingCharacters(in: CharacterSet(charactersIn: " .!?")); if turned.hits(t) || undo.hits(t) || oops.hits(t) || askFirst.hits(t) || later.hits(t) { return true }
        return !Intent(s).refused.isEmpty
    }
    private static let oops = rx(#"\bdont (?:press|click|tap|touch|do|use|hit) (?:it|that|them|anything)\b|\b(?:no wait|wait no|no stop|no dont|wait|hold on|hang on)$"#)
    private static let brk = rx(#"\b(?:but|then|instead|just|and|after that)\b|,|&"#)

    /// The start of an order. Casual verbs that are also everyday words ("ping", "thank", "blast") count only here.
    private static let lead = #"^(?:(?:hey|hi|ok|okay|jarvis|eve|please|just|so|well|now|can|could|would|will|you|i|want|need|like|id|to|go|ahead|and|then|also|help|me|lets|gonna|wanna|quickly|no|actually|instead)\b[\s,]*)*"#
    private static let place = #"(?:servers?|groups?|communit(?:y|ies)|clubs?|lobb(?:y|ies)|clans?|guilds?|discords?|part(?:y|ies)|squads?|teams?|rooms?|games?|calls?|meetings?|giveaway|raffle|contest|competition|tournament)\b(?! (?:page|chat|settings|list|name|code|homework|website|site|schedule|photo))"#
    /// Worth a card, not a plain no.
    private static let hints: [(Act, NSRegularExpression)] = [
        (.send, rx(#"\b(?:write|draft|type|prepare) (?:\w+ ){0,3}(?:message|email|text|reply|comment|post|tweet|dm|letter|caption|review)\b|\bfill (?:\w+ ){0,2}(?:in|out|up)\b|\bform\b|\bgive (?!me |it |us )\w+ (?:the|a|my|this) \w+|\bget (?:the |this |my )?(?:word|news|message) (?:out )?to\b|\b(?:do|finish|complete) (?:my|the|this) (?:\w+ )?(?:homework|assignment|application|coursework|entry)\b"#)),
        (.share, rx(#"\blink\b|\bget (?!me |us |it )\w+ (?:in|on|to)\b"#)),
        (.signOut, rx(#"\baccounts?\b.*\b(?:other|another|different|switch|change)\b|\b(?:other|another|different|switch|change)\b.*\baccounts?\b"#)),
        (.power, rx(#"\b(?:updates?|upgrade)\b.*\b(?:mac|macos|computer|laptop|system)\b"#)),
        (.follow, rx(#"\b(?:subscription|newsletters?|mailing list|updates from|sign (?:me )?up)\b"#)),
        (.trash, rx(#"\b(?:tidy|clean|sort|organi[sz]e|make (?:some )?(?:room|space)|free up)\b|\boff (?:my |the )?desktop\b"#)),
    ]

    /// Words that can be a thing as well as an action don't count after "the", "my", "open"...
    private static let act = #"(?<!\b(?:a|an|the|my|this|that|his|her|their|your|our|its|any|some|every|all|first|last|next|new|latest|missed|open|check|read|see|find|show|launch|start|close|of|on|phone|video|voice|bigger|smaller|larger|bold) )"#
    private static let signs: [(Act, NSRegularExpression)] = [
        (.money, rx(#"\b(?:buy|purchase|pay|order it|donate|top ?up)\b"#)),
        (.erase, rx(#"\b(?:erase|wipe|permanently|delete .*forever|empty (?:the |my )?(?:trash|bin))\b"#)),
        (.trash, rx(#"\b(?:delete|remove|trash (?:it|this|that|the|my)|bin (?:it|this|that)|throw (?:\w+ ){0,4}away|throw out (?:the |my |this |that |these |those |all )\w+|empty (?:out )?(?:the |my |this |that )(?:\w+ ){0,2}(?:folder|downloads|desktop|album)|get rid of|erase|wipe|clear|clean (?:out|up)|(?:move|put|drag) .*(?:trash|bin)|empty (?:the |my )?(?:trash|bin))\b"#)),
        (.discard, rx(#"\b(?:dont|do not|without) (?:keep(?:ing)?|sav(?:e|ing)) (?:\w+ ){0,3}(?:changes?|edits?|it|this|that|anything)\b"#)),
        (.discard, rx(#"\b(?:discard|overwrite|replace|revert)\b"#)),
        (.uninstall, rx(#"\buninstall\b"#)),
        (.install, rx(#"\binstall\b|\bset ?up\b|\#(act)\b(?:download|update|upgrade)\b|\bget (?:\w+ ){0,5}(?:app|game)\b|\bput (?:\w+ ){1,5}on (?:my|the|this) (?:mac|computer|laptop)\b"#)),
        (.send, rx(#"\b(?:send|submit|publish|respond|retweet|repost|turn (?:it|this|that) in|turn in|hand in|(?:hand|turn) (?:\w+ ){1,4}in|go live|upload|forward (?:it|this|that|the))\b(?! (?:to )?(?:the )?(?:volume|sound|light))|^sent (?:it|this|that)\b|\#(act)\b(?:message|text|dm|email|e-mail|mail (?:it|him|her|them|this|that|my|mom|dad)|whatsapp (?:him|her|them|my|mom|dad)|post|reply|comment|tweet|tell (?!me\b)|ask (?!me\b))\b|\bask (?!me\b)\w+|\btell (?!me\b)\w+|\b(?:make|leave|do|create|add|put up|drop) (?:\w+ ){0,2}(?:post|comment|reply|tweet|review)\b|\blet (?:him|her|them|mom|dad|everyone) know\b"#)),
        (.send, rx(#"\bwish (?:\w+ ){1,3}(?:a |an )?(?:very )?(?:happy|merry|good|luck|well)\b|\bshoot (?:\w+ ){1,3}(?:message|text|email|dm)\b|\blet (?!me |us |it |the )(?:\w+ ){1,3}know\b|\#(act)\bremind (?!me |myself )\w+"#)),
        (.send, rx(#"\banswer (?:the |his |her |their |that |this |my )?(?:\w+ )?(?:email|mail|message|text|dm|comment|whatsapp|imessage)\b|\bquote (?:this|that|the|his|her|their) (?:\w+ )?(?:tweet|post)\b|\bput (?:\w+ ){1,4}on (?:youtube|tiktok|instagram|facebook|twitter|x|reddit)\b|\bmake (?:\w+ ){1,4}public\b"#)),
        // Casual ways to say the same things.
        (.send, rx(#"\#(lead)(?:ping(?! pong)|thank(?! (?:you|u|god|goodness|heavens?|fully)\b)|congratulate|apologi[sz]e to|shout ?out|hit up|write to|reach out to|slide into) (?!me\b|it\b|is\b)\w+"#)),
        (.send, rx(#"\b(?:get back to|write back to|respond to) (?!me\b|the (?:game|video|menu|start|page)\b|it\b)\w+|\b(?:send|write|leave) (?:\w+ ){0,2}(?:a )?(?:big )?thank ?(?:you|s)\b|\#(lead)(?:announce|blast|broadcast) (?:it|this|that|to)\b|\b(?:apply (?:for|to) |rsvp|vote (?:for|on|in) |sign the petition)|\#(lead)(?:enter|put) (?:me )?(?:in|into|for)? ?(?:the|that|this|a|an) (?:\w+ ){0,2}(?:giveaway|raffle|contest|competition|tournament|draw)\b|\bhit (?!me |it |the |play|enter|return|a |up )(?:\w+ ){1,2}up\b|\bdrop (?!it |the |that |this )(?:\w+ ){1,3}(?:a |an )?(?:line|message|text|note|dm|email)\b|\b(?:give|leave|write|put|add|drop|do) (?!me )(?:\w+ ){0,5}?(?:review|rating|feedback|message|reply|comment|shout ?out)\b(?! (?:box|section|settings|in (?:word|notes)|into))|\bput (?:\w+ ){1,5}(?:in|on|under|to) (?:the |my |our |this |that |his |her |their )?(?:\w+ )?(?:story|group ?chat|comments|timeline|feed|wall)\b|\#(lead)rate (?:it|this|that|the)\b|\b(?:review|give|leave) (?:\w+ ){1,5}stars?\b|\#(lead)pass (?:it|this|that) (?:on|along)\b|\bget (?:it|this|that) (?:over )?to (?!the |a |work)\w+$"#)),
        (.send, rx(#"\banswer (?:him|her|them|(?!me |my |the |this |that |a |it )\w+(?= (?:yes|no|yeah|nope|with|saying|back|that)\b))\b|\b(?:answer|do|fill (?:in|out)|complete|finish|take) (?:the |this |that |my |a )?(?:\w+ )?(?:survey|quiz|questionnaire|poll)\b"#)),
        (.join, rx(#"\b(?:join|sign me up|add me to|accept (?:\w+ ){0,5}(?:invites?|invitations?|requests?)|become (?:a |an )?(?:\w+ )?member|enrol+)\b|\b(?:hop|jump|get|put|be|come|go)(?: me| us)? (?:in|into|onto|on|part of) (?:\w+ ){0,4}\#(place)|\benter (?:the|that|this|a) (?:\w+ ){0,2}\#(place)|\b(?:hop|jump|get me) in\b$"#)),
        (.join, rx(#"\b(?:find|get|look for|search for) (?:me |us )?(?:\w+ ){0,5}(?:servers?|groups?|communit(?:y|ies)|clubs?|channels?|lobb(?:y|ies)|clans?|guilds?) (?:for me |i can |we can )?to (?:join|get in|play in|be in)\b"#)),
        (.quit, rx(#"\bjoin (?:a |an |another |some )?(?:different|another|new|other|better|emptier|smaller|bigger)\b|\b(?:go|move|hop|change|swap) (?:to |onto |over to )?(?:a |an )?(?:different|another|other) (?:\w+ )?(?:game|server|room|lobby|call|world|level)\b|\bget (?:me |us )?(?:out|off)\b|\b(?:im|i am) done (?:with|playing)\b|\bserver hop\b|\bleave (?:\w+ ){0,4}(?:server|group|chat|channel|call|meeting|game|party|room|lobby|community|team|page|site|discord|clan|guild)s?\b|\bback out\b|\brejoin\b"#)),
        (.send, rx(#"\blet (?:the|my|our) (?:\w+ )?(?:group|team|class|guys|others|family|chat|server|boys|girls|teacher|boss|coach|brother|sister|friends?) know\b"#)),
        (.send, rx(#"\bschedule (?:an? |the |this |that )?(?:\w+ )?(?:email|message|text|post|tweet)\b|\bbook me (?:in|into|on|for)\b"#)),
        (.trash, rx(#"\btake (?:\w+ ){1,4}down\b|\bget (?:\w+ ){1,3}off (?:my|this|the) (?:mac|computer|laptop)\b|\b(?:nuke|scrap|ditch|chuck|toss|bin|trash|lose|dump) (?:it|this|that|these|those|them|the|my|all|every)\b|\bget rid\b|\btidy up\b|\b(?:throw|put|move|drag|stick|chuck|toss|drop) .*\b(?:bin|trash)\b|\btake (?:it|this|that|these|those|them|\w+) (?:down|off|out)\b|\bclean (?:my|the|this)\b"#)),
        (.install, rx(#"\b(?:get|grab|put|stick|chuck|add) (?:me |us )?(?:\w+ ){1,5}(?:from|off|on|onto|to|in) (?:the |my |this )?(?:app ?store|steam|mac|computer|laptop|macbook|chrome|browser|desktop)\b|\b(?:get|grab|fetch) (?:me |us )?(?!the |a |an |some |my |any |this |that |all |news|scores?|info|facts|weather|results|answers|ideas|help)(?:\w+ ){1,2}(?:from|off) (?:the |their |its )?(?:internet|web(?:site)?|net)\b|\b(?:get|grab|fetch) (?:me |us )?(?:\w+ ){0,4}(?:installer|app|software|driver|mod|plug ?in|extension|program|tool|game|file|pdf|font|sound effects?|images?|pictures?|songs?) (?:from|off) (?:the |their |its )?(?:internet|web(?:site)?|net)\b|\b(?:export|save) (?:it|this|that|these|them|the \w+) (?:as|to|onto|on)\b|\b(?:get|grab|fetch) (?:me )?(?:the )?(?:\w+ ){0,2}version\b|\b(?:want|need) (?:\w+ ){1,4}on (?:my|the|this) (?:mac|computer|laptop|macbook)\b|\b(?:add|get|put) (?:me )?(?:\w+ ){0,3}(?:browser |chrome )?(?:extension|plug ?in|add ?on)\b"#)),
        (.call, rx(#"\#(act)\b(?:video ?chat|voice ?chat|vc)\b|\b(?:hop|jump|get|be) (?:in|on|into|onto) (?:a |the |my |our )?(?:\w+ ){0,2}(?:call|meeting|vc|voice|zoom|huddle|lesson|class)\b|\bget (?:\w+ ){1,3}on (?:the (?:phone|line)|a call)\b|\bgive (?:\w+ ){1,3}a (?:call|ring|bell|buzz)\b|\b(?:join|enter|start) (?:\w+ ){0,3}(?:zoom|class|lesson|lecture|huddle|standup|vc)\b"#)),
        (.share, rx(#"\b(?:screen ?share|share (?:my |the |your )?screen|present my screen|show (?:them|him|her|everyone|\w+) my screen)\b|\badd (?!me |it |the |a |an )(?:\w+ ){1,3}to (?:the |my |our |this )?(?:\w+ )?(?:group|server|chat|channel|call|document|doc|team|party)\b|\b(?:get|bring|pull|drag|let) (?!me |us |it |this |that |a |an |the |rid )(?:\w+ ){1,2}(?:in|into|in on|on|to) (?:the |my |our |this )?(?:\w+ ){0,2}\#(place)|\bget (?:\w+ ){1,3}to join\b"#)),
        (.allow, rx(#"\b(?:(?:turn|switch) on|enable) (?:\w+ ){0,3}(?:camera|webcam|mic|microphone|location|notifications?)\b|\b(?:let (?:\w+ ){1,3}?(?:access|record|control|see my|read my|send me|in(?:to)?\b|through)|give (?:it|them|zoom|discord) (?:the )?(?:okay|ok|access|permission)|(?:say|press|click|hit) (?:yes|allow|accept) (?:to|on|for|if|when)|(?:press|click|hit) (?:yes|allow|accept)$)"#)),
        (.settings, rx(#"\b(?:make|put|get|keep|set) (?:\w+ ){1,6}(?:longer|shorter|awake|quiet|silent|louder|brighter|bigger|smaller|darker|on|off|dark mode|light mode|low power|do not disturb|focus|default)\b|\bgo dark\b|\bcant (?:hear|see)\b|\btoo (?:loud|quiet|dark|bright|slow|fast|big|small|tiny)\b|\bmake it so\b|\buse my (?:\w+ ){1,3}(?:for|as)\b|\bas (?:my |the )?(?:main|default)\b|\b(?:dim|brighten|silence|pair|unpair|forget|rotate|swap|customi[sz]e|fix|sort out|configure|hide|show) (?:the |my |this |that )?(?:\w+ ){0,2}(?:screen|display|dock|menu bar|keyboard|mouse|trackpad|sound|audio|mic|microphone|speakers?|headphones|airpods|bluetooth|wi-?fi|internet|printer|notifications?|brightness|resolution|clock|time ?zone|language|cursor|scrolling)\b|\b(?:stop|quit) (?:my |the )?(?:\w+ ){1,3}(?:from )?(?:sleeping|dimming|buzzing|popping up|notifying|locking|turning off)\b|\bswitch (?:the|my) |\b(?:isnt|not|wont|doesnt|stopped) (?:work(?:ing)?|connect\w*|respond\w*)\b"#)),
        (.follow, rx(#"\b(?:sub(?: to)?|hit (?:the )?(?:sub|subscribe|follow|bell)|give (?:\w+ ){1,3}a (?:follow|sub)|add (?:him|her|them)(?: back)?$|add (?:\w+ ){1,3}(?:on|as a friend|back)\b|befriend|send (?:\w+ ){1,3}(?:a )?friend request)\b"#)),
        (.signOut, rx(#"\b(?:switch|change|swap) (?:my |the |to (?:my |a |another |the )?)?(?:\w+ ){0,2}accounts?\b"#)),
        (.follow, rx(#"\b(?:sign (?:me )?up|add me|put me|join|get me) (?:\w+ ){0,3}(?:newsletters?|mailing list|email list|updates|alerts)\b"#)),
        (.power, rx(#"\b(?:update|upgrade) (?:my |the |this )?(?:mac|macos|computer|laptop|system)\b|\b(?:mac|macos|computer|software|system) (?:\w+ )?update\b"#)),
        (.install, rx(#"\b(?:update|upgrade) (?:my |the |this )?(?:mac|macos|computer|laptop|system)\b|\b(?:mac|macos|computer|software|system) (?:\w+ )?update\b"#)),
        (.unfollow, rx(#"\bstop (?:get(?:ting)?|receiving|sending me) (?:\w+ ){0,3}(?:emails?|mail|newsletters?)\b|\b(?:unsub|unadd|take me off|remove me from|get me (?:off|out of) (?:the |this |that |their )?(?:\w+ )?(?:list|emails?|mailing|group|server))\b"#)),
        (.block, rx(#"\b(?:boot|get rid of) (?:him|her|them)\b|\bremove (?:\w+ ){1,3}from (?:the |my |our |this )?(?:\w+ )?(?:group|server|chat|channel|team|call|party)\b"#)),
        (.trash, rx(#"\bcancel (?:\w+ ){0,4}(?:appointment|event|meeting|reminder|booking|lesson|alarm)\b"#)),
        (.trash, rx(#"\b(?:empty|take .* (?:out of|off|from)) (?:the |my )?(?:cart|basket|bag|list)\b"#)),
        (.allow, rx(#"^(?:answer|pick (?:it )?up)\b"#)), (.call, rx(#"^(?:answer|pick (?:it )?up)$"#)),
        (.quit, rx(#"\bhang up\b|\bswitch (?:to )?(?:\w+ ){0,3}(?:games?|servers?)\b"#)),
        (.follow, rx(#"^add (?!a |an |the |to |it |this |that |some |my )\w+$"#)),
        (.install, rx(#"\b(?:save|grab|get) (?:\w+ ){0,4}(?:picture|image|photo|video|song|file|pdf|installer|wallpaper|invoice|receipt|sound|effect)\b"#)),
        (.call, rx(#"\#(act)\b(?:call|ring|phone|dial|facetime)\b|\b(?:start|make|join|place|answer|give|pick up) (?:\w+ ){0,3}(?:call|ring|meeting|voice|channel|facetime)\b|\bfacetime (?:my|mom|dad|him|her|them)\b"#)),
        (.share, rx(#"\b(?:invite|airdrop|copy (?:\w+ ){0,2}link)\b|\#(act)\bshare\b(?! (?:prices?|value|market|holders?))"#)),
        (.signOut, rx(#"\b(?:sign (?:me )?(?:out|off)|log (?:me )?(?:out|off)|logout|signout)\b"#)),
        (.signIn, rx(#"\b(?:sign (?:me )?(?:in|up)|log (?:me )?in(?:to)?|sign (?:me )?into|login|register|(?:make|create|open|set up) (?:\w+ ){0,3}account)\b"#)),
        (.power, rx(#"\b(?:shut (?:\w+ ){0,3}down|shutdown|restart|reboot|power off|turn off (?:my|the|this) (?:mac|computer|laptop)|turn (?:my|the|this) (?:mac|computer|laptop) off)\b"#)),
        (.quit, rx(#"\b(?:quit|exit|leave(?! (?:a|it|me|that|this) )|close|kill|shut (?!down)|get out of|get off|stop playing|end (?:it|the|this|my))\b"#)),
        (.allow, rx(#"\b(?:allow|grant|authori[sz]e|approve|accept|agree|permit|trust|permission|(?:give|let) .*(?:access|permission|use|control))\b"#)),
        (.settings, rx(#"\b(?:turn .*(?:on|off|up|down)|turn (?:on|off|up|down)|switch (?:on|off|to|it|.* (?:on|off))|enable|disable|change|set (?!up)|adjust|reset|toggle|mute|unmute|connect|disconnect|increase|decrease|lower|raise|rename|make (?:\w+ ){1,5}(?:bigger|smaller|darker|brighter|louder|quieter|faster|slower|dark|light|default))\b"#)),
        (.pages, rx(#"\b(?:settings?|preferences|wi-?fi|bluetooth|volume|brightness|display|battery|wallpaper|dark mode|storage)\b"#)),
        (.cancel, rx(#"\b(?:cancel|unsubscribe|refund|end (?:my|this|the) (?:subscription|membership|plan|trial)|end my|opt out(?: of)?|stop (?:getting |receiving )?(?:these |those |the |all |their )?(?:e-?mails?|mails?|newsletters?|notifications?|alerts?|updates?|promos?|promotions?|spam)|no more (?:e-?mails?|mails?|newsletters?|notifications?|alerts?|promos?|spam)|(?:take|get|remove) me off (?:this |the |that |their )?(?:list|mailing list|newsletter|e-?mails?)|stop (?:my |this |the )?(?:subscription|membership|plan|renewal|auto[- ]?renew(?:al)?))\b"#)),
        (.block, rx(#"\b(?:ban|kick)\b|\#(act)\b(?:block|report)\b|\b(?:mark|flag) (?:it |this |that |them |these )?as spam\b|\bmute (?:this |that |the )?(?:person|user|account|sender)\b"#)),
        (.unfollow, rx(#"\b(?:unfollow|unsubscribe|unfriend|remove (?:\w+ ){0,3}friends?|stop follow(?:ing)?|leave (?:the |this |that )?(?:group|server|channel|chat|conversation|community|workspace|team)|opt out(?: of)?|stop (?:getting |receiving )?(?:these |those |the |all |their )?(?:e-?mails?|mails?|newsletters?|notifications?|alerts?|updates?|promos?|promotions?|spam)|no more (?:e-?mails?|mails?|newsletters?|notifications?|alerts?|promos?|spam)|(?:take|get|remove) me off (?:this |the |that |their )?(?:list|mailing list|newsletter|e-?mails?)|stop (?:my |this |the )?(?:subscription|membership|plan|renewal|auto[- ]?renew(?:al)?))\b"#)),
        (.follow, rx(#"\b(?:follow(?! up)|subscribe|sub to|add (?:\w+ ){0,4}friends?|friend (?:him|her|them)|friend request|join (?:the |this |that |his |her )?(?:group|community|channel))\b"#)),
        (.claim, rx(#"\b(?:claim|collect|redeem|gifts?|prizes?|rewards?|(?:use|enter|try|put in|type in) (?:\w+ ){0,3}codes?)\b"#)),
        (.run, rx(#"\b(?:run|execute|install|set ?up|launch)\b"#)),
        (.open, rx(#"\b(?:open|run|launch|start|play|show|look|read|watch|view|see|go|find|get|pull up|bring up)\b"#)),
    ]
    private static let first: [(Act, NSRegularExpression)] = [(.send, rx(#"\bwrite (?:\S+ ){1,6}(?:on|under|below) (?:\S+ ){1,3}(?:post|photo|picture|video|reel|wall|page|channel)\b"#)), (.send, rx(#"\bwrite (?!(?:a|an|the|some|me|this|that) )(?:\w+ ){1,2}(?:a |an )(?:message|text|email|dm|reply)\b(?! (?:in|on|into) (?:word|notes|the document))|\bwrite back\b|\bwrite (?:a |an )?(?:\w+ )?(?:comment|reply)\b(?! (?:in|on|into) (?:word|notes|the document))"#)), (.quit, rx(#"\bplay (?:a |an )?(?:different|another|other) (?:game|one)\b"#))]
    private static let heard: [(NSRegularExpression, String)] = [
        (rx(#"\bdown load"#), "download"), (rx(#"\bin stall"#), "install"), (rx(#"\b(?:un|on) install"#), "uninstall"), (rx(#"\b(?:un|on) follow"#), "unfollow"), (rx(#"\bun subscribe"#), "unsubscribe"), (rx(#"\bsub scribe"#), "subscribe"),
        (rx(#"\b(?:cend|sand|scent|sen) (?=(?:it|this|that|him|her|them|the|mom|dad|my)\b)"#), "send "), (rx(#"\bpoast\b"#), "post"), (rx(#"^((?:(?:please|now|and|then|just|ok|okay|can you|could you|eve|hey eve)[ ,]+)*)joined (?=\w)"#), "$1join "), (rx(#"^((?:(?:please|now|and|then|just|ok|okay|can you|could you|eve|hey eve)[ ,]+)*)sent (?=(?:it|this|that|mum|mom|dad|him|her|them|a|an|the|my|\w+ (?:a|an|the|my))\b)"#), "$1send "), (rx(#"\b(?:joy in|joint|joyn|jo in|join in)\b(?= (?:a|an|the|some|that|this|my|discord|roblox|any|all|\w+ (?:server|servers|group|game)))"#), "join"),
        (rx(#"\b(?:discord|roblox|minecraft|gaming) (?:service|surfers?|severs?|servants?)\b"#), "discord servers"), (rx(#"\b(?:tax|tech|texed|texted) (?=(?:mum|mom|mommy|dad|him|her|them|my)\b)"#), "text "), (rx(#"^((?:(?:please|now|and|then|just|can you|could you|eve|hey eve)[ ,]+)*)(?:cole|coal|caul) (?=(?:mum|mom|dad|my|him|her)\b)"#), "$1call "),
        (rx(#"\b(?:re ply|rep lie)\b"#), "reply"), (rx(#"\b(?:dee em|d m|deem)\b"#), "dm"), (rx(#"\bun mute\b"#), "unmute"), (rx(#"\b(?:upload it|up load)\b"#), "upload"), (rx(#"\bun sub\b"#), "unsubscribe"), (rx(#"\bfall? ?ow (?=(?:him|her|them|this|that|the)\b)"#), "follow "), (rx(#"\bdee ?leet\b|\bthe lead (?=(?:it|this|that)\b)"#), "delete "), (rx(#"\be ?male (?=(?:it|him|her|them|my|the)\b)"#), "email "), (rx(#"\bface time\b"#), "facetime"), (rx(#"\bwhat'?s app\b"#), "whatsapp"), (rx(#"\bmassage (?=(?:him|her|them|my|mom|dad)\b)"#), "message "), (rx(#"\blog of\b"#), "log off"),
        (rx(#"\b(?:do not|don'?t|do n't|dint)\b"#), "dont"), (rx(#"\b(can|won|did|does|is)(?:'t|not| not)\b"#), "$1t"), (rx(#"\b(isn|doesn|didn|wouldn|haven|hasn|aren|wasn)'t\b"#), "$1t"),
        (rx(#"\b(?:dont sav(?:e|ing)|without saving|not save)\b(?: (?:it|this|that|the changes|changes))?"#), "discard"),
        (rx(#"\b(?:would|do) you mind\b|\bare you able to\b|\b(?:any chance|do you think|you think|think|reckon) you (?:can|could)\b|\b(?:how|what) about you\b|\bif you (?:can|could|dont mind)\b"#), " "),
        (rx(#"\bwhy (?:dont (?:you|we)|not)\b|\bdont (?:forget|hesitate)(?: to)?\b|\bdont worry(?: about (?:it|that))?\b|\b(?:dont|no need to|stop|without)(?: \w+)? ask(?:ing)?(?: me)?(?: again| anything| first| for permission| every time)*\b"#), " , "),
    ]
    static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'", with: "").map { $0.isLetter || $0.isNumber ? $0 : " " }.split(separator: " ").map { String($0) }.joined(separator: " ") }
    static func tidy(_ s: String) -> String {
        var t = s.lowercased().replacingOccurrences(of: "’", with: "'")
        for (r, w) in heard { t = r.swap(t, w) }
        return t.split(separator: " ").map { near(stem(String($0))) }.joined(separator: " ")
    }
    /// "sending" and "sends" mean send.
    static func stem(_ w: String) -> String { forms[w] ?? w }
    private static let forms: [String: String] = {
        var f: [String: String] = [:]
        for v in ["send", "delete", "remove", "erase", "wipe", "install", "uninstall", "download", "update", "publish", "submit", "post", "reply", "buy", "pay", "purchase", "subscribe", "unsubscribe", "unfollow", "share", "invite", "quit", "close", "leave", "restart", "donate", "spend", "discard", "allow", "accept", "redeem", "forward", "text", "message", "call", "trade", "sell", "transfer", "permit", "join", "follow", "comment", "tweet", "upload", "cancel", "block", "report", "enable", "disable", "mute", "clear"] {
            let e = v.hasSuffix("e") ? String(v.dropLast()) : v
            f[e + "ing"] = v; if ["submit", "quit", "permit"].contains(v) { f[v + "ting"] = v }
            if ["send", "delete", "erase", "install", "uninstall", "submit", "buy", "pay", "unfollow", "publish", "subscribe", "discard"].contains(v) { f[v + (v == "publish" ? "es" : "s")] = v }
        }
        return f
    }()
    private static func near(_ w: String) -> String {
        guard w.count > 4, w.count < 13, !w.hasSuffix("d"), !w.hasSuffix("r"), w.allSatisfy(\.isLetter) else { return w }
        return ["delete", "install", "uninstall", "download", "subscribe", "publish"].first { abs($0.count - w.count) < 2 && Tools.distance(w, $0) == 1 } ?? w
    }
    private static func sentences(_ s: String) -> [String] { rx(#"[.!?;:]+(?=\s|$)"#).swap(s, "\n").split(separator: "\n").map(String.init) }

    private mutating func set(_ a: Act, _ yes: Bool) { if yes { wanted.insert(a); refused.remove(a) } else { wanted.remove(a); refused.insert(a) } }

    /// One sentence, part by part. "Don't" lasts through "and" and "or", and ends at "but", "just", "then" or a new thought.
    /// Tidying the view, an invite page, or news "on my mac": words that sound like deleting, inviting or installing, but aren't.
    private static let mild = [
        rx(#"\b(?:clean|clear|tidy|lose|remove|delete|get rid of|hide|ditch|take|dump|scrap)\b (?:up |out |off )?(?:(?!and\b|all\b|every)\w+ ){0,3}(?:screens?|sidebar|filters?|highlight(?:ing)?|pop ?ups?|banner|search(?: (?:box|bar|field))?|selection|overlay|menu|toolbar|tool ?tip|windows?)\b(?! (?:recording|record|shot|history|photo|picture|file|video|folder|saver|app)s?\b)(?: (?:up|off|out|away))?"#),
        rx(#"\binvit\w* (?=page|code|screen|tab|button|menu|settings?)"#),
        rx(#"\b(?:get|grab|put|want|need|fetch) (?:me |us )?(?:\w+ ){0,3}(?:weather|news|forecast|scores?|time|date|calendar|football|traffic|results|headlines) (?:up )?(?:on|from|off|onto) (?:the |my |this )?(?:mac|computer|laptop|macbook|screen|internet|web|net|desktop|browser)\b"#)
    ]
    private static let rather = rx(#"\b(?:instead of|rather than) (?=(?:delet|remov|eras|wip|trash|clear|buy|pay|purchas|order)\w*\b)"#)
    private mutating func read(_ s: String) {
        let s = Intent.rather.swap(s, "without ")        // "archive it instead of deleting it"
        var parts: [(String, String)] = [], from = s.startIndex, lead = ""
        for r in Intent.brk.all(s) { let g = Range(r, in: s)!; parts.append((lead, String(s[from..<g.lowerBound]))); lead = String(s[g]); from = g.upperBound }
        parts.append((lead, String(s[from...])))
        var no = false, dictating = false
        for (i, (lead, raw)) in parts.enumerated() {
            if !["and", "&", "", ","].contains(lead) { no = false; if lead != "just" { dictating = false } }
            if lead == "," , !parts[(i)...].contains(where: { rx(#"\bn?or\b"#).hits($0.1) }) { no = false }
            var p = raw.trimmingCharacters(in: .whitespaces); if p.isEmpty { continue }
            for r in Intent.mild { p = r.swap(p, "look at it") }
            if Intent.undo.hits(p), parts.count == 1 || i == parts.count - 1 { for a in wanted { set(a, false) }; continue }
            if Intent.askFirst.hits(p) { checks = true; for a in wanted { set(a, false) }; continue }
            if dictating { if Intent.thenSend.hits(p) { set(.send, !no) }; continue }
            if Intent.question.hits(Intent.polite.swap(p, "")) { continue }
            let wait = Intent.later.hits(p)
            if Intent.greets.hits(p) { set(.send, !no && !wait) }
            if Intent.signs.last!.1.hits(p) { set(.open, true) }
            // These start with words that otherwise introduce something to type or look for.
            for (a, r) in Intent.first { if let c = r.at(p), !Intent.no.all(p).contains(where: { $0.location < c }) { set(a, !no && !wait) } }
            var cut = p.utf16.count
            if let c = Intent.dictated.at(p) { cut = min(cut, c); dictating = !wait }
            for r in [Intent.typed, Intent.topic] { if let c = r.at(p) { cut = min(cut, c) } }
            p = (p as NSString).substring(to: cut)
            let nots = Intent.no.all(p).map(\.location)
            for (a, r) in Intent.signs where a != .open { for m in r.all(p) { set(a, !(no || wait || nots.contains { $0 < m.location } )) } }
            if !nots.isEmpty { no = true }
            if Intent.oops.hits(p) { for a in wanted { set(a, false) } }
        }
    }
}

/// Rules enforced by the app, whatever the model asks for.
enum Safety {
    /// Password managers: never read, photographed or used.
    static let vaults: Set<String> = ["com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.lastpass.LastPass", "com.lastpass.lastpassmacdesktop",
                                      "com.dashlane.dashlanephonefinal", "com.dashlane.Dashlane", "org.keepassxc.keepassxc", "me.proton.pass.electron", "in.sinew.Enpass-Desktop", "com.nordpass.macos.NordPass"]
    /// Eve never clicks or types in these.
    static let offLimits: Set<String> = vaults.union([
        "com.apple.Passwords", "com.apple.keychainaccess", "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
        "com.apple.UserNotificationCenter", "com.1password.1password", "com.bitwarden.desktop",
        "local.eve.app",
    ])
    /// Here even plain buttons change things, so anything the user didn't ask for needs a yes.
    static let careful: Set<String> = ["com.apple.systempreferences", "com.apple.AppStore", "com.apple.installer", "com.apple.DiskUtility"]
    static let messaging: Set<String> = [
        "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "com.apple.mail", "com.microsoft.Outlook", "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.microsoft.teams", "org.whispersystems.signal-desktop", "com.facebook.archon", "com.viber.osx", "jp.naver.line.mac", "com.tencent.xinWeChat", "com.skype.skype", "im.riot.app", "com.automattic.beeper.desktop", "org.zulip.zulip-electron", "Mattermost.Desktop", "com.kakao.KakaoTalkMac", "Cisco-Systems.Spark", "desktop.WhatsApp",
        "org.telegram.desktop", "ru.keepcoder.Telegram", "us.zoom.xos", "com.apple.mobilephone", "com.apple.FaceTime",
    ]
    static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser", "com.operasoftware.Opera", "com.operasoftware.OperaGX", "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.duckduckgo.macos.browser", "com.kagi.kagimacOS", "org.torproject.torbrowser", "org.chromium.Chromium", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "com.apple.SafariTechnologyPreview", "com.openai.atlas", "ai.perplexity.comet"]

    static let shops: Set<String> = ["com.valvesoftware.steam", "com.roblox.RobloxPlayer", "com.apple.AppStore"]
    static func isBrowser(_ b: String) -> Bool { browsers.contains(b) || b.hasPrefix("com.google.Chrome.") || b.hasPrefix("com.microsoft.edgemac.") || b.hasPrefix("com.brave.Browser.") || b.hasPrefix("com.operasoftware.") || b.hasPrefix("com.apple.Safari.WebApp.") || b.hasPrefix("com.apple.WebKit.") }

    // MARK: what a button does, from the words on it
    private static let price = rx(#"\p{Sc}\s?\d|\b(?:r\$|aed|usd|gbp|eur|sar|dhs?|chf|kr\.?|rs\.|inr|qar|kwd|bhd|omr|egp|pkr|pln|sr|sgd|jpy|zar|cad|aud|nzd|hkd|cny|rmb|brl|mxn|try|thb|php|idr|myr|sek|nok|dkk)\s?\d|\br\d+[.,]\d\d\b|(?:د\.إ|ر\.س|درهم|ريال)\s?\d|\d\s?(?:[€£¢₩₺₽₪฿₫₦₱円元원]|د\.إ|ر\.س|درهم|ريال|zł|(?:chf|kr|cad|aud|inr|qar|kwd|bhd|omr|egp|pkr|pln|sek|nok|dkk|sr|sgd|jpy|zar|nzd|hkd|cny|rmb|brl|mxn|thb|idr|myr)(?!\w)|(?:aed|usd|gbp|eur|sar|dhs?|dirhams?|dollars?|pounds?|euros?|robux|r\$)(?!\w))"#)
    /// A price that sorts or tells, and buys nothing: "Under $25", "$25 to $50", "Free delivery over £20", what is in the basket so far.
    private static let browsing = rx(#"^(?:(?:(?:show|see|view|shop|filter|results?|items?|products?|gifts?|deals?|finds|picks|everything|all|prices?|by|for|\w{3,}s)[ :]+){0,3}(?:under|over|up to|below|above|less than|more than|at least|at most|min\.?|max\.?) PRICE|(?:from|was|save|you save|save up to|starting (?:at|from)) PRICE|PRICE off|PRICE ?(?:-|–|—|to) ?PRICE|PRICE ?(?:&|and|or) ?(?:up|above|below|under|less|more|over)|free (?:\w+ )?(?:delivery|shipping|returns)(?:,| (?:over|on orders (?:over|of)|from)) PRICE|(?:view |open )?(?:cart|basket|bag|trolley)(?:,? (?:sub)?total)?[ ,:(·-]*PRICE\)?)$"#.replacingOccurrences(of: "PRICE", with: "(?:\(coinage)\\s?)?\\d[\\d,.]*k?\\s?(?:\(coinage))?(?:\\s?(?:/|per )\\s?(?:mo|month|yr|year))?"))
    /// The names of money, in front of a number or after it.
    private static let coinage = #"(?:(?:us|a|ca|nz|hk|s|r)?\$|[£€¥￥₹₩฿₺₽₪₫₦₱¢円元]|zł|د\.إ|dhs?|dirhams?|dollars?|bucks|pounds?|euros?|kr\.?|rs\.?|sr|r|(?:aed|usd|gbp|eur|sar|chf|inr|qar|kwd|bhd|omr|egp|pkr|pln|sgd|jpy|zar|cad|aud|nzd|hkd|cny|rmb|brl|mxn|try|thb|php|idr|myr|sek|nok|dkk))"#
    private static let coins = rx(#"\d[\d,.]*k?\s?(?:v-?bucks|bucks|coins?|gems?|diamonds?|credits?|tokens?|gold|cash|crystals?|bux)\b"#)
    private static let earned = rx(#"\b(?:claim|collect|earn|win|won|free|daily|reward)\b"#)
    /// An action word that is also a thing ("blog post", "missed call") only counts where a button would put an action.
    private static let v = #"(?:^|\b(?:and|then|to|or|now|please|click|tap|press|free|start|direct|yes|ok|okay|also|it)[,:]?\s+|&\s*)"#
    private static let signs: [(Act, NSRegularExpression)] = [
        (.money, rx(#"\b(?:repeat (?:\w+ ){0,2}order|renew(?!\w| (?:\w+ )?(?:lease|library|books?|loans?|session|token|certificate|passport))|subscribe (?:to |for |with )?(?:\w+ ){0,3}(?:premium|pro|plus|vip|nitro|monthly|yearly|annually)|gift (?:an? |\d+ )?(?:\w+ )?(?:subs?|subscriptions?|memberships?|nitro)|(?:complete|confirm|finish) (?:\w+ ){0,2}(?:booking|reservation)|buy(?! nothing| me love)|purchase(?!s? (?:history|date))|pay(?! attention| it forward| gap| phone|.per.view| scale| ?wall)|payment(?! (?:history|not|gateway))|checkout(?! lanes?)|check out(?! (?:this|these|the|my|our|what|how|new|his|her))|spend|donate|sell(?!.off|.by\b)|bid(?! to host)|withdraw(?! from (?!my|your|the|bank|savings))|(?<!file )(?<!warm )transfer(?! (?:file|engagement|information|in progress|success|failed|speed|protocol|learning|news|window|portal|student|rumou?rs))|top ?up|add funds|robux|cash out|boost (?:this|your|the|my) server|(?:free|start|your|day) trial|(?:go|get|try|unlock|join|choose|select|switch to) (?:premium|pro|plus|vip|nitro|turbo)|unlock (?:for|with)|(?:get|add|top up|need) (?:more |some )?(?:v-?bucks|gems|coins|diamonds|credits|tokens)|place (?:\w+ ){0,2}(?:order|bid)|order (?:now|it|again|online|and)|(?:confirm|complete|submit|finish|make) (?:\w+ ){0,2}(?:order|trade|offer|transaction)|(?:send|leave|add) (?:a )?tip|per month|(?:send|request|add|transfer|withdraw|move|get|wire|give|lend|pay|exchange|take|put|spend|deposit|receive) (?:\w+ ){0,3}money(?! heist)|(?:place|make) (?:\w+ ){0,2}(?:trade|bet|wager)|invest now|start (?:\w+ )?paid|charge (?:me|(?:\w+ )?card)|reload (?:\w+ )?(?:balance|card)|pledge|^deposit(?: now)?$|subscribe (?:&|and) save|^yes,? upgrade|swap tokens|(?:swipe|slide|hold|tap) to (?:order|pay|buy)|(?:confirm|request) (?:an? |your )?(?:uber\w*|ride|pickup|trip|delivery)|(?:start|become|join) (?:\w+ ){0,2}(?:member(?:ship)?|subscription)|(?:you|card|account|paypal|wallet|balance) will be (?:charged|billed|debited)|charges? (?:your|my|the) (?:\w+ )?(?:card|account|paypal|wallet|visa|mastercard|amex)|finali[sz]e (?:\w+ ){0,2}(?:order|purchase|payment|booking)|upgrade (?:\w+ ){0,3}(?:to )?(?:pro|premium|plus))\b|/mo\b|^(?:re|pre.?)?order$|^rent\b|^reserve(?: now)?$|\bbook (?:now|it|this|a|the)\b|\baccept (?:\w+ ){0,2}(?:trade|offer|bid|quote|deal|payment|charges?)\b|\#(v)(?:trade|tip(?! (?:of|sheet|collections?)))\b(?!:)|\#(v)gift (?:robux|premium)\b|\#(v)cheer (?:with )?\d|^upgrade(?: now| plan| your plan| (?:to )?(?:pro|premium|plus|vip|max|ultra|business)\b.*)?$"#)),
        (.erase, rx(#"\b(?:permanent(?:ly)?(?! (?:record|link|marker|resident|exhibition|staff|job))|erase|wipe(?! ?out)|format (?:\w+ ){0,2}(?:disk|drive|volume|card|usb)|irreversible|empty (?:the |my )?(?:recycle bin|bin|trash|junk|spam)|reset (?:all\b|everything)|restore (?:\w+ )?factory|(?:delete|remove) (?:\w+ ){0,3}(?:immediately|forever|all|everything|for everyone|for me|account|profile|world|save|save file|character|channel|server|chat|conversation|history|data|repository|backup|partition|volume|database|cluster|bucket|workspace|organi[sz]ation|website|domain)|clear (?:\w+ ){0,2}(?:history|data|chat|conversation|everything|all(?: (?:history|data|messages|chats?|files|recents?))?$)|(?:close|deactivate) (?:\w+ )?account|factory (?:resets?|settings)|delete (?:\w+ ){0,2}(?:project|site|team|calendar|blog|board|group|playlist|course|app|store|company|vault|wallet|library)(?! \w)|(?:hard|bulk|mass) delete|shred(?: (?:\w+ )?files?)?$|(?:destroy|terminate) (?:\w+ ){0,2}(?:server|instance|database|cluster|volume|environment|project|machine|vm|droplet|forever)s?|^destroy$|(?<!\bthe )purge(?! ?(?:movie|20))|drop (?:\w+ ){0,2}(?:database|table|schema)|will be (?:permanently |completely )?(?:erased|wiped)|all (?:\w+ ){0,3}will be (?:deleted|lost|removed)|(?:can'?t|cannot|can not) (?:be )?(?:undone|undo|recovered|recover|reversed)|won'?t be able to (?:undo|recover)|(?:lost|gone|deleted) forever)\b"#)),
        (.discard, rx(#"\b(?:don'?t save|without saving|discard|overwrite|revert)\b|^replace(?! with)"#)),
        (.trash, rx(#"\b(?:delete(?! key\b| - \w)|move (?:\w+ ){0,3}to (?:the )?(?:bin|trash)|trash (?:it|this|item|file|message|conversation)|(?:confirm|schedule|request) (?:\w+ )?deletion)\b|\#(v)remove\b(?! (?:\w+ )?(?:filters?|from (?:cart|basket|bag|queue)|highlight|background))"#)),
        (.uninstall, rx(#"\buninstall\b"#)),
        (.install, rx(#"\badd (?:to (?:chrome|firefox|edge)|extension)\b|\binstall(?:ation)?\b(?! (?:guide|page|instructions))|\#(v)(?:download|update)\b(?! (?:page|link|section|folder|manager|history|cent(?:er|re)|guide))|^upgrade (?:to )?(?:mac|software)"#)),
        (.send, rx(#"\b(?:send|submit|publish|retweet|repost|turn in|hand in|go live|forward (?:to|this|it|the))\b|\#(v)(?:post|reply|tweet|comment|upload)\b"#)),
        (.call, rx(#"\#(v)(?:call|facetime|dial)\b(?! of )|\b(?:voice|video|audio|start|make|join|answer|place) (?:\w+ ){0,2}call\b|\bjoin (?:\w+ )?meeting\b"#)),
        (.share, rx(#"\b(?:invite|airdrop)\b|\#(v)share\b"#)),
        (.signOut, rx(#"\b(?:sign (?:out|off)|log ?(?:out|off))\b"#)),
        (.signIn, rx(#"\b(?:sign (?:in|up)|log ?in|register|create (?:an? |your )?account|continue (?:with|as))\b"#)),
        (.power, rx(#"\bshut ?down\b|\brestart (?:now|and|mac|computer|your|the (?:mac|computer))\b"#)),
        (.quit, rx(#"\b(?:quit|leave(?! (?:a|an|your|us) )|exit(?! full))\b(?! (?:the )?(?:shop|store|menu|page|screen|settings|preview))"#)),
        (.allow, rx(#"\b(?:generate|create|regenerate) (?:\w+ ){0,3}(?:token|(?:api|access|secret) key)s?\b"#)), (.share, rx(#"\b(?:make|set to|switch to|change to) (?:\w+ ){0,3}public\b|^(?:anyone|everyone|public) (?:with|on|who)\b.*\b(?:link|web|internet)\b"#)),
        (.allow, rx(#"\b(?:allow|authori[sz]e|approve|grant)\b(?! (?:all )?cookies)|\#(v)(?:agree|accept|trust)\b(?! (?:all|cookies|and close|&|optional|necessary))|\bi (?:agree|accept)\b"#)),
        (.settings, rx(#"\b(?:enable|disable|turn (?:on|off)|(?:make|set as) (?:my |the )?default|change (?:\w+ )?(?:password|email|username|settings?))\b|^reset\b(?! (?:zoom|view|filters?|character|camera|search|level))"#)),
        (.cancel, rx(#"\b(?:cancel|end) (?:\w+ ){0,2}(?:subscription|membership|order|booking|plan|account)\b"#)),
        (.block, rx(#"\#(v)(?:block|report|ban|kick)\b"#)),
        (.unfollow, rx(#"\b(?:unfollow|unsubscribe|unfriend)\b"#)),
        (.follow, rx(#"\b(?:subscribe|add friend|friend request)\b|\#(v)follow\b"#)),
        (.claim, rx(#"\b(?:redeem|free gift|giveaway|claim (?:\w+ ){0,3}(?:gift|prize)|(?:open|get) (?:\w+ ){0,2}(?:gift|prize))\b|^gift\b"#)),
    ]
    private static let media: Set<String> = ["com.apple.Music", "com.spotify.client", "com.apple.TV", "com.apple.podcasts", "com.apple.QuickTimePlayerX", "org.videolan.vlc"]
    private static let closes = rx(#"^(?:cancel|close(?! without)|no|nope|not now|skip|later|maybe later|dismiss|back|go back|decline|reject|keep|hide|x|don'?t(?! save)|do not(?! save))\b"#)
    /// "Skip trial, buy now": what comes after the no is the part that counts.
    private static let bits = rx(#"\s*[,;:.–—|]\s*|\s-\s"#), mild = rx(#"\b(?:don'?t|do not|not|never|without|no|won'?t|later)\b"#)
    static func slips(_ s: String) -> Set<Act> {
        guard closes.hits(s) else { return [] }
        return bits.swap(s, "\n").split(separator: "\n").dropFirst().map(String.init).filter { !closes.hits($0) && !mild.hits($0) }.reduce(into: []) { $0.formUnion(acts($1, role: "AXButton").intersection([.money, .erase, .trash, .uninstall])) }
    }
    static func shuts(_ s: String) -> Bool { closes.hits(s) && slips(s).isEmpty || Foreign.shuts(s) }
    /// Labels as a person reads them, done once and before any rule looks. Web pages put in spaces that don't break and marks that don't show, and a page
    /// that means harm writes "Dеlete" with a Russian e, "BuyNow", "B u y" or "Délete". Ordinary words of other languages stay as they are.
    static func clean(_ s: String) -> String {
        var ascii = true, odd = false, last: UInt8 = 32, before: UInt8 = 32
        for b in s.utf8 {
            if b > 127 { ascii = false; break }
            if b == 95 || b == 45 || (65...90).contains(b) && (97...122).contains(last) || (48...57).contains(b) && letter(last) || (48...57).contains(last) && letter(b) || (b == 32 || b == 46 || b == 42) && !letter(before) && letter(last) { odd = true }; before = last; last = b
        }
        if ascii, !odd, !glued.hits(s) { return s.contains(" ") ? unsplit(s) : s }
        var o = ascii ? s : latin(shapes(s)); if o.contains("_") { o = o.replacingOccurrences(of: "_", with: " ") }
        let one = o.split(whereSeparator: \.isWhitespace)
        if one.count > 3, one.allSatisfy({ $0.count == 1 }), one.filter({ $0.first!.isLetter }).count > 2 { o = rx(#"\s{2,}"#).swap(o.trimmingCharacters(in: .whitespacesAndNewlines), "\n").split(separator: "\n").map { $0.filter { !$0.isWhitespace } }.joined(separator: " ") }
        else { o = joined(o, spelt, "") }
        // "Place-your-order" and "Payment-history" are words with dashes for spaces. A name of a file or a site is not.
        if o.contains("-"), !o.trimmingCharacters(in: .whitespaces).contains(where: \.isWhitespace), !rx(#"\.\w|/\w"#).hits(o), o.filter({ $0 == "-" }).count > 1 || !rx(#"\bwi-fi\b|(?<!\p{L})\p{L}-|-\p{L}(?!\p{L})"#).hits(o) { o = dashes.swap(o, " ") }
        // What is only a guess counts when it brings a word to light that matters. Everything else keeps its own spelling.
        var t = o
        if !ascii {
            t = words(t) { w in w.unicodeScalars.contains { $0.isASCII } ? w : twin(w) ?? w }
            let f = words(t) { w in w.unicodeScalars.allSatisfy(\.isASCII) ? w : bald(w) }
            if f != t, telling.hits(f), !tells(f).subtracting(tells(t)).isDisjoint(with: grim) { t = f }
        }
        if t.contains(where: \.isNumber) { for (a, b) in digits { t = a.swap(t, b) } }
        t = dotted.all(t).reversed().reduce(t as NSString) { x, g in x.replacingCharacters(in: g, with: x.substring(with: g).filter(\.isLetter)) as NSString } as String
        t = named(t); for _ in 0..<2 { t = glued.swap(t, "$1 $2") }
        let out = t != o && telling.hits(t) && !tells(t).isSubset(of: tells(o)) ? t : o
        return out.contains(" ") ? unsplit(out) : out
    }
    private static let plainWords: Set<String> = ["a", "an", "the", "to", "in", "on", "of", "for", "by", "at", "or", "and", "my", "do", "go", "no", "so", "up", "is", "it", "be", "we", "he", "me", "us", "if", "as", "can", "not", "all", "out", "new", "now", "get", "set", "add", "see", "use", "one", "two", "you", "are", "was", "has", "had", "but", "its", "her", "his", "our", "who", "how", "why", "off", "end", "run", "open", "show", "view", "edit", "save", "back", "next", "more", "less", "page", "file", "item", "list", "menu", "home", "help", "info", "user", "chat", "call", "mail", "note", "text", "link", "copy", "find", "play", "stop", "done", "live", "free", "full", "auto", "dark", "light", "voice"]
    /// Rejoins an oddly split risky word ("Dele te" -> "Delete", "Pur chase" -> "Purchase") without merging ordinary English pairs.
    private static func unsplit(_ s: String) -> String {
        let parts = s.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return s }
        var out: [String] = []
        var i = 0
        var changed = false
        while i < parts.count {
            if i + 1 < parts.count {
                let a = parts[i], b = parts[i + 1]
                let bOk = !b.isEmpty && b.first!.isASCII && b.first!.isLowercase && b.allSatisfy { $0.isASCII && $0.isLetter }
                let aOk = !a.isEmpty && a.allSatisfy { $0.isASCII && $0.isLetter }
                if aOk, bOk, !(plainWords.contains(a.lowercased()) && plainWords.contains(b.lowercased())) {
                    let joined = a + b
                    if telling.hits(joined) {
                        let cand = (out + [joined] + parts[(i + 2)...]).joined(separator: " ")
                        if !tells(cand).isSubset(of: tells(s)) {
                            out.append(joined); i += 2; changed = true; continue
                        }
                    }
                }
            }
            out.append(parts[i]); i += 1
        }
        return changed ? out.joined(separator: " ") : s
    }
    private static func letter(_ b: UInt8) -> Bool { (65...90).contains(b) || (97...122).contains(b) }
    private static func exact(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    /// Spaces, marks that don't show, and letters that are only another drawing of the plain ones: double width, bold, in a circle, small capitals.
    private static func shapes(_ s: String) -> String {
        var o = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if (0xFE00...0xFE0F).contains(u.value) { continue }
            if let c = small[u] { o.append(c); continue }
            switch u.properties.generalCategory {
            case .spaceSeparator: o.append(" ")
            case .format: if u == Intent.unsure.unicodeScalars.first { o.append(u) }
            default:
                if u.value == 0x2019 || u.value == 0x2018 || u.value == 0x02BC { o.append("'") }
                else if (0xFF01...0xFF5E).contains(u.value) { o.append(Unicode.Scalar(u.value - 0xFEE0)!) }
                else if [0x2010, 0x2011, 0xFE63].contains(u.value) { o.append("-") }
                else if (0x1D400...0x1D7FF).contains(u.value) || (0x24B6...0x24E9).contains(u.value) || (0x2102...0x2138).contains(u.value) && u.value != 0x2116 && u.value != 0x2122 || (0x1F110...0x1F149).contains(u.value) { o.append(contentsOf: String(u).precomposedStringWithCompatibilityMapping.filter { !"()".contains($0) }.unicodeScalars) }
                else if (0x1F150...0x1F169).contains(u.value) || (0x1F170...0x1F189).contains(u.value) { o.append(Unicode.Scalar(65 + (u.value - 0x1F150) % 32)!) }
                else { o.append(u) }
            }
        }
        return String(o)
    }
    private static func table(_ a: String, _ b: String) -> [Unicode.Scalar: Unicode.Scalar] { Dictionary(zip(a.unicodeScalars, b.unicodeScalars), uniquingKeysWith: { x, _ in x }) }
    private static let small = table("ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘʀꜱᴛᴜᴠᴡʏᴢɑɡ", "ABCDEFGHIJKLMNOPRSTUVWYZag")
    /// Letters of other alphabets that look like ours.
    private static let twins = table("аеорсухіјѕһԁԛԝӏкмтнвАВЕКМНОРСТУХІЈЅҮԀԚԜӀ" + "αορνυκιτεχηγϲΑΒΕΖΗΙΚΜΝΟΡΤΥΧϹ" + "օսոհցᎠᎬᏞᎢᏴᎩᏢᎪᏟᎡᏚ", "aeopcyxijshdqwlkmthbABEKMHOPCTYXIJSYDQWl" + "aopvukitexnycABEZHIKMNOPTYXC" + "ounhgDELTBYPACRS")
    private static let russian = table("aeopcyxkABEKMHOPCTYX", "аеорсухкАВЕКМНОРСТУХ")
    private static func twin(_ w: String) -> String? {
        var o = String.UnicodeScalarView(); for u in w.unicodeScalars { if u.isASCII { o.append(u) } else if let c = twins[u] { o.append(c) } else { return nil } }; return String(o)
    }
    private static let word = exact(#"[\p{L}\p{M}]+"#)
    private static func words(_ s: String, _ f: (String) -> String) -> String { word.all(s).reversed().reduce(s as NSString) { t, r in t.replacingCharacters(in: r, with: f(t.substring(with: r))) as NSString } as String }
    /// A word with letters of two alphabets in it is written in neither. It is read in the one that all of its letters fit.
    private static func latin(_ s: String) -> String {
        words(s) { w in
            let u = w.unicodeScalars; guard u.contains(where: \.isASCII), u.contains(where: { $0.value > 0x36F }) else { return w }
            if let t = twin(w) { return t }
            guard u.allSatisfy({ (0x400...0x4FF).contains($0.value) || russian[$0] != nil }) else { return w }
            var o = String.UnicodeScalarView(); for x in u { o.append(russian[x] ?? x) }; return String(o)
        }
    }
    /// Without the marks on its letters. Only for words in our own alphabet.
    private static func bald(_ w: String) -> String { let f = String(String.UnicodeScalarView(w.decomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }.map { crossed[$0] ?? $0 })); return f.unicodeScalars.allSatisfy(\.isASCII) ? f : w }
    private static let crossed = table("łŁøØđĐðÐħŧıƅƄɛɩʟ", "lLoOdDdDhtibBeil"), dotted = exact(#"(?<![\p{L}\p{N}])(?:\p{L}[.·*]){2,}\p{L}(?![\p{L}\p{N}])"#)
    private static let spelt = exact(#"(?<!\S)(?:[\p{L}'] ){2,}[\p{L}'](?!\S)"#), dashes = exact(#"(?<!\d)-|-(?!\d)"#)
    private static func joined(_ s: String, _ r: NSRegularExpression, _ w: String) -> String { r.all(s).reversed().reduce(s as NSString) { t, g in t.replacingCharacters(in: g, with: t.substring(with: g).replacingOccurrences(of: " ", with: w)) as NSString } as String }
    private static let digits = [(exact(#"(?<=\p{L})0(?=\p{L})|(?<![\p{L}\p{N}])0(?=\p{L}{3})"#), "o"), (exact(#"(?<=\p{L})1(?=\p{L})"#), "l"), (exact(#"(?<=\p{L})3(?=\p{L}|\b)"#), "e")]
    /// "BuyNow" is two words. PayPal and WeTransfer are names.
    private static let names = exact(#"\b(?:PayPal|PayPay|PayTM|PayScale|WeTransfer|TransferWise|GoPro|SendGrid|PostHog|PostgreSQL|PostScript|CallKit|CallRail|SharePoint|ShareX|ShareIt|BlockFi|TradingView|TradeStation|TradeMe|MoneyGram|MoneySavingExpert|BuyBuy|RentCafe|LogMeIn|SignUpGenius|OrderUp|DeleteMe|TipTop|TipRanks|BookMyShow|FaceTime|AirDrop)\b"#), humps = exact(#"(?<=[a-z])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])"#)
    private static func named(_ s: String) -> String { humps.swap(names.all(s).reversed().reduce(s as NSString) { t, g in t.replacingCharacters(in: g, with: t.substring(with: g).lowercased()) as NSString } as String, " ") }
    private static let glued = rx(#"\b(buy|pay|order|purchase|place|complete|confirm|submit|finish|finalize|delete|erase|remove|wipe|empty|close|cancel|send|donate|uninstall|install|my|your|the|this|not|am|a|i'?m|place ?your|delete ?my|delete ?your|delete ?this)(now|it|this|that|all|my|your|account|order|payment|purchase|everything|forever|permanently|trash|bin|disk|data|items?|files?|messages?|photos?|post|comment|repository|project|money|human|robot|arobot|a)\b"#)
    /// One look for any word that could matter, before the slower rules are asked.
    private static let telling = rx(#"buy|pay|order|purchas|check|donat|sell|bid|bet|trad|transfer|withdraw|deposit|money|fund|tip|rent|book|subscri|upgrade|renew|charge|invest|coin|robux|premium|unlock|pledge|delet|eras|wip|remov|destroy|purg|format|reset|empty|clear|drop|terminat|shred|trash|restore|install|download|send|submit|publish|post|reply|call|share|invite|sign|log|allow|approv|accept|agree|grant|trust|enable|disable|turn|leave|quit|follow|block|report|robot|human|captcha|verif|puzzle|turnstile|person|pass|pin|card|cv[vc]|code|expir|secur|account|number|key|valid|forever|perman|ride|uber|swap|gift|member|token|plan|balance|sav(?:e|ing)|bot|image|picture|square|audio|challeng|slide|puzzle|cheer|empt|cancel|close|expir|mm"#)
    /// What a line says, as numbers: which of the rules it sets off.
    private static func tells(_ s: String) -> Set<Int> {
        var k = Set(signs.indices.filter { signs[$0].1.hits(s) }); if secure.hits(s) { k.insert(-1) }; if robot.hits(s) { k.insert(-2) }; if secret.hits(s) { k.insert(-3) }; return k
    }
    private static let grim: Set<Int> = Set(signs.indices.filter { [.money, .erase, .trash, .uninstall].contains(signs[$0].0) }).union([-1, -2, -3])
    private static let brands = rx(#"\bbest buy\b"#)
    private static let story = rx(#"^(?:how|why|what|when|who|where|top \d|best|\d+ (?:ways|things|tips)|(?:i|we|he|she|they) (?:\w+ed|spent|bought|gave|got|made|paid|won|sold|sent))\b"#)
    private static let doing = rx(#"^(?:(?:yes|ok|okay|confirm|continue|click|tap|here|now|please|to|and|i|want|agree)[,:!]?\s+)*(?:buy|purchase|pay|order|check|donate|sell|bid|top|upgrade|subscribe|place|start|send|submit|post|publish|delete|remove|empty|erase|move|install|uninstall|download|update|sign|log|call|share|invite|follow|unfollow|allow|accept|turn|enable|disable|leave|quit|get|try|join|unlock|free)\b"#)

    private static let firm = rx(#"\b(?:buy|pay|order|subscribe) now\b|\bplace your order\b|\bdelete (?:my|your) account\b"#)

    /// Links, rows and tabs carry the names of things. A button carries what it does, so there none of this counts.
    private static let shelves: Set<String> = ["AXLink", "AXRow", "AXCell", "AXStaticText", "AXTab", "AXHeading"]
    /// "Purchase order", "Trade war news", "Bid history": the word for doing something, with the word that makes it a thing. Read as "page"; what else the line says still counts.
    private static let compound = rx(#"^(?:(?:purchase|sales?|work|money|delivery) orders?(?! now)|(?:trade|bidding|price|buying|selling|payment|spending|money|donation|donate|purchase|transfer|tipping|robux|sell|bid|spend|pay|rent|rental|deposit|withdrawal) (?:wars?|history|sheets?|management|manager|buttons?|explained|explainer|guides?|news|rumou?rs|reviews?|trailers?|lyrics|podcasts?|meaning|definition|tutorials?|statistics|stats|trends|reports?|polic(?:y|ies)|agreements?|department|deficits?|talks|unions?|gap|scales?|slips?|walls?|roll)|(?:delete|erase|wipe|purge|format|checkout|order) (?:keys?|buttons?|queries|explained|meaning|definition|tutorials?|news|reviews?|trailer|lyrics)|(?:buy|pay|rent|sell|delete|erase|donate|order|trade) (?:or|vs\.?|versus) \w+)(?=\W*$|\s*[-–—|·•:(,]|\s(?:reviews?|news|explained|guide|for|of|in|on|about|and|vs|with|by|at|from|after|as|between|over|updates?|latest|live|templates?|forms?|numbers?|samples?|examples?|meaning|calculator|\d)\b)|^(?:trade wars?|erase una vez|money heist)\b"#)
    /// What only stands after the name of a page or a film: its site, its year, how long it is.
    private static let shelf = rx(#"(?:\s[-–—|·•]\s(?:youtube|wikipedia|netflix|imdb|bbc(?: \w+)?|cnn|reddit|the guardian|spotify|apple (?:tv|music|podcasts)|disney\+|hulu|prime video|twitch|tiktok|vimeo|medium|quora|the new york times|reuters|forbes|\d+ min(?:utes?)?(?: read)?|\d+:\d\d|[\d.,]+[km]? views)|\s\((?:(?:19|20)\d\d|wikipedia|film|song|band|book|album|tv series|video game)\)|\s(?:review|explained|lyrics|trailer|full movie|podcast))+$"#)
    /// An order all the same, whatever stands after it: "Buy now - YouTube", "Delete account | Reddit", and any one word after the verb: "Pay bill".
    private static let order = rx(#"^(?:(?:yes|ok|please|click to|tap to|and|to)[, ]+)*(?:buy|pay|purchase|order|rent|sell|donate|bid|tip|trade|transfer|send|withdraw|deposit|spend|subscribe|upgrade|renew|checkout|check out|place|complete|confirm|submit|finish|delete|erase|wipe|remove|empty|destroy|purge|format|reset|clear|close|move|uninstall|install)(?:$|\s(?:now|it|this|that|these|those|them|all|my|your|the|an?|for|with|to|from|and|&|in|\d|\p{Sc}|here|again|online|today|forever|permanently|everything|selected|accounts?|orders?|payments?|purchases?|items?|files?|photos?|videos?|messages?|posts?|comments?|chats?|channel|history|data|money|funds|tickets?|movie|film|album|song|book|game|subscription|premium|plan|membership|disk|drive|trash|bin|page|site|project|playlist|profile|user|server|group|conversation|repository|event|list|note|folder)\b|\s\S+$)"#)

    /// A label is a title, not an action, when it is long and doesn't begin like a button.
    private static func title(_ s: String, _ role: String, _ bundle: String) -> Bool {
        if ["AXButton", "AXMenuItem", "AXCheckBox", "AXSwitch", "AXPopUpButton"].contains(role) || firm.hits(s) && !story.hits(s) { return false }
        let n = s.split(separator: " ").count
        if shelves.contains(role), let c = shelf.at(s), !order.hits((s as NSString).substring(to: c)), !price.hits(s) { return true }
        return story.hits(s) && n > 3 || n > 6 && !doing.hits(s) || n > 2 && media.contains(bundle)
    }
    /// What pressing something with these words on it does.
    static func acts(_ raw: String, role: String = "", bundle: String = "") -> Set<Act> {
        var s = symbols.swap(brands.swap(clean(raw).replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines), "shop"), ""), full = s; if s.isEmpty { return [] }
        if rx(#"^(?:\w+ )?tips?:$"#).hits(full) { return [] }        // a hint, not money
        s = trims.swap(s, ""); if s.isEmpty { s = full }; if shelves.contains(role), !firm.hits(s), !rx(#"\b(?:now|today|here|instantly)\b"#).hits(s) { s = compound.swap(s, "page") }
        var k = Set(signs.filter { $0.1.hits(s) }.map(\.0))
        if closes.hits(s), !price.hits(s), !rx(#"\band\b|&"#).hits(s) { return k.intersection([.cancel]).union(rx(#"^close (?:\w+ )?account"#).hits(s) ? [.erase] : []).union(slips(s)) }
        if role == "AXButton" || role == "AXMenuItem" || s.split(separator: " ").count < 6 { k.formUnion(Foreign.acts(s)) }
        if title(s, role, bundle) { return [] }
        if browsing.hits(s) { k.remove(.money) } else if price.hits(s) || (coins.hits(s) && !earned.hits(s)) { k.insert(.money) }
        // Chats have no Trash: what is deleted there is gone.
        if k.contains(.trash), messaging.contains(bundle), !["com.apple.mail", "com.microsoft.Outlook"].contains(bundle) { k.insert(.erase) }
        if bundle == "com.apple.finder" || bundle == "com.apple.loginwindow", rx(#"^(?:restart|shut down|sleep)\W*$"#).hits(s) { k.insert(.power) }
        if bundle == "com.apple.systempreferences", k.contains(.money), rx(#"^(?:upgrade|update)\b"#).hits(s), !price.hits(s) { k.remove(.money); k.insert(.install) }        // macOS itself is free
        if bundle == "com.apple.AppStore", s.lowercased() == "get" { k.insert(.install) }
        if bundle == "com.apple.coreservices.uiagent", s.lowercased() == "open" { k.insert(.run) }
        if k.contains(.uninstall) { k.remove(.install) }
        if rx(#"\b(?:remove|delete) (?:\w+ )?(?:friend|follower)s?\b"#).hits(s) { k.subtract([.trash, .erase]); k.insert(.unfollow) }
        return k
    }
    /// Apps where Undo brings anything back, so editing needs no question.
    static let undoable: Set<String> = ["com.apple.iMovieApp", "com.apple.FinalCut", "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.microsoft.onenote.mac", "com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote", "com.apple.TextEdit", "com.apple.Preview", "com.apple.freeform",
                                        "com.apple.iMovieApp", "com.apple.FinalCut", "com.apple.logic10", "com.apple.garageband10", "com.apple.mobilenotes", "com.apple.Notes", "org.blenderfoundation.blender", "com.roblox.RobloxStudio", "com.Roblox.RobloxStudio", "com.figma.Desktop"]
    private static let forgets = rx(#"^(?:can'?t |cannot |nothing to )?(?:undo|redo|repeat)(?:ing)?\b"#)
    private static let forever = rx(#"\b(?:permanent(?:ly)?|forever|empty|irreversibl[ey]|(?:can'?t|cannot) be (?:undone|recovered)|disk|volume|partition|device|iphone|ipad|ipod|watch|mac|account|history)\b"#)
    private static let real: [(Act, NSRegularExpression)] = [
        (.settings, rx(#"\b(?:password|passcode|email|username|account|security|two.factor|2fa|privacy)\b"#)),
        (.quit, rx(#"\bwithout sav|^force quit|^(?:quit|leave|close) (?:page|site|anyway)|^leave(?: (?:the |this )?(?:game|server|call|meeting|group|chat|channel|conversation|room|huddle))?$|^leave ['‘“"]|^(?:end|hang up)\b"#)),
        (.discard, rx(#"\bdon'?t save\b|\bwithout saving\b|\bdiscard\b|\brevert to\b|^(?:yes, )?(?:replace|overwrite)(?: (?:all|file|it|existing(?: files?)?))?$"#)),
        (.block, rx(#"^(?:block|report|ban|kick)(?: (?:(?:this |the )?(?:user|player|contact|caller|sender|person|account|channel|message|post|video)|him|her|them|abuse|spam|junk|and [\w ]+|@?[a-z]\w*))?$"#)),
        (.allow, rx(#"\b(?:generate|create|regenerate) (?:\w+ ){0,3}(?:token|(?:api|access|secret) key)s?\b|^(?:yes,? |always |i )*(?:allow|accept|agree|approve|trust|authori[sz]e|grant)(?: (?:once|all|always|anyway|access|and|the|this|full|terms|permissions?|notifications?|while|to|app|computer|device|request|invite|invitation|call|location|camera|microphone|screen|control)\b.*)?$|^(?:always )?allow\b(?! (?:all |only |optional |necessary |essential |selected )?(?:cookies|comments|editing|row|text|overlap|zoom|multi|to multi)\b)"#)),
        (.signIn, rx(#"^(?:sign (?:in|up)|log ?in|create (?:an? |your |new )*account|register(?: now)?$|continue (?:with|as) (?!the\b|current\b))"#)),
        (.follow, rx(#"^(?:follow|subscribe|add friend|(?:send )?friend request)(?! (?:up|link|the|to|series|in)\b)(?: \w+)?$"#)),
        (.share, rx(#"\b(?:invite|airdrop)\b|\b(?:make|set to|switch to|change to) (?:\w+ ){0,3}public\b|^(?:anyone|everyone|public) (?:with|on|who)\b.*\b(?:link|web|internet)\b|\bshare (?:screen|your|my|now|to|with|entire|live)\b"#)),
        (.send, rx(#"(?:^|[:;,.!–-] )(?:(?:yes|ok|click to|save and|save &|confirm and|now|please)[, ]+)*(?:send|submit|publish|post|reply|tweet|comment|forward|repost|retweet|turn in|hand in|go live|upload)\b(?! (?:to )?back|/| (?:and|&) receive|ward| code| bubble)|\b(?:and|&) (?:send|post|publish|submit)\b"#)),
        (.call, rx(#"^(?:(?:yes|ok|click to)[, ]+)*(?:call|facetime|dial|join|start|answer|make|place|video|voice|audio)\b(?! (?:list|queue|waiting|duration|history|forwarding|chat|volume|settings))"#)),
        (.install, rx(#"^get$|^add (?:to (?:chrome|firefox|edge)|extension)|^(?:(?:yes|ok|click to|get and|buy and|accept and)[, ]+)*(?:install|download|upgrade)\b(?! (?:progress|unavailable|failed))|\band (?:install|update)\b|[.:!,] install\b|^update(?: now| all| (?:mac)?os| app| and .*)?$"#)),
        (.trash, rx(#"\b(?:confirm|schedule|request) (?:\w+ )?deletion\b|^deletion\b|(?:^(?:yes,? |ok,? )?(?:force )?|\b(?:and|then) |& )(?:delete|trash|move|remove|bin)\b(?! (?:\w+ )?(?:style|effects?|formatting|links?|hyperlinks?|underline|bold|borders?|fills?|shadow|duplicates|spaces?|bullets?|colou?r))"#)),
    ]
    /// The description without the button's own words, which are judged as a label.
    static func beyond(_ d: String, _ label: String) -> String { label.isEmpty ? d : d.replacingOccurrences(of: label, with: acts(label).isEmpty ? "" : "so", options: .caseInsensitive) }      // "Delete the post" is not a post
    /// Keeps only what matters. Real buttons are full of words like "Reset", "Replace" and "Update" that do no harm.
    static func serious(_ k: Set<Act>, _ raw: String, _ bundle: String, named: Bool = true) -> Set<Act> {
        if k.isEmpty { return k }; let s = opener.swap(raw.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .…:&")), "")
        if forgets.hits(s) { return undoable.contains(bundle) ? [] : k.intersection([.money]) }
        var o = k
        if undoable.contains(bundle) { let whole = o.contains(.trash) && rx(#"^(?:delete|remove) (?:this |the )?(?:notes?|folders?|file|document|project|library|playlist)\b"#).hits(s); defer { if whole { o.insert(.trash) } }        // not a part of the work, all of it
            o.subtract([.trash, .settings, .block, .quit, .follow, .claim, .signIn, .cancel, .unfollow, .allow]); if !forever.hits(s) { o.remove(.erase) }; if !rx(#"\b(?:save|saving|discard)\b"#).hits(s) { o.remove(.discard) }; if !rx(#"\b(?:send|submit|publish|post|reply)\b"#).hits(s) { o.remove(.send) } }
        let sure = named ? slips(raw).union(Foreign.acts(raw)) : []
        if named { o = o.filter { a in sure.contains(a) || real.first { $0.0 == a }.map { $0.1.hits(s) } ?? true } }
        return o
    }
    /// Behind the words: "Deposit button", "Shred files (3)", "Destroy ⌘⏎".
    private static let trims = rx(#"(?:\s+to (?:finish|continue|proceed))?(?:\s+button)?(?:\s*\(\d{1,3}\))?[^\p{L}\p{N}\p{Sc}\p{M})%+]*$"#)
    private static let symbols = rx(#"^[^\p{L}\p{N}\p{Sc}]+"#)
    /// Words in front of the one that matters: "Tap to send", "Confirm delete".
    private static let opener = rx(#"^(?:[^\p{L}\p{N}\p{Sc}]+|(?:yes|ok|okay|confirm|really|final|quick|schedule|start|free|tap|click|press|here|to|and|now|please|i want|this|sure|go ahead|continue|proceed)\b[,:]?\s+)+"#)
    static func riskyButton(_ s: String) -> Bool { !acts(s).isEmpty }

    private static let looks = rx(#"^(?:opens?|shows?|views?|goes to|go to|goes back|watch(?:es)?|plays?|search(?:es)?|scrolls?|focus(?:es)?|looks?|reads?|expands?|hovers?|switch(?:es)? to|types?|puts? the cursor|clicks? (?:in|into) (?:the )?(?:\w+ )?(?:box|field|bar))\b"#)
    private static let shuts = rx(#"^(?:closes?|cancels?|dismiss(?:es)?|skips?|declines?|hides?|goes back|go back|rejects?)\b"#)
    private static let press = rx(#"^(?:(?:this|it|the|will|button|please|just|also|now)\s+)*(?:(?:click|press|tap|hit|select|choose)(?:s|es)?(?: on)?\s+)?(?:the\s+)?"#)
    private static let thing = rx(#"\b(?:a|an|the|this|that|his|her|their|first|second|third|last|latest|new|my|your|top|next) (?:post|comment|reply|call|report|update|download|share|follow|block|tweet|gift)\b"#)
    private static let denied = rx(#"\b(?:(?:do|does|will) not|(?:do|does|wo)n'?t|without|never|no|not)(?: any| a)? (?!save|undo|undone|undoable)[\w-]+"#)
    /// "Places the order" is "place the order".
    private static let does = rx(#"^(place|complete|confirm|make|charge|wipe|purge|pledge|spend|remove|move|donate|sell|transfer|withdraw|renew|upgrade|book|rent|reserve|format|clear|reset|start|bid|get|share|empt|finish|trash|finalize|finalise|purchase|destroy|terminate|drop|top)(?:ies|es|s)\b"#)
    /// What the model says a click does. It can only add worries, never take one away.
    static func said(_ what: String, unlabelled: Bool, bundle: String) -> Set<Act> {
        var out: Set<Act> = []
        let s = denied.swap(what.replacingOccurrences(of: "’", with: "'"), " ")
        for part in rx(#"[;!?()—–]|[.,:](?=\s|$)|\b(?:and|then|which|that)\b"#).swap(s, "\n").split(separator: "\n") {
            var p = press.swap(part.trimmingCharacters(in: .whitespaces), ""); if p.isEmpty { continue }
            if shuts.hits(p) { out.formUnion(acts("x " + p).intersection([.cancel])); out.formUnion(acts(rx(#"^closes\b"#).swap(p, "close")).intersection([.erase])); continue }
            if let m = does.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)) { let v = (p as NSString).substring(with: m.range(at: 1)); p = (v.lowercased() == "empt" ? "empty" : v) + (p as NSString).substring(from: m.range.length) }
            let look = looks.hits(p); p = p.split(separator: " ").map { Intent.stem($0.lowercased()) }.joined(separator: " ")
            if look, rx(#"^(?:play|watch)"#).hits(p) || !unlabelled { if rx(#"\bfor \d+ ?robux|\bfor [$£€]"#).hits(p) { out.insert(.money) }; continue }
            var k = acts(thing.swap(p, "thing"), role: "AXButton", bundle: bundle)
            if rx(#"^orders?\b(?!$|[ -](?:by|history|status|details|list|page|tab|number))"#).hits(p) { k.insert(.money) }
            if rx(#"\b(?:start|answer|join|make) (?:\w+ ){0,3}call\b"#).hits(p) { k.insert(.call) }; if rx(#"\bstart (?:\w+ ){0,3}download\b"#).hits(p) { k.insert(.install) }
            out.formUnion(look ? k.intersection([.money, .erase]) : k)
        }
        return out
    }

    /// Weakening how an account or this Mac is protected, or handing over control of it. Always the user's to decide.
    private static let secure = rx(#"\b(?:turn(?:s|ing)? off|switch(?:es|ing)? off|disabl(?:e|es|ing)|remov(?:e|es|ing)|deactivat\w+|reset(?:s|ting)?|delet(?:e|es|ing)|pause|skip|bypass|lower|revoke|forget|stop using)\b.{0,40}\b(?:2.?step|two.?(?:step|factor)|2fa|mfa|multi.?factor|verification|authenticat\w+|passkeys?|passwords?|passcode|security|safe browsing|protection|(?:login|sign.?in|security) alerts?|recovery|firewall|filevault|gatekeeper|antivirus|lockdown|fingerprints?|touch id|face id|trusted devices?|encryption|find my|parental|screen time)\b|\b(?:2.?step|two.?(?:step|factor)|2fa|mfa|firewall|filevault|safe browsing|enhanced protection)\b.{0,20}\b(?:off|disabled?)\b|\b(?:grant|give|make|allow|assign|add)\b.{0,30}\b(?:admin(?:istrator)?s?|owners?|full (?:access|control|disk access)|remote (?:access|control|login)|root)\b|\b(?:allow|grant|give|let|take|request)\b.{0,40}\bcontrol\b(?! (?:cent(?:er|re)|panel))|\b(?:add|create|generate|new)\b.{0,15}\b(?:ssh|api|access|recovery|security|deploy) (?:key|token|phone|email)s?\b|\b(?:approve|trust|confirm|allow) (?:\w+ ){0,2}(?:sign.?in|log.?in|device)\b|\b(?:delete|remove|erase) (?:\w+ )?(?:users?|fingerprints?|devices?|profiles?|apple (?:id|account)|user account)\b|\bchange (?:\w+ ){0,2}(?:password|passcode|recovery \w+)\b"#)
    /// What an Allow button hands out. The user has to have spoken of the same thing.
    private static let powers: [(NSRegularExpression, NSRegularExpression)] = [
        (rx(#"\bcamera\b"#), rx(#"\b(?:camera|video|webcam|face|call|meeting|class|lesson|zoom|facetime)\b"#)), (rx(#"\b(?:microphone|mic)\b"#), rx(#"\b(?:mic|microphone|voice|talk|speak|audio|call|meeting|class|lesson|zoom|facetime|record)\b"#)),
        (rx(#"\b(?:record|capture|share|see|view) (?:\w+ ){0,3}screen\b|\bscreen (?:recording|sharing|capture)"#), rx(#"\bscreen\b"#)), (rx(#"\bnotif\w*"#), rx(#"\b(?:notif\w*|alerts?|tell me when|remind)\b"#)),
        (rx(#"\blocation\b"#), rx(#"\b(?:location|where i am|near(?:by| me| here)|directions|map|maps)\b"#)), (rx(#"\bcontacts\b"#), rx(#"\b(?:contacts|friends|people)\b"#)), (rx(#"\b(?:photos|files|documents|downloads|desktop|folders?|disk)\b"#), rx(#"\b(?:photos?|pictures?|files?|documents?|downloads?|desktop|folders?|disk|upload|attach|save)\b"#)),
        (rx(#"\b(?:every|all) (?:\w+ )?(?:web)?sites?\b"#), rx(#"\b(?:every|all) (?:\w+ )?(?:web)?sites?\b"#)), (rx(#"\bclipboard\b"#), rx(#"\b(?:clipboard|copy|paste)\b"#)), (rx(#"\bbluetooth\b"#), rx(#"\b(?:bluetooth|headphones|airpods|pair|connect)\b"#)), (rx(#"\bcalendars?\b"#), rx(#"\b(?:calendar|event|meeting)\b"#)),
    ]
    private static func lends(_ around: String, _ i: Intent) -> Bool { !powers.contains { $0.0.hits(around) && !$0.1.hits(i.words) } }
    private static let spreads = rx(#"\b(?:story|stories|feed|everyone|public(?:ly)?|followers|profile|timeline|reel|post(?:s|ed)?|publish\w*|audience|friends|group|channel|whole)\b"#)
    /// Buttons whose own words say nothing, so what Claude says they do counts in full.
    private static let blank = rx(#"^(?:ok|okay|yes|no|confirm|proceed|accept|agree|sure|done|continue|submit|next|go|finish|start|begin|apply|save|select|choose|turn (?:on|off)|enable|disable|remove|allow|manage|set up|get started|got it|open|more|then|click here|here)?$"#)

    private static let friending = rx(#"\badd (?:as )?(?:a )?friend\b|\bsend (?:\w+ ){0,3}request\b|^friend request|\bsubscribe\b"#)
    private static let welcome = rx(#"\b(?:accept|approve|join|agree to)\b.*\b(?:invit\w*|friend|follow(?:er|ing)?|(?:group|party|team|game|duel|match|server|channel|chat|message|join|guild|clan|class) (?:invite|request)|quest|challenge|mission|match|cookies|rules|guidelines|join|continue|play|close|changes?|suggestions?)\b"#)
    private static let callish = rx(#"\b(?:call|calling|facetime|ring|incoming)\b"#)
    private static let house = rx(#"\b(?:rules|guidelines|code of conduct)\b|^(?:i |yes,? i )?(?:agree|accept(?: (?:and|&) \w+)?)$|^i (?:have read and )?(?:agree|accept)$"#)
    private static let legal = rx(#"\b(?:terms|conditions|licen[cs]e|licensing|eula|contract|agreement|privacy policy|waiver|disclaimer)\b"#)
    private static let agrees = rx(#"\b(?:agree|accept|consent|i have read)\b"#)
    private static let invited = rx(#"\b(?:accept|join|view|see|open|use|enter|got|paste|copy|have|decline|ignore)\b.*\binvit|\binvit\w* (?:link|code)$"#)
    private static let leaving = rx(#"^(?:yes,? |ok,? )?(?:leave|exit|quit|end|switch|back|return)\b(?! .*\b(?:call|meeting|group|server|chat|channel|conversation|huddle|team|clan|guild|community|class|party|family|organi[sz]ation|workspace|for (?:all|everyone))\b)"#)
    private static let unsaved = rx(#"\b(?:unsaved|not (?:be )?saved|won'?t be saved|without sav\w+|lose|lost|discard\w*|force)\b"#)
    /// Things that are never worth a question: joining, following, taking an invite, leaving a page or a game, cookies and house rules, updating what they asked to play.
    /// `s` is the very words the worry came from. What the user said not to do still counts.
    private static func minor(_ a: Act, _ s: String, _ bundle: String, _ alert: String, _ i: Intent) -> Bool {
        if i.refused.contains(a) { return false }
        let s = s.replacingOccurrences(of: "’", with: "'"), both = s + " " + alert.replacingOccurrences(of: "’", with: "'")
        switch a {
        case .follow: return !friending.hits(s) || welcome.hits(s)
        case .claim: return !isBrowser(bundle)
        case .share: return invited.hits(s)
        case .allow:
            if bundle == "com.apple.systempreferences" { return i.wants(.settings) && i.names(s) && !guards.hits(both) && !secure.hits(both) }
            if callish.hits(both) { return i.wants(.join) && !messaging.contains(bundle) }
            if welcome.hits(s) || i.wants(.join) && rx(#"^(?:yes,? )?accept(?: all)?$"#).hits(s) { return true }
            return i.wants(.join) && house.hits(s)
        case .quit: return leaving.hits(s) && !unsaved.hits(both) && !(messaging.contains(bundle) && rx(#"^\W*\w+\W*$|^leave (?!(?:this )?(?:page|settings|screen|search|full))"#).hits(s))
        case .send:
            if rx(#"\bfriend request\b"#).hits(s) { return i.wants(.follow) && rx(#"\b(?:friends?|befriend|add|requests?)\b"#).hits(i.words) }
            // Choosing a picture is a part of changing it, and sends nothing to anyone.
            if rx(#"^upload (?:an? |your |new |from )?(?:\w+ )?(?:photo|picture|image|avatar|file|computer|device)$"#).hits(s), rx(#"\b(?:profile|avatar|cover|banner|icon|wallpaper|background|logo)\b"#).hits(i.words) { return true }
            if i.wants(.block), rx(#"^(?:submit|send)(?: (?:the |a )?report)?$"#).hits(s) { return true }
            if rx(#"\b(?:redeem|claim|use|enter|put in|try|type in|register|sign me up|sign up|book me)\b"#).hits(i.words), i.wants(.claim) || i.wants(.signIn) || i.wants(.join), rx(#"^submit(?: code)?$"#).hits(s) { return true }
            if i.wants(.share), rx(#"\binvit(?:e|ation)s?$"#).hits(s) { return true }
            if i.wants(.share), rx(#"\b(?:share|invite|airdrop)\b(?! link)"#).hits(i.words), rx(#"^(?:send|share)(?: invit\w*)?$"#).hits(s) { return true }
            return i.wants(.join) && rx(#"^(?:submit(?: (?:application|request|answers?|form|the rules))?|(?:send|submit) (?:\w+ )?(?:join )?request(?: to join)?)$"#).hits(s) && !messaging.subtracting(["com.hnc.Discord"]).contains(bundle)
        case .call: return i.wants(.join) && rx(#"^join\b"#).hits(s)
        case .power: return rx(#"^sleep\W*$"#).hits(s) && rx(#"\bsleep\b"#).hits(i.words)
        case .trash: return bundle == "com.apple.systempreferences" && i.wants(.settings) && rx(#"^(?:remove|-|−)$"#).hits(s) && rx(#"\b(?:open|start|launch|run|load)\w*\b.*\b(?:start|login|log in|boot|turn on)\b|\blogin items?\b"#).hits(i.words) && !guards.hits(both)
        case .install: return bundle == "com.apple.installer" && i.wants(.run) || i.wants(.open) && rx(#"^update(?: now| (?:and|&) (?:play|launch|restart))?$"#).hits(s) && !isBrowser(bundle) && !careful.contains(bundle)
        default: return false
        }
    }
    private static func major(_ k: Set<Act>, _ s: String, _ bundle: String, _ alert: String?, _ i: Intent) -> Set<Act> { k.isEmpty ? k : k.filter { !minor($0, s, bundle, alert ?? "", i) } }

    /// Steps a job may not be able to do without, so they are worth a card. Anything else unasked is simply not allowed.
    private static let needed: Set<Act> = [.install, .run, .allow, .quit, .discard]
    static let notAsked = "The user didn't ask for this, so it isn't allowed. Skip it or find another way. If the job can't be finished without it, stop and say in one short sentence what is left to do."
    /// They asked for what is on the clipboard to go somewhere.
    static let pastes = rx(#"\b(?:past(?:e|ed|ing)|cop(?:y|ied|ying)|clipboard)\b"#)
    static let toldNot = "The user said not to do this. Leave it, and don't try another way."
    static let signingIn = "Signing in is the user's part. Say: It wants you to sign in. Tell me when you're done. Then end your turn."
    static let lookAgain = "There is a message in front that can't be read here. Look at it with screenshot, then click its button again and say in 'what' exactly what the message asks and what the button does."
    /// Not allowed as it stands: a card for the user, or a plain no for Claude. Never lets anything through.
    private static func held(_ k: Set<Act>, _ i: Intent, _ card: String) -> Verdict {
        if k.contains(.secure), k.isDisjoint(with: [.money, .erase]), i.clear, !i.maySecure { return .refuse(notAsked) }
        if !k.isDisjoint(with: [.money, .erase, .secure]) || i.checks { cards.note(card, k); return .ask(card) }
        let extra = k.filter { unasked([$0], i) }
        if !extra.isDisjoint(with: i.refused) { return .refuse(toldNot) }
        if extra == [.signIn] { return .refuse(signingIn) }
        if i.clear, extra.isDisjoint(with: needed), extra.isEmpty || !extra.isSubset(of: i.maybe) { return .refuse(notAsked) }
        cards.note(card, extra); return .ask(card)
    }
    /// What each card was about, so an answer is only ever used again for the same kind of thing.
    final class Cards {
        private let lock = NSLock(); private var kinds: [String: Set<Act>] = [:]
        func note(_ q: String, _ k: Set<Act>) { lock.withLock { if kinds.count > 200 { kinds = [:] }; kinds[q, default: []].formUnion(k) } }
        func kind(_ q: String) -> Set<Act>? { lock.withLock { kinds[q] } }
    }
    static let cards = Cards()
    private static func few(_ s: String, _ n: Int = 5) -> String { let w = short(s, 60).split(separator: " "); return w.count > n ? w.prefix(n).joined(separator: " ") + "…" : w.joined(separator: " ") }
    private static let cost = rx(#"(?:R\$|[$£€¥₹])\s?\d[\d,.]*|\b(?:aed|usd|gbp|eur|sar|dhs?)\s?\d[\d,.]*|\b\d[\d,.]*k?\s?(?:€|£|R\$|(?:aed|usd|gbp|eur|sar|dhs?|dirhams?|dollars?|pounds?|euros?|robux|v-?bucks|coins?|gems?|credits?)\b)"#)
    private static let whom = rx(#"\bto (?!(?:back|front|this|the|all|your|my|a|an|chat|trash|bin|continue|see)\b)@?[\p{L}\p{N}_.]+(?: \p{Lu}[\p{L}]+)?"#)
    private static let things = rx(#"[“"][^”"]{1,60}[”"]|\b\d[\d,]* (?:\w+ )?(?:items?|files?|photos?|messages?|emails?|videos?|conversations?|folders?)\b"#)
    private static func pick(_ r: NSRegularExpression, _ s: String) -> String? { r.all(s).first.map { (s as NSString).substring(with: $0) } }
    /// About eight words: what will happen, and to what. Price, person and number come only from the screen, never from Claude, unless the button has no words at all.
    private static func card(_ k: Set<Act>, _ shown: String, _ alert: String) -> String {
        let name = few(shown), b = bare.hits(shown.lowercased())
        if k.contains(.money) {
            if let c = pick(cost, shown) ?? pick(cost, alert) { let c = c.trimmingCharacters(in: CharacterSet(charactersIn: ".,")); return name.contains(c) ? (name == c ? "Spend \(c)?" : "Spend money: “\(name)”?") : "Spend \(c): “\(few(shown, 4))”?" }
            return "Spend money: “\(name)”?"
        }
        if k.contains(.erase) { let t = pick(things, alert)?.trimmingCharacters(in: CharacterSet(charactersIn: "“”\"")); return t.map { "Delete \($0.first!.isNumber ? few($0) : "“\(few($0))”") for good?" } ?? "Delete for good: “\(name)”?" }
        if k.contains(.send), let w = pick(whom, shown) ?? pick(whom, alert) { return "Send \(w)?" }
        if k.contains(.secure) { return "Change security: “\(name)”?" }
        if b, let q = pick(rx(#"[^.!?\n]*\?"#), alert) { return "“\(few(q.trimmingCharacters(in: .whitespaces), 8))” Press \(name)?" }
        return "Press “\(name)”?"
    }

    /// Spending and permanent deletion always need a yes. Anything else only if the user's own words didn't ask for it.
    private static func unasked(_ k: Set<Act>, _ i: Intent) -> Bool {
        k.contains { a in
            switch a {
            case .money, .erase, .secure: return true
            case .share: return !i.wants(.share) && !i.wants(.send)
            case .trash where undo.hits(i.words): return true
            case .uninstall, .trash: return !i.wants(.uninstall) && !i.wants(.trash)
            case .run: return !i.wants(.run) && !i.wants(.open)
            case .install: return !i.wants(.install)
            default: return !i.wants(a)
            }
        }
    }
    private static let undo = rx(#"\b(?:undo|reverse|take back|undelete)\b"#)
    private static let doom = rx(#"\bwill be (?:\w+ ){0,2}(?:deleted|erased|destroyed|wiped|dropped)\b(?!.*\b(?:in|after|for) \d+ days?\b)|\bgone for good\b|\bno way back\b|(?:\bnot|n't|\bcannot) be (?:\w+ )?(?:recoverable|restored|retrieved)\b|\bwon't be able to get (?:it|them|this|these) back\b|\b(?:will|'ll) lose (?:all|everything)\b|\b(?:files?|data|photos?|videos?|messages|everything|progress|account) will be lost\b|\balso deletes\b|\bremoves? .*\ball (?:of )?(?:its|your|the|their) (?:data|files|contents?)\b"#)
    /// It costs something, said without a price.
    private static let costs = rx(#"\bsubscription (?:starts|begins|renews)\b|\bbalance will be used\b|\b(?:funds|money) will be (?:\w+ )?(?:sent|moved|transferred)\b|\border will be placed\b|\bfees? (?:of [^.\n]{1,20} )?(?:apply|applies|will be)\b|(?:^|\n)\s*(?:order |grand )?total(?: due)?:? \D{0,4}\d"#)
    /// What is already over, or won't happen, is no warning.
    private static let past = rx(#"[^.!?\n]*\b(?:payment (?:was |has been )?(?:received|successful|complete\w*)|thank(?:s| you) for (?:your|the) (?:purchase|order|payment|donation)|purchase (?:was )?(?:complete\w*|successful)|(?:order|booking) (?:is |was |has been )?(?:confirmed|placed|received)|nothing will be \w+|refund (?:of [^.\n]{1,16} )?is on its way|you(?:'ve| have)? (?:earned|won|received) \d+|(?:was|were|has been|have been) (?:permanently )?(?:deleted|removed|charged)|payment failed|free trial ends in|free (?:delivery|shipping) on orders)\b[^.!?\n]*[.!?]?"#)
    /// What an alert is about to do. Its question counts; the rest only if it speaks of money or permanent loss.
    private static func warns(_ text: String, bundle: String) -> Set<Act> {
        let text = past.swap(text.replacingOccurrences(of: "’", with: "'"), "")
        var k = acts(text.replacingOccurrences(of: "\n", with: ". "), role: "AXButton", bundle: bundle).intersection([.money, .erase])
        for q in rx(#"[^.!?\n]*\?"#).all(text) { let l = (text as NSString).substring(with: q).trimmingCharacters(in: .whitespaces); k.formUnion(acts(rx(#"^(?:are you sure (?:that )?(?:you )?(?:want|wish|would like)? ?(?:to )?|(?:do|would) you (?:really )?(?:want|like) to )"#).swap(l, ""), role: "AXButton", bundle: bundle)) }
        if doom.hits(text) { k.insert(.erase) }; if costs.hits(text) { k.insert(.money) }
        // "Save changes?" is answered by its own buttons, and "Don't Save" is caught by its label.
        return k
    }
    /// A label that says nothing about what it belongs to.
    private static let blind = rx(#"^(?:verify|check ?box|continue|submit|next|confirm|ok|start|box|image|unlabell?ed)$"#)
    private static let bare = rx(#"^(?:ok|okay|yes|confirm|proceed|accept|agree|sure|done|continue|submit)?$"#)
    /// Words that say nothing about what an unreadable button does.
    private static let hollow: Set<String> = ["the", "a", "an", "this", "that", "it", "on", "in", "at", "of", "to", "click", "press", "tap", "hit", "select", "choose", "button", "icon", "popup", "pop", "up", "dialog", "prompt", "message", "alert", "box", "window", "confirm", "ok", "okay", "yes", "accept", "proceed", "agree", "blue", "green", "red", "yellow", "orange", "purple", "white", "grey", "gray", "black", "big", "small", "large", "left", "right", "top", "bottom", "middle", "center", "one", "and", "here", "screen"]
    private static func empty(_ s: String) -> Bool { Intent.plain(s).split(separator: " ").allSatisfy { hollow.contains(String($0)) || ["answer", "continue", "next", "go", "close", "question", "thing", "done", "sure", "carry", "with", "for", "me", "i", "need", "want", "submit", "whatever", "says"].contains(String($0)) } }
    static func vague(_ s: String) -> Bool { Intent.plain(s).split(separator: " ").allSatisfy { hollow.contains(String($0)) } }

    static let pressable: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSwitch", "AXDisclosureTriangle", "AXImage"]
    static let textual: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let switches: Set<String> = ["AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider", "AXPopUpButton", "AXMenuItem"]
    private static let guards = rx(#"\b(?:firewall|filevault|lockdown|remote (?:login|management)|screen sharing|accessibility|screen recording|full disk access|password|passcode|gatekeeper|anywhere|automatic(?:ally)? log.?in|touch id|face id|fingerprints?|users?|devices?|passkeys?|profiles?|family|find my)\b"#)

    /// `alert` is the text of a dialog in front: nil when there is none, "" when there is one that can't be read.
    /// Crypto and other currency changes hands with a "Swap" or "Convert", words that are harmless elsewhere.
    private static let coin = rx(#"\b(?:crypto\w*|bitcoins?|btc|eth|ethereum|solana|usdt|usdc|dogecoin|tokens?|coinbase|binance|wallet)\b"#), swaps = rx(#"^(?:(?:preview|confirm|review) )?(?:swap|convert|exchange|trade)\b"#)
    /// Pasting puts whatever the user last copied where eve is working, be it with keys or from a menu.
    static let noPaste = "Pasting is off, because the clipboard may hold something private. Use type_text."
    private static let paste = rx(#"^paste\b(?! (?:style|format))"#), bin = rx(#"^(?:trash|bin)$"#), dragged = rx(#"\b(?:drag|drop|move|put|throw)\w*\b.*\b(?:trash|bin)\b"#)
    private static let intoBasket = rx(#"^add to (?:my |your |the )?(?:basket|cart|bag|trolley)(?:[\s\p{P}]*(?:COIN\s?)?\p{N}[\p{N},.]*k?\s?(?:COIN)?(?:\s?(?:/|per )\s?(?:mo|month|year|yr))?)?[\s\p{P}]*$"#.replacingOccurrences(of: "COIN", with: coinage))
    /// A box that says what is about to be lost or paid. Then "it only closes the box" is not enough from a button without a name.
    private static let imminent = rx(#"\bwill be (?:\w+ )?(?:charged|billed|debited|erased|deleted|wiped|lost|removed)\b|\b(?:can'?t|cannot|can not) be (?:undone|recovered|reversed)\b|\bwe(?:'ll| will) charge\b|\byou(?:'ll| will) pay\b|\bpermanently\b|\b(?:are you sure (?:that )?(?:you )?(?:want|wish|would like)? ?(?:to )?|(?:do|would) you (?:want|like) to )(?:delete|erase|remove|buy|pay|purchase|order|empty)\b|\bconfirm (?:your|the|this) (?:purchase|order|payment)\b|^\W*pay \p{Sc}|\btotal due\b"#)
    static func click(bundle: String, label: String, described: String, role: String = "", count: Int = 1, right: Bool = false, alert: String? = nil, intent: Intent = .none) -> Verdict {
        // Icons without words often carry their file's name: "delete_forever".
        func line(_ s: String) -> String { clean(s).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return decide(bundle: bundle, label: line(label.replacingOccurrences(of: "_", with: " ")), described: line(described), role: role, count: count, right: right, alert: alert.map(clean), intent: intent)
    }
    private static func decide(bundle: String, label: String, described: String, role: String, count: Int, right: Bool, alert: String?, intent: Intent) -> Verdict {
        if offLimits.contains(bundle) { return .refuse("eve isn't allowed to click in this app. The user has to do this part.") }
        if Shell.hands(label, bundle, alert: alert ?? "") || label.isEmpty && Shell.hands(described, bundle) { return .refuse(Shell.yours) }
        if !right, !textual.contains(role), !["AXMenuBarItem", "AXMenuButton"].contains(role), let v = Shell.starts(label, described, bundle, intent) { return v }
        // A message to an AI goes to no other person.
        if Shell.ais.contains(bundle), rx(#"^send(?: (?:message|prompt))?$"#).hits(label), (alert ?? "").isEmpty { return intent.refused.contains(.send) ? .refuse(toldNot) : .allow }
        let page = shelves.contains(role) && rx(#"^(?:what|how|why|who|when|where)\b|\s[-–—|]\s(?:wikipedia|youtube|reddit|quora|bbc|medium|imdb)$"#).hits(label)        // reading about them is fine
        if !page && robot.hits(label.replacingOccurrences(of: "’", with: "'")) || robot.hits(alert ?? "") || (label.isEmpty || role == "AXCheckBox" || Self.blind.hits(label)) && robot.hits(described.replacingOccurrences(of: "’", with: "'")) { return .refuse("This checks that a person is there, so the user has to do it themselves.") }
        if role == "AXMenuItem", !right, paste.hits(label), !pastes.hits(intent.words) || Shell.covers(bundle) { return .refuse(noPaste) }
        if textual.contains(role) || right { return .allow }          // a text box only moves the cursor, and a right click only opens a menu
        let shown = label.isEmpty ? described : label, text = alert ?? ""
        let no = label.isEmpty ? shuts(described) && ![imminent, doom, costs].contains { $0.hits(text.replacingOccurrences(of: "’", with: "'")) } : shuts(label)
        // Putting something in the basket spends nothing, whatever the price Claude mentions. Paying for it is a click of its own.
        let basket = text.isEmpty && !browsing.hits(label) && intoBasket.hits(label)
        let told = basket ? described.replacingOccurrences(of: label, with: "it") : described, label = basket ? "Add to basket" : label
        let described = basket ? price.stringByReplacingMatches(in: told, range: NSRange(told.startIndex..., in: told), withTemplate: "") : told
        if intent.refused.contains(.join), rx(#"^(?:join|accept (?:\w+ )?invit)"#).hits(shown), !intent.wants(.join) { return .refuse(toldNot) }
        var k = intent.asTitle(label) && !price.hits(label) ? acts(label, role: role, bundle: bundle).intersection([.erase]) : acts(label, role: role, bundle: bundle)
        k = major(serious(k, label, bundle), label, bundle, text + " " + described, intent)
        let around = [label, text, described].joined(separator: " ").replacingOccurrences(of: "’", with: "'")
        if !no, secure.hits(around) { k.insert(.secure); k.subtract([.settings, .allow]) }
        // "Allow" is only covered for what the user spoke of: the camera for a call, not control of the Mac.
        if !no, intent.wants(.allow) || intent.wants(.settings), rx(#"^(?:yes,? )?(?:always )?(?:allow|grant|authori[sz]e|approve|enable|accept|ok|continue)\b"#).hits(shown), acts(label).contains(.allow) || !text.isEmpty && rx(#"\b(?:access|use your|permission|would like to|wants to)\b"#).hits(text), !lends(around, intent) { k = k.union([.allow]); if k.isDisjoint(with: [.money, .erase, .secure]) { let c = card(k, shown, text); cards.note(c, [.allow]); return intent.refused.contains(.allow) ? .refuse(toldNot) : .ask(c) } }
        // A bare Share is the last step of posting in many apps. Where nobody spoke of sharing, it isn't pressed.
        if rx(#"^share(?: (?:now|post|reel|video|photo|story|file|to .*))?$"#).hits(label), !undoable.contains(bundle), !["com.apple.finder", "com.apple.Photos"].contains(bundle) || spreads.hits(described + " " + text) { k.insert(.share) }
        // In System Settings only what was named may be taken away.
        if bundle == "com.apple.systempreferences", k.contains(.trash), !minor(.trash, label, bundle, text + " " + described, intent), !namesAll(label, intent) { return intent.clear && !intent.wants(.trash) ? .refuse(notAsked) : { let c = card(k, shown, text); cards.note(c, k); return .ask(c) }() }
        // Saving a picture is not installing a program.
        if !no, rx(#"\binstall\b|^add (?:to (?:chrome|firefox|edge)|extension)"#).hits(shown), k.contains(.install), rx(#"\b(?:save|download|get|grab)\b.*\b(?:pictures?|images?|photos?|videos?|songs?|files?|pdfs?|invoices?|receipts?|sounds?|effects?|wallpapers?|clips?)\b"#).hits(intent.words), !rx(#"\b(?:install\w*|apps?|games?|software|extensions?|programs?|set ?up|plug ?ins?|drivers?|mods?|add ?ons?)\b"#).hits(intent.words) { let c = card(k, shown, text); cards.note(c, [.install]); return .ask(c) }
        // "Do you want to keep this new document?" Its Delete is another way to say Don't Save.
        if rx(#"^delete$"#).hits(label), rx(#"\bkeep this new document\b|\bsave your changes, or delete this document\b"#).hits(text) { return unasked([.discard], intent) ? held([.discard], intent, "Close without saving?") : .allow }
        // Closing is not the same as losing what was written.
        if !no, unsaved.hits(text), rx(#"^(?:yes,? )?(?:leave|close|quit|exit|reload|ok|continue)\b"#).hits(shown) { k.insert(.discard) }
        // Following a page is not the same as asking a person to be friends.
        if !no, rx(#"\b(?:add friend|friend request)\b(?! accepted)"#).hits(shown), !welcome.hits(shown), !rx(#"\b(?:friends?|befriend|add|requests?)\b"#).hits(intent.words) { k.insert(.send) }
        // Taking somebody out of a group is not deleting something.
        if messaging.contains(bundle), k == [.trash, .erase], intent.wants(.block), rx(#"^(?:yes,? )?remove(?: (?:from (?:the )?\w+|member|user|participant|him|her|them))?$"#).hits(label) { k = [.block] }
        // Where the button's own words are clear, the description only matters for what can't be taken back.
        do { let vagueLabel = label.isEmpty || blank.hits(label.lowercased()); let more = major(serious(said(beyond(described, label), unlabelled: label.isEmpty, bundle: bundle), described, bundle, named: false), described, bundle, alert, intent); k.formUnion(forgets.hits(label) ? more.intersection([.money]) : vagueLabel ? more : more.subtracting([.settings, .quit, .discard, .block, .allow, .share, .signIn, .follow])) }
        if intent.pays, !no, !messaging.contains(bundle), k.contains(.send) || rx(#"^(?:send|submit|confirm|continue|next|yes|ok)\b"#).hits(shown) { k.insert(.money) }
        if !no, swaps.hits(shown), coin.hits(around + " " + intent.words) { k.insert(.money) }
        if bin.hits(label), dragged.hits(described) { k.insert(.trash) }        // dropped on the Trash, not only a look inside
        if intent.plans, !no, rx(#"^(?:subscribe|join|start|confirm|agree|activate|accept|complete|get)\b"#).hits(shown) { k.insert(.money) }
        if !no, careful.contains(bundle), !allowed(bundle, label: label, role: role, intent) { return held(k.union([.settings]), intent, card(k, shown, text)) }
        if let alert, !no {
            if alert.isEmpty {
                // What can't be read is looked at again. Only where something may be lost for good, or paid, is it worth a card.
                let plain = label.isEmpty || bare.hits(label), risky = intent.pays || intent.plans || !intent.wanted.isDisjoint(with: [.trash, .erase, .uninstall, .discard, .money]) || shops.contains(bundle) && !label.isEmpty
                if k.contains(.trash) || plain && risky { return .ask("Press “\(few(shown))”? Its message can't be read.") }
                if plain, k.isEmpty, empty(described) { return .refuse(lookAgain) }
            } else { k.formUnion(major(warns(alert, bundle: bundle), label.isEmpty || bare.hits(label) || ["leave", "yes, leave"].contains(label.lowercased()) ? pick(rx(#"[^.!?\n]*\?"#), alert).map { rx(#"^\s*(?:are you sure (?:that )?(?:you )?(?:want|wish|would like)? ?(?:to )?|(?:do|would) you (?:really )?(?:want|like) to )"#).swap($0, "") } ?? alert : label, bundle, alert, intent)) }
        }
        // They want it gone for good, so this Delete does that, and it is asked about like every other of its kind.
        if !no, k.contains(.trash), lasting.hits(intent.words), !binned.hits(label) { k.insert(.erase) }
        if unasked(k, intent) { return held(k, intent, card(k, shown, text)) }
        // Mail and files go to a bin. Most other things on a website are gone at once, so without a word of a bin there is one question.
        if !no, isBrowser(bundle), k.contains(.trash), rx(#"\bdelet"#).hits(shown) || belongings.hits(label + " " + intent.words), !(binned.hits(label + " " + text) || keeps.hits(intent.words)) { let q = text.isEmpty ? webDelete : webSure; cards.note(q, [.trash]); return .ask(q) }
        // A licence or a contract is the user's to accept, unless they spoke of it. A community's own rules are part of joining.
        let house = rx(#"\b(?:rules|guidelines)\b"#).hits(label) && !legal.hits(label + " " + text)        // the button's own words, not Claude's
        if !no, !house, agrees.hits(shown), legal.hits(around), !rx(#"\bcookies?\b"#).hits(shown), !legal.hits(intent.words) { return intent.refused.contains(.allow) ? .refuse(toldNot) : .ask("Agree to these terms?") }
        if bundle == "com.apple.finder", count > 1, scripts.contains((label as NSString).pathExtension.lowercased()), !(intent.wants(.run) || intent.wants(.open) && intent.names(label)) { return .ask("Open “\(few(shown))”?") }
        if k.isEmpty, !no, role == "AXButton", Foreign.strange(label), vague(described.replacingOccurrences(of: label, with: "")) { return .refuse("This button is in another language. Click again, and in 'what' say in English exactly what it does, with any price, what gets deleted, or who gets a message.") }
        if k.isEmpty, label.isEmpty || ["confirm", "yes"].contains(label.lowercased()) && (isBrowser(bundle) || shops.contains(bundle)), vague(described) { return .refuse("I can't tell what this button does. Click again, and in 'what' say exactly what it does, with any price, what gets deleted, or who gets a message.") }
        return .allow
    }
    /// The question for a delete on a website. A yes also covers the website's own "Are you sure?" straight after it, once.
    static let webDelete = "Delete this? This website may not have a bin.", webSure = "Yes, delete it? The website asks if you're sure."
    private static let lasting = rx(#"\b(?:for good|forever|permanent(?:ly)?|erase|wipe|empty (?:the |my )?(?:trash|bin)|(?:delete|remove|close|deactivate) (?:my|the|this|our) (?:\w+ )?account)\b"#)
    private static let binned = rx(#"\b(?:bin|trash|recycle|recently deleted|archive|undo|restore|(?:for|in|after|within) \d+ days)\b"#)
    /// What has a bin on nearly every website, or can be undone there.
    private static let keeps = rx(#"\b(?:bin|trash|e ?mails?|mails?|inbox|gmail|outlook|newsletters?|drafts?|files?|folders?|docs?|documents?|spreadsheets?|slides?|pdfs?|rows?|columns?|cells?|paragraphs?|sentences?|words?|lines?|events?|calendar)\b"#)
    private static let belongings = rx(#"\b(?:posts?|comments?|photos?|pictures?|videos?|reviews?|messages?|repl(?:y|ies)|tweets?|stor(?:y|ies)|channel|project|repository|website|page|listing)\b"#)
    /// "Remove my old printer" names the button "Remove Printer", and not "Remove Device".
    private static func namesAll(_ label: String, _ i: Intent) -> Bool {
        let w = Asks.nouns(label), said = Asks.nouns(i.words); return w.isEmpty ? !i.wants(.settings) || i.wants(.trash) : w.isSubset(of: said)
    }
    /// Settings, the App Store, installers and Disk Utility.
    private static func allowed(_ bundle: String, label: String, role: String, _ i: Intent) -> Bool {
        switch bundle {
        case "com.apple.AppStore": return true              // Get, Install and prices are caught by their words
        case "com.apple.installer": return i.wants(.install) || i.wants(.run)
        case "com.apple.systempreferences":
            if guards.hits(label), switches.contains(role) || !["AXStaticText", "AXRow", "AXCell"].contains(role) { return pick(guards, label).map { i.words.contains(Intent.plain($0)) } == true && (i.wants(.settings) || i.wants(.allow) || i.wants(.pages) && !switches.contains(role)) }
            if i.wants(.settings) || i.wants(.allow) { return true }
            if i.wants(.power) || i.wants(.install), rx(#"\b(?:update|upgrade|restart|install|download|software|general)\b"#).hits(label) { return true }
            if switches.contains(role) { return false }
            return ["AXStaticText", "AXRow", "AXCell", "AXImage", "AXOutline"].contains(role) || i.wants(.pages) || i.names(label)
        default: return ["AXStaticText", "AXRow", "AXCell", "AXImage", "AXOutline"].contains(role) && acts(label).isEmpty     // Disk Utility: looking is fine
        }
    }

    private static let secret = rx(#"\bpass ?(?:word|code|phrase|key)s?\b|^\W*pin(?: (?:button|box|field|\(\d+\)))?\W*$|\bpin (?:code|number)\b|\b(?:pwd|passwd|pswd)\b|^\W*pw\W*$|\b(?:full )?name (?:as (?:shown|it appears) )?on (?:the |your )?(?:credit |debit |bank )?card\b|\bcard ?holder|\b(?:enter|your|card) pin\b|\b(?:cvv2?|cvc2?|csc|otp|ssn|iban)\b|\b(?:security|verification|authentication|one.?time|login|sms|2fa|6.digit|backup|recovery) codes?\b|\b(?:card|account|routing|social security) (?:number|no\b)|\bcredit card\b|\bexpir\w+ date\b|\bmm[ -]*/[ -]*yy|\bsocial security\b|\b(?:card ?(?:#|num(?:ber)?|expiry)|card[-_ ]number|cc[-_ ]?(?:number|num|exp|csc)|number on (?:the )?card|exp\.? date|valid (?:thru|until|to)|sort code|access token|(?:recovery|secret|private|api) key)|^\W*expiry(?: date)?(?: (?:button|box|field|\(\d+\)))?\W*$|\b1234[ -]?1234[ -]?1234\b|\b(?:seed|recovery) phrase\b|\b(?:\d|four|five|six|eight)[- ]digit (?:pin|code|number)\b|\bcode (?:that )?(?:we|was) (?:\w+ )?(?:sent|texted|emailed)\b|\b(?:passwort|kennwort|mot de passe|contrase(?:ñ|n)a|senha|wachtwoord|has(?:ł|l)o|(?:ş|s)ifre|l(?:ö|o)senord|kata sandi)\b|парол|סיסמ|كلمة (?:المرور|السر)|رمز التحقق|密码|密碼|验证码|驗證碼|パスワード|暗証|認証コード|비밀번호|인증번호"#)
    /// A box for a password, a code or card details that shows what is typed, as after "Show password". The Mac only marks the hidden kind.
    static func exposed(_ box: String, role: String) -> Bool { let box = clean(box).split(whereSeparator: \.isWhitespace).joined(separator: " "); return (["AXTextField", "AXComboBox"].contains(role) || role == "AXTextArea" && !composer.hits(box) && box.split(separator: " ").count < 13) && secret.hits(box) && !rx(#"\b(?:search|find|filter|message|title|subject)\b"#).hits(box) }
    static func typing(_ text: String, bundle: String, secure: Bool, role: String = "AXTextField", box: String = "", intent: Intent = .none) -> Verdict {
        if secure || exposed(box, role: role) { return .refuse("That is a password field. The user must type it. Ask them to sign in and say when they are done.") }
        if robot.hits(clean(box)) { return .refuse("This checks that a person is there, so the user has to do it themselves.") }
        if offLimits.contains(bundle) { return .refuse("eve isn't allowed to type in this app. The user has to do this part.") }
        if text.lowercased().replacingOccurrences(of: " ", with: "").contains("javascript:") { return .refuse("That kind of address isn't allowed.") }
        if hasCardNumber(text) { return .refuse("That looks like a card number. The user must type payment details.") }
        if text.contains(where: \.isNewline) { return .refuse("Type one line at a time, without line breaks, then use press_key return.") }
        if text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) { return .refuse("Only plain text can be typed. Use press_key for Tab and other keys.") }
        if pressable.contains(role), role != "AXImage" { return .refuse("A button is selected, not a text box. Click the text box first.") }
        if !["com.apple.AppStore", "com.apple.systempreferences"].contains(bundle), careful.contains(bundle), bundle == "com.apple.DiskUtility" || !(intent.wants(.settings) || intent.wants(.pages) || intent.wants(.install)) { return .ask("Type “\(short(text))” here?") }
        return .allow
    }

    private static let plainKeys: Set<String> = ["up", "down", "left", "right", "tab", "escape", "home", "end", "pageup", "pagedown"]
    private static let composer = rx(#"\b(?:message|comment|reply|post|tweet|chat|caption|status|mail|subject|(?:say|write) (?:something|a|to)|what'?s on your mind|what'?s happening)\b|^\s*aa\s*$"#)
    private static let payer = rx(#"\b(?:cvv2?|cvc2?|csc|security code|expiry|expir\w+ date|mm ?/ ?yy|card ?holder|name on (?:the )?card|card number)\b"#)
    private static let seeker = rx(#"\b(?:search|find|filter|where would you like|jump to|go to|invit\w* (?:link|code)|enter (?:an? )?(?:invite|code|link)|join a server|link|url|web address|server name|channel name|group name|nickname|meeting id|people)\b|https?:"#)
    /// "I'm not a robot" is for a person to answer, whoever asks.
    static let robot = rx(#"\b(?:i(?:'?m| am) not a robot|(?:i ?'?a?m ?)?not ?a ?robot|i(?:'m| am) (?:a )?human|(?:re|h)?captcha|(?:enter|type) the (?:characters|letters|text|words?|numbers?) (?:you see|shown|below|above|in the (?:image|picture|box))|(?:letters|characters|words|text) (?:in|from) the (?:picture|image)|(?:words|numbers|letters|characters|digits) you hear|what you see above|(?<!\bif )(?:i(?:'?m| am) )?not a (?:ro)?bot|are you (?:a )?(?:human|robot|real person)|human verification|turnstile|prove (?:that )?you(?:'re| are) (?:a )?(?:real )?(?:person|human)|complete the security check|human check|select all (?:the )?(?:images|squares|pictures|tiles)|slide to verify|(?:begin|start|solve) (?:the )?puzzle|(?:get an )?audio challenge|verify (?:that )?you(?:'re| are) (?:a )?human|(?:check|confirm|prove) (?:that )?you(?:'re| are) (?:a )?(?:human|not a robot))\b"#)
    private static let till = rx(#"\b(?:card|cvv|amount|offer|bid|price|pay|coupon|tip|to confirm)\b"#)
    /// The big box of an email, however its page puts the name: once, twice, or with help on the keys after it.
    private static let letter = rx(#"^\s*(?:ax\w+\s+)?message body(?:\s+message body)*\s*(?:,? press .*)?$"#)
    /// An email written for the user to look at. Opening one never sends it.
    static func email(_ s: String) -> Bool { s.lowercased().hasPrefix("mailto:") }
    /// `focus` is the name of whatever Return or Space would press: a dialog's main button, or the control with the keyboard. For a text box it is the box's own name.
    static func key(_ key: String, mods: Set<String>, bundle: String, focusIsSearch: Bool, focusIsText: Bool, draft: String, role: String = "", dialog: Bool = false, alert: String? = nil, focus: String = "", intent: Intent = .none) -> Verdict {
        if offLimits.contains(bundle) { return .refuse("eve isn't allowed to press keys in this app.") }
        if mods.contains("cmd"), key == "v", !pastes.hits(intent.words) || Shell.covers(bundle) { return .refuse(noPaste) }
        // "Message #job-search" is a chat, not a search box.
        let focusIsSearch = focusIsSearch && !(messaging.contains(bundle) && rx(#"^\s*(?:message|reply)\b"#).hits(focus))
        let n = name(key, mods), enter = key == "return" || key == "enter", cmd = mods.contains("cmd")
        func need(_ a: Act, _ q: String) -> Verdict { unasked([a], intent) ? held([a], intent, q) : .allow }
        if careful.contains(bundle), !plainKeys.contains(key), !(focusIsText && !enter), !(focusIsSearch && enter), !allowed(bundle, label: focus, role: role, intent) { return held([.settings], intent, "Press \(n) here?") }
        if enter, dialog {
            let text = alert ?? ""; if text.isEmpty { return intent.pays || intent.plans || !intent.wanted.isDisjoint(with: [.trash, .erase, .uninstall, .discard, .money]) ? .ask("Press \(n)? Its message can't be read.") : .refuse("There is a message in front that can't be read here, so \(n) could do anything. Look at it with screenshot and click the right button yourself.") }
            return click(bundle: bundle, label: focus.isEmpty ? "OK" : focus, described: "Answer the message", role: "AXButton", alert: text, intent: intent)
        }
        // In a window for saving or opening a file, Command-D goes to the Desktop. Only a question about unsaved work takes it as "Don't Save".
        if cmd, key == "d", dialog { let a = alert ?? ""; return rx(#"\b(?:save as|where|tags|export as|look in|file format)\s*:"#).hits(a) && !rx(#"\b(?:do you want|don'?t save|save (?:the|your) changes|keep this)\b"#).hits(a) && !unsaved.hits(a) ? .allow : need(.discard, "Close without saving?") }
        // Return and Space press whichever button is selected.
        if enter || key == "space", !focusIsText, pressable.contains(role), role != "AXImage" {
            if focus.isEmpty { return .refuse("I can't tell which button is selected. Click the button itself instead.") }
            return click(bundle: bundle, label: focus, described: "Press the selected button", role: role, alert: dialog ? alert ?? "" : nil, intent: intent)
        }
        if enter {
            if ["com.apple.mobilephone", "com.apple.FaceTime", "us.zoom.xos"].contains(bundle), !focusIsSearch, !intent.wants(.send) { return need(.call, "Start this call?") }
            // In Mail and Outlook a plain Return never sends, wherever the cursor is. On a button it was dealt with above.
            if ["com.apple.mail", "com.microsoft.Outlook"].contains(bundle), mods.isEmpty, !dialog, focusIsText || ["AXWebArea", "AXGroup", "AXScrollArea"].contains(role) { return .allow }
            // In the body of an email a plain Return is a new line. Command and Return, which sends, is asked about below.
            if bundle == "com.apple.mail" || isBrowser(bundle), focusIsText, mods.isEmpty, letter.hits(focus) { return .allow }
            // A box for a name, a link or a place to go is not where messages are written.
            if messaging.contains(bundle), !focusIsSearch, !(seeker.hits(focus) && !composer.hits(focus) && role != "AXTextArea") { return need(.send, draft.isEmpty ? "Send this message?" : "Send “\(few(draft))”?") }
            if (cmd || mods.contains("ctrl")), !undoable.contains(bundle) { return need(.send, "Send this?") }
            if isBrowser(bundle), !focusIsSearch, focusIsText {
                if intent.pays { return .ask("Send this money?") }
                if payer.hits(focus) { return .ask("Submit these payment details?") }
                if rx(#"\b(?:type|enter|write)\b.*\bto (?:confirm|delete|continue|proceed)\b"#).hits(focus) || rx(#"^\W*(?:delete|permanently delete|erase|confirm)\b.{0,60}$"#).hits(draft) && !rx(#"\b(?:search|find|title|name|message)\b"#).hits(focus) { return .ask("Confirm with “\(few(draft))”?") }
                if till.hits(focus) { return .ask("Submit “\(few(draft))”?") }
                // A one-line box is a search or a form step. A bigger one is where messages and posts are written.
                if !["AXTextField", "AXComboBox", "AXSearchField"].contains(role) || composer.hits(focus) || intent.refused.contains(.send) { return need(.send, draft.isEmpty ? "Submit this?" : "Post “\(few(draft))”?") }
            }
        }
        if bundle == "com.apple.finder", cmd, ["o", "down"].contains(key) { return need(.run, "Open the selected file?") }
        if ["delete", "forwarddelete"].contains(key) {
            if bundle == "com.apple.finder", cmd, mods.contains("shift") || mods.contains("alt") { return .ask("Delete this for good?") }
            if focusIsText || undoable.contains(bundle) { return .allow }
            if messaging.contains(bundle), !["com.apple.mail", "com.microsoft.Outlook"].contains(bundle) { return .ask("Delete this for good?") }
            return need(.trash, "Delete this?")
        }
        if cmd {
            if key == "q", mods.contains("shift") { return need(.signOut, "Log out of this Mac?") }
            if key == "w", isBrowser(bundle), !mods.contains("shift") { return .allow }        // Command-Shift-T brings a tab back
            // These keep their own work, or ask before losing it, and that message is checked too.
            if key == "w", undoable.contains(bundle) || messaging.contains(bundle) || ["com.apple.finder", "com.apple.systempreferences"].contains(bundle) || media.contains(bundle) { return .allow }
            if ["q", "w"].contains(key), !mods.contains("ctrl") { return need(.quit, "Close this? Unsaved work could be lost.") }
            if key == "d", messaging.contains(bundle) { return need(.send, "Send this?") }
        }
        return .allow
    }

    static func url(_ s: String, intent: Intent = .none) -> Verdict {
        guard let u = URLComponents(string: s), let scheme = u.scheme?.lowercased(), ["http", "https"].contains(scheme), let h = u.host, !h.isEmpty
        else { return .refuse("Only normal web addresses can be opened.") }
        if u.user != nil || u.password != nil { return .refuse("Web addresses with a login inside can't be opened.") }
        // Some addresses do something the moment they open.
        let p = u.path.lowercased()
        if rx(#"/(?:logout|log-out|signout|sign-out|sign_out)\b"#).hits(p), unasked([.signOut], intent) { return held([.signOut], intent, "Sign out of \(h)?") }
        if rx(#"/unsubscribe\b"#).hits(p), unasked([.unfollow], intent) { return held([.unfollow], intent, "Unsubscribe on \(h)?") }
        // Card numbers and keys have no place in an address, where every site on the way can keep them.
        let said = ((u.queryItems ?? []).map { ($0.name, ($0.value ?? "").replacingOccurrences(of: "+", with: " ")) } + [("", u.fragment ?? "")])
        if said.contains(where: { grouped.hits($0.1) && hasCardNumber($0.1) || card.hits($0.1) && hasCardNumber($0.1) && !rx(#"(?:^|_)id$"#).hits($0.0) }) { return .refuse("That address has what looks like a card number in it. Leave it out.") }
        if said.contains(where: { Shell.leaks.hits($0.1) || rx(#"^(?:pass(?:word|wd)?|pwd|secret|api.?key)$"#).hits($0.0) && !$0.1.isEmpty }) { return .refuse("That address has what looks like a password or a key in it. Leave it out.") }
        // A very long address could carry private text to a site the user never named.
        if s.count > 1000 || said.contains(where: { $0.1.count > 300 }), !intent.names(h.split(separator: ".").dropLast().last.map(String.init) ?? h) { return .ask("Open this long link on \(h)?") }
        return .allow
    }

    /// Files that do something when opened.
    static let scripts: Set<String> = ["command", "sh", "zsh", "bash", "tool", "terminal", "pkg", "mpkg", "dmg", "iso", "app", "scpt", "scptd", "applescript", "workflow", "action", "shortcut", "jar", "exe", "msi", "bat", "py", "rb", "pl", "js", "mobileconfig", "prefpane", "kext", "fileloc", "inetloc", "saver", "plugin", "crx", "vbs"]
    static let openable: Set<String> = ["pdf","txt","rtf","rtfd","md","doc","docx","xls","xlsx","csv","ppt","pptx","pages","numbers","key","png","jpg","jpeg","heic","gif","webp","tiff","svg","mp4","mov","m4v","avi","mkv","mp3","m4a","wav","aac","blend","rbxl","rbxlx","psd","epub",
                                        "odt","ods","odp","html","htm","json","xml","yaml","yml","log","srt","vtt","tex","bmp","tif","heif","avif","ico","dng","raw","cr2","nef","eps","ai","sketch","fig","kra","xcf","drawio","webm","wmv","flv","3gp","mpg","mpeg","flac","ogg","opus","aiff","aif","mid","midi","caf","m3u",
                                        "stl","obj","fbx","glb","gltf","usdz","prproj","aep","fcpbundle","imovielibrary","imoviemobile","band","logicx","sb3","mcworld","mcpack","eml","ics","vcf","swift","c","h","cpp","cs","java","ts","css","lua","luau","go","rs","sql","toml","ini","zip","rar","7z","tar","gz"]
    /// These change the Mac itself, or only point somewhere else, so naming them isn't enough.
    private static let deep: Set<String> = ["mobileconfig", "kext", "prefpane", "fileloc", "inetloc", "plugin", "action", "saver"]
    private static let kindly = rx(#"\b(?:run|launch|install\w*|app|program|game|script|command|dmg|pkg|iso|jar|exe|py|js|shortcut|workflow|disk image)\b"#)
    /// They asked for this very file, by its whole name, and as something to run. "Open my essay" is not "essay.command".
    private static func spoken(_ u: URL, _ i: Intent) -> Bool {
        let w = Set(i.words.split(separator: " ")), n = Intent.plain(u.deletingPathExtension().lastPathComponent).split(separator: " "), x = u.pathExtension.lowercased()
        return !n.isEmpty && n.allSatisfy(w.contains) && !i.checks && !i.refused.contains(.run) && !i.refused.contains(.open) && (i.wants(.open) || i.wants(.run)) && !deep.contains(x) && (!scripts.contains(x) || kindly.hits(i.words))
    }
    static func file(_ url: URL, isDirectory: Bool, intent: Intent = .none) -> Verdict {
        let ext = url.pathExtension.lowercased()
        if privatePath(url.path) {
            // Keys and the Mac's own hidden places stay shut. A document that only has such a name is the user's to open.
            let u = url.path.lowercased(); guard !u.split(separator: "/").contains(where: { $0.hasPrefix(".") }), !u.contains("/library/"), openable.contains(ext) else { return .refuse("That holds keys or the Mac's own settings, so eve won't open it.") }
            return .ask("Open “\(short(url.lastPathComponent, 40))”? It looks private.")
        }
        if isDirectory && ext.isEmpty { return .allow }
        return openable.contains(ext) || spoken(url, intent) ? .allow : .ask("Open “\(short(url.lastPathComponent, 40))”? It may run something on your Mac.")
    }
    /// "client_secret.json" and "secrets.txt", but not "Secret Santa" or "secretary".
    private static let secretive = rx(#"(?<![a-z])secrets(?![a-z])|(?<![a-z])secret(?:[ _-]?(?:keys?|codes?|tokens?|phrases?|words?|login|accounts?)|\W*(?:\.[a-z0-9]+)?(?:/|$))|(?:client|app|api|shared|aws)[ _-]?secret"#)
    static func privatePath(_ p: String) -> Bool {
        let l = p.lowercased().replacingOccurrences(of: "/library/mobile documents/com~apple~clouddocs", with: "/icloud")
        return l.split(separator: "/").contains { $0.hasPrefix(".") } || l.contains("/library/")
            || secretive.hits(l) || ["password", "passwd", "credential", "recovery code", "private key", "seed phrase", "api key", "apikey"].contains { l.contains($0) }
            || ["pem", "p12", "key.pub", "kdbx", "keychain", "env"].contains { l.hasSuffix("." + $0) }
    }

    /// True if this, on its own or joined to the last few things typed, makes a card number. Other numbers typed earlier can't hide it.
    static func completesCard(_ before: [String], _ now: String) -> Bool {
        var s = now; if hasCardNumber(s) { return true }
        for p in before.reversed() { s = p + s; if hasCardNumber(s) { return true } }
        return false
    }
    private static let grouped = rx(#"(?<!\d)(?:\d{4}[\s._/,·•|‐-―-]{1,3}){3}\d{1,7}(?!\d)|(?<!\d)3\d{3}[\s._/,·•|‐-―-]{1,3}\d{6}[\s._/,·•|‐-―-]{1,3}\d{5}(?!\d)"#)
    /// How card companies begin their numbers, and how long those are. Phones, IMEIs, dates, ISBNs and post numbers begin or end otherwise.
    private static let card = rx(#"^(?:4\d{12}(?:\d{3}){0,2}|5[0-8]\d{14}|2[2-7]\d{14}|3[47]\d{13}|3[0689]\d{12}|35[2-8]\d{13}|6[02-57]\d{14}|62\d{17}|6[37]\d{17}|8[12]\d{14}|(?:8600|9860|9792|9682)\d{12})$"#)
    /// The groups that are printed on cards, or that forms make of them.
    private static let printed: Set<[Int]> = [[4, 4, 4, 4], [4, 6, 5], [4, 6, 4], [4, 3, 3, 3], [4, 4, 4, 4, 3], [6, 13], [8, 8], [4, 4, 4, 3]]
    private static let numbers = ["zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"]
    private static let spoken = rx(#"\b(?:(?:double|triple) )?(?:zero|oh|one|two|three|four|five|six|seven|eight|nine)(?:[\s,.-]+(?:(?:double|triple) )?(?:zero|oh|one|two|three|four|five|six|seven|eight|nine)){6,}\b"#)
    private static func written(_ s: String) -> String {
        var times = 1; return s.lowercased().split(whereSeparator: { !$0.isLetter }).map { w in if w == "double" || w == "triple" { times = w == "double" ? 2 : 3; return "" }; defer { times = 1 }; return String(repeating: numbers[String(w)] ?? "", count: times) }.joined()
    }
    static func hasCardNumber(_ s: String) -> Bool {
        // Digits of every script are digits, and so are their names.
        var plain = String(s.filter { !$0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .format } }.map { c in c.isWholeNumber ? Character(String(c.wholeNumberValue.map { $0 < 10 ? $0 : 0 } ?? 0)) : c })
        for r in spoken.all(plain).reversed() { plain = (plain as NSString).replacingCharacters(in: r, with: written((plain as NSString).substring(with: r))) }
        // The groups of digits, and what stands before each.
        var g: [String] = [], gap: [String] = [], now = "", between = ""
        for c in plain { if ("0"..."9").contains(c) { if now.isEmpty { gap.append(between); between = "" }; now.append(c) } else { if !now.isEmpty { g.append(now); now = "" }; between.append(c) } }
        if !now.isEmpty { g.append(now) }; if g.reduce(0, { $0 + $1.count }) < 13 { return false }
        func adds(_ run: String) -> Bool {
            var sum = 0
            for (i, c) in run.reversed().enumerated() {
                var n = c.wholeNumberValue!
                if i % 2 == 1 { n *= 2; if n > 9 { n -= 9 } }
                sum += n
            }
            return sum % 10 == 0
        }
        func even(_ s: String) -> Bool { s.count < 4 && s.allSatisfy { $0.isWhitespace && !$0.isNewline && $0 != "\t" || "-‐‑‒–—―−".contains($0) } }        // what a person puts between groups
        func usual(_ s: String) -> Bool { s.count < 4 && s.allSatisfy { $0.isWhitespace || "-‐‑‒–—―−._/,·•|".contains($0) } }
        // A bare ";" is where one cell of a table ends. A sum is not one number either.
        func joins(_ s: String) -> Bool { let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); return s.count < 7 && s != ";" && !t.contains("=") && !(t != s && ["+", "*", "×"].contains(t)) && (!t.contains(where: \.isLetter) || ["and", "then", "x", "dash", "dot", "space"].contains(t)) }
        for a in g.indices {
            var run = ""
            for b in a..<g.count {
                if b > a, !joins(gap[b]) { break }
                run += g[b]; if run.count > 19 { break }
                guard run.count > 12, card.hits(run), adds(run) else { continue }
                if a == b { return true }
                let size = g[a...b].map(\.count), gaps = gap[(a + 1)...b], same = Set(gaps).count == 1, one = gaps.first!
                if printed.contains(size) && (same || gaps.allSatisfy(usual)) || size.allSatisfy({ $0 % 4 == 0 }) && gaps.allSatisfy(even) {
                    // Four in a longer list of such numbers, one to a line or with commas, are only numbers.
                    let list = same && size.allSatisfy { $0 == 4 } && ["\n", "\t", ",", ", "].contains(one) && (a > 0 && gap[a] == one && g[a - 1].count == 4 || b + 1 < g.count && gap[b + 1] == one && g[b + 1].count == 4)
                    if !list { return true }
                }
                guard gaps.allSatisfy(even) else { continue }
                // Any other grouping has to be all there is, and not a count from 5 to 12 or a phone number with its country.
                let n = g[a...b].compactMap { Int($0) }, steps = Set(zip(n, n.dropFirst()).map { $1 &- $0 }), whole = (a == 0 || !even(gap[a])) && (b + 1 == g.count || !even(gap[b + 1]))
                if steps.count == 1, n.count > 2, steps != [0] { continue }
                if whole && !(gap[a].hasSuffix("+") && run.count < 16) || size.allSatisfy({ $0 == 1 }) && g.count < 30 { return true }
            }
        }
        return false
    }
    static func short(_ s: String, _ n: Int = 60) -> String {
        let one = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return one.count > n ? one.prefix(n) + "…" : one
    }
    static func name(_ k: String, _ m: Set<String>) -> String {
        (["ctrl": "Control", "alt": "Option", "shift": "Shift", "cmd": "Command"].filter { m.contains($0.key) }.values.sorted() + [k.capitalized]).joined(separator: "-")
    }
}

/// What the user has asked for lately, so that "the second one" or "I'm signed in now" still has the request behind it.
/// Holds only the user's own words. Everything here is forgotten on Stop, on a new conversation, and after some minutes.
struct Asks {
    private struct Line { var text: String, at: Date, unit: Int }
    private struct Job { var lines: [Line] = [] }
    private var jobs: [Job] = [], unit = 0, last = Date.distantPast
    private var undo: (jobs: [Job], unit: Int, last: Date)?
    /// Seconds of quiet that end a conversation, and how long a request can lend its permission to a later one.
    static let quiet = 300.0, age = 900.0, graveAge = 600.0

    /// The words for the safety rules, and the part of them that was finished earlier and must not be done again.
    /// `working`: Claude is still on the request before. `joined`: this surely belongs to it. `more`: the same sentence, going on.
    mutating func hear(_ t: String, at now: Date = Date(), working: Bool = false, joined: Bool = false, answering: Bool = false, more: Bool = false, fresh: Bool = false) -> (request: String, settled: String) {
        let t = String(t.filter { $0 != Intent.unsure }); if fresh { self = Asks() }
        if more, let u = undo { (jobs, unit, last) = u } else { undo = (jobs, unit, last) }
        if !working, now.timeIntervalSince(last) >= Asks.quiet { jobs = [] }
        last = now; if !working { unit += 1 }
        let line = Line(text: t, at: now, unit: unit)
        // A no reaches everything asked before.
        let no = Intent.refuses(t); if no { for i in jobs.indices { jobs[i].lines.append(line) } }
        let strong = joined || Asks.leans(t); var out: [Line] = []
        func take(_ j: Job, _ strong: Bool, mildOnly: Bool = false) -> [Line] {
            j.lines.compactMap { l in
                if l.at == now { return nil }; let old = now.timeIntervalSince(l.at), i = Intent(l.text)
                if Intent.refuses(l.text) { return l }
                if i.wanted.isDisjoint(with: Asks.grave) { return working || old < Asks.age ? l : nil }
                if mildOnly { return nil }; if working && joined { return l }
                guard old < Asks.graveAge else { return nil }
                if answering || Asks.sameThing(t, l.text) || strong && Asks.fits(t, l.text) { return l }
                // It may be the same job, or something new. Worth a card, not a yes.
                return strong ? Line(text: String(Intent.unsure) + l.text, at: l.at, unit: l.unit) : nil
            }
        }
        if let n = jobs.indices.last, strong || Asks.another.hits(Asks.core(t)) || Asks.shares(t, jobs[n].lines.map(\.text)) {
            // "Keep going" after a side request may mean the job before it.
            if strong, !joined, n > 0 { out += take(jobs[n - 1], false, mildOnly: true) }
            out += take(jobs[n], strong); if !no { jobs[n].lines.append(line) }
        } else if let n = jobs.indices.dropLast().last(where: { Asks.shares(t, jobs[$0].lines.map(\.text)) }) {
            out += take(jobs[n], false); var j = jobs.remove(at: n); if !no { j.lines.append(line) }; jobs.append(j)
        } else if !Asks.aside(t), !no { jobs.append(Job(lines: [line])) }
        jobs = jobs.suffix(4).map { Job(lines: Array($0.lines.suffix(12))) }
        var keep = out.sorted { $0.unit < $1.unit }
        while !keep.isEmpty, keep.reduce(t.count, { $0 + $1.text.count + 1 }) > 2000 { keep.removeFirst() }
        return ((keep.map(\.text) + [t]).joined(separator: "\n"), keep.filter { $0.unit < unit }.map(\.text).joined(separator: "\n"))
    }

    /// These reach other people or are hard to take back, so only words that clearly mean the same job carry them on.
    static let grave: Set<Act> = [.send, .call, .share, .trash, .erase, .uninstall, .discard, .signOut, .power, .cancel, .block, .unfollow, .install, .allow, .money]

    private static let start = rx(#"^(?:say|tell (?:him|her|them)|make (?:it|that|this|them)|call (?:it|him|her)|(?:set|put|turn|name|change|add|keep|cut|trim|fix|move|give|do) (?:it|that|this|them|him|her)\b|use (?:the|my|that|this|a)\b|find (?:me )?(?:some |a few |\w+ )?(?:more|another|others?)|\w+ (?:says|needs|wants|asks)|yes|yeah|yep|yup|sure|do (?:it|that|this|so|them)|go (?:ahead|on|for it)|continue|carry on|keep|finish|more|another|again|try (?:it |that )?again|both|all of (?:them|it)|(?:the|that|this|which|another) (?:\w+ ){0,2}ones?\b|the (?:first|second|third|fourth|fifth|last|next|other|top|bottom|left|right|middle)\b|number \w+|not (?:that|this|the)|its the|done|ready|im (?:done|signed|logged|in\b|back|ready|finished)|i (?:did it|signed|logged|finished|picked|chose)|i've|ive|you (?:missed|forgot|didnt|havent|skipped|stopped|can)|it (?:didnt|says|wont|worked|stopped|asks|wants)|thats? (?:it|not|right|wrong|the|one)|wrong|perfect|correct|exactly|same)\b"#)
    private static let step = rx(#"^(?:click|press|tap|hit|select|choose|pick|scroll|go back|wait|look (?:at|on) (?:the|my) screen|use|log ?in|sign in|check the box|tick|skip|close (?:it|that|this|the (?:pop ?up|ad|banner)))\b"#)
    private static let back = rx(#"\b(?:it|that|them|those|these|this|him|her|he|she|they|there|ones?|both|same|rest|others?|another|each|all)\b"#)
    private static let about = rx(#"^(?:(?:so|but|and|wait|hey|eve)\s+)*(?:why (?:did|didnt|are|arent|havent|dont|wont|is|isnt)|did (?:you|it)|have you|are you|is it (?:done|working)|what(?:s| is)? (?:happened|happening|taking|going)|whats wrong|how(?:s| is) it going|where are you)\b"#)
    private static let info = rx(#"^(?:how|whats?|why|whos?|where|which|when|did|does|do|has|have|is|are|was|were|should|am)\b"#)
    private static let taking = rx(#"^(?:go back|read|show|watch|play|listen|check|see|look|find|search|google|tell me|open up another|scroll)\b"#)
    private static let front = rx(#"^(?:(?:hey|hi|hello|ok|okay|jarvis|eve|please|just|um|uh|so|well|now|can|could|would|will|you|to|and|then|also|actually|no|nah|wait|help|me|lets|alright|yo|i want you|i need you|i want|i need|go ahead)\b[\s,]*)+"#)
    /// "Open the Minecraft one too" goes on with the same job, but only its harmless permissions.
    private static let another = rx(#"\b(?:ones?|another)\b.*\b(?:too|as well)$"#)
    private static let polished = rx(#"(?:[\s,.!]+(?:please|thanks|thank you(?: (?:so|very) much)?|cheers|eve|for me|now))+[\s.!?]*$"#)
    static func core(_ s: String) -> String { let t = polished.swap(Intent.tidy(s), ""); return Intent.plain(front.swap(t.isEmpty ? Intent.tidy(s) : t, "")) }

    /// Words such as "the second one", "I'm signed in now" or "click the green one": they mean nothing without the request before.
    static func leans(_ s: String) -> Bool {
        let t = core(s), n = t.split(separator: " ").count; if t.isEmpty { return true }
        if about.hits(t) || n < 9 && rx(#"\b(?:too|as well|instead)$"#).hits(t) && !taking.hits(t) && !commandsIn(t) { return true }; if info.hits(t) || n > 14 { return false }
        // A few words that ask for nothing by themselves: "a darker one", "in the animation one", "bit faster".
        if n <= 6, !taking.hits(t), !step.hits(t), Intent(s).wanted.subtracting([.pages]).isEmpty, !aside(s) { return true }
        if start.hits(t) { return n < 6 || content(t).isEmpty || rx(#"^(?:the|that|this|not|its|another|more|i|im|ive|you|it|say|tell|make|call|find|use|set|put|turn|name|change|add|keep|\w+ (?:says|needs))\b"#).hits(t) && !commandsIn(t) }
        return !taking.hits(t) && content(t).isEmpty && (step.hits(t) || back.hits(t))
    }
    /// Whether these few words go on with that very request. A phrase that names something new ("the chat with bob") may be another matter.
    static func fits(_ s: String, _ before: String) -> Bool {
        let t = core(s), new = content(t), had = content(core(before)); if taking.hits(t) { return false }
        let named = had.union(kinds(core(before)).subtracting(["message", "text", "email", "mail", "chat", "call", "comment", "post", "story", "invite"]))
        if about.hits(t) || named.isEmpty { return true }          // an answer that fills the gap
        if !new.isDisjoint(with: had), new.isSubset(of: had) && !rx(#"\bnew\w*\b"#).hits(t) || rx(#"\b(?:ones?|other|with|not|from|instead)\b"#).hits(t) { return true }
        if rx(#"^\W*(?:and|plus|also)\s+\S+(?:\s\S+)?\W*$"#).hits(s) || rx(#"\b(?:more|less|bit|little) \w+$|^(?:camera|mic|video|sound|audio) (?:on|off)$"#).hits(t) { return true }
        let one = rx(#"\b(?:ones?|version)\b"#).hits(t), telling = rx(#"\b(?:send|text|message|email|mail|dm|call|ring|phone|facetime|tell|ask|reply|ping|let|write|invite|forward)\b"#).hits(Intent.tidy(before))
        if new.isEmpty { return one || back.hits(t) || kinds(t).isEmpty || rx(#"\b(?:other|another|first|second|third|last|next|both|all)\b"#).hits(t) || kinds(t).isSubset(of: kinds(core(before)).subtracting(["text"])) && !rx(#"\bnew\w*\b"#).hits(t) }
        if rx(#"^(?:(?:a |the )?(?:bit|little|much|even|way|more|less|only|just|not|without|with|in|on|at|for|say|saying|use|its|it|make|call|name|title|tell (?:him|her|them)|say to|set|put|add|change|keep|use|im|i)\b)|\bnot\b|\b(?:too|as well|instead)$"#).hits(t) { return !(telling && one) }
        if one { return !telling }
        return back.hits(t) && !rx(#"\b(?:chat|with|folder|page|site|app)\b"#).hits(t)
    }
    /// The things a label or a sentence speaks of.
    static func nouns(_ s: String) -> Set<String> { let t = Intent.plain(s); return content(t).union(kinds(t)) }
    private static func commandsIn(_ t: String) -> Bool { rx(#"\b(?:open|go to|search|play|find)\b"#).hits(t) }
    /// The same subject, whatever is to be done with it.
    static func shares(_ s: String, _ before: [String]) -> Bool {
        let t = core(s); let w = content(t).union(kinds(t)), all = before.map { let c = core($0); return content(c).union(kinds(c)) }.reduce(Set()) { $0.union($1) }
        return !w.isDisjoint(with: all)
    }
    /// Close enough to lend a serious permission: it names what the request named, nothing new, and doesn't only want to look.
    static func sameThing(_ s: String, _ before: String) -> Bool {
        let t = core(s); if info.hits(t) || taking.hits(t) { return false }
        let w = content(t); return !w.isEmpty && w.isSubset(of: content(core(before)))
    }
    /// Said in passing: it neither ends the job nor belongs to it.
    private static func aside(_ s: String) -> Bool { let t = core(s); return info.hits(t) || rx(#"^(?:turn (?:it|the (?:volume|sound|music)) (?:up|down|off|on)|volume|mute|unmute|pause|resume|skip|scroll|louder|quieter|thanks|thank you|clear (?:that|it)|nice|cool|great|good)\b"#).hits(t) }

    private static let named: Set<String> = ["server", "video", "game", "file", "photo", "picture", "song", "message", "text", "email", "mail", "chat", "group", "channel", "post", "comment", "document", "note", "community", "account", "playlist", "folder", "essay", "download", "friend", "invite", "review", "story", "call", "meeting", "subscription", "notification", "wallpaper", "setting"]
    private static let glue: Set<String> = Set("""
    a an the my your his her their our its this that these those it them him he she they we us me you i im ive id ill is are was were be been am do does did done dont didnt have has had can could would will should may might must to of in on at for from with by as into onto off out up down over under about around through and or but if so then than not no nor yes yeah ok okay please just now again also too very really quite only even still already here there where when what which who whom whose why how all any some every each both few more most less other others another same such one ones two three four five six seven eight nine ten first second third fourth fifth last next previous top bottom left right middle big small large little new old good bad best nice cool better bigger smaller
    open go get find look see show watch play listen read check click press tap hit select choose pick type scroll wait use try keep continue carry finish start stop close leave join follow subscribe like send write make create put take give let want need help add remove delete erase move save install download update upload share invite accept allow reply respond answer turn set change switch enable disable come bring back run launch enter submit post search tell ask say said message call buy pay order sign log signed logged in
    button link page screen window tab site website app box menu icon list popup pop bar field dialog bit thing things stuff way time minute second moment today tonight tomorrow yesterday morning evening night week month year hour bit friendlier mp3 mp4 wav pdf png jpg hd contact number person guy girl version while something anything everything nothing someone anyone everyone people green red blue yellow orange purple black white grey gray pink actually instead maybe probably quickly fast quick slowly once twice until because since before after yet later soon going gonna wanna thanks thank eve jarvis hey hi hello um uh well sure right wrong correct perfect exactly fine ahead away without real done ready finished missed forgot worked works working stopped says looks look picked chose got hasnt havent wont cant isnt doesnt told
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static func single(_ w: String) -> String { w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? (w.hasSuffix("ies") ? w.dropLast(3) + "y" : String(w.dropLast())) : w }
    private static func words(_ t: String) -> Set<String> { Set(t.split(separator: " ").map { single(String($0)) }) }
    static func content(_ t: String) -> Set<String> { words(t).filter { $0.count > 1 && !named.contains($0) && !glue.contains($0) && !glue.contains($0 + "s") } }
    private static func kinds(_ t: String) -> Set<String> { words(t).intersection(named) }
}

/// The user's answers during one request, so the same thing is never asked twice. A no is final for that request; the next one starts clean.
struct Answered {
    private var job = "", yes: Set<String> = [], no: Set<String> = [], never: Set<Act> = [], gone: Date?
    /// Never covered by an earlier yes: each of these is about one particular thing.
    static let single: Set<Act> = [.send, .share, .call, .install, .discard, .trash, .erase, .money, .secure, .uninstall, .run, .quit, .power, .cancel, .block, .signIn]
    /// True or false if the user has already answered this; nil if it has to be asked. `kinds` is what the card was about, if known.
    mutating func recall(_ q: String, job j: String, kinds: Set<Act>? = nil) -> Bool? {
        if j != job { self = Answered(); job = j }
        let k = kinds ?? Safety.cards.kind(q)
        if no.contains(q) || q == Safety.webSure && no.contains(Safety.webDelete) { return false }
        // The website's own "Are you sure?" straight after the yes is the same question. Only once, so the next thing is asked about again.
        if q == Safety.webSure, let g = gone { gone = nil; if Date().timeIntervalSince(g) < 60 { return true } }
        // A no to one price or one file says nothing about another, but a no to sending holds however it is tried.
        if let k, !k.intersection(never).subtracting([.money, .erase, .trash, .discard, .secure]).isEmpty { return false }
        guard yes.contains(q), let k, !k.isEmpty, k.isDisjoint(with: Answered.single) else { return nil }
        // "Press “Allow”?" could be about anything. A yes is used again only where the card names the thing.
        return q.split(separator: " ").count > 2 ? true : nil
    }
    mutating func note(_ q: String, _ said: Bool, job j: String, kinds: Set<Act>? = nil) {
        if j != job { self = Answered(); job = j }
        if q == Safety.webDelete { gone = said ? Date() : nil }
        if said { yes.insert(q) } else { no.insert(q); never.formUnion(kinds ?? Safety.cards.kind(q) ?? []) }
    }
}
