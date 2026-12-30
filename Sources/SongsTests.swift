#if TESTING
import AppKit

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

        // Words in a song are nobody's orders.
        Songs.loud = true; Songs.heard("Playing", "Music")
        for s in ["I'm in love with the shape of you", "Never gonna give you up", "Hello from the other side", "And I will always love you"] { t("songs lyrics: \(s)", Songs.lyrics(s, answering: false)) }
        for s in ["pause", "next song", "hey eve, what's the weather", "can you open Word", "open my downloads", "turn it down", "stop", "play something else please"] { t("songs still heard: \(s)", !Songs.lyrics(s, answering: false)) }
        t("songs answering", !Songs.lyrics("the blue one from yesterday", answering: true)); Songs.loud = false; t("songs headphones", !Songs.lyrics("never gonna give you up", answering: false))
        Songs.loud = true; Songs.heard("Paused", "Music"); t("songs paused", !Songs.lyrics("never gonna give you up", answering: false) && Songs.state.paused)
    }
}
#endif
