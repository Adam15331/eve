#if TESTING
import AppKit

/// Who is being talked to. JARVIS_ONLY=meant; JARVIS_MEANT=<file of label, state and sentence> only prints what eve makes of each.
enum MeantTests {
    static func run(_ t: (String, Bool) -> Void) {
        if let f = ProcessInfo.processInfo.environment["JARVIS_MEANT"], let s = try? String(contentsOfFile: f, encoding: .utf8) {
            for l in s.split(separator: "\n") {
                let p = l.components(separatedBy: "\t"); guard p.count == 3 else { continue }
                print("V", p[0], p[1], Meant.judge(p[2], busy: p[1] == "busy", order: Model.quick(p[2]) != nil), p[2], Meant.judge(p[2], busy: false) == .yes ? "likely" : "-", separator: "\t")
            }
            return
        }
        if let f = ProcessInfo.processInfo.environment["JARVIS_ROOM"] { room(f); return }
        words(t); aside(t); alive(t); whole(t)
    }
    private static func words(_ t: (String, Bool) -> Void) {
        for s in ["Eve, use the blue one", "Hey Eve what's on my calendar", "Good morning Eve, what have I got today?", "make it bigger, Eve", "scroll down a bit", "No, the other folder", "And then email it to Dad", "Cancel, cancel, cancel.", "Wait wait, not yet.", "Don't book it yet, just show me", "hold on", "wrong one", "don't", "Don't send it", "No, I said Bali", "delete the second paragraph", "open the downloads folder"] { t("for eve, at work: \(s)", Meant.judge(s, busy: true) == .yes) }
        for s in ["Did you eat yet?", "He never even called me back", "Mum, can you pass me the salt", "What time are you leaving tomorrow?", "Close the door please", "And in tonight's top story, the government has announced new plans for the railways", "Turn around and put your shoes on", "They've scored again in the eighty ninth minute", "Eve is so quick at this, look", "wait for me", "Okay.", "yeah", "Really?", "Stop it, Dad", "I told him he can't just take my phone"] { t("not for eve, at work: \(s)", Meant.judge(s, busy: true) == .no) }
        // It could be either: the work isn't stopped, and the AI is told.
        for s in ["Too long, cut it in half", "who's winning right now", "Only places with a pool", "Window seats if they're free", "Can you make the voice more formal"] { t("perhaps for eve, at work: \(s)", Meant.judge(s, busy: true) == .maybe) }
        for s in ["What's the weather in Bali?", "How do you say library in Spanish?", "remind me to call Grandma at six", "What year did the first person walk on the moon?", "Play something calm", "Eve?", "Tell Ann I'm late", "Are you listening to me right now?"] { t("for eve, at rest: \(s)", Meant.judge(s, busy: false) == .yes) }
        for s in ["Did you do your homework?", "She said she'd be home by eight", "Bro, where were you yesterday?", "It's Christmas Eve, so the shops shut early and everyone has gone home", "We went to the beach and then it started raining on us"] { t("not for eve, at rest: \(s)", Meant.judge(s, busy: false) == .no) }
        t("either version counts", Meant.judge("leave make a note", "Eve, make a note", busy: true) == .yes && Meant.judge("he never called me back", "she never called me back", busy: true) == .no)
        t("a follow-up", Meant.turns("No, something calmer") && !Meant.turns("so what did she say"))
        t("the AI's word for it", Meant.silent("Not for me.") && Meant.silent("not for me") && !Meant.silent("ok") && !Meant.silent("That's not for me to say"))
        // Greetings and short replies when idle vs busy or another voice.
        for s in ["hi", "Hi.", "hello eve", "hey eve", "good morning", "what time is it"] { t("greeting/time at rest: \(s)", Meant.judge(s, busy: false) == .yes) }
        t("instant greeting reply", Meant.reply("hi") == "Hi." && Meant.reply("hello eve") == "Hi." && Meant.reply("good morning") == "Morning." && Meant.reply("hi, open Safari") == nil)
        t("thanks only after a job or named", Meant.reply("thanks", recent: true) == "Anytime." && Meant.reply("thanks", recent: false) == nil && Meant.reply("thanks eve", recent: false) == "Anytime.")
        t("greeting while busy without name is ignored", Meant.judge("hi", busy: true) == .no && Meant.judge("hello", busy: true) == .no)
        for s in ["hi", "hello", "what time is it", "tell me something funny", "thanks"] { t("other voice still ignored: \(s)", Meant.judge(s, busy: false, speaker: .other) == .no) }
    }
    /// Plays a recording of a room, and prints what gets through and how loud somebody must be by then. JARVIS_OLDBAR: as it was until 31 December 2026.
    private static func room(_ f: String) {
        setvbuf(stdout, nil, _IOLBF, 0); setenv("JARVIS_WAV", f, 1); let v = Voice(), old = ProcessInfo.processInfo.environment["JARVIS_OLDBAR"] != nil, long = Double(ProcessInfo.processInfo.environment["JARVIS_SECS"] ?? "") ?? 60, t0 = Date()
        if !old { v.owner = { Meant.judge($0, $1, busy: false, order: Model.quick($0) != nil) } }
        v.heard = { s, o in print(String(format: "ROOM %5.1f bar %.3f", Date().timeIntervalSince(t0), v.level0), old ? "-" : "\(Meant.judge(s, o, busy: false, order: Model.quick(s) != nil))", s, separator: "\t") }
        v.working = { true }; v.listen(); if ProcessInfo.processInfo.environment["JARVIS_CLEANED"] != nil { RunLoop.main.run(until: Date().addingTimeInterval(1)); v.pretendClean() }
        while Date().timeIntervalSince(t0) < long { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        print(String(format: "BAR at the end %.3f", v.level0), "filter on:", v.isClean, String(format: "tried again in %.0f s", max(0, Echo.again))); v.stop(); v.ears.close()
    }
    private static func aside(_ t: (String, Bool) -> Void) {
        var a = Meant.Aside(); let now = Date(); t("nothing heard", a.take(123_456, now) == nil)
        a.add("too long", likely: true, now); a.add("who is it", now); let s = a.take(123_456, now) ?? ""
        t("what was heard: \(s)", s.contains("[Heard 123456, probably the user: \"too long\"]") && s.contains("[Heard 123456, the user or somebody else: \"who is it\"]") && a.isEmpty)
        for n in 0..<6 { a.add("line \(n)", now) }; let l = a.take(1, now) ?? ""; t("only the last three", !l.contains("line 2") && l.contains("line 3") && l.contains("line 5"))
        a.add("old", likely: true, now); t("not what is long past", a.take(1, now.addingTimeInterval(40)) == nil)
        a.add("open it", likely: true, now); t("said as it ended", a.late(now.addingTimeInterval(2)) == "open it" && a.isEmpty); a.add("he did", now); t("somebody else as it ended", a.late(now) == nil)
        let r = Brain.adding("\n[x]", to: ["content": [["type": "image"], ["type": "text", "text": "Done."]], "isError": false]); t("at the end of a result", ((r["content"] as? [[String: Any]])?[1]["text"] as? String) == "Done.\n[x]" && r["isError"] as? Bool == false)
    }
    /// The Mac's own way of taking its sound out: when it counts as dead, and that nothing is lost until it works.
    private static func alive(_ t: (String, Bool) -> Void) {
        let now = Date(); var a = Echo.Alive(now); t("alive: just begun", !a.dead(now.addingTimeInterval(3))); t("alive: nothing for long", a.dead(now.addingTimeInterval(4.5)))
        a.hear(true, now.addingTimeInterval(200)); a.hear(false, now.addingTimeInterval(202)); t("alive: a quiet moment", !a.dead(now.addingTimeInterval(203))); t("alive: died later", a.dead(now.addingTimeInterval(205)))
        Echo.forget(); Echo.silent(); let first = Echo.again; Echo.silent(); let second = Echo.again; Echo.forget(); t("silence: tried again later, then no more: \(first)", first > 290 && first < 301 && second > 1e6 && !Echo.broken)
        let v = Voice(), s = v.pretend([("plain", 0.01), ("bridge", 0.01), ("clean", 0), ("bridge", 0.01), ("clean", 0), ("clean", 0.00001), ("bridge", 0.01), ("clean", 0)])
        t("the second recorder goes on until there is sound: \(s)", s == ["plain", "bridge", "bridge", "bridge", "bridge", "clean", "clean", "clean"])
    }
    /// An AI that looks at the screen six times, half a second apart, and writes down what it gets.
    private static let script = #"""
    #!/usr/bin/python3 -u
    import sys,json,time,threading,queue,re
    if len(sys.argv)>1 and sys.argv[1]=='auth': print('{"loggedIn":true}'); sys.exit()
    q=queue.Queue(); log=open(__file__+'.log','a')
    def w(o): sys.stdout.write(json.dumps(o)+'\n'); sys.stdout.flush()
    def note(s): log.write(s+'\n'); log.flush()
    def read():
        for l in sys.stdin: q.put(json.loads(l))
        q.put(None)
    threading.Thread(target=read,daemon=True).start(); n=0; back=[]
    def get(kind,secs):
        end=time.time()+secs
        while time.time()<end:
            try: o=q.get(timeout=max(0.01,end-time.time()))
            except queue.Empty: return None
            if o is None: sys.exit()
            if o['type']==kind: return o
            if o['type']=='user': back.append(o)
            elif o['type']=='control_request' and o['request'].get('subtype')=='interrupt': note('interrupt'); return 'stop'
    while True:
        o=back.pop(0) if back else get('user',60)
        if o in (None,'stop'): continue
        t=[c['text'] for c in o['message']['content'] if c['type']=='text'][0]; m=re.search(r'marked Heard (\d+)',t); ask=t.split('[End of screen')[-1]; note('asked '+ask.replace('\n','|')); said='ok'; cut=False
        if 'hall' in ask:
            for k in range(6):
                n+=1; w({"type":"control_request","request_id":"a%d"%n,"request":{"subtype":"mcp_message","server_name":"jarvis","message":{"jsonrpc":"2.0","id":n,"method":"tools/call","params":{"name":"read_screen","arguments":{}}}}})
                r=get('control_response',9)
                if r in (None,'stop'): cut=True; break
                x=r['response']['response']['mcp_response']['result']['content'][0]['text']; note('look %d'%k)
                for h in re.findall(r'\[Heard (\d+), ([^:]*): "([^"]*)"\]',x): note('heard %s %s: %s'%('right' if m and h[0]==m[1] else 'WRONG',h[1],h[2]))
                if get('nothing',0.5)=='stop': cut=True; break
            if not cut and 'slowly' in ask: note('last'); get('nothing',1.5)
        elif 'moon' in ask: said='The moon is far away.'
        elif 'Probably not said to you' in ask: said='not for me'
        w({"type":"result","is_error":False,"result":said}); note('cut' if cut else 'over')
    """#
    /// The way it goes for real: words come in while eve works.
    private static func whole(_ t: (String, Bool) -> Void) {
        let f = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-meant-\(getpid()).py"), out = f.path + ".log", was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], practice = Screen.practice
        try? script.write(to: f, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path); setenv("JARVIS_CLAUDE", f.path, 1); Screen.practice = true
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; Screen.practice = practice; try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(atPath: out) }
        let d = AppDelegate(), m = d.m; m.tools.screen.fake = { _ in AX.hop { var k = FakeScreen.page(["Door"], title: "Hall"); k.pid = NSRunningApplication.current.processIdentifier; return k } }
        func notes() -> String { (try? String(contentsOfFile: out, encoding: .utf8)) ?? "" }
        func count(_ s: String) -> Int { notes().components(separatedBy: "\n").filter { $0.hasPrefix(s) }.count }
        func wait(_ s: Double, _ ok: () -> Bool) { let end = Date().addingTimeInterval(s); while Date() < end, !ok() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        func begin(_ s: String) { m.fresh(); try? "".write(toFile: out, atomically: false, encoding: .utf8); m.voice.heard(s, ""); wait(8) { count("look 0") == 1 } }
        // A room full of people. Nothing stops, nothing waits, and it is asked once.
        begin("look round the hall"); t("at work", m.busy && count("look 0") == 1); var held = false, lit = false
        for s in ["He never even called me back", "did you eat yet", "and now over to the weather with Tom", "I can't believe she said that to him", "pass me the salt please"] {
            m.voice.partial(s); held = held || m.tools.userTalking; lit = lit || m.hearing; m.voice.heard(s, ""); wait(0.35) { false }
        }
        t("its hands don't wait for the room", !held); t("it doesn't look up", !lit); wait(8) { !m.busy }
        t("a chat doesn't stop the work: \(notes().suffix(300))", count("asked") == 1 && count("interrupt") == 0 && count("look") == 6 && count("over") == 1)
        // A remark that could be for eve goes along, with the right number, and nothing stops.
        begin("look round the hall"); m.voice.partial("make it sound less stiff"); held = m.tools.userTalking; m.voice.heard("Make it sound less stiff", ""); wait(8) { !m.busy }
        t("a remark goes along: \(notes().suffix(300))", !held && count("asked") == 1 && count("interrupt") == 0 && count("heard right") == 1 && notes().contains("Make it sound less stiff") && count("heard WRONG") == 0)
        // Clearly for eve: at once, as always.
        begin("look round the hall"); m.voice.partial("Eve, look at the door instead"); t("words for eve hold its hands", m.tools.userTalking && m.hearing); m.voice.heard("Eve, look at the door instead", ""); wait(4) { count("asked") == 2 }; t("words for eve are taken at once", count("interrupt") == 1 && count("asked") == 2)
        begin("look round the hall"); m.voice.heard("Stop", ""); wait(3) { !m.busy }; t("stop still stops", !m.busy && count("look") < 6)
        // Said when the last look was over already.
        begin("look round the hall slowly"); wait(8) { count("last") == 1 }; m.voice.heard("What's the capital of France?", ""); wait(6) { count("asked") == 2 }; t("a question as it ended isn't lost: \(notes().suffix(200))", count("asked") == 2 && count("interrupt") == 0)
        // At rest: what isn't for eve is met with nothing, and the answer that stood there stays.
        begin("nothing"); m.fresh(); m.voice.heard("how far away is the moon", ""); wait(5) { m.note != nil }; let note = m.note; t("an answer: \(note ?? "-")", note?.contains("far away") == true)
        m.voice.heard("Excuse me, is this seat taken?", ""); wait(5) { !m.busy && count("over") > 1 }; wait(0.3) { false }; t("not for eve, so nothing is said: \(m.note ?? "-") \(m.hint ?? "-")", m.note == note && m.hint == nil && m.tools.request.isEmpty)
        let n = count("asked"); m.voice.heard("She said she'd be home by eight", ""); wait(0.5) { false }; t("a chat doesn't even reach the AI", count("asked") == n && !m.busy && m.note == note)
        // Greetings and thanks right after a job get an instant note without the AI.
        m.openedAt = Date(); m.voice.heard("hi", ""); t("hi answered instantly: \(m.note ?? "-")", m.note == "Hi." && count("asked") == n && !m.busy)
        m.voice.heard("hello eve", ""); t("hello eve answered instantly: \(m.note ?? "-")", m.note == "Hi." && count("asked") == n && !m.busy)
        m.voice.heard("what time is it", ""); t("what time is it answered instantly: \(m.note ?? "-")", m.note?.hasPrefix("It's ") == true && count("asked") == n && !m.busy)
        m.spokeAt = Date(); m.voice.heard("thanks", ""); t("thanks right after a job answered instantly: \(m.note ?? "-")", m.note == "Anytime." && count("asked") == n && !m.busy)
        // Short requests right after opening are for eve (not doubtful); chatter to others still isn't.
        m.openedAt = Date(); t("short request right after open is .yes", m.who("help me out") == .yes && m.who("tell me something funny") == .yes)
        t("talk to another person right after open stays .no", m.who("Mum, pass the salt") == .no && m.who("She said she'd be home by eight") == .no)
        m.openedAt = .distantPast; m.spokeAt = .distantPast; t("stray thanks long after stays .no", m.who("thanks") == .no)
        m.fresh()
    }
}
#endif
