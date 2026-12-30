#if TESTING
import Foundation
/// What a person says, against what eve does with it at once. JARVIS_ONLY=words. "-" means it goes to the AI, which is always safe.
enum WordsTests {
    static let known = Model.nicknamed(["discord": "Discord", "microsoftword": "Microsoft Word", "microsoftexcel": "Microsoft Excel", "microsoftpowerpoint": "Microsoft PowerPoint", "googlechrome": "Google Chrome", "safari": "Safari", "steam": "Steam", "roblox": "Roblox", "notes": "Notes", "music": "Music", "messages": "Messages", "mail": "Mail", "calendar": "Calendar", "photos": "Photos", "systemsettings": "System Settings", "spotify": "Spotify", "finder": "Finder", "terminal": "Terminal", "zoomus": "zoom.us", "calculator": "Calculator", "maps": "Maps", "preview": "Preview", "chess": "Chess", "minecraft": "Minecraft", "appstore": "App Store", "facetime": "FaceTime", "tv": "TV", "news": "News", "weather": "Weather", "clock": "Clock", "reminders": "Reminders", "shortcuts": "Shortcuts", "contacts": "Contacts", "books": "Books", "stocks": "Stocks", "tips": "Tips", "home": "Home", "vlc": "VLC"])
    static func does(_ s: String, _ front: String = "") -> String {
        func say(_ q: Model.Quick?) -> String {
            switch q {
            case nil: return "-"
            case .app(let a)?: return "app " + a
            case .fresh(let a)?: return "new " + a
            case .site(let n, _)?: return "site " + n
            case .scroll(let d)?: return "scroll " + d
            case .back?: return "back"
            case .answer(let k)?: return k
            case .several(let l)?: return l.map(say).joined(separator: " + ")
            case .act(let t, let a, _, _, _)?: return t + " " + (a["url"] ?? a["keys"] ?? a["name"] ?? a["label"] ?? a["to"] ?? a["by"] ?? a["mute"] ?? "")
            }
        }
        return say(Model.quick(s, in: known, front: front))
    }
    static func long() {
        for (n, u) in [("words", "the quick brown fox jumps over it. "), ("spaces", " "), ("please", "please "), ("commas", "a, "), ("emoji", "🙂"), ("and", "and ")] { for k in [1000, 2000, 4000, 8000] {
            let s = "open " + String(repeating: u, count: k / u.count) + "x"; var o = "\(n) \(k):"
            func go(_ f: String, _ g: () -> Void) { let d = Date(); g(); o += String(format: " %@ %.3f", f, Date().timeIntervalSince(d)) }
            go("quick") { _ = Model.quick(s, in: known, front: "") }; go("lead") { _ = Model.lead(s, in: known) }; go("fits") { _ = Memory.fits(s) }; go("tidy") { _ = Voice.tidy(s) }; go("wipes") { _ = Memory.wipes(s) }; go("back") { _ = Back.words(s) }; go("trim") { _ = Direct.trim(s) }; go("follows") { _ = Model.followsOn(s) }; go("hear") { var a = Asks(); _ = a.hear(s) }
            print(o)
        } }
    }
    static func run(_ t: (String, Bool) -> Void) {
        let ch = "com.google.Chrome", ro = "com.roblox.RobloxPlayer", wo = "com.microsoft.Word", yt = "open_url https://www.youtube.com/results?search_query="
        func is_(_ s: String, _ w: String, _ f: String = "") { let g = does(s, f); t("\(s)\(f.isEmpty ? "" : " in " + f) -> \(g), not \(w)", g == w) }
        func ai(_ l: [String], _ f: String = "") { for s in l { is_(s, "-", f) } }
        // Changed their mind halfway: nothing happens at once, not even the first half.
        let turned = ["Open Chrome, no wait, Safari.", "open chrome no wait safari", "Open Chrome, actually Safari.", "Open Chrome. No, Safari.", "Open Chrome, sorry, I mean Safari", "Open Notes, actually don't.", "Open Discord. Never mind.", "Open Discord, nevermind", "open steam, scratch that", "Open Word. Actually, open Pages.", "Open Steam, wait, Discord", "Open Chrome, don't", "Open Notes, just kidding"]
        for s in turned { is_(s, "-"); t("nothing opens early: \(s) -> \(Model.lead(s, in: known) ?? "-")", Model.lead(s, in: known) == nil) }
        ai(["search youtube for cats, no wait, dogs", "search youtube for cats, actually dogs", "search youtube for cats, I mean dogs", "search youtube for cats sorry I meant dogs", "google cats, no wait, dogs", "directions to london, no wait, paris", "search amazon for headphones, not earbuds"])
        for s in ["open privacy actually no notifications in settings", "open the sound page, no, the display page"] { t("not kept: \(s)", !Memory.fits(s)) }
        for (s, a) in [("open word and write a story", "Microsoft Word"), ("Open Word, then write a story", "Microsoft Word"), ("open notes, write milk and eggs", "Notes"), ("Open Notes. Write milk.", "Notes")] { t("still opens early: \(s)", Model.lead(s, in: known) == a) }
        // A second job after a search belongs to the AI, not in the search box.
        ai(["search youtube for cat videos and watch one", "search youtube for cat videos and watch the first one", "search youtube for cats, click the first one", "search youtube for cats. Play the first one", "search youtube for lofi and turn the volume up", "search youtube for lofi and turn it up", "search amazon for headphones and add them to my cart", "search amazon for headphones and buy the cheapest", "search amazon for headphones and sort by price", "search amazon for headphones and pick the best one", "search amazon for headphones but don't buy anything", "search google for flights to london and book one", "search reddit for eve and read me the top post", "search youtube for mrbeast and subscribe", "google the best laptops and compare them", "look up cats on youtube but only new ones"])
        for (s, w) in [("cats and dogs", "cats%20and%20dogs"), ("rock and roll", "rock%20and%20roll"), ("law and order", "law%20and%20order"), ("how to cut and paste", "how%20to%20cut%20and%20paste"), ("drag and drop tutorial", "drag%20and%20drop%20tutorial"), ("stop and stare", "stop%20and%20stare"), ("don't stop believing", "don%27t%20stop%20believing"), ("my hero academia", "my%20hero%20academia"), ("this is america", "this%20is%20america"), ("lights, camera and action", "lights%2C%20camera%20and%20action"), ("read and write", nil)] as [(String, String?)] { is_("search youtube for " + s, w.map { yt + $0 } ?? "-") }
        // Words that point at something can't be typed into a search box.
        ai(["search for this song on youtube", "search for that guy on tiktok", "look up these shoes on amazon", "look for his channel on youtube", "look for their page on reddit", "google what this error means", "google how to fix this", "google her name", "google him", "find my order on amazon", "find my last order on amazon", "find my latest video on youtube", "look for my messages on reddit", "find my phone on google maps", "find the subscribe button on youtube", "find the cheapest one on amazon", "find the settings on youtube", "google is down", "google isn't working", "google doc"])
        is_("find a coffee shop on google maps", "open_url https://www.google.com/maps/search/a%20coffee%20shop"); is_("find the best pizza on google maps", "open_url https://www.google.com/maps/search/the%20best%20pizza"); is_("google flights to paris", "open_url https://www.google.com/search?q=flights%20to%20paris"); is_("google is it going to rain", "open_url https://www.google.com/search?q=is%20it%20going%20to%20rain"); is_("google how to tie a tie", "open_url https://www.google.com/search?q=how%20to%20tie%20a%20tie")
        // An address keeps its capitals: another case is another page.
        is_("open discord.gg/AbCdE1", "open_url https://discord.gg/AbCdE1"); is_("go to TinyURL.com/MyLink", "open_url https://tinyurl.com/MyLink"); is_("Go to BBC dot co dot uk", "open_url https://bbc.co.uk")
        ai(["directions to london from paris", "directions to my house", "directions to the airport by train", "directions to there", "directions to the nearest petrol station avoiding tolls", "directions for baking bread", "walking directions to the park"])
        is_("directions to the airport", "open_url https://www.google.com/maps/dir/?api=1&destination=airport"); is_("directions to reading", "open_url https://www.google.com/maps/dir/?api=1&destination=reading")
        // Part of the page or the game, not the Mac's app of that name.
        for (s, f) in [("close messages", ch), ("close the calendar", ch), ("close the music", ch), ("close the news", ch), ("close maps", ch), ("close settings", ro), ("exit home", ro), ("close the preview", wo)] { is_(s, "-", f) }
        is_("close messages", "quit_app Messages"); is_("quit messages", "quit_app Messages", ch); is_("close the messages app", "quit_app Messages", ch); is_("close notes", "quit_app Notes", "com.apple.Notes"); is_("close discord", "quit_app Discord", ch); is_("close word", "quit_app Microsoft Word", ro)
        ai(["take screenshots", "take the trash"]); is_("start music", "music "); is_("start the music", "music "); is_("open music", "app Music")
        t("take me there", does("take me to my screenshots").hasPrefix("open_place"))
        // Sums and times: right, or not at all.
        for (s, w) in [("what's 2 1/2 times 4", "=10."), ("what's 2 1/2 + 1 1/4", "=3.75."), ("what's 3/4", "=0.75."), ("what's one fifty plus 20", "=170."), ("what's nineteen ninety nine plus 1", "=2,000."), ("what's twenty twenty six minus 1990", "=36."), ("it's 5 pm, what time will it be in 3 hours", "=8:00 pm."), ("what time will it be in 20 minutes if it's 5 50", "-"), ("spell hello backwards", "=olleh.")] { is_(s, w) }
        ai(["what's 5 5 plus 2", "what's 100 50 plus 2", "i have 2 exams in 3 hours what time should i leave", "what time is my 3 pm meeting in 2 hours", "my train is at 5 30 and takes 20 minutes, what time after 10 minutes", "spell backwards", "spell it backwards", "spell that backwards", "how many letters in this", "how many s's in this"])
        // Never an order.
        ai(["don't open chrome", "please don't open chrome", "never open chrome", "can you not open chrome", "why did you open chrome", "how do i open chrome", "should i open chrome", "don't quit discord", "close everything except discord", "don't undo", "don't save", "don't scroll down", "don't click send", "🙂", "...", "", "open", "abre chrome", "افتح كروم", "打开 chrome", "open discord at 5", "open discord in 10 minutes", "open discord not steam", "shut down", "empty the trash", "set the volume to 150"])
        for s in ["open chrome?", "OPEN CHROME", "open chrome 🙂", "\"open chrome\"", "open  chrome", "eve can you please open chrome now thanks"] { is_(s, "app Google Chrome") }
        // Stop, however politely.
        for s in ["please stop", "stop please", "Okay, stop.", "stop now", "No, stop!", "wait stop", "stop stop stop", "Nevermind.", "oh never mind", "actually never mind", "hey eve please stop", "Eve, stop that please", "just stop", "can you stop", "stop everything", "stop doing that", "forget it"] { t("stops: \(s)", Model.stops(s)) }
        for s in ["stop the music", "stop the timer", "stop recording", "don't stop", "stop at the first one", "cancel my subscription", "cancel the download", "no", "wait", "please", "now", "can you", "", "forget it all and open steam", "stop and stare"] { t("not a stop: \(s)", !Model.stops(s)) }
        // A friend called Travis stays Travis.
        for s in ["text Travis I'm late", "Play Travis Scott", "Email Travis about lunch", "message travis"] { t("heard right: \(Voice.tidy(s))", Voice.tidy(s) == s) }
        for (a, b) in [("Hey Travis, open Minecraft", "Hey Jarvis, open Minecraft"), ("Hey Travis.", "Hey Jarvis."), ("Hello Jervis", "Hello Jarvis")] { t("heard: \(Voice.tidy(a))", Voice.tidy(a) == b) }
        // Very long or odd input is quick to turn down.
        for s in [String(repeating: " ", count: 40000) + "x", String(repeating: "please ", count: 1500), String(repeating: "a, ", count: 20000), String(repeating: "🙂", count: 20000), "open " + String(repeating: "and ", count: 15000)] { let d = Date(); _ = does(s); _ = Model.lead(s, in: known); _ = Memory.fits(s); _ = Voice.tidy(s); let e = Date().timeIntervalSince(d); t("long input took \(e) s: \(s.prefix(12))", e < 1.5) }
        busy(t)
    }
    /// What is said or typed while a job is going on. The AI here is a program that does nothing.
    static func busy(_ t: (String, Bool) -> Void) {
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"]; setenv("JARVIS_CLAUDE", "/usr/bin/false", 1); defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func job() -> Model { let m = Model(); wait(0.3); m.clearNote(); m.tools.begin(); m.busy = true; m.tools.request = "tidy my desktop"; return m }
        for s in ["please stop", "stop please", "nevermind", "cancel that", "cancel it", "okay stop"] { let m = job(); m.voice.heard(s, ""); t("said while busy: \(s): busy \(m.busy) stopped \(m.tools.stopped) last \(m.tools.request)", !m.busy && m.tools.stopped && m.tools.request.isEmpty); m.brain.reset() }
        for s in ["don't send", "don't", "hold on", "wrong one"] { let m = job(); m.voice.heard(s, ""); t("not ignored while busy: \(s): last \(m.tools.request)", m.tools.request.contains(s) || m.tools.request.isEmpty); m.brain.reset() }
        for s in ["blue door", "hello there"] { let m = job(); m.voice.heard(s, ""); t("stray words change nothing: \(s)", m.busy && m.tools.request == "tidy my desktop" && !m.tools.stopped); m.brain.reset() }
        for s in ["stop", "Please stop."] { let m = job(); m.text = s; m.submit(s); t("typed while busy: \(s): busy \(m.busy) last \(m.tools.request)", !m.busy && m.tools.stopped && m.tools.request.isEmpty && m.text.isEmpty); m.brain.reset() }
        do { let m = Model(); wait(0.3); let had = Connect.pretend; Connect.pretend = ([:], nil); Connect.reset(); m.needSignIn = true; m.clearNote(); m.signIn(); t("the AI is gone: \(m.note ?? "-")", m.note?.contains("I need Claude") == true && !m.needSignIn); m.brain.reset(); Connect.pretend = had; Connect.reset() }
        do { let m = Model(); wait(0.3); m.clearNote(); m.submit("stop"); t("typed with nothing going on: \(m.hint ?? "-")", !m.busy && m.tools.request.isEmpty && m.hint != nil); m.brain.reset() }
    }
}
#endif
