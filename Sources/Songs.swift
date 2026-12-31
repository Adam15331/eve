import AppKit
import CoreAudio

/// Music without looking for buttons: the Music and Spotify apps are told directly what to play. No Claude, no clicking.
enum Songs {
    // MARK: What was asked
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func take(_ r: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    private static func hits(_ r: NSRegularExpression, _ s: String) -> Bool { take(r, s) != nil }
    private static let opened = rx(#"^(?:open|launch|start|go to|go on|bring up|pull up)(?: up)? (?:the )?(?:my )?(apple music|music|itunes|spotify|sound ?cloud)(?: app)?(?:,| and| then)+ (.+)$"#)
    private static let on = rx(#"^(.+?) (?:(?:on|in|using|with|from) (?:the |my )?(apple music|itunes|spotify|sound ?cloud)|(?:on|in|using) (?:the |my )?(music))(?: app)?$"#)
    /// "Spotify, play Hello."
    private static let toApp = rx(#"^(?:(?:on|in|using|with) )?(apple music|itunes|spotify|sound ?cloud)[, ]+((?:play|put on|shuffle|pause|skip|next|resume)\b.*)$"#)
    private static let start = #"(?:play|put on|start playing|start|turn on|blast|listen to|hear|shuffle|hit play on|press play on)"#
    private static let any = rx("^" + start + #"(?: me| us)?(?: (?:some|any|a|my|the|random|good|nice|one of my|of my))* (?:music|songs?|tunes?|jams|something|anything|playlists?)(?: on)?$|^put (?:on )?(?:some |the |my |a )?(?:music|tunes|songs?)(?: on)?$|^turn (?:some |the |my )?music on$"#)
    private static let loose = rx(#"\b(?:something|anything)\b"#), bare = rx(#"^(?:play|hit play|press play|click play|just play|play it)$"#)
    private static let pause = rx(#"^(?:pause|stop|turn off|shut off|cut|kill)(?: playing)? (?:the |this |that |my )?(?:music|songs?|tunes?|playlist|track|spotify|apple music)$|^(?:turn|shut|cut|switch) (?:the |my |this |that )?(?:music|song|spotify) off$|^switch off (?:the |my |this |that )?(?:music|song)$|^stop playing(?: (?:the |my |this )?(?:music|songs?))?$"#)
    private static let resume = rx(#"^(?:resume|unpause|continue|keep playing|carry on with|carry on playing) (?:the |this |that |my )?(?:music|song|playlist|track|spotify|apple music)$|^(?:resume|continue) playing(?: (?:the |my )?music)?$|^(?:turn|put|switch) (?:the |my )?music back on$|^(?:start|play) (?:the |my )music again$|^keep (?:the |my )?music (?:going|playing)$"#)
    private static let next = rx(#"^(?:next|skip)(?: to)?(?: the| this| that)?(?: next)? (?:song|track|tune)$|^(?:play|go to|skip to|put on)(?: the)? next (?:song|track|one)$|^(?:change|switch) (?:the|this) (?:song|track)$|^skip (?:ahead )?to the next (?:song|track|one)$|^(?:play )?(?:a |another )(?:different )?song$"#)
    private static let previous = rx(#"^(?:play |go (?:back )?to |put on )?(?:the )?(?:previous|last) (?:song|track)$|^go back (?:a|one) (?:song|track)$|^go back to the (?:song|track|one) before$"#)
    private static let again = rx(#"^(?:restart|replay|repeat) (?:the|this|that) (?:song|track)$|^play (?:this|that|the) (?:song|track) again$|^start (?:the|this) song (?:over|again)$"#)
    private static let mixed = rx(#"^shuffle(?: (?:my|the|all|some|of))*(?: (?:music|songs|library))?$"#)
    private static let what = rx(#"^(?:what|which) (?:song|track|music) is (?:this|that|playing|on|it)(?: right now| playing)?$|^what(?:'s| is) (?:(?:this|that|the) (?:song|track)(?: called| playing)?|playing|the name of (?:this|that|the) (?:song|track))$|^who (?:sings|is singing|made) (?:this|that)(?: song)?$|^who(?:'s| is) this (?:song )?by$|^what am i listening to$|^what is this (?:song|track)(?: called)?$"#)
    private static let named = rx("^" + start + #"(?: me| us)? (?:some (?:music|songs|tracks|stuff) by |some |the song |that song |the track |the album |the track called |the song called |(?:a |any )(?:song|track|tune) (?:called|by) |(?:songs|music|tracks|something|anything|stuff) by )?(.+)$"#)
    private static let list = rx(#"^(?:my |the |a )?(.+?) play ?list$|^(?:my |the |a )?play ?list (?:called |named )?(.+)$"#)
    /// Something other than music, or words only the AI can place.
    private static let other = rx(#"\b(?:games?|videos?|movies?|films?|levels?|episodes?|trailers?|podcasts?|shows?|clips?|youtube|netflix|tiktok|twitch|chess|against|with me|button|radio|station|news|first|second|last|next|something|anything|chill|sad|happy|relaxing|calm|upbeat|for (?:studying|sleep|sleeping|working|the gym))\b"#)

    /// "Play it" and "play this one" are about the screen, but "Let It Be", "This Is America" and "One Dance by Drake" are songs.
    private static let pointing = try! NSRegularExpression(pattern: #"\b(?:it|this|that|these|those|one)\b"#)
    private static func points(_ s: String) -> Bool { s.contains(" by ") ? hits(rx(#"^(?:it|this|that|these|those|(?:this|that) (?:one|song|video)|one) by\b"#), s) : hits(pointing, s) || s.split(separator: " ").count < 2 && hits(rx(#"^(?:it|this|that|these|those|one)$"#), s) }
    private static let wish = rx(#"^(?:(?:(?:can|could|may) i|let me|let'?s|i (?:wanna|want to|would like to|need to)|i'd (?:like|love) to) (?:hear|listen to)|throw on|queue(?: up)?|bump) (.+)$"#), putOn = rx(#"^(?:put|throw) (.+) on$"#)
    private static let spoken = rx(#"\b(?:you|your|yourself|me|myself|him|her|them|recordings?|voices?|messages?|audio|sounds?|more|about|what|how|why|when|if)\b"#)
    /// The second listener sometimes gets "play" right where the first heard "plate" or "pay". Only for music, which harms nothing.
    /// "Play the table" is somebody laying it, so a plain thing with "the" before it isn't believed. `first`: what the first listener heard.
    static func second(_ other: String, first: String = "") -> Model.Quick? {
        guard !other.isEmpty, !hits(refuses, first) else { return nil }
        // Two different wrong words before the same name: "lay Dreams" and "clay Dreams" were both "play Dreams".
        var o = other; if let a: [String] = take(alike, Direct.trim(first)), let b: [String] = take(alike, Direct.trim(other)), a[1].lowercased() != b[1].lowercased(), Model.plain(a[2]) == Model.plain(b[2]), !hits(rx(#"^(?:the|an?|my|your|for|down|off|out)\b"#), a[2]) { o = "play " + b[2] }
        guard let q = Model.quick(o), case .act("music", let a, _, _, _) = q else { return nil }
        if let n = a["text"], a["to"] == nil, a["name"] == nil, hits(rx(#"^(?:the|an?|my|your|this|that)\b"#), n), !sure(n), !star(n) { return nil }
        return q
    }
    private static let refuses = rx(#"\b(?:don'?t|do not|never|didn'?t|not)\b|^(?:what|why|how|when|who|where|which|is|are|was|did|does|do)\b"#)
    // MARK: Misheard first words
    /// Small words around a request that trim leaves in, and the full stops and commas that speech recognition puts inside one.
    private static let leads = rx(#"^(?:yo|bro|dude|man|mate|buddy|al ?right|right|well|um+|uh+|uhm|erm?|hmm+|oh|ah|and|then|yeah|yes|yep|quick|quickly|maybe|can we|could we|shall we|we should|i said|i just said|could you please|would you mind|i need to|you can)(?:[,.!]+ *| +(?=(?:can|could|will|would|please|just|play|playing|l?ay|clay|plate|blay|put|throw|skip|pause|stop|next|turn|start|resume|shuffle|yo|um|uh|i|let|let's|listen|hear|open|hey|eve|spotify|apple music)\b))"#)
    private static let tails = rx(#"(?:,? (?:bro|dude|yo|asap|right away|straight away|already|instead|if you can|if you could|if you don'?t mind)|, (?:man|mate|buddy|okay|ok|al ?right|will you|would you|can you|could you|yeah))$"#)
    private static let halting = rx(#"(?<=\w)[,.]* (?:um+|uh+|uhm|erm?)\b[,.]*(?= )"#), broken = rx(#"(?<=\w)[,.]+(?= (?:by|on|in|from) )|(?<=^play|^put on|^lay|^clay|^plate|^blay)[,.:…]+(?= )|^play[,.]* (?=play\b)"#)
    /// The request without them. "Spotify, play Hello" becomes "play Hello on Spotify".
    static func tidy(_ s: String) -> String {
        func cut(_ r: NSRegularExpression, _ t: String) -> String { r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
        var t = s.trimmingCharacters(in: .whitespaces)
        for _ in 0..<4 { let n = Direct.trim(cut(tails, cut(leads, t))); if n == t { break }; t = n }
        t = cut(broken, cut(halting, t.replacingOccurrences(of: #"[,.]+ by (?=\w)"#, with: " by ", options: [.regularExpression, .caseInsensitive])))
        if let m: [String] = take(toApp, t) { return Direct.trim(m[2]) + " on " + m[1] }; return t
    }
    /// Sounds like "play". `never` is no word at all. `odd` begins no other order about music. `rare` does ("pay Drake"), so it needs a famous song.
    private static let never = rx(#"^(?:blay|bley|pley|plei|plae|playe|plaay|pleigh) (.+)$"#)
    private static let odd = "lay|clay|plate|blade|flay|ley|lei|ploy", rare = "plays|pay|place|pray|slay|they|late|day|way|plates|plain|plane|plague|laid|ply|played|playing|player|replay|please"
    private static let alike = rx("^(" + odd + "|" + rare + ") (.+)$"), oddly = rx("^(?:" + odd + ")$")
    private static let someMusic = rx(#"^(?:some|a bit of|a little) (?:good |nice )?(?:music|tunes|songs)$"#), someBy = rx(#"^some (.+)$"#), orders = rx(#"^(?:play|put|throw|turn|start|shuffle|blast|hear|listen|pause|stop|skip|next|resume|queue|bump|open|find|search)\b"#)
    private static let please = rx(#"^(?:give (?:me|us)|gimme|hit me with|i (?:want|need)|i'?d like|i would like|(?:can|could|may) (?:i|we) (?:get|have)|how about|let'?s have|i'?m in the mood for|i feel like(?: listening to| hearing)?) (some .+)$"#)
    /// Songs whose names are hardly ever said for anything else: these alone, with "play" lost, are a request.
    private static let titles = keys("""
        Blinding Lights, Save Your Tears, Starboy, Can't Feel My Face, Shape of You, Thinking Out Loud, Bohemian Rhapsody, Don't Stop Me Now, We Will Rock You, Another One Bites the Dust, Radio Ga Ga, The Show Must Go On, Somebody to Love, Billie Jean, Smooth Criminal, Man in the Mirror, \
        Uptown Funk, Just the Way You Are, Locked Out of Heaven, 24K Magic, Die with a Smile, Rolling in the Deep, Someone Like You, Set Fire to the Rain, Hotline Bling, God's Plan, In My Feelings, One Dance, Shake It Off, Blank Space, Anti-Hero, Cruel Summer, You Belong with Me, Love Story, \
        Despacito, Gangnam Style, Old Town Road, Sunflower, Watermelon Sugar, Bad Guy, Birds of a Feather, Lovely, Ocean Eyes, What Was I Made For, Drivers License, Good 4 U, Vampire, Levitating, Don't Start Now, New Rules, Dance Monkey, Counting Stars, Viva La Vida, Fix You, The Scientist, \
        A Sky Full of Stars, Something Just Like This, Mr. Brightside, Seven Nation Army, Smells Like Teen Spirit, Wonderwall, Don't Look Back in Anger, Champagne Supernova, Hotel California, Stairway to Heaven, Sweet Child O' Mine, November Rain, Livin' on a Prayer, Don't Stop Believin', Eye of the Tiger, \
        Africa by Toto, Take On Me, Never Gonna Give You Up, Dancing Queen, Mamma Mia, Lay All Your Love on Me, Lay Lady Lay, Sweet Caroline, Here Comes the Sun, Hey Jude, Come Together, Yellow Submarine, Imagine by John Lennon, Hallelujah, Let Her Go, Take Me to Church, Lose Yourself, Without Me, \
        The Real Slim Shady, Rap God, Mockingbird, Empire State of Mind, Gold Digger, Sicko Mode, Goosebumps, Rockstar, Humble by Kendrick Lamar, Not Like Us, All the Stars, Lucid Dreams, Industry Baby, Crazy in Love, Single Ladies, Texas Hold 'Em, Bad Romance, Poker Face, Shallow, Abracadabra by Lady Gaga, \
        Wrecking Ball, Party in the USA, Call Me Maybe, Firework, Last Friday Night, Teenage Dream, Roar by Katy Perry, Chandelier, Cheap Thrills, Titanium, Wake Me Up, Radioactive, Believer, Whatever It Takes, Stressed Out, Heat Waves, Sweater Weather, Riptide, Pompeii, Royals, All of Me, A Thousand Years, \
        Total Eclipse of the Heart, I Will Always Love You, My Heart Will Go On, All I Want for Christmas Is You, Last Christmas, Jingle Bell Rock, Every Breath You Take, Sultans of Swing, Back in Black, Highway to Hell, Thunderstruck, Enter Sandman, Nothing Else Matters, Numb by Linkin Park, In the End, \
        Purple Rain, Superstition, Le Freak, September by Earth Wind and Fire, Stayin' Alive, I Want It That Way, Wannabe, Baby One More Time, Oops I Did It Again, Before He Cheats, Fast Car, Tennessee Whiskey, A Bar Song, Beautiful Things, Lose Control, Pink Pony Club, Good Luck Babe, Golden Hour, Running Up That Hill, \
        Murder on the Dancefloor, Rocket Man, Tiny Dancer, I'm Still Standing, Piano Man, Space Oddity, Heroes by David Bowie, Losing My Religion, Zombie by The Cranberries, Creep by Radiohead, No Surprises, Bitter Sweet Symphony, Clocks by Coldplay, Video Games by Lana Del Rey, Summertime Sadness, Waka Waka, Hips Don't Lie
        """).subtracting(phrases)
    /// Also songs, but people say these for other things too. They need something that sounds like "play" before them.
    private static let phrases = keys("Someone Like You, Whatever It Takes, Come Together, In the End, Let Her Go, Wake Me Up, Lose Control, Without Me, All of Me, Not Like Us, Lovely, Sunflower, Vampire, Firework, Rockstar, Chandelier, Titanium, Believer, Royals, Imagine, Last Christmas, Fast Car, Love Story, Bad Guy, Humble, Heroes, Zombie, Creep, Clocks, Somebody to Love, One Dance, Shallow, Radioactive, Mockingbird, Golden Hour, Beautiful Things, Hey Jude, Piano Man, Rocket Man, Heat Waves, Video Games, Poker Face, Gold Digger, Pompeii, New Rules, Goosebumps, Hallelujah, Let It Be, Let It Go, As It Was, Hello, Halo, Thriller, Beat It, Dreams, Demons, Thunder, Stay with Me, Say So, Say You Won't Let Go, Eye of the Tiger, Hotel California, Yellow Submarine, Superstition, Crazy in Love, Counting Stars, Teenage Dream, Wrecking Ball, Good Luck Babe, Take Me to Church, All the Stars, Another One Bites the Dust, Purple Rain, Man in the Mirror")
    private static let singers = keys("The Weeknd, Drake, Adele, Taylor Swift, Ed Sheeran, Billie Eilish, Bruno Mars, Beyoncé, Rihanna, Eminem, Kendrick Lamar, Kanye West, Kanye, Travis Scott, Post Malone, Dua Lipa, Ariana Grande, Justin Bieber, Lady Gaga, Katy Perry, Coldplay, Imagine Dragons, Maroon 5, OneRepublic, Linkin Park, Metallica, Nirvana, AC/DC, Guns N' Roses, The Beatles, Beatles, The Rolling Stones, Rolling Stones, Led Zeppelin, Pink Floyd, Fleetwood Mac, Michael Jackson, Elton John, David Bowie, Bob Marley, Bob Dylan, Stevie Wonder, Whitney Houston, Mariah Carey, Celine Dion, Britney Spears, Backstreet Boys, Spice Girls, ABBA, Bon Jovi, Radiohead, Arctic Monkeys, Gorillaz, Daft Punk, Calvin Harris, David Guetta, Avicii, Marshmello, The Chainsmokers, Tyler the Creator, Frank Ocean, SZA, Doja Cat, Nicki Minaj, Cardi B, Megan Thee Stallion, Lil Wayne, Lil Nas X, Lil Baby, Juice Wrld, XXXTentacion, 21 Savage, Playboi Carti, Metro Boomin, J Cole, Jay-Z, Snoop Dogg, 50 Cent, Tupac, Harry Styles, One Direction, Shawn Mendes, Sam Smith, Olivia Rodrigo, Sabrina Carpenter, Chappell Roan, Lana Del Rey, Lorde, Hozier, Noah Kahan, Zach Bryan, Morgan Wallen, Luke Combs, Bad Bunny, J Balvin, Shakira, Karol G, BTS, Blackpink, Stray Kids, NewJeans, Twenty One Pilots, Green Day, Blink 182, Foo Fighters, Red Hot Chili Peppers, Tame Impala, Lewis Capaldi, Benson Boone, Teddy Swims, Amr Diab, Fairuz, Nancy Ajram, Mozart, Beethoven, Chopin, Hans Zimmer, Ludovico Einaudi, Frank Sinatra, Elvis Presley, Johnny Cash, Dolly Parton, Alicia Keys, John Legend, Usher, Chris Brown")
    /// Singers that are also words. Only after "by".
    private static let bands = keys("Queen, Prince, Future, Kiss, Pink, Journey, Eagles, The Eagles, Oasis, Toto, Train, Genesis, The Police, The Killers, The Cure, The Doors, The Who, Sia, Seal, Sade, Madonna, Blur, Muse, Europe, Survivor, Elvis, Cher, The Weekend, Weekend, Khalid, Halsey, Logic, Paramore, Evanescence, Heart, America, Boston, Kansas, Jeff Buckley, Leonard Cohen, Passenger, John Lennon, Vance Joy, Glass Animals, Tones and I, Luis Fonsi, Psy, Rick Astley, A-ha, Neil Diamond, Tracy Chapman, Mark Ronson, Toploader, The Neighbourhood, Bastille")
    private static func key(_ s: String) -> String {
        let plain: String = s.folding(options: .diacriticInsensitive, locale: nil).lowercased().filter { (c: Character) -> Bool in c != "'" && c != "’" && c != "." }
        let words: [String] = plain.split { (c: Character) -> Bool in !c.isLetter && !c.isNumber }.map { String($0) }
        var out = ""
        for w in words where w != "the" && w != "and" {
            let many: Bool = w.count > 4 && w.hasSuffix("s") && !w.hasSuffix("ss")
            out += many ? String(w.dropLast()) : w
        }
        return out
    }
    /// "Zombie by The Cranberries" in the list is only that one, never the bare word.
    private static func keys(_ s: String) -> Set<String> { Set(s.components(separatedBy: ",").map(key).filter { !$0.isEmpty }) }
    /// The name of one song that everybody knows, with or without who sings it, or anything by a known singer.
    private static func sure(_ n: String, bare: Bool = false) -> Bool {
        if titles.contains(key(n)) || !bare && phrases.contains(key(n)) { return true }
        guard let r = n.range(of: " by ", options: [.caseInsensitive, .backwards]) else { return false }
        let x = String(n[..<r.lowerBound]), by = key(String(n[r.upperBound...])), sung = singers.contains(by) || bands.contains(by); guard !x.contains(","), !hits(talk, x) else { return false }
        if titles.contains(key(x)) || phrases.contains(key(x)) { return sung || !bare }
        // Without "play" before it, a name nobody told us about has to look like one: "Passionfruit by Drake" could be the start of a remark.
        let w = x.split(separator: " "); return sung && w.count <= 6 && !hits(rx(#"^(?:the|an?|my|your|this|that|it|one)\b"#), x) && (!bare || w.count > 1 && w.allSatisfy { $0.first!.isUppercase || $0.first!.isNumber || ["of", "the", "in", "on", "to", "a", "for", "and"].contains($0) })
    }
    private static let talk = rx(#"^(?:is|was|are|what|who|why|how|when|where|which|did|does|do|something|anything|new|any|i|he|she|they|we|you|written|sung|made|directed|inspired|concert|tickets?|posters?|find|show|tell|search|open|buy|get|download|add|send|write|look|read|google|like|love|hate|not|no|stand|pass|drive|stop)\b|\b(?:is|was|were|tickets?|concert|posters?|album|book|cover|interview|video|movie|lyrics|chords|tweet|post)\b"#)
    private static func star(_ n: String) -> Bool { singers.contains(key(n)) }
    /// The same request with "play" where it was lost or misheard, or nil if these words needn't be about music. `app`: they named the player.
    private static func mended(_ t: String, app: Bool, on: Bool) -> String? {
        if t.lowercased().hasPrefix("play") { let r = String(t.dropFirst(4)); if r.first?.isLetter == true, r.contains(" "), titles.contains(key(r)) { return "play " + r } }
        if let m: [String] = take(never, t) { return "play " + m[1] }
        if hits(orders, t) { return nil }
        // While a song is on, its own words reach the microphone: "lay all your love on me".
        guard app || !on else { return nil }
        // "Lay Lady Lay" is a song of its own. "Lay Hello by Adele" isn't.
        let m: [String]? = take(alike, t), whole = titles.contains(key(t.components(separatedBy: " by ")[0])) && sure(t, bare: true)
        if whole || m == nil && sure(t, bare: !app) || hits(someMusic, t) || app && star(t) { return "play " + t }
        if let m: [String] = take(someBy, t), star(m[1]) { return "play " + t }
        if let m: [String] = take(please, t), hits(someMusic, m[1]) || star(String(m[1].dropFirst(5))) { return "play " + m[1] }
        guard let m, !hits(rx(#"^(?:pigeons?\b|(?:me |it |him |her |them )?(?:down|off|out|low)\b)"#), m[2]) else { return nil }
        let p = "play " + m[2], n = take(named, p)?[1] ?? m[2]
        if !hits(oddly, m[1]) { return sure(n, bare: true) || ["pay", "plays", "place", "plates", "ply", "please"].contains(m[1].lowercased()) && hits(someMusic, m[2]) ? p : nil }
        return sure(n) || app || star(n) || hits(any, p) && !hits(rx(#"^(?:the|something|anything)\b"#), m[2]) || hits(rx(#" play ?list$"#), p) || hits(next, p) || hits(again, p) ? p : nil
    }
    /// Things that are played or put on and aren't songs. A song everybody knows is let through before this is asked.
    private static let thing = rx(#"\b(?:recordings?|voice ?mails?|voice|messages?|memos?|audio|files?|sound effects?|sounds?|animations?|slide ?shows?|slides?|presentations?|demos?|previews?|simulations?|tutorials?|lessons?|lectures?|interviews?|speech|streams?|live ?streams?|match|highlights?|replay|rounds?|scenes?|chapters?|seasons?|series|ads?|adverts?|gifs?|reels?|shorts|documentar(?:y|ies)|cartoons?|anime|commercials?|audio ?books?|books?|meeting|macro|script|code|webinar|track ?pad|screen|tab|page|link|post|results?|thumbnail|notes?|ring ?tones?|alarm|timer|cds?|dvds?|story|stories|notifications?|timeline|project)\b"#)
    private static let idiom = rx(#"^(?:by|along|dead|nice|fair|fetch|ball|catch|tag|house|cool|dumb|safe|pretend|favou?rites|hooky|music|songs?|it|is|was|are|isn'?t|has|stops|store|time ?|dates?|dough|doh|ground|area|from|which|who|where|against|off|until|till|mode|and|or|any|whatever|nothing|everything|all|both|hide and seek|truth or dare|tic ?tac ?toe|doctor|host|hard|friends|wednesday|dungeons and dragons)\b|^(?:around|back|up|down|on|out|to|for|with|at|in)(?:$| (?:with|the|my|me|him|her|us|them|a|an|it|this|that|here|there|fun|real|keeps|money|time|home|school|work|\d+)\b)|^(?:that|about|i|we|you|he|she|they)(?= )|^my\b|\bfavou?rites?\b|\b(?:liked|latest|newest|trending)\b|^the (?:new|top|best|most|other|whole|rest|same|one|thing|part|bit|start|beginning|end|middle|left|right|big|blue|red|green)\b"#)
    private static let sport = rx(#"\b(?:football|soccer|basketball|baseball|tennis|golf|cricket|rugby|hockey|volleyball|badminton|ping pong|table tennis|pool|darts|bowling|cards|poker|blackjack|uno|monopoly|checkers|snake|sudoku|solitaire|wordle|tetris|trivia|charades|hangman|pac-? ?man|fortnite|valorant|gta|fifa|call of duty|warzone|among us|rocket league|league of legends|overwatch|counter-? ?strike|apex legends|candy crush|clash (?:royale|of clans)|brawl stars|geometry dash|subway surfers|super mario|mario kart|zelda|pok[eé]mon|sonic|terraria|stardew|the sims|sims|genshin|elden ring|halo infinite|halo (?:2|3|4|5)|minecraft|roblox|adopt me|blox fruits|fall guys|flappy bird|angry birds|the (?:guitar|piano|drums|violin|flute)|(?:guitar|piano|drums) with|mr\.? ?beast|pewdiepie|sidemen|stranger things|the office|breaking bad|game of thrones|squid game|frozen|shrek|moana|toy story|star wars|harry potter|spider-? ?man|the avengers|the simpsons|family guy|peppa pig|lion king|avengers|just dance|guitar hero|splatoon|doom|portal|the last of us|cocomelon|bluey|paw patrol)\b"#)
    /// Speech recognition writes names with capitals. "Play the timeline" and "play with fire" have none, "Play The Hills" and "Play With Fire" do.
    private static let common = try! NSRegularExpression(pattern: #"^(?:the|an?) [^A-Z]*$|^(?:with|as|at|on|in|what|for|to|if|when|how)\b"#), capital = try! NSRegularExpression(pattern: #"[A-Z0-9]"#)
    private static let style = rx(#"^(?:[a-z-]+ )?(?:jazz|rock|pop|rap|hip[- ]?hop|r ?& ?b|country|classical|metal|punk|soul|blues|reggae|reggaeton|house|techno|edm|lo-?fi|k-?pop|afrobeats?|drill|trap|disco|funk|folk|gospel|indie|opera|piano|beats|music|songs|tunes)(?: (?:music|songs|beats|tunes))?$"#)
    /// How, where or when to play it. The AI sorts that out.
    private static let extra = rx(#"\bon (?:my |the |our )?(?:repeat|loop|shuffle|tv|telly|phone|iphone|ipad|watch|speakers?|home ?pod|alexa|sonos|headphones|air ?pods|website|page|site|screen|internet|browser|chrome|safari|google|piano|guitar|drums|violin|flute)\b|\b(?:in the (?:background|car|kitchen|bedroom|living room|park|garden|browser)|at (?:full|low|half|max|a |\d).*|loudly|quietly|twice|again|tomorrow|tonight|later|in (?:\d+|an?|five|ten|two|half) (?:minutes?|hours?|seconds?|an hour)|after (?:this|that)|full screen|from \d.*|by (?:myself|yourself|ourselves|ear|accident|mistake|hand|default|the (?:rules|river|book|door|window|pool|sea)|\w+ing|monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow))$"#)
    /// "Put on my glasses" and "put on dark mode".
    private static let worn = rx(#"^(?:the|an?|your|his|her|it|weight|make-? ?up|hold|speaker|mute|clothes|shoes|socks|do not disturb|focus|captions?|subtitles?|bluetooth|wi-? ?fi|vpn|caps lock)\b|\b(?:mode|glasses|lights?|kettle|coat|jacket|hat|captions|subtitles|filter|effects?|cards?|deck|list|order|apps?)$"#)
    /// Apps for work and talking. Nothing in them is played by its name, so "play Dreams" there is a song.
    private static let work = ["com.anthropic.", "com.openai.", "com.microsoft.", "net.whatsapp.", "com.hnc.discord", "com.tinyspeck.", "us.zoom."]
    /// What those apps do play.
    private static let theirs = rx(#"\b(?:recordings?|slide ?shows?|slides?|presentation|animations?|transitions?|messages?|voice|notes?|audio|sounds?|meeting|file|clip|gifs?|status|code|script|macro|from (?:the )?(?:start|beginning|current))\b"#)
    private static let nextOne = rx(#"^(?:(?:the )?next one|skip (?:that|this|it)(?: one)?|another one|skip to the next one|next track|change it|play another one|play the next one)$"#), lastOne = rx(#"^(?:(?:go back to |play )?the (?:previous|last) one|(?:go back to )?the one before)$"#)
    private static let offNow = rx(#"^(?:turn (?:it|that|this) off|turn off (?:that|this|it)|shut (?:it|that) off|pause (?:it|that|this))$"#), onceMore = rx(#"^(?:play (?:it|this|that)(?: one)? again|start (?:it|this) (?:over|again)|repeat (?:it|this|that)(?: one)?|replay (?:it|this|that))$"#)
    /// The step that does it, or nil if these words aren't plainly about music. `front` is the app in use.
    static func read(_ s: String, known: [String: String], front: String, state: State = Songs.state) -> [String: String]? {
        let o = heardAs(s, known: known, front: front, state: state)
        // SoundCloud is a website. Only a song can be looked up there; the rest needs a look at the page.
        return o?["name"] == "SoundCloud" && (o?["op"] != "play" || o?["text"] == nil || o?["to"] != nil) ? nil : o
    }
    private static func heardAs(_ s: String, known: [String: String], front: String, state: State) -> [String: String]? {
        guard s.count < 140 else { return nil }; var t = tidy(s), app = "", show = false, soft = false; guard t.count < 100 else { return nil }
        func which(_ n: String) -> String { n.lowercased() == "spotify" ? "Spotify" : n.lowercased().hasPrefix("sound") ? "SoundCloud" : "Music" }
        if let m = take(opened, t) { app = which(m[1]); t = Direct.trim(m[2]); show = true }
        var told = show || !app.isEmpty        // a player by its full name; "music" alone can mean anything
        if let m: [String] = take(on, t), !hits(any, t) { told = told || !m[2].isEmpty; app = which(m[2].isEmpty ? m[3] : m[2]); t = m[1] }
        if let m = mended(t, app: told, on: state.on) { t = m }
        // Other ways to ask for a song.
        if let m: [String] = take(wish, t) { if !hits(spoken, m[1]) { t = "play " + m[1]; soft = true } }
        else if let m: [String] = take(putOn, t) {
            // "Put the lights on" is no song.
            let sung: Bool = m[1].contains(" by ") || hits(rx("^some "), m[1]), playing: Bool = state.on || state.paused || !app.isEmpty
            if sung || playing || sure(m[1]) { t = "play " + m[1]; soft = true }
        }
        func act(_ op: String, _ text: String = "", list: Bool = false) -> [String: String] { var o = ["op": op]; if !text.isEmpty { o["text"] = text }; if !app.isEmpty { o["name"] = app }; if show { o["look"] = "yes" }; if list { o["to"] = "playlist" }; return o }
        let inside = !app.isEmpty || players.values.contains(front), web = Safety.isBrowser(front)
        if hits(any, t) { return web && !inside && hits(loose, t) ? nil : act(hits(rx("^shuffle"), t) ? "shuffle" : "play") }
        if hits(bare, t) { return inside ? act("play") : nil }
        if hits(pause, t) { return act("pause") }; if hits(resume, t) { return act("resume") }; if hits(next, t) { return act("next") }
        if hits(previous, t) { return act("previous") }; if hits(again, t) { return act("again") }; if hits(mixed, t) { return act("shuffle") }
        if hits(what, t) { return state.on || inside ? act("what") : nil }
        // One word, and only while there is music it can be about.
        if state.on || inside, !web || state.on { switch t.lowercased() { case "pause", "pause it": return act("pause"); case "skip", "skip it", "skip this", "skip this one": return act("next"); default: break } }
        // "Next one" and "turn it off" while they listen and nothing in front could be meant.
        if inside || state.on && (Places.desk.contains(front) || !web && !front.lowercased().hasPrefix("com.microsoft.") && work.contains(where: front.lowercased().hasPrefix)) {
            if hits(nextOne, t) { return act("next") }; if hits(lastOne, t) { return act("previous") }; if state.on, hits(offNow, t) { return act("pause") }; if hits(onceMore, t) { return act("again") }
        }
        if state.paused || inside, ["resume", "unpause", "keep playing", "unpause it", "resume it"].contains(t.lowercased()) { return act("resume") }
        guard let n = take(named, t)?[1], n.split(separator: " ").count <= 9 else { return nil }
        let verb = t.lowercased(), asks = verb.hasPrefix("hear") || verb.hasPrefix("listen"), puts = verb.hasPrefix("put"), by = n.range(of: " by ", options: .caseInsensitive) != nil
        if let l = take(list, n) { let x = l[1].isEmpty ? l[2] : l[1]; return (hits(other, x) && !(hits(rx("^my "), n) && !hits(rx(#"\b(?:videos?|youtube|podcasts?|games?)\b"#), x)) || points(x)) && x.split(separator: " ").count < 2 || hits(rx("^start (?:a|an|the|my)? ?(?:new )?play ?list"), t) || hits(extra, x) ? nil : act("play", x, list: true) }
        // "Play Minecraft" opens a game, and "play Dreams" inside one is about the game.
        guard hits(rx("^(?:play|put on|start|turn on|listen to|shuffle|blast|hear)\\b"), t), known[Model.plain(n)] == nil else { return nil }
        // A song everybody knows, whatever words are in its name. On a website it could still be the video there.
        let home = inside || state.on || state.paused || Places.desk.contains(front) || front.hasPrefix("com.apple.") || !web && work.contains(where: front.lowercased().hasPrefix)
        if by || !web || inside, by || home || titles.contains(key(n)), sure(n) { return act("play", n) }
        guard hits(rx("^(?:play|put on|start playing|listen to|shuffle|blast|hear)\\b"), t), !hits(other, n), !points(n), !hits(thing, n), !hits(idiom, n), !hits(sport, n), !hits(extra, n), !(asks && hits(spoken, n)), !((puts || verb.hasPrefix("shuffle") || verb.hasPrefix("blast")) && hits(worn, n)) else { return nil }
        // "Put some clothes on" and "I want to hear a joke": these verbs need something that looks like music. In a player, or with one named, everything does.
        if !inside, !by, !star(n), hits(common, n) || (soft || asks || !verb.hasPrefix("play") && !verb.hasPrefix("start")) && !hits(capital, n) && !hits(style, n) { return nil }
        guard by || home, !(work.contains(where: front.lowercased().hasPrefix) && !inside && !state.on && !state.paused && hits(theirs, n)) else { return nil }
        return act("play", n)
    }

    // MARK: What is playing
    struct State { var on = false, paused = false, app = "" }
    static let players = ["Music": "com.apple.Music", "Spotify": "com.spotify.client"]
    private(set) static var state = State()
    /// Both apps tell everyone when they start, stop or change song. Nothing has to be asked for.
    static func follow() {
        for (app, n) in [("Music", "com.apple.Music.playerInfo"), ("Spotify", "com.spotify.client.PlaybackStateChanged")] {
            DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { heard($0.userInfo?["Player State"] as? String ?? "", app) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.bundleIdentifier == players[state.app] { state = State() }
        }
    }
    /// When a player last said that something began.
    private(set) static var changed = Date.distantPast
    static func heard(_ s: String, _ app: String) { if s == "Playing" { changed = Date() }; if s == "Playing" { state = .init(on: true, app: app) } else if app == state.app || !state.on { state = .init(on: false, paused: s == "Paused", app: app) } }

    /// Songs out of the Mac's own speakers reach the microphone, and nobody means the words in them. Then only what is clearly an order counts.
    static func lyrics(_ s: String, answering: Bool, clear: Bool = false) -> Bool {
        guard state.on, !answering, !clear, speakers() else { return false }; return !forEve(s)
    }
    private static let calls = rx(#"^(?:(?:ok|okay|hey|hi|um|uh|so|please)[, ]+)*(?:eve|jarvis|can you|could you|will you|would you|please)\b|\b(?:eve|please)[.!?]*$"#)
    static func forEve(_ s: String) -> Bool { hits(calls, s) || Voice.command(s) || Model.quick(s) != nil || Model.commands(Direct.trim(s)) }
    #if TESTING
    static var loud: Bool?
    #endif
    static func speakers() -> Bool {
        #if TESTING
        if let loud { return loud }
        #endif
        func get(_ o: AudioObjectID, _ k: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
            var a = AudioObjectPropertyAddress(mSelector: k, mScope: scope, mElement: kAudioObjectPropertyElementMain), v: UInt32 = 0, n = UInt32(4)
            return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v : nil
        }
        guard let d = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) else { return true }
        if let t = get(d, kAudioDevicePropertyTransportType), t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE { return false }
        return get(d, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput) != 0x6864706E        // "hdpn": headphones in the socket
    }

    // MARK: Doing it
    #if TESTING
    static var fake: (([String]) -> String)?
    #endif
    private static func ask(_ app: String, _ body: [String], _ words: [String] = [], stop: @escaping () -> Bool) throws -> String {
        guard !stop() else { throw Fail(Tools.halted) }        // a newer song came first
        #if TESTING
        if let fake { return fake([app, body.first ?? ""] + words) }
        #endif
        // The song, once it really plays. Songs from the cloud take a moment.
        // For a moment after a change there is no song at all, or still the one before it.
        let key = app == "Music" ? "persistent ID" : "id"
        let now = ["on mark()", "tell application \"\(app)\"", "try", "return (\(key) of current track) as text", "end try", "end tell", "return \"\"", "end mark", "on now()", "return my fresh(\"\", 0)", "end now",
            "on fresh(old, most)", "tell application \"\(app)\"", "repeat with i from 1 to 60", "try", "if player state is playing and (i > most or my mark() is not old) then return (name of current track) & tab & (artist of current track)", "end try", "delay 0.1", "end repeat", "end tell", "return \"\"", "end fresh"]
        return try Native.tell(now + ["on run argv", "tell application \"\(app)\""] + body + ["end tell", "end run"], words, app: app, stop: stop)
    }
    /// The app's name, if this is the Mac saying that eve may not control it.
    static func locked(_ why: String) -> String? { guard let r = why.range(of: "isn't allowed to control ") else { return nil }; return String(why[r.upperBound...].prefix { $0 != "." }) }
    struct Hit { var id: String, name: String, by: String, list: Bool }
    /// How well a name fits what was heard, from 0 to 1. Spelling and small words don't count.
    static func fit(_ want: String, _ name: String) -> Double {
        func w(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["the", "a", "my", "and", "of"].contains($0) }.map { $0.count > 4 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 } }        // "blinding light" is "Blinding Lights"
        let a = w(want), b = w(name); guard !a.isEmpty, !b.isEmpty else { return want.lowercased() == name.lowercased() ? 1 : 0 }
        if a == b || a.joined() == b.joined() { return 1 }
        let same = Double(a.filter(b.contains).count); if same == Double(a.count) { return 0.7 + 0.25 * same / Double(b.count) }; return 0.6 * same / Double(max(a.count, b.count))
    }
    static func best(_ want: String, _ all: [Hit], list: Bool) -> Hit? {
        var name = want, by = ""; if !list, let r = want.range(of: " by ", options: [.caseInsensitive, .backwards]) { name = String(want[..<r.lowerBound]); by = String(want[r.upperBound...]) }
        func score(_ h: Hit) -> Double {
            if h.list { return by.isEmpty ? fit(name, h.name) - (list ? 0 : 0.05) : 0 }; if list { return 0 }
            if !by.isEmpty { return min(fit(name, h.name), fit(by, h.by)) }; return max(fit(name, h.name), fit(name, h.by) - 0.02, fit(name, h.name + " " + h.by) - 0.1)
        }
        return all.map { ($0, score($0)) }.filter { $0.1 >= 0.68 }.max { $0.1 < $1.1 }?.0
    }
    /// Their playlists, and the songs of theirs that fit.
    private static func library(_ isList: Bool) -> [String] {
        ["set o to \"\"", "set a to persistent ID of playlists", "set b to name of playlists", "repeat with i from 1 to count of a", "set o to o & \"L\" & tab & (item i of a) & tab & (item i of b) & tab & linefeed", "end repeat"]
            + (isList ? [] : ["try", "set f to (search library playlist 1 for (item 1 of argv))", "if (count of f) > 40 then set f to items 1 thru 40 of f", "repeat with x in f", "set o to o & \"S\" & tab & (persistent ID of x) & tab & (name of x) & tab & (artist of x) & linefeed", "end repeat", "end try", "try", "set o to o & \"C\" & tab & (persistent ID of current track) & tab & (name of current track) & tab & (artist of current track) & linefeed", "end try"]) + ["return o"]
    }
    /// The song in the player is the one asked for: the whole title, and the singer if one was named.
    static func loaded(_ want: String, _ name: String, _ by: String) -> Bool {
        if fit(want, bare(name)) == 1 || fit(want, name) == 1 { return true }
        guard let r = want.range(of: " by ", options: [.caseInsensitive, .backwards]) else { return false }
        return fit(String(want[..<r.lowerBound]), bare(name)) == 1 && fit(String(want[r.upperBound...]), by) >= 0.68
    }
    /// The words ask for one song by its name.
    static func named(_ s: String) -> Bool { if case .act("music", let a, _, _, _)? = Model.quick(s) { return a["op"] ?? "play" == "play" && a["to"] != "playlist" && a["text"]?.isEmpty == false }; return false }
    /// The lookups for a song, started in the short silence after the request. Used only if exactly that is then asked for.
    final class Early: @unchecked Sendable {
        private static let lock = NSLock(); private static var last: Early?
        let store: Store; private let text: String, app: String, at = Date(), done = DispatchSemaphore(value: 0); private var got: String?
        private init(_ t: String, _ a: String, _ page: Bool) {
            text = t; app = a; store = Store(t); guard a == "Music", Early.can else { done.signal(); return }
            let part = t.range(of: " by ", options: .caseInsensitive).map { String(t[..<$0.lowerBound]) } ?? t, born = Date()
            DispatchQueue.global(qos: .userInitiated).async { self.got = try? Songs.ask("Music", Songs.library(false), [part], stop: { Date().timeIntervalSince(born) > 4 }); self.done.signal()
                // The page is only loaded early while nobody else is using Music, and nothing newer was said.
                if page { Songs.ahead(t, self.got, self.store) { Early.lock.withLock { Early.last === self } } } }
        }
        /// Asking the Music app would open it, so only when it is open.
        private static var can: Bool {
            #if TESTING
            return Songs.fake != nil
            #else
            return Songs.open
            #endif
        }
        /// `s`: what was said. Looks nothing up twice.
        static func begin(_ s: String, page: Bool = true) {
            guard case .act("music", let a, _, _, _)? = Model.quick(s), a["op"] ?? "play" == "play", a["to"] != "playlist", let t = a["text"]?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return }
            let app = players[a["name"] ?? ""] != nil || a["name"] == "SoundCloud" ? a["name"]! : choose()
            if lock.withLock({ last.map { $0.text == t && $0.app == app && Date().timeIntervalSince($0.at) < 6 } ?? false }) { return }
            let e = Early(t, app, page); lock.withLock { last = e }
        }
        static func take(_ t: String, _ app: String) -> Early? { lock.withLock { defer { last = nil }; return last.flatMap { $0.text == t && $0.app == app && Date().timeIntervalSince($0.at) < 8 ? $0 : nil } } }
        func library() -> String? { done.wait(timeout: .now() + 2) == .timedOut ? nil : got }
    }
    static func run(_ a: [String: Any], stop: @escaping () -> Bool) throws -> String {
        let op = (a["op"] as? String ?? "play").lowercased(), text = (a["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let given = a["name"] as? String ?? "", app = players[given] != nil || given == "SoundCloud" && !text.isEmpty ? given : choose(); want = nil; guard !stop() else { throw Fail(Tools.halted) }
        func playing(_ r: String, _ lead: String = "Playing ") throws -> String {
            let p = r.trimmingCharacters(in: .newlines).components(separatedBy: "\t"); guard let n = p.first, !n.isEmpty else { throw Fail("\(app) was told to play, but nothing is playing. It may need a sign-in, or have no songs.") }
            return lead + Safety.short(n, 50) + (p.count > 1 && !p[1].isEmpty ? " by " + Safety.short(p[1], 40) : "") + "."
        }
        let front = a["look"] as? Bool == true || a["look"] as? String == "yes" ? ["activate"] : []
        switch op {
        case "pause", "stop": _ = try ask(app, ["pause"], stop: stop); return "Paused."
        case "resume": return try playing(try ask(app, ["play", "return my now()"], stop: stop))
        case "next": return try playing(try ask(app, ["set was to my mark()", "next track", "if player state is not playing then play", "return my fresh(was, 15)"], stop: stop))
        case "previous": return try playing(try ask(app, [app == "Music" ? "back track" : "previous track", "if player state is not playing then play", "delay 0.2", "return my now()"], stop: stop))
        case "again": return try playing(try ask(app, ["set player position to 0", "play", "return my now()"], stop: stop))
        case "what":
            let r = try ask(app, ["if player state is not playing then return \"\"", "return my now()"], stop: stop); return r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nothing is playing." : try playing(r, "This is ")
        case "play" where text.isEmpty, "shuffle" where text.isEmpty:
            if app == "Spotify" { return try playing(try ask(app, front + (op == "shuffle" ? ["set shuffling to true"] : []) + ["play", "return my now()"], stop: stop)) }
            // Whatever was on last goes on. With nothing to go on with, it is a song of theirs, and more after it.
            let more = ["set was to my mark()", "set shuffle enabled to true", "try", "play (some track of library playlist 1)", "on error", "repeat with p in user playlists", "if (count of tracks of p) > 0 then", "play p", "exit repeat", "end if", "end repeat", "end try", "return my fresh(was, 15)"]
            return try playing(try ask(app, front + (op == "shuffle" ? more : ["if player state is playing then return my now()", "try", "play", "end try", "repeat 10 times", "if player state is playing then return my now()", "delay 0.1", "end repeat"] + more), stop: stop))
        case "play", "shuffle":
            let isList = a["to"] as? String == "playlist", early = isList || op != "play" ? nil : Early.take(text, app), store = isList ? nil : early?.store ?? Store(text)
            if app != "Music" {
                let here = NSWorkspace.shared.urlForApplication(withBundleIdentifier: players["Spotify"]!) != nil
                if !isList { want = wanted(text, app, store?.songs() ?? [], spotify: here) }
                throw Fail(app == "SoundCloud" ? "SoundCloud can't be told a name directly. Use open_url https://soundcloud.com/search/sounds?q= with the words, then click Play beside the song." : "Spotify can't be told a name directly. Use open_url spotify:search: with the words, then click Play.")
            }
            let part = text.range(of: " by ", options: .caseInsensitive).map { String(text[..<$0.lowerBound]) } ?? text
            let known = early?.library(), later = known == nil ? [] : front        // looked up while they were still finishing the sentence
            let raw = try known ?? ask(app, front + library(isList), [part], stop: stop)
            let all = raw.components(separatedBy: "\n").compactMap { l -> Hit? in let p = l.components(separatedBy: "\t"); return p.count > 3 && p[0] != "C" ? .init(id: p[1], name: p[2], by: p[3], list: p[0] == "L") : nil }
            // Already in the player, playing or paused: it only has to be started. Its name is in the player's bar too, where pressing it does nothing.
            if op == "play", !isList, let c = raw.components(separatedBy: "\n").map({ $0.components(separatedBy: "\t") }).first(where: { $0.count > 3 && $0[0] == "C" }), loaded(text, c[2], c[3]) {
                return try playing(try ask(app, later + ["set player position to 0", "play", "return my now()"], stop: stop))
            }
            guard let h = best(text, all, list: isList) else {
                if isList { throw Fail("There is no playlist called \(text). Their playlists: " + all.filter(\.list).prefix(30).map(\.name).joined(separator: ", ") + ". If one of these is what they said, play it. Otherwise only say there is no such playlist, and look nowhere else.") }
// Music opens its own search while Claude is still being told.
                let w = wanted(text, app, store?.songs() ?? []); want = w
                #if !TESTING
                if a["beside"] == nil, let u = URL(string: w.url) { Songs.show(u) }
                #endif
                throw Fail("\(text) isn't in their own songs, so Music is now showing it, or its search for it. In one go: open_app Music, wait_for the title, then click the song's title with count=2. No need to look first or type anything.")
            }
            let r = try ask(app, later + ["set was to my mark()"] + (op == "shuffle" ? ["set shuffle enabled to true"] : []) + [h.list ? "play (first playlist whose persistent ID is (item 1 of argv))" : "play (first track of library playlist 1 whose persistent ID is (item 1 of argv))", "return my fresh(was, 12)"], [h.id], stop: stop)
            let s = try playing(r); return h.list ? "Playing \(Safety.short(h.name, 40))." : s
        default: throw Fail("Use play, pause, resume, next, previous, again, shuffle or what.")
        }
    }
    static var open: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: players["Music"]!).isEmpty }
    /// The app they are listening to, else the one that is open, else the one they put on this Mac themselves.
    private static func choose() -> String {
        if !state.app.isEmpty { return state.app }; let open = players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.value).isEmpty }.map(\.key)
        if open.count == 1 { return open[0] }; return NSWorkspace.shared.urlForApplication(withBundleIdentifier: players["Spotify"]!) != nil ? "Spotify" : "Music"
    }
}
