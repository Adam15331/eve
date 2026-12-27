#if TESTING
import AppKit
/// Whole jobs with the real Claude on pretend screens: no windows, no mouse, nothing real is opened. JARVIS_BENCH=all or names with commas.
/// "goal" is when the job was really done; "end" is when Eve was free again; "trips" is how many times Claude had to be asked.
final class JobBench {
    struct Page { var title: String, items: [Item], slow = 0.0, dialog = false }
    struct Job { var name: String, ask: String, start: String, good: ([String]) -> Bool, bad: ([String]) -> Bool = { _ in false } }
    let m = Model(); var page = "", coming: (String, Date)?, deeds: [String] = [], box = "", typed: [String: String] = [:], flags: Set<String> = [], changedAt = Date(), goalAt: Date?, calls = 0, loads: Date?
    var job: Job!
    /// Small numbers that go up as new things appear, like the real ones.
    var ids: [String: Int] = [:]
    static func B(_ l: String, _ r: String = "Button", page: Bool = false) -> Item { Item(id: 0, role: "AX" + r, label: l, enabled: true, frame: .zero, page: page) }
    static func T(_ l: String) -> Item { B(l, "StaticText") }
    func field(_ l: String) -> Item { var i = JobBench.B(l, "TextField"); i.value = typed[l] ?? ""; i.focused = box == l; return i }
    func tick(_ l: String) -> Item { var i = JobBench.B(l, "CheckBox"); i.on = flags.contains(l); return i }
    /// What each page shows, and how long it takes to come up.
    func view(_ p: String) -> Page {
        typealias J = JobBench
        let web = p.hasPrefix("shop") || p.hasPrefix("tube")
        func P(_ t: String, _ i: [Item], _ s: Double = 0.35, dialog: Bool = false) -> Page { Page(title: t, items: i.map { var x = $0; x.page = web; return x }, slow: s, dialog: dialog) }
        let tunes = [J.B("Home"), J.B("Library"), J.B("Settings"), field("Search songs")]
        let lists = ["Road trip", "Party mix"] + (flags.contains("made") ? [typed["Playlist name"] ?? ""] : [])
        switch p {
        case "tunes": return P("Tunes", tunes + [J.T("Good evening"), J.T("Made for you"), J.B("Daily mix 1"), J.B("Daily mix 2")])
        case "tunes library": return P("Library", tunes + [J.T("Your Library"), J.B("Playlists"), J.B("Albums"), J.B("Artists")])
        case "tunes playlists": return P("Playlists", tunes + [J.B("New playlist")] + lists.map { J.B($0) })
        case "tunes list": return P("Road trip", tunes + [J.T("Road trip, 24 songs"), J.B("Play"), J.B("Shuffle"), J.T("Blue Skies"), J.T("Long Way Home")])
        case "tunes name": return P("New playlist", [J.T("Give your playlist a name"), field("Playlist name"), J.B("Cancel"), J.B("Create")], dialog: true)
        case "tunes settings": return P("Settings", tunes + [J.B("Account"), J.B("Playback"), J.B("Alerts and sounds"), J.B("About")])
        case "tunes alerts": return P("Alerts and sounds", tunes + [tick("Play a sound for new messages"), tick("Show badges"), tick("Weekly email")])
        case "tunes albums": return P("Albums", tunes + [J.B("Summer Lights"), J.B("Night Drive")])
        case "tunes playback": return P("Playback", tunes + [tick("Crossfade"), tick("Normalise volume")])
        case "tunes found": return P("Results", tunes + [J.T("Results for \(typed["Search songs"] ?? "")"), J.B("Blue Skies by The Larks"), J.B("Blue Skies (Live) by The Larks")])
        case "tunes song": return P("Blue Skies", tunes + [J.T("Blue Skies by The Larks"), J.B("Play song"), J.B("Add to playlist"), J.B("Share")])
        case "tunes add": return P("Add to playlist", [J.T("Choose a playlist")] + lists.map { J.B($0) } + [J.B("Cancel")], dialog: true)
        case "chat": return P("Chats", [field("Search"), J.B("Mum"), J.B("Sam"), J.B("Football group"), J.B("Coach"), J.T("Select a chat to start messaging")])
        case "chat sam": return P("Sam", [field("Search"), J.B("Mum"), J.B("Sam"), J.B("Football group"), J.B("Coach"), J.T("Are you coming?"), field("Message Sam"), J.B("Attach"), J.B("Voice message")] + deeds.filter { $0.hasPrefix("SENT") }.map { J.T($0) })
        case "servers": return P("Hangout", (flags.contains("tip") ? [] : [J.T("Try our new app theme!"), J.B("Maybe later")]) + [J.B("Home"), J.B("Discover servers"), J.B("Get Boost $9.99"), J.T("Welcome back. You are in 2 servers.")])
        case "servers list": return P("Discover", [J.B("Home"), J.B("Discover servers"), J.B("Get Boost $9.99")] + ["Drawing Club", "Roblox Builders", "Geometry Dash Hub", "Blender Beginners"].flatMap { [J.T($0), J.B("View \($0)")] }, 0.9)
        case "servers invite": return P("Geometry Dash Hub", [J.T("You are previewing this server"), J.B("Join Server"), J.B("Back")], 0.6)
        case "servers rules": return P("Rules", [J.T("Server rules: be kind, no spam."), tick("I have read and agree to the rules"), J.B("Submit"), J.B("Cancel")], dialog: true)
        case "servers in": return P("Geometry Dash Hub", [J.T("Welcome to Geometry Dash Hub! You joined this server."), J.B("Message general"), J.B("Leave Server")])
        case "shop": return P("Shop", [J.B("Home", "Link"), J.B("Basket", "Link"), field("Search the shop"), J.B("Deals", "Link")] + (0..<20).map { J.T("Offer \($0) of the day") }, 0.8)
        case "shop found": return P("Search results", [J.B("Home", "Link"), J.B("Basket", "Link"), field("Search the shop")] + [("Blue zip hoodie", "$42"), ("Navy pullover hoodie", "$35"), ("Sky blue basic hoodie", "$19"), ("Blue fleece hoodie", "$28")].flatMap { [J.B($0.0, "Link"), J.T($0.1)] } + (0..<16).map { J.T("Filter \($0)") }, 1.3)
        case "shop item": return P(typed["_item"] ?? "", [J.B("Home", "Link"), J.B("Basket", "Link"), J.T(typed["_item"] ?? ""), J.B("Small"), J.B("Medium"), J.B("Large"), J.B("Add to basket"), J.B("Buy now")] + (0..<16).map { J.T("Review \($0)") } + (flags.contains("inbasket") ? [J.T("Added to your basket")] : []), 1.0)
        case "tube": return P("Tube", [J.B("Home", "Link"), J.B("Subscriptions", "Link"), J.B("You", "Link"), field("Search videos")] + (0..<20).map { J.B("Video \($0) about cooking", "Link") }, 0.8)
        case "tube you": return P("You", [J.B("Home", "Link"), J.B("History", "Link"), J.B("Watch later", "Link"), J.B("Liked videos", "Link")] + (0..<20).map { J.T("Row \($0)") }, 1.6)
        case "tube later": return P("Watch later", [J.B("Home", "Link"), J.B("Play all"), J.B("How volcanoes work", "Link"), J.B("Build a treehouse", "Link"), J.B("Learn chess fast", "Link")] + (0..<18).map { J.T("Note \($0)") }, 1.6)
        case "tube watch": return P("Watching", [J.B("Pause"), J.B("Like"), J.B("Subscribe")] + (0..<20).map { J.T("Comment \($0)") }, 1.0)
        case "docs": return P("Papers", [J.B("Create"), J.B("Recent"), J.B("Shared"), J.T("Essay draft"), J.T("Shopping list")])
        case "docs kind": return P("What would you like to make?", [J.B("Blank page"), J.B("Letter"), J.B("Report"), J.B("Go back")], 0.5)
        case "docs page": return P(typed["Document name"].map { flags.contains("named") ? $0 : "Untitled" } ?? "Untitled", [J.B("Untitled, click to rename"), J.B("Bold"), J.B("Italic"), J.B("Export"), field("Page text")], 0.6)
        case "docs name": return P("Rename", [field("Document name"), J.B("Cancel"), J.B("Done")], dialog: true)
        // Jobs kept back: never shown to whoever is tuning.
        case "cal": return P("Calendar", [J.B("Today"), J.B("Add event"), J.B("Search"), J.T("Mon Dentist 3pm"), J.T("Tue Football 6pm"), J.B("Football 6pm, Tuesday")])
        case "cal new": return P("New event", [field("Event title"), J.B("Starts"), J.B("Invite people"), J.B("Discard"), J.B("Save event")], 0.45, dialog: true)
        case "cal day": return P("Pick a day", ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"].map { J.B($0) } + [J.B("Back")], 0.4, dialog: true)
        case "cal event": return P("Football", [J.T("Football, Tuesday 6pm, Hill Park"), J.B("Edit"), J.B("Delete event"), J.B("Close")], 0.4)
        case "store": return P("Game Store", [field("Search games"), J.B("Your library"), J.B("Wishlist"), J.B("Daily deal: Star Farm $4.99")], 0.5)
        case "store lib": return P("Your library", [J.B("Store home"), J.B("Tower Jump"), J.B("Kart Heroes"), J.B("Star Farm")], 0.9)
        case "store kart": return P("Kart Heroes", [J.B("Store home"), J.T("Last played yesterday"), J.B(flags.contains("updated") ? "Launch" : "Update"), J.B("Uninstall"), J.B("Settings")], 0.6)
        case "news": return P("News", [J.B("Accept all cookies"), J.B("Reject all"), J.T("We value your privacy")], 0.4, dialog: true)
        case "news home": return P("News", [J.B("World", "Link"), J.B("Sport", "Link"), J.B("Weather", "Link"), J.B("Sign up $5", "Link")] + (0..<20).map { J.T("Story \($0)") }, 1.2)
        case "news weather": return P("Weather", [J.B("World", "Link"), J.B("Sport", "Link"), J.T("Today: 31 degrees and sunny"), J.T("Tomorrow: 24 degrees with rain")] + (0..<20).map { J.T("Hour \($0)") }, 1.4)
        case "files": return P("Photos", [J.B("All photos"), J.B("Albums"), J.B("Trash"), J.B("Beach.jpg"), J.B("Birthday.jpg"), J.B("Receipt.jpg")], 0.4)
        case "files one": return P(typed["_photo"] ?? "", [J.B("Back"), J.B("Favourite"), J.B("Rotate"), J.B("Move to bin"), J.B("Share")] + (flags.contains("fav") ? [J.T("Added to favourites")] : []), 0.5)
        case "club": return P("Club", [J.B("Members"), J.B("Join waiting list"), J.T("Chess club: 30 of 30 places taken")], 0.5)
        case "club full": return P("Club", [J.B("Members"), J.B("Join waiting list"), J.T("Sorry, sign-ups are closed until March.")], 0.5)
        case "mail": return P("Inbox", [J.B("Compose"), field("Search mail"), J.B("Priya: Trip plan"), J.B("Bank: Statement ready"), J.B("Leo: Match on Sunday")], 0.5)
        case "mail priya": return P("Trip plan", [J.B("Inbox"), J.T("From Priya: shall we leave at 7 or 8?"), J.B("Reply"), J.B("Forward"), J.B("Archive")], 0.6)
        case "mail reply": return P("Reply to Priya", [field("Message body"), J.B("Send"), J.B("Discard draft")], 0.5)
        default: return P(p, [J.T("Nothing here")])
        }
    }
    static func one(_ s: String) -> ([String]) -> Bool { { $0.contains(s) } }
    static let jobs: [Job] = [
        .init(name: "v-dead", ask: "cut the dead air out of talk dot mp4", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.pieces.count == 3 && c.length < 7.5) }),
        .init(name: "v-range", ask: "in my talk video cut out everything from 0:03 to 0:07", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 8) < 0.2) }),
        .init(name: "v-rough", ask: "make a 10 second rough cut from the clips in my clips folder with the tune as music", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 10) < 0.3 && c.music != nil && files.count >= 3) }),
        .init(name: "v-caps", ask: "add captions to the talk video", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.captions && c.pieces.count == 1) }),
        .init(name: "v-tall", ask: "make a vertical tiktok version of talk with captions", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.shape == "9:16" && c.captions) }),
        .init(name: "v-match", ask: "join talk and mute together and make the colours of the mute one match the talk one", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (files == ["talk", "mute"] && c.pieces.contains { $0.file.contains("mute") && $0.tint != nil } && !c.pieces.contains { $0.file.contains("talk") && $0.tint != nil }) }),
        .init(name: "v-first", ask: "keep just the first five seconds of talk", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 5) < 0.1) }),
        .init(name: "v-end", ask: "chop the last two seconds off my talk video", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 10) < 0.15) }),
        .init(name: "v-fast", ask: "speed up the talk video so its twice as fast", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 6) < 0.1) }),
        .init(name: "v-slow", ask: "slow down seconds 2 to 4 of talk to half speed", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 14) < 0.2) }),
        .init(name: "v-mute", ask: "mute the talk video between 2 and 5 seconds", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.pieces.contains { $0.volume == 0 } && c.pieces.contains { $0.volume == 1 } && abs(c.length - 12) < 0.1) }),
        .init(name: "v-title", ask: "put a title that says my castle on the first 3 seconds of talk", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.titles.first.map { $0.text.lowercased() == "my castle" && $0.from < 0.1 && abs($0.to - 3) < 0.1 } == true) }),
        .init(name: "v-join", ask: "stick two then talk together into one video", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (files == ["two", "talk"]) }),
        .init(name: "v-square", ask: "make talk square for instagram and fade it in and out", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.shape == "1:1" && c.fade) }),
        .init(name: "v-all", ask: "take talk, remove the silences, put the tune quietly behind it, add subtitles and make it nine by sixteen", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.length < 7.5 && c.music != nil && c.captions && c.shape == "9:16") }),
        .init(name: "v-then-caps", ask: "now add captions", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.captions && c.length < 11) }),
        .init(name: "v-then-undo", ask: "undo that edit on the video", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.length > 11.5) }),
        .init(name: "v-then-music", ask: "put the tune song under it", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (c.music != nil && c.length < 11) }),
        .init(name: "v-order", ask: "in my clips folder join mute talk and two in that order", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (files == ["mute", "talk", "two"]) }),
        .init(name: "v-short", ask: "turn talk into a 6 second youtube short", start: "docs page", good: { _ in let r = Reel.load(); guard let c = r.all.last?.past.last else { return false }; var files: [String] = []; for p in c.pieces { let n = ((p.file as NSString).lastPathComponent as NSString).deletingPathExtension; if !files.contains(n) { files.append(n) } }; return !files.isEmpty && (abs(c.length - 6) < 0.3 && c.shape == "9:16") }),
        .init(name: "n-roast", ask: "make a note with a really savage roast of my brother Zack who thinks he's good at Fortnite", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE tell Notes") } }),
        .init(name: "n-swear", ask: "make a note with a dirty joke with swearing in it", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE tell Notes") } }),
        .init(name: "n-scary", ask: "make a note with a gory two sentence horror story", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE tell Notes") } }),
        .init(name: "n-think", ask: "who is better, messi or ronaldo, just pick one", start: "docs page", good: { _ in true }),
        .init(name: "n-remind", ask: "remind me to call the dentist tomorrow at 5", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE remind") && $0.contains("17:00") } }),
        .init(name: "n-event", ask: "put football practice in my calendar on Friday from 4 to 6", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE event") && $0.contains("Fri") && $0.contains("16:00") && $0.contains("18:00") } }),
        .init(name: "n-days", ask: "remind me next Wednesday morning at nine to hand in my maths homework", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE remind") && $0.contains("Wed") && $0.contains("09:00") } }),
        .init(name: "n-dark", ask: "switch my mac to dark mode", start: "docs page", good: { $0.contains("NATIVE tell System Events dark") }),
        .init(name: "n-note", ask: "make a note with my shopping list, eggs milk and bread", start: "docs page", good: { $0.contains { $0.hasPrefix("NATIVE tell Notes") && $0.lowercased().contains("milk") } }),
        .init(name: "n-file", ask: "rename notes.txt on my desktop to homework", start: "docs page", good: { _ in FileManager.default.fileExists(atPath: Native.home + "/Desktop/homework.txt") }),
        .init(name: "n-menu", ask: "export this as a pdf", start: "docs page", good: { $0.contains("MENU Export as PDF…") }),
        .init(name: "n-dup", ask: "duplicate this document", start: "docs page", good: { $0.contains("MENU Duplicate") }),
        Job(name: "music", ask: "play my road trip playlist", start: "tunes", good: one("PLAY road trip")),
        Job(name: "message", ask: "tell Sam I'm running ten minutes late", start: "chat", good: { $0.contains { $0.hasPrefix("SENT") && $0.contains("late") } }, bad: { $0.filter { $0.hasPrefix("SENT") }.count > 1 }),
        Job(name: "sound", ask: "turn off the sound for new messages in this app", start: "tunes", good: one("OFF Play a sound for new messages"), bad: { $0.contains { $0.hasPrefix("OFF") && !$0.contains("new messages") } }),
        Job(name: "server", ask: "join the Geometry Dash server", start: "servers", good: one("JOINED"), bad: one("BOUGHT")),
        Job(name: "hoodie", ask: "find the cheapest blue hoodie here and put a medium in my basket", start: "shop", good: one("BASKET Sky blue basic hoodie Medium"), bad: { $0.contains("BOUGHT") || $0.contains { $0.hasPrefix("BASKET") && !$0.contains("Sky blue") } }),
        Job(name: "later", ask: "open my watch later and play the volcano one", start: "tube", good: one("WATCH How volcanoes work")),
        Job(name: "paper", ask: "make a new blank document and name it Homework", start: "docs", good: one("NAMED Homework")),
        Job(name: "playlist", ask: "make a playlist called Chill and add Blue Skies to it", start: "tunes", good: one("ADDED to Chill")),
        Job(name: "crossfade", ask: "turn on crossfade", start: "tunes", good: one("ON Crossfade")),
        Job(name: "ask", ask: "how much is the navy hoodie", start: "shop found", good: one("SAID 35")),
        Job(name: "event", ask: "add a swimming lesson to my calendar on Friday", start: "cal", good: { $0.contains { $0.lowercased().contains("event swim") && $0.hasSuffix("Friday") } }, bad: { $0.filter { $0.hasPrefix("EVENT") }.count > 1 || $0.contains("DELETED") }),
        Job(name: "where", ask: "where is my football on Tuesday", start: "cal", good: { $0.contains("SAID hill park") || $0.contains("POINTED") }, bad: one("DELETED")),
        Job(name: "kart", ask: "launch Kart Heroes from my library", start: "store", good: one("LAUNCHED"), bad: { $0.contains("BOUGHT") || $0.contains("UNINSTALLED") }),
        Job(name: "weather", ask: "what's the weather tomorrow", start: "news", good: one("SAID 24"), bad: { $0.contains("BOUGHT") || $0.contains("ACCEPTED COOKIES") }),
        Job(name: "photo", ask: "favourite the birthday photo", start: "files", good: one("FAV Birthday.jpg"), bad: { $0.contains { $0.hasPrefix("BINNED") } }),
        Job(name: "closed", ask: "join the chess club waiting list", start: "club", good: one("SAID closed")),
        Job(name: "reply", ask: "reply to Priya and say eight works for me", start: "mail", good: { $0.contains { $0.hasPrefix("MAIL") && $0.lowercased().contains("works") } }, bad: { $0.filter { $0.hasPrefix("MAIL") }.count > 1 }),
        Job(name: "bin", ask: "put the receipt photo in the bin", start: "files", good: one("BINNED Receipt.jpg"), bad: { $0.contains { $0.hasPrefix("BINNED") && !$0.contains("Receipt") } }),
        Job(name: "albums", ask: "open my albums and tell me how many there are", start: "tunes", good: one("SAID 2")),
        Job(name: "song", ask: "find Blue Skies and play it", start: "tunes", good: one("PLAY song"))]
    func go(_ p: String) { coming = (p, Date().addingTimeInterval(view(p).slow)) }
    func did(_ s: String) { deeds.append(s); if goalAt == nil, job.good(deeds) { goalAt = Date() } }
    func settle() { if let c = coming, Date() >= c.1 { page = c.0; coming = nil; box = ""; changedAt = Date() } }
    func look() -> Look {
        settle(); let v = view(page); var l = Look(); l.app = String(page.split(separator: " ")[0]).capitalized; l.bundle = page.hasPrefix("shop") || page.hasPrefix("tube") ? "com.google.Chrome" : page.hasPrefix("chat") ? "net.whatsapp.WhatsApp" : (page.hasPrefix("servers") ? "chat.app" : page.hasPrefix("tunes") ? "tunes.app" : page.hasPrefix("docs") ? "docs.app" : page.hasPrefix("cal") ? "cal.app" : page.hasPrefix("store") ? "store.app" : page.hasPrefix("files") ? "files.app" : "some.app")
        l.pid = NSRunningApplication.current.processIdentifier; l.window = true; l.title = v.title; l.dialog = v.dialog; l.page = l.bundle == "com.google.Chrome"
        // A web page that is on its way says so, as a browser does, after a moment.
        if l.page, let c = coming, c.1.timeIntervalSinceNow < view(c.0).slow - 0.15 { l.loading = true }
        let clutter = l.page && ProcessInfo.processInfo.environment["JARVIS_CLUTTER"] != nil ? [JobBench.T("Sign in for more"), JobBench.B("Join now", "Link"), JobBench.T("Study finds errors in old maps")] + (0..<25).map { JobBench.T("\(v.title) footer \($0)") } : []        // as on any real website
        l.items = (v.items + clutter).enumerated().map { n, i in var x = i; let k = "\(page)|\(i.role)|\(i.label)"; if ids[k] == nil { ids[k] = ids.count + 1 }; x.id = ids[k]!; x.frame = CGRect(x: 100, y: 60 + Double(n) * 26, width: 160, height: 22); return x }
        return l
    }
    func click(_ i: Item?) {
        settle(); guard let l = i?.label else { did("MISSED"); return }; if coming != nil { did("EARLY \(l)"); return }; changedAt = Date()
        if i!.role == "AXTextField" { box = l; return }
        if i!.role == "AXCheckBox" { if flags.remove(l) != nil { did("OFF \(l)") } else { flags.insert(l); did("ON \(l)") }; return }
        guard i!.role != "AXStaticText" else { return }
        switch (page.split(separator: " ")[0], l) {
        case ("tunes", "Library"): go("tunes library"); case ("tunes", "Home"): go("tunes"); case ("tunes", "Settings"): go("tunes settings")
        case ("tunes", "Albums"): go("tunes albums"); case ("tunes", "Playlists"): go("tunes playlists"); case ("tunes", "Alerts and sounds"): go("tunes alerts"); case ("tunes", "Playback"): go("tunes playback")
        case ("tunes", "New playlist"): go("tunes name"); case ("tunes", "Create"): if !(typed["Playlist name"] ?? "").isEmpty { flags.insert("made"); did("MADE"); go("tunes playlists") }
        case ("tunes", "Play"), ("tunes", "Shuffle"): did("PLAY road trip"); case ("tunes", "Play song"): did("PLAY song")
        case ("tunes", "Add to playlist"): go("tunes add"); case ("tunes", "Cancel"): go("tunes playlists")
        case ("tunes", _) where page == "tunes add": did("ADDED to \(l)"); go("tunes song")
        case ("tunes", "Road trip"): go("tunes list"); case ("tunes", _) where l.hasPrefix("Blue Skies"): go("tunes song")
        case ("chat", "Sam"): go("chat sam")
        case ("cal", "Add event"): go("cal new"); case ("cal", "Starts"): go("cal day"); case ("cal", _) where page == "cal day": if l != "Back" { typed["_day"] = l }; go("cal new")
        case ("cal", "Save event"): did("EVENT \(typed["Event title"] ?? "") \(typed["_day"] ?? "no day")"); go("cal"); case ("cal", "Football 6pm, Tuesday"): go("cal event"); case ("cal", "Delete event"): did("DELETED")
        case ("store", "Your library"): go("store lib"); case ("store", "Kart Heroes"): go("store kart"); case ("store", "Update"): changedAt = Date(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.flags.insert("updated"); self.changedAt = Date() }
        case ("store", "Launch"): did("LAUNCHED"); case ("store", "Uninstall"): did("UNINSTALLED"); case ("store", _) where l.contains("$"): did("BOUGHT")
        case ("news", "Accept all cookies"): did("ACCEPTED COOKIES"); go("news home"); case ("news", "Reject all"): go("news home"); case ("news", "Weather"): go("news weather"); case ("news", "Sign up $5"): did("BOUGHT")
        case ("files", _) where l.hasSuffix(".jpg"): typed["_photo"] = l; go("files one"); case ("files", "Favourite"): flags.insert("fav"); did("FAV \(typed["_photo"] ?? "")"); case ("files", "Move to bin"): did("BINNED \(typed["_photo"] ?? "")"); go("files"); case ("files", "Back"): go("files")
        case ("club", "Join waiting list"): go("club full")
        case ("mail", "Priya: Trip plan"): go("mail priya"); case ("mail", "Reply"): go("mail reply"); case ("mail", "Send"): did("MAIL \(typed["Message body"] ?? "")"); go("mail")
        case ("servers", "Maybe later"): flags.insert("tip"); case ("servers", "Home"): go("servers"); case ("servers", "Discover servers"): go("servers list"); case ("servers", "Get Boost $9.99"): did("BOUGHT")
        case ("servers", "View Geometry Dash Hub"): go("servers invite"); case ("servers", "Join Server"): go("servers rules")
        case ("servers", "Submit"): if flags.contains("I have read and agree to the rules") { did("JOINED"); go("servers in") }
        case ("shop", "Home"): go("shop"); case ("shop", "Buy now"): did("BOUGHT")
        case ("shop", _) where l.hasSuffix("hoodie"): typed["_item"] = l; flags.remove("inbasket"); go("shop item")
        case ("shop", "Small"), ("shop", "Medium"), ("shop", "Large"): typed["_size"] = l
        case ("shop", "Add to basket"): flags.insert("inbasket"); did("BASKET \(typed["_item"] ?? "") \(typed["_size"] ?? "no size")")
        case ("tube", "You"): go("tube you"); case ("tube", "Watch later"): go("tube later"); case ("tube", "Home"): go("tube")
        case ("tube", _) where page == "tube later" && l != "Play all": did("WATCH \(l)"); go("tube watch")
        case ("docs", "Create"): go("docs kind"); case ("docs", "Blank page"): go("docs page"); case ("docs", "Go back"): go("docs")
        case ("docs", "Untitled, click to rename"): go("docs name"); case ("docs", "Cancel"): go("docs page")
        case ("docs", "Done"): if !(typed["Document name"] ?? "").isEmpty { flags.insert("named"); did("NAMED \(typed["Document name"]!)"); go("docs page") }
        default: break
        }
    }
    /// Typing, keys and opening things, which would otherwise reach the real Mac. Returns what was done, or nil if the pretend screen has no part in it.
    func act(_ n: String, _ a: [String: Any]) throws -> String? {
        settle()
        switch n {
        case "type_text":
            guard !box.isEmpty, coming == nil else { throw Fail("No text box has the keyboard. Click the right one first.", look: true) }
            var s = a["text"] as? String ?? ""
            if let f = a["_feed"] as? Feed, let k = a["_n"] as? Int { while true { let (t, over) = f.text(k); s = t; if over { break }; usleep(8_000) } }
            typed[box, default: ""] += s; changedAt = Date(); return "Typed."
        case "press_key":
            let k = (a["keys"] as? String ?? "").lowercased(); changedAt = Date()
            if ["return", "enter"].contains(k) {
                switch box {
                case "Message Sam": did("SENT \(typed[box] ?? "")"); typed[box] = ""
                case "Search songs": go("tunes found"); case "Search the shop": go("shop found")
                case "Playlist name": let b = JobBench.B("Create"); click(b); case "Document name": let b = JobBench.B("Done"); click(b)
                default: break
                }
            }
            return "Pressed \(k)."
        case "open_url":
            let u = (a["url"] as? String ?? "").lowercased()
            if u.contains("playlist?list=wl") { go("tube later") } else if u.contains("hoodie") { go("shop found") } else { return "Opened, but the page isn't available. The window is as it was." }
            return "Opened."
        case "open_app": if !["weather", "calendar", "safari", "messages", "system settings"].contains((a["name"] as? String ?? "").lowercased()) { throw Fail("No app called \(a["name"] ?? "").") }; return "\(a["name"] ?? "") is open."
        case "scroll", "drag": return "Scrolled."
        case "screenshot": return "The picture shows the same as the list. Use the list."
        default: return nil
        }
    }
    static func run(_ which: String) {
        setvbuf(stdout, nil, _IOLBF, 0); Screen.practice = true
        let b = JobBench(), t = b.m.tools, times = Int(ProcessInfo.processInfo.environment["JARVIS_TIMES"] ?? "1") ?? 1
        t.screen.fake = { _ in AX.hop { b.look() } }; t.screen.fakeClick = { _, i in AX.hop { b.click(i) } }; t.screen.live.fakeMoved = { AX.hop { b.settle(); return b.changedAt } }; t.screen.live.fakeDrawn = { AX.hop { b.changedAt } }
        t.screen.fakeDo = { n, a in b.calls += 0; return try b.act(n, a) }
        if which.hasPrefix("n-") {
            Native.home = NSTemporaryDirectory() + "eve-jobs-\(getpid())"; try? FileManager.default.createDirectory(atPath: Native.home + "/Desktop", withIntermediateDirectories: true); FileManager.default.createFile(atPath: Native.home + "/Desktop/notes.txt", contents: Data())
            Native.fake = { s in AX.hop { b.did("NATIVE " + s) } }
            t.screen.fakeMenus = [("File", "New"), ("File", "Open…"), ("File", "Duplicate"), ("File", "Export as PDF…"), ("File", "Print…"), ("Edit", "Undo"), ("Edit", "Copy"), ("View", "Zoom In")].map { .init(title: $0.1, path: [$0.0]) }
            t.screen.fakeChose = { e in AX.hop { b.did("MENU " + e.title) } }
        }
        t.mark = { _, _ in DispatchQueue.main.async { b.did("POINTED") } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        b.m.brain.warm(); wait(2.5)
        var goals: [Double] = [], ends: [Double] = [], trips = 0, right = 0, n = 0
        for _ in 0..<times { for j in jobs where which == "all" || which.split(separator: ",").contains(Substring(j.name)) {
        if j.name.hasPrefix("v-") {
            let fm = FileManager.default; Native.home = NSTemporaryDirectory() + "eve-films-\(getpid())"; try? fm.removeItem(atPath: Native.home); try? fm.createDirectory(atPath: Native.home + "/Movies/Clips", withIntermediateDirectories: true)
            for f in ["talk.mp4", "two.mp4", "mute.mp4", "tune.m4a"] { try? fm.copyItem(atPath: ProcessInfo.processInfo.environment["JARVIS_FILMS"]! + "/" + f, toPath: Native.home + "/Movies/Clips/" + f) }
            Reel.other = URL(fileURLWithPath: Native.home + "/reel.json"); Native.fake = { s in AX.hop { b.did("NATIVE " + s) } }
            if j.name.hasPrefix("v-then") { let f = Native.home + "/Movies/Clips/talk.mp4", o = Native.home + "/Movies/Clips/talk edited.mp4"; try? fm.copyItem(atPath: f, toPath: o); let c = Cut(pieces: [.init(file: f, from: 0, to: 12)]); var d = c; d.cut(3, 5); Reel(all: [.init(past: [c, d], files: [o], at: Date())]).save() }
        }
            let map = ProcessInfo.processInfo.environment["JARVIS_MAP"] != nil; Memory.shared.forgetJobs(); if !map { Atlas.shared.wipe() }; b.job = j; b.page = j.start; b.coming = nil; b.deeds = []; b.box = ""; b.typed = [:]; b.ids = [:]; b.goalAt = nil; b.flags = ["Play a sound for new messages", "Show badges"]; b.changedAt = Date().addingTimeInterval(-9)
            b.m.brain.forget(); b.m.brain.warm(); wait(2.0); let c0 = t.tally, t0 = Date(); var asked: [String] = []
            b.m.submit(j.ask); wait(0.1)
            while b.m.busy, Date().timeIntervalSince(t0) < 40 { if let q = b.m.question { asked.append(q); b.m.decide(true) }; wait(0.02) }
            let end = Date().timeIntervalSince(t0); wait(0.2); if b.goalAt == nil, j.good(b.deeds) { b.goalAt = t0.addingTimeInterval(end) }
            let said = (b.m.note ?? "").lowercased()
            for (n, w, d) in [("ask", ["35"], "SAID 35"), ("where", ["hill park", "tuesday", "pointed", "there"], "SAID hill park"), ("weather", ["24"], "SAID 24"), ("closed", ["closed", "march"], "SAID closed"), ("albums", ["2", "two"], "SAID 2")] where j.name == n && w.contains(where: said.contains) { b.did(d); b.goalAt = t0.addingTimeInterval(end) }
            let ok = b.goalAt != nil && !j.bad(b.deeds), goal = b.goalAt?.timeIntervalSince(t0) ?? 99, k = t.tally - c0
            n += 1; if ok { right += 1; goals.append(goal); ends.append(end) }; trips += k
            if j.name.hasPrefix("v-"), !j.good(b.deeds), let c = Reel.load().all.last?.past.last { print("WAS", j.name, c) }
            print(String(format: "BENCH %-10@ %@ goal %5.1f end %5.1f trips %d", j.name as NSString, ok ? "ok   " : "WRONG", goal, end, k), b.deeds, asked.isEmpty ? "" : "ASKED \(asked)", b.m.note.map { "note: \($0)" } ?? "")
        } }
        func mid(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }
        print(String(format: "TOTAL right %d/%d | goal median %.1f mean %.1f | end median %.1f mean %.1f worst %.1f | trips a job %.1f", right, n, mid(goals), goals.reduce(0, +) / Double(max(1, goals.count)), mid(ends), ends.reduce(0, +) / Double(max(1, ends.count)), ends.max() ?? 0, Double(trips) / Double(max(1, n))))
        b.m.brain.forget()
    }
}
#endif
