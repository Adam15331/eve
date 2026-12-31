#if TESTING
import AppKit
import AVFoundation

enum SongsTests {
    static func run(_ t: (String, Bool) -> Void) {
        let known = ["minecraft": "Minecraft", "roblox": "Roblox", "music": "Music", "word": "Microsoft Word", "googlechrome": "Google Chrome", "chrome": "Google Chrome"], finder = "com.apple.finder", chrome = "com.google.Chrome", roblox = "com.roblox.RobloxPlayer"
        func r(_ s: String, _ f: String = "com.apple.finder", on: Bool = false, paused: Bool = false) -> String {
            guard let m = Songs.read(Direct.trim(s), known: known, front: f, state: .init(on: on, paused: paused, app: on || paused ? "Music" : "")) else { return "-" }
            return [m["op"], m["text"], m["to"], m["name"], m["look"]].compactMap { $0 }.joined(separator: "|")
        }
        for s in ["play music", "Play some music.", "hey eve, can you play some music please", "put on some music", "put some music on", "turn on some music", "play a song", "play me some tunes", "start the music", "play something", "play one of my playlists", "I want to listen to some music", "turn the music on"] { t("songs any: \(s) \(r(s))", r(s) == "play") }
        for f in [chrome, roblox, "com.microsoft.Word"] { t("songs any in \(f)", r("play some music", f) == "play") }
        for s in ["open music and play a playlist", "open the music app and hit play", "open up apple music, then play some music", "Open Music and hit play on a playlist"] { t("songs opened: \(s) \(r(s))", r(s) == "play|Music|yes") }
        t("songs opened with a list", r("open music and play my gym playlist") == "play|gym|playlist|Music|yes"); t("songs on spotify \(r("play some music on spotify"))", r("play some music on spotify") == "play|Spotify")
        for (s, w) in [("play my gym playlist", "play|gym|playlist"), ("play the playlist called road trip", "play|road trip|playlist"), ("play Blinding Lights by The Weeknd", "play|Blinding Lights by The Weeknd"), ("play some Drake", "play|Drake"), ("play 1999", "play|1999"), ("play songs by Adele", "play|Adele"), ("shuffle my music", "shuffle"), ("shuffle my gym playlist", "-"),
            ("pause the music", "pause"), ("stop the music", "pause"), ("turn off the music", "pause"), ("turn the music off", "pause"), ("next song", "next"), ("skip this song", "next"), ("play the next song", "next"), ("play the last song", "previous"), ("play that song again", "again"), ("resume the music", "resume")] { t("songs: \(s) \(r(s))", r(s) == w || s.hasPrefix("shuffle my gym") && r(s).hasPrefix("play")) }
        for s in ["pause", "skip", "what song is this", "who sings this"] { t("songs while on: \(s)", r(s, on: true) != "-" && r(s, chrome) == "-" && r(s, roblox) == "-") }
        t("songs resume", r("resume", paused: true) == "resume" && r("resume") == "-")
        for s in ["play minecraft", "play roblox", "play the video", "play it", "play this", "play the first one", "play a game", "play a video on youtube", "play chess", "play against the computer", "play episode 4", "play something chill", "don't play music", "what is music", "find some music for my video", "write a song", "play the trailer", "stop", "open music", "pause the video", "skip the ad", "next", "play"] { t("songs not: \(s) \(r(s))", r(s) == "-") }
        for s in ["play Dreams", "play MrBeast"] { t("songs not in a game or on a page: \(s)", r(s, roblox) == "-" && r(s, chrome) == "-") }

        let some = ["youtube": "YouTube", "music": "Music", "microsoftword": "Microsoft Word", "googlechrome": "Google Chrome"]
        func both(_ s: String) -> Int { if case .several(let a)? = Model.quick(s, in: some, front: "com.apple.finder") { return a.count }; return 0 }
        t("songs with an app", both("open microsoft word and play some music") == 2); for s in ["open google chrome and play a song", "go to youtube.com and play a song"] { t("songs elsewhere: \(s)", both(s) == 0) }

        // Which one is meant.
        typealias H = Songs.Hit; let all = [H(id: "1", name: "Gym 💪", by: "", list: true), H(id: "2", name: "Road Trip 2026", by: "", list: true), H(id: "3", name: "Blinding Lights", by: "The Weeknd", list: false), H(id: "4", name: "Blinding Lights (Cover)", by: "Someone", list: false), H(id: "5", name: "Hello", by: "Adele", list: false), H(id: "6", name: "Library", by: "", list: true)]
        for (w, l, id) in [("gym", true, "1"), ("road trip", true, "2"), ("blinding lights", false, "3"), ("blinding lights by the weeknd", false, "3"), ("adele", false, "5"), ("hello by drake", false, "-"), ("study", true, "-"), ("jim's holiday mix", false, "-"), ("hello", true, "-")] { t("songs best: \(w)", (Songs.best(w, all, list: l)?.id ?? "-") == id) }

        // On a pretend Music app.
        var told: [[String]] = [], out = ["Hello\tAdele\n"]; Songs.fake = { told.append($0); return out.count > 1 ? out.removeFirst() : out[0] }; defer { Songs.fake = nil; Songs.loud = nil; Songs.heard("Stopped", "Music") }
        func go(_ a: [String: Any]) -> String { do { return try Songs.run(a, stop: { false }) } catch { return "bad: " + ((error as? Fail)?.m ?? "\(error)") } }
        var o = go(["op": "play", "name": "Music"]); t("songs play: \(o)", o == "Playing Hello by Adele." && told.count == 1)
        out = [""]; o = go(["op": "play", "name": "Music"]); t("songs silent is said: \(o)", o.hasPrefix("bad: ") && o.contains("nothing is playing"))
        out = ["L\t1\tGym 💪\t\nL\t6\tLibrary\t\n", "Hello\tAdele\n"]; told = []; o = go(["op": "play", "text": "gym", "to": "playlist", "name": "Music"]); t("songs playlist: \(o)", o == "Playing Gym 💪." && told.last?.last == "1")
        out = ["L\t1\tGym 💪\t\n"]; o = go(["op": "play", "text": "study", "to": "playlist", "name": "Music"]); t("songs no such list: \(o)", o.contains("no playlist called study") && o.contains("Gym"))
        out = ["\n"]; o = go(["op": "what", "name": "Music"]); t("songs nothing on", o == "Nothing is playing.")
        o = go(["op": "dance", "name": "Music"]); t("songs unknown", o.hasPrefix("bad: "))

        for f in ["com.anthropic.claudefordesktop", "com.microsoft.Word", "net.whatsapp.WhatsApp"] { t("songs by name in \(f)", r("play Blinding Lights", f) == "play|Blinding Lights" && r("play Dreams", f) == "play|Dreams"); for s in ["play the voice message", "play the slideshow", "play from the start", "play the recording"] { t("songs not theirs in \(f): \(s)", r(s, f) == "-") } }
        for (s, w) in [("Play Let It Be", "Let It Be"), ("Play This Is America", "This Is America"), ("Play One Dance by Drake", "One Dance by Drake"), ("start playing Blinding Lights", "Blinding Lights"), ("Play that song Blinding Lights", "Blinding Lights")] { t("songs title: \(s) \(r(s))", r(s) == "play|" + w) }
        for s in ["Play it", "play this one", "play that", "Play this", "play this by accident", "play the other one", "start playing it", "play that song"] { t("songs pointing: \(s) \(r(s))", r(s) == "-") }
        for s in ["I wanna hear Blinding Lights", "let me hear Blinding Lights", "Can I hear Blinding Lights", "can I listen to Blinding Lights?", "I'd love to hear Blinding Lights", "throw on Blinding Lights", "queue up Blinding Lights"] { t("songs wish: \(s) \(r(s))", r(s) == "play|Blinding Lights") }
        t("songs put on", r("put Blinding Lights by The Weeknd on") == "play|Blinding Lights by The Weeknd" && r("put some Drake on") == "play|Drake")
        for s in ["put the lights on", "put captions on", "let me hear you", "can I hear the voice message", "I want to hear more about that", "I wanna hear what you think"] { t("songs no wish: \(s) \(r(s))", r(s) == "-") }
        t("songs second listener", Songs.second("play some music") != nil && Songs.second("open Safari") == nil && Songs.second("") == nil)
        t("songs not in a browser of theirs", r("play Dreams", "com.microsoft.edgemac") == "-")
        // Songs that aren't theirs.
        t("songs soundcloud", r("play Hello by Adele on soundcloud") == "play|Hello by Adele|SoundCloud" && r("play some Drake on sound cloud") == "play|Drake|SoundCloud" && r("open soundcloud and play Hello by Adele", chrome) == "play|Hello by Adele|SoundCloud|yes")
        for s in ["pause the music on soundcloud", "play some music on soundcloud", "play my gym playlist on soundcloud"] { t("songs soundcloud page: \(s) \(r(s))", r(s) == "-") }
        let shop = [Songs.StoreSong(name: "Blinding Lights (Remix)", by: "The Weeknd & ROSALÍA", url: "https://music.apple.com/us/album/r/1?i=2"), Songs.StoreSong(name: "Blinding Lights", by: "The Weeknd", url: "https://music.apple.com/us/album/b/3?i=4")]
        var w = Songs.wanted("blinding lights by the weekend", "Music", shop); t("songs misheard singer isn't guessed", !w.exact && w.url == "music://music.apple.com/search?term=blinding%20lights%20the%20weekend")
        w = Songs.wanted("blinding lights by the weeknd", "Music", shop); t("songs store \(w)", w.exact && w.title == "Blinding Lights" && w.url == "music://music.apple.com/us/album/b/3?i=4")
        w = Songs.wanted("blinding lights", "Spotify", shop); t("songs spotify link \(w.url)", w.url == "spotify:search:Blinding%20Lights%20The%20Weeknd"); t("songs spotify page", Songs.wanted("blinding lights", "Spotify", shop, spotify: false).url == "https://open.spotify.com/search/Blinding%20Lights%20The%20Weeknd/tracks")
        w = Songs.wanted("R&B / soul", "SoundCloud", []); t("songs coded \(w.url)", w.url == "https://soundcloud.com/search/sounds?q=R%26B%20%2F%20soul")
        t("songs reply", Songs.stored(Data(#"{"results":[{"trackName":"A","artistName":"B","trackViewUrl":"https://music.apple.com/x"},{"trackName":"C","artistName":"D","trackViewUrl":"file:///x"},{"trackName":"E"}]}"#.utf8)).map(\.name) == ["A"] && Songs.stored(Data("no".utf8)).isEmpty)
        func at(_ id: Int, _ role: String, _ l: String, _ x: CGFloat, _ y: CGFloat) -> Item { var i = FakeScreen.item(id, role, l); i.frame = CGRect(x: x, y: y, width: 60, height: 20); return i }
        func pick(_ w: SongWant, _ i: [Item]) -> String { Songs.spot(w, i).map { "\($0.item.id)x\($0.count)" } ?? "-" }
        w = Songs.wanted("blinding lights", "Music", shop); t("songs row under the album's name", pick(w, [at(1, "StaticText", "Blinding Lights", 0, 50), at(2, "StaticText", "Blinding Lights", 0, 300), at(3, "StaticText", "Blinding Lights Radio", 0, 400)]) == "2x2")
        t("songs not there yet", pick(w, [at(1, "StaticText", "Loading", 0, 50)]) == "-")
        w = Songs.wanted("blinding lights", "SoundCloud", shop); t("songs the right play button", pick(w, [at(1, "Button", "Play", 0, 100), at(2, "Link", "Blinding Lights", 80, 100), at(3, "Link", "Someone", 80, 80), at(4, "Button", "Play", 0, 300), at(5, "Link", "Blinding Lights", 80, 300), at(6, "Link", "The Weeknd", 80, 280), at(7, "Button", "Play current", 0, 700)]) == "4x1")
        t("songs only someone else's", pick(w, [at(1, "Button", "Play", 0, 100), at(2, "Link", "Blinding Lights", 80, 100), at(3, "Link", "Someone", 80, 80)]) == "-")
        w = Songs.wanted("blinding lights", "Spotify", shop); t("songs spotify button", pick(w, [at(1, "Button", "Play Blinding Lights by Someone Else", 0, 90), at(2, "Button", "Play Blinding Lights by The Weeknd", 0, 100)]) == "2x1"); t("songs spotify row", pick(w, [at(1, "StaticText", "Blinding Lights", 0, 100), at(2, "Link", "The Weeknd", 0, 120)]) == "1x2")
        Songs.fakeStore = { _ in shop }; out = ["\n"]; o = go(["op": "play", "text": "blinding lights", "name": "Music"]); t("songs handed on: \(o)", o.hasPrefix("bad: ") && Songs.want?.exact == true)
        o = go(["op": "play", "text": "blinding lights", "name": "SoundCloud"]); t("songs soundcloud handed on", o.contains("SoundCloud") && Songs.want?.app == "SoundCloud"); out = ["Hello\tAdele\n"]; o = go(["op": "next", "name": "Music"]); t("songs old wish is gone", Songs.want == nil)
        for s in ["play blinding lights on apple music", "play one dance by drake on spotify"] { t("songs named: \(s)", Songs.named(s) && !Voice.unfinished(s)) }
        for s in ["pause the music", "play my gym playlist", "play some music", "next song", "open Safari"] { t("songs not named: \(s)", !Songs.named(s)) }
        t("songs an s too few", Songs.fit("blinding light", "Blinding Lights") == 1 && Songs.fit("play less", "Play Lesson") < 1 && Songs.wanted("blinding light", "Music", shop).exact)
        t("songs still being said", Voice.unfinished("play one dance by") && Voice.unfinished("play the"))
        // The song that is in the player already.
        t("songs loaded", Songs.loaded("blinding lights", "Blinding Lights", "The Weeknd") && Songs.loaded("hello by adele", "Hello (Live)", "Adele") && !Songs.loaded("hello by adele", "Hello", "Lionel Richie") && !Songs.loaded("blinding", "Blinding Lights", "The Weeknd") && !Songs.loaded("hello", "Hello Goodbye", "The Beatles"))
        told = []; out = ["S\tid7\tStarboy\tThe Weeknd\nC\tid9\tBlinding Lights\tThe Weeknd\n", "Blinding Lights\tThe Weeknd\n"]; o = go(["op": "play", "text": "blinding lights", "name": "Music"]); t("songs starts the one in the player: \(o) \(told)", o == "Playing Blinding Lights by The Weeknd." && told.last == ["Music", "set player position to 0"])
        told = []; out = ["S\tid7\tStarboy\tThe Weeknd\nC\tid9\tBlinding Lights\tThe Weeknd\n", "Starboy\tThe Weeknd\n"]; o = go(["op": "play", "text": "starboy", "name": "Music"]); t("songs another than in the player: \(o)", o == "Playing Starboy by The Weeknd." && told.last?.last == "id7")
        // Looked up while the sentence was still ending.
        var looks = 0; Songs.fakeStore = { _ in looks += 1; return shop }; told = []; out = ["S\tid7\tBlinding Lights\tThe Weeknd\n", "Blinding Lights\tThe Weeknd\n"]
        Songs.Early.begin("play blinding lights on apple music"); Songs.Early.begin("play blinding lights on apple music"); o = go(["op": "play", "text": "blinding lights", "name": "Music"])
        t("songs looked up early, once: \(o) \(told.count) \(looks)", o == "Playing Blinding Lights by The Weeknd." && told.count == 2 && looks == 1 && told.last?.last == "id7")
        told = []; looks = 0; out = ["S\tid8\tStarboy\tThe Weeknd\n", "S\tid7\tBlinding Lights\tThe Weeknd\n", "Blinding Lights\tThe Weeknd\n"]
        Songs.Early.begin("play starboy on apple music"); usleep(200_000); o = go(["op": "play", "text": "blinding lights", "name": "Music"]); t("songs another song isn't mixed up: \(o) \(told.count)", o == "Playing Blinding Lights by The Weeknd." && told.count == 3 && told.last?.last == "id7" && looks == 2)
        looks = 0; for s in ["pause the music", "open Safari", "play my gym playlist", "what's the weather"] { Songs.Early.begin(s) }; t("songs nothing else is looked up early", looks == 0); Songs.fakeStore = nil

        // Words in a song are nobody's orders.
        Songs.loud = true; Songs.heard("Playing", "Music")
        for s in ["I'm in love with the shape of you", "Never gonna give you up", "Hello from the other side", "And I will always love you"] { t("songs lyrics: \(s)", Songs.lyrics(s, answering: false)) }
        for s in ["pause", "next song", "hey eve, what's the weather", "can you open Word", "open my downloads", "turn it down", "stop", "play something else please"] { t("songs still heard: \(s)", !Songs.lyrics(s, answering: false)) }
        do { var n = Near(usual: 0); n.least = Voice.faint; let f = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!, b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 2048)!; b.frameLength = 2048
            t("echo: a soft voice nobody knows yet", n.take(b, 0.012).talking); var q = Near(usual: 0); q.least = Voice.faint; t("echo: what is left of a song", !q.take(b, 0.002).talking) }
        t("songs over the music", !Songs.lyrics("write an email to sam about the trip", answering: false, clear: true))
        do { let n = Date(); for (since, top, usual, yes) in [(nil, 0.1, 0.1, false), (0.5, 0.1, 0.1, false), (3, 0.1, 0.1, true), (3, 0.05, 0.1, true), (3, 0.02, 0.1, false), (3, 0.03, 0, true)] as [(Double?, Float, Float, Bool)] { t("echo: theirs \(since ?? -1) \(top) \(usual)", Echo.theirs(since: since.map { n.addingTimeInterval(-$0) }, top: top, usual: usual, now: n) == yes) } }
        t("songs answering", !Songs.lyrics("the blue one from yesterday", answering: true)); Songs.loud = false; t("songs headphones", !Songs.lyrics("never gonna give you up", answering: false))
        Songs.loud = true; Songs.heard("Paused", "Music"); t("songs paused", !Songs.lyrics("never gonna give you up", answering: false) && Songs.state.paused)
        ZergAirouteTests.run(t); ZergSoundcloudTests.run(t); ZergHearingTests.run(t); ZergWordingTests.run(t); ZergApplemusicTests.run(t)
    }
}
#endif
