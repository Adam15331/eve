#if TESTING
import AppKit
/// Music asked for while Claude is busy, one song after another, and what Claude is told when a direct try failed. The Claude here is a small script, and no app is touched.
/// Called with ZergAirouteTests.run(t), at the end of SongsTests.run.
enum ZergAirouteTests {
    /// Answers after a second, or after 5 if the request says "long". Lets go at once when told to stop.
    static let script = #"""
    #!/usr/bin/python3 -u
    import sys,json,time,threading,queue
    if len(sys.argv)>1 and sys.argv[1]=='auth': print('{"loggedIn":true}'); sys.exit()
    q=queue.Queue(); log=open(__file__+'.log','a')
    def w(o): sys.stdout.write(json.dumps(o)+'\n'); sys.stdout.flush()
    def note(s): log.write(s+'\n'); log.flush()
    def read():
        for l in sys.stdin: q.put(json.loads(l))
        q.put(None)
    threading.Thread(target=read,daemon=True).start()
    while True:
        o=q.get()
        if o is None: sys.exit()
        if o['type']!='user': continue
        t=[c['text'] for c in o['message']['content'] if c['type']=='text'][0]
        note('asked '+('seen ' if '[End of screen' in t else 'blind ')+t.split('[End of screen')[-1].replace('\n','|'))
        end=time.time()+(5 if 'long' in t else 1)
        while time.time()<end:
            try: o=q.get(timeout=max(0.01,end-time.time()))
            except queue.Empty: break
            if o is None: sys.exit()
            if o['type']=='control_request' and o['request'].get('subtype')=='interrupt': note('interrupt'); break
        w({"type":"result","is_error":False,"result":"Forty two."})
    """#
    static func run(_ t: (String, Bool) -> Void) {
        let practice = Screen.practice; Screen.practice = true; defer { Screen.practice = practice }
        Songs.heard("Paused", "Music")
        // Which words are a request of their own.
        for (last, s, own) in [("what's the capital of France", "play hello by adele", true), ("text Sam I'm late", "pause the music", true), ("open YouTube", "play hello by adele", false), ("find a video about cats", "play hello by adele", false), ("open YouTube", "play hello by adele on spotify", true), ("open WhatsApp and", "play hello by adele", false), ("open YouTube", "next song", true), ("what's the capital of France", "and of Spain", false), ("", "play hello by adele", true), ("play something nice", "by adele", false)] {
            t("airoute own request: \(last) / \(s)", Model.apart(s, "", after: last) == own)
        }
        t("airoute the other listener", Model.apart("plate hello by adele", "play hello by adele", after: "what's the capital of France"))
        for (s, yes) in [("play hello by adele", true), ("play some sad songs", true), ("put on a relaxing playlist", true), ("play a game of chess", false), ("play the song and text Sam I'm late", false), ("play a video by adele", false), ("turn off music notifications", false), ("play hello by adele and then open Word", false), ("find songs by adele", false)] { t("airoute only music: \(s)", Model.sings(s) == yes) }
        let ch = "com.google.Chrome", fi = "com.apple.finder"
        for (s, f, yes) in [("play some sad songs", fi, true), ("play some sad songs", ch, false), ("play some sad songs on spotify", ch, true), ("play this song", fi, false), ("play the first song", fi, false), ("play some sad songs", "com.apple.Music", false), ("open Word", fi, false)] { t("airoute needs no look: \(s) in \(f)", Model.unseen(s, front: f) == yes) }
        t("airoute what ends a song", Model.replaces(["op": "play"]) && Model.replaces(["op": "pause"]) && !Model.replaces(["op": "next"]) && !Model.replaces(["op": "what"]))
        t("airoute told what failed", { let a = Model.tried(["op": "play", "text": "hello"], "No."), b = Model.tried(["op": "play", "text": "gym", "to": "playlist"], "No."); return a.contains("don't give a music step") && !b.contains("don't give") && b.contains("No.") }())

        // The whole way.
        let f = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-airoute-\(getpid()).py"), log = f.path + ".log"
        try? script.write(to: f, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], fake = Songs.fake, store = Songs.fakeStore; setenv("JARVIS_CLAUDE", f.path, 1)
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; Songs.fake = fake; Songs.fakeStore = store; Model.finder = nil; try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(atPath: log) }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        func logged() -> String { (try? String(contentsOfFile: log, encoding: .utf8)) ?? "" }
        func asked() -> Int { logged().components(separatedBy: "\n").filter { $0.hasPrefix("asked") }.count }
        /// Their library: Hello is in it. `slow` songs take a while to look up.
        let lock = NSLock(); var told: [String] = []
        Songs.fakeStore = { _ in [] }; Songs.fake = { a in
            lock.withLock { told.append(a.last ?? "") }
            if a[1].hasPrefix("set o to") { if a.last?.lowercased().contains("slow") == true { usleep(700_000) }; return "S\tid1\tHello\tAdele\nS\tid2\tSlow Hands\tNiall Horan\n" }
            return a.last == "id2" ? "Slow Hands\tNiall Horan\n" : a.last == "id1" ? "Hello\tAdele\n" : "\n"
        }
        let m = Model(); m.tools.screen.fake = { _ in AX.hop { var k = FakeScreen.page(["Door"], title: "Hall"); k.pid = NSRunningApplication.current.processIdentifier; return k } }
        func begin(_ s: String) { m.fresh(); wait(0.2); m.clearNote(); try? FileManager.default.removeItem(atPath: log); m.brain.warm(); wait(0.4); lock.withLock { told = [] }; if !s.isEmpty { m.submit(s); wait(4) { asked() == 1 } } }
        func took(_ s: Double, _ done: () -> Bool) -> Double { let t0 = Date(); wait(s, done); return Date().timeIntervalSince(t0) }

        begin("tell me a long story"); t("airoute the ai is busy", m.brain.taken && asked() == 1)
        m.voice.heard("play hello by adele", ""); var d = took(4) { m.note?.contains("Playing") == true }
        print(String(format: "airoute theirs, while the ai is busy: %.2f s", d)); t("airoute a song beside the ai's job: \(d) \(m.note ?? "-")", m.note == "Playing Hello by Adele." && d < 0.5 && m.brain.taken && !logged().contains("interrupt") && asked() == 1)

        begin("play some sad long songs"); m.voice.heard("play hello by adele", ""); d = took(4) { m.note?.contains("Playing") == true && !m.busy }; wait(0.5)
        print(String(format: "airoute instead of the ai's song: %.2f s", d)); t("airoute another song ends the ai's: \(d) \(logged())", m.note == "Playing Hello by Adele." && d < 0.7 && logged().contains("interrupt") && asked() == 1 && !m.brain.taken)

        // Not theirs, so it needs the screen: right after the answer, and without asking the AI.
        var found: [String] = []; Model.finder = { w in AX.hop { found.append(w.title) }; return "Playing \(w.title) by \(w.by)." }
        begin("what's the capital of France"); m.voice.heard("play starboy by the weeknd", ""); d = took(5) { !found.isEmpty && !m.busy }; wait(0.3)
        print(String(format: "airoute not theirs, while the ai answers: %.2f s", d)); t("airoute after the answer: \(d) \(found) \(logged())", found == ["starboy"] && d < 1.4 && asked() == 1 && !logged().contains("interrupt") && m.note == "Forty two." && m.hint == "Playing starboy by the weeknd.")
        // It couldn't be found there either: the AI hears so.
        Model.finder = { _ in nil }; begin("what's the capital of France"); m.voice.heard("play starboy by the weeknd", ""); wait(5) { asked() == 2 }
        t("airoute the ai carries on from there: \(logged())", asked() == 2 && logged().contains("eve tried this directly first") && logged().contains("don't give a music step"))
        // The AI has a long job: it gets both, and is told what is known.
        begin("tell me a long story"); m.voice.heard("play starboy by the weeknd", ""); wait(5) { asked() == 2 }
        t("airoute both are kept: \(logged())", asked() == 2 && logged().contains("One music step") && logged().components(separatedBy: "\n").last { $0.hasPrefix("asked") }?.contains("starboy") == true)

        let cuts = logged().components(separatedBy: "interrupt").count, on = m.brain.taken; m.voice.heard("pause the music", ""); wait(0.4); t("airoute pause leaves the ai's own job alone: \(on) \(logged())", on && logged().components(separatedBy: "interrupt").count == cuts)
        for x in ["play some music and email mom", "play my playlist and print the essay"] { t("airoute more than music: \(x)", !Model.sings(x)) }

        // The pretend app can't be interrupted, as the real script is, so only what the user is told counts here.
        // Stop ends it, also when it is only the song that is left.
        begin("tell me a long story"); m.voice.heard("play slow hands by niall horan", ""); wait(0.2); m.stop(); wait(1.2); t("airoute stop ends the song: \(m.note ?? "-") \(told)", m.note == nil && asked() == 1)
        // One song after another, with no AI in it.
        begin(""); m.submit("play slow hands by niall horan"); wait(0.2); m.submit("play hello by adele"); d = took(4) { m.note?.contains("Playing") == true }; wait(1)
        t("airoute the second song wins: \(m.note ?? "-") \(told) \(m.brain.news)", m.note == "Playing Hello by Adele." && d < 0.5 && asked() == 0 && !m.busy && !m.brain.news.contains("slow hands"))
        begin(""); m.submit("play hello by adele"); m.submit("next song"); wait(1.5) { !m.busy }; t("airoute next adds to a song", told.contains("id1"))
        // Straight to the AI, without a look at the screen first.
        begin("play some sad songs"); let front = Screen.frontApp?.bundleIdentifier ?? ""; t("airoute no look first: \(front) \(logged())", logged().contains("asked blind") == Model.unseen("play some sad songs", front: front) && logged().contains("asked"))
        begin("what's the capital of France"); t("airoute anything else is seen: \(logged())", logged().contains("asked seen") || !Screen.trusted); m.fresh(); wait(0.2)
    }
}
#endif
