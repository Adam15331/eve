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
    private static let opened = rx(#"^(?:open|launch|start|go to|go on|bring up|pull up)(?: up)? (?:the )?(?:my )?(apple music|music|itunes|spotify)(?: app)?(?:,| and| then)+ (.+)$"#)
    private static let on = rx(#"^(.+?) (?:on|in|using|with|from) (?:the |my )?(apple music|music|itunes|spotify)(?: app)?$"#)
    private static let start = #"(?:play|put on|start|start playing|turn on|blast|listen to|hear|shuffle|hit play on|press play on)"#
    private static let any = rx("^" + start + #"(?: me| us)?(?: (?:some|any|a|my|the|random|good|nice|one of my|of my))* (?:music|songs?|tunes?|jams|something|anything|playlists?)(?: on)?$|^put (?:on )?(?:some |the |my |a )?(?:music|tunes|songs?)(?: on)?$|^turn (?:some |the |my )?music on$"#)
    private static let loose = rx(#"\b(?:something|anything)\b"#), bare = rx(#"^(?:play|hit play|press play|click play|just play|play it)$"#)
    private static let pause = rx(#"^(?:pause|stop|turn off|shut off|cut|kill)(?: playing)? (?:the |this |that |my )?(?:music|songs?|tunes?|playlist|track|spotify)$|^turn (?:the |my )?music off$|^stop playing(?: music)?$"#)
    private static let resume = rx(#"^(?:resume|unpause|continue|keep playing|carry on with|carry on playing) (?:the |this |that |my )?(?:music|song|playlist|track)$"#)
    private static let next = rx(#"^(?:next|skip)(?: to)?(?: the| this| that)?(?: next)? (?:song|track|tune)$|^(?:play|go to|skip to|put on)(?: the)? next (?:song|track|one)$|^change (?:the|this) song$|^(?:play )?(?:a |another )(?:different )?song$"#)
    private static let previous = rx(#"^(?:play |go (?:back )?to |put on )?(?:the )?(?:previous|last) (?:song|track)$|^go back (?:a|one) (?:song|track)$"#)
    private static let again = rx(#"^(?:restart|replay|repeat) (?:the|this|that) (?:song|track)$|^play (?:this|that|the) (?:song|track) again$|^start (?:the|this) song (?:over|again)$"#)
    private static let mixed = rx(#"^shuffle(?: (?:my|the|all|some|of))*(?: (?:music|songs|library))?$"#)
    private static let what = rx(#"^(?:what|which) (?:song|track|music) is (?:this|that|playing|on|it)(?: right now| playing)?$|^what(?:'s| is) (?:(?:this|that|the) (?:song|track)(?: called| playing)?|playing|the name of (?:this|that|the) (?:song|track))$|^who (?:sings|is singing|made) (?:this|that)(?: song)?$|^who(?:'s| is) this (?:song )?by$"#)
    private static let named = rx("^" + start + #"(?: me| us)? (?:some |the song |the track |the album |a song called |songs by |music by |some music by |some songs by )?(.+)$"#)
    private static let list = rx(#"^(?:my |the |a )?(.+?) play ?list$|^(?:my |the |a )?play ?list (?:called |named )?(.+)$"#)
    /// Something other than music, or words only the AI can place.
    private static let other = rx(#"\b(?:games?|videos?|movies?|films?|levels?|episodes?|trailers?|podcasts?|shows?|clips?|youtube|netflix|tiktok|twitch|chess|against|with me|button|radio|station|news|it|this|that|these|those|one|first|second|last|next|something|anything|chill|sad|happy|relaxing|calm|upbeat|for (?:studying|sleep|sleeping|working|the gym))\b"#)

    /// The step that does it, or nil if these words aren't plainly about music. `front` is the app in use.
    static func read(_ s: String, known: [String: String], front: String, state: State = Songs.state) -> [String: String]? {
        var t = s.trimmingCharacters(in: .whitespaces), app = "", show = false; guard t.count < 100 else { return nil }
        func which(_ n: String) -> String { n.lowercased() == "spotify" ? "Spotify" : "Music" }
        if let m = take(opened, t) { app = which(m[1]); t = Direct.trim(m[2]); show = true }
        if let m = take(on, t), !hits(any, t) { app = which(m[2]); t = m[1] }
        func act(_ op: String, _ text: String = "", list: Bool = false) -> [String: String] { var o = ["op": op]; if !text.isEmpty { o["text"] = text }; if !app.isEmpty { o["name"] = app }; if show { o["look"] = "yes" }; if list { o["to"] = "playlist" }; return o }
        let inside = !app.isEmpty || players.values.contains(front), web = Safety.isBrowser(front)
        if hits(any, t) { return web && !inside && hits(loose, t) ? nil : act(hits(rx("^shuffle"), t) ? "shuffle" : "play") }
        if hits(bare, t) { return inside ? act("play") : nil }
        if hits(pause, t) { return act("pause") }; if hits(resume, t) { return act("resume") }; if hits(next, t) { return act("next") }
        if hits(previous, t) { return act("previous") }; if hits(again, t) { return act("again") }; if hits(mixed, t) { return act("shuffle") }
        if hits(what, t) { return state.on || inside ? act("what") : nil }
        // One word, and only while there is music it can be about.
        if state.on || inside, !web || state.on { switch t.lowercased() { case "pause", "pause it": return act("pause"); case "skip", "skip it", "skip this", "skip this one": return act("next"); default: break } }
        if state.paused || inside, ["resume", "unpause", "keep playing"].contains(t.lowercased()) { return act("resume") }
        guard let n = take(named, t)?[1], n.split(separator: " ").count <= 9 else { return nil }
        if let l = take(list, n) { let x = l[1].isEmpty ? l[2] : l[1]; return hits(other, x) && x.split(separator: " ").count < 2 ? nil : act("play", x, list: true) }
        // "Play Minecraft" opens a game, and "play Dreams" inside one is about the game.
        guard hits(rx("^(?:play|put on|listen to|shuffle|blast|hear)"), t), !hits(other, n), known[Model.plain(n)] == nil else { return nil }
        guard inside || state.on || state.paused || n.contains(" by ") || Places.desk.contains(front) || front.hasPrefix("com.apple.") else { return nil }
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
    static func heard(_ s: String, _ app: String) { if s == "Playing" { state = .init(on: true, app: app) } else if app == state.app || !state.on { state = .init(on: false, paused: s == "Paused", app: app) } }

    /// Songs out of the Mac's own speakers reach the microphone, and nobody means the words in them. Then only what is clearly an order counts.
    static func lyrics(_ s: String, answering: Bool) -> Bool {
        guard state.on, !answering, speakers() else { return false }; return !forEve(s)
    }
    private static let calls = rx(#"^(?:(?:ok|okay|hey|hi|um|uh|so|please)[, ]+)*(?:eve|jarvis|can you|could you|will you|would you|please)\b|\b(?:eve|please)[.!?]*$"#)
    static func forEve(_ s: String) -> Bool { hits(calls, s) || Voice.command(s) || Model.quick(s) != nil || Model.commands(Direct.trim(s)) }
    #if TESTING
    static var loud: Bool?
    #endif
    private static func speakers() -> Bool {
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
        func w(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["the", "a", "my", "and", "of"].contains($0) } }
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
    static func run(_ a: [String: Any], stop: @escaping () -> Bool) throws -> String {
        let op = (a["op"] as? String ?? "play").lowercased(), text = (a["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let given = a["name"] as? String ?? "", app = players[given] != nil ? given : choose(); guard !stop() else { throw Fail(Tools.halted) }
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
            guard app == "Music" else { throw Fail("Spotify can't be told a name directly. Use open_url spotify:search: with the words, then click Play.") }
            let isList = a["to"] as? String == "playlist", part = text.range(of: " by ", options: .caseInsensitive).map { String(text[..<$0.lowerBound]) } ?? text
            let raw = try ask(app, front + ["set o to \"\"", "repeat with p in playlists", "set o to o & \"L\" & tab & (persistent ID of p) & tab & (name of p) & tab & linefeed", "end repeat"]
                + (isList ? [] : ["try", "set f to (search library playlist 1 for (item 1 of argv))", "if (count of f) > 40 then set f to items 1 thru 40 of f", "repeat with x in f", "set o to o & \"S\" & tab & (persistent ID of x) & tab & (name of x) & tab & (artist of x) & linefeed", "end repeat", "end try"]) + ["return o"], [part], stop: stop)
            let all = raw.components(separatedBy: "\n").compactMap { l -> Hit? in let p = l.components(separatedBy: "\t"); return p.count > 3 ? .init(id: p[1], name: p[2], by: p[3], list: p[0] == "L") : nil }
            guard let h = best(text, all, list: isList) else {
                if isList { throw Fail("There is no playlist called \(text). Their playlists: " + all.filter(\.list).prefix(30).map(\.name).joined(separator: ", ") + ". If one of these is what they said, play it. Otherwise only say there is no such playlist, and look nowhere else.") }
// Music opens its own search while Claude is still being told.
                #if !TESTING
                if let u = URL(string: find(text)) { NSWorkspace.shared.open(u) }
                #endif
                throw Fail("\(text) isn't in their own songs, so Music is now showing its search for it. In one go: open_app Music, wait_for the title, then click the song's title with count=2. No need to look first or type anything.")
            }
            let r = try ask(app, ["set was to my mark()"] + (op == "shuffle" ? ["set shuffle enabled to true"] : []) + [h.list ? "play (first playlist whose persistent ID is (item 1 of argv))" : "play (first track of library playlist 1 whose persistent ID is (item 1 of argv))", "return my fresh(was, 12)"], [h.id], stop: stop)
            let s = try playing(r); return h.list ? "Playing \(Safety.short(h.name, 40))." : s
        default: throw Fail("Use play, pause, resume, next, previous, again, shuffle or what.")
        }
    }
    private static func find(_ s: String) -> String {
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-_.~"); return "music://music.apple.com/search?term=" + (s.replacingOccurrences(of: " by ", with: " ").addingPercentEncoding(withAllowedCharacters: ok) ?? "")
    }
    static var open: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: players["Music"]!).isEmpty }
    /// The app they are listening to, else the one that is open, else the one they put on this Mac themselves.
    private static func choose() -> String {
        if !state.app.isEmpty { return state.app }; let open = players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.value).isEmpty }.map(\.key)
        if open.count == 1 { return open[0] }; return NSWorkspace.shared.urlForApplication(withBundleIdentifier: players["Spotify"]!) != nil ? "Spotify" : "Music"
    }
}
