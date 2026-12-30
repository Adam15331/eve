#if TESTING
import AppKit

/// Spoken music requests, as speech recognition writes them, and talk that must never start music.
enum ZergWordingTests {
    static let finder = "com.apple.finder", chrome = "com.google.Chrome", roblox = "com.roblox.RobloxPlayer", word = "com.microsoft.Word"
    static func said(_ a: [String: String]?) -> String { a.map { a in [a["op"], a["text"], a["to"], a["name"]].compactMap { $0 }.joined(separator: "|") } ?? "-" }
    /// Through every step the app itself takes. "-" is anything but music.
    static func hear(_ s: String, _ f: String = "com.apple.finder", _ state: String = "") -> String {
        Songs.heard("Stopped", Songs.state.app); if !state.isEmpty { Songs.heard(state, "Music") }; defer { Songs.heard("Stopped", "Music") }
        if case .act("music", let a, _, _, _)? = Model.quick(s, in: WordsTests.known, front: f) { return said(a) }; return "-"
    }
    static func run(_ t: (String, Bool) -> Void) {
        // SONGLIST: a file of "wanted <tab> sentence <tab> app in front <tab> Playing or Paused". "+" is any music, "-" is none.
        if let f = ProcessInfo.processInfo.environment["SONGLIST"], let l = try? String(contentsOfFile: f, encoding: .utf8) {
            var n = 0; for x in l.split(separator: "\n") { let p = x.components(separatedBy: "\t"); guard p.count > 1 else { continue }; n += 1; let r = hear(p[1], p.count > 2 && !p[2].isEmpty ? p[2] : finder, p.count > 3 ? p[3] : ""); if p[0] == "+" ? r == "-" : r != p[0] { print("MISS", x, "=>", r) } }; print("SONGLIST", n, "lines")
        }
        func all(_ want: String, _ l: [String], _ f: String = "com.apple.finder", _ state: String = "") { for s in l { let r = hear(s, f, state); t("wording: \(s) [\(f) \(state)] \(r)", r.lowercased() == want.lowercased()) } }
        // "Play" lost, or heard as something else.
        all("play|Blinding Lights", ["Blinding Lights.", "Hey blinding lights.", "Lay blinding lights.", "Clay Blinding Lights", "Blay Blinding Lights.", "Plate Blinding Lights.", "Pay blinding lights.", "They blinding lights.", "Playblinding lights.", "Play. Blinding Lights.", "Play play Blinding Lights.", "Play, uh, Blinding Lights.", "Um, can you lay Blinding Lights, please?", "Yo play Blinding Lights bro.", "I said play Blinding Lights.", "Put Blinding Lights on.", "Start Blinding Lights."])
        all("play|Blinding Lights|Spotify", ["Lay Blinding Lights on Spotify.", "Blinding Lights on Spotify.", "Play Blinding Lights. On Spotify.", "Open Spotify and lay Blinding Lights."]); all("play|Blinding Lights|Music", ["Clay Blinding Lights on Apple Music."]); all("play|Blinding Lights|SoundCloud", ["Plate Blinding Lights on Sound Cloud.", "Blinding Lights on SoundCloud."])
        all("play|Hello by Adele", ["Lay Hello by Adele.", "Play Hello, by Adele."]); all("play|Drake", ["Lay some Drake.", "Some Drake, please.", "Give me some Drake.", "Play something by Drake.", "Play some music by Drake."]); all("play|gym|playlist", ["Lay my gym playlist.", "Clay my gym playlist."]); all("play|chill|playlist", ["Play my chill playlist."])
        all("play", ["Lay some music.", "Pay some music.", "Some music, please.", "I want some music."]); all("play|Lay All Your Love on Me", ["Lay All Your Love on Me."]); all("next", ["Lay the next song.", "Can we skip this song?", "Switch the song."]); all("pause", ["Turn that song off.", "Pause Apple Music."]); all("resume", ["Turn the music back on.", "Resume music."])
        for s in ["Play Last Christmas.", "Play The Show Must Go On.", "Play Radio Ga Ga.", "Play Video Games by Lana Del Rey.", "Put on some jazz.", "Play The Hills.", "Put on Midnight City."] { t("wording title: \(s)", hear(s).hasPrefix("play|")) }
        for s in ["Yo, play Blinding Lights.", "Play, play Blinding Lights.", "Play Blinding Lights instead."] { t("wording comma: \(s)", said(Songs.read(Direct.trim(s), known: [:], front: finder)) == "play|Blinding Lights") }
        t("wording app first", said(Songs.read("Spotify, play Hello", known: [:], front: finder)) == "play|Hello|Spotify")
        for f in [finder, "com.spotify.client"] { all("next", ["Next one.", "Skip this."], f, "Playing"); all("pause", ["Turn it off."], f, "Playing"); all("again", ["Play it again."], f, "Playing") }
        // None of these is about music.
        all("-", ["Lay the table.", "Lay the table by the window.", "Lay me down.", "Lay it on me.", "Lay flowers.", "Lay the music on the stand.", "Clay pigeons.", "Clay Thompson.", "Plate tectonics.", "Pay Drake.", "Pay my bill on Spotify.", "Place an ad on Spotify.", "Place some music under the video.", "They let it go.", "They play Blinding Lights at every party.", "Playing music helps me focus.", "Please let it go.", "Say hello.", "Late last Christmas.",
            "Hello.", "Dreams.", "Drake.", "In the end.", "Someone like you.", "Let it be.", "Blinding Lights is my favorite song.", "Who sings Blinding Lights?", "I love Blinding Lights.", "Blinding Lights lyrics.", "Is Blinding Lights on Spotify?", "Something by Drake.", "A poster by Queen.", "I need some music for my video.", "Don't play Blinding Lights.", "Drake on YouTube.",
            "Play Fortnite.", "Play chess by myself.", "Play tennis by the river.", "Play the recording.", "Play the voice message.", "Play the timeline.", "Play a prank.", "Play with fire.", "Play around with music.", "Play dead.", "Play Stranger Things.", "Play MrBeast.", "Play Blinding Lights on YouTube.", "Play Blinding Lights on repeat.", "Play Blinding Lights at 7 pm.", "Play music for my video.", "Play the song I heard yesterday.",
            "Put on my glasses.", "Put on do not disturb.", "Put on dark mode.", "Put some clothes on.", "Throw on a jacket.", "Queue the download.", "Shuffle the slides.", "I want to hear a joke.", "I want to hear what you think.", "Start a playlist called Gym.", "Turn it off.", "Next one.", "Skip this."])
        all("-", ["Blinding Lights.", "Play Dreams.", "Play the first one.", "Play the demo.", "Lay Dreams."], chrome); all("-", ["Play Thunder.", "Play the obby.", "Dreams."], roblox); all("-", ["Next one.", "Turn it off."], word, "Playing")
        // A song's own words, out of the speakers.
        all("-", ["Blinding lights.", "Shape of you.", "Lay all your love on me.", "Some music."], finder, "Playing")
        // The second listener.
        func two(_ a: String, _ b: String) -> String { if case .act("music", let x, _, _, _)? = Songs.second(b, first: a) { return said(x) }; return "-" }
        t("wording second", two("Hey Hello by Adele", "Play Hello by Adele") == "play|Hello by Adele" && two("Lay Passion by Someone New", "Clay Passion by Someone New") == "play|Passion by Someone New"); t("wording second isn't believed", two("Lay the table", "Play the table") == "-" && two("Don't play Hello by Adele", "Play Hello by Adele") == "-" && two("Lay the table", "Clay the table") == "-")
    }
}
#endif
