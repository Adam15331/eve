#if TESTING
import AppKit
/// Jobs that end with their last step instead of with Claude's closing word. The Claude here is a small script; the screens are made up.
enum TripTests {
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
    n=0; back=[]
    def get(kind,secs=9):
        end=time.time()+secs
        while time.time()<end:
            try: o=q.get(timeout=max(0.01,end-time.time()))
            except queue.Empty: return None
            if o is None: sys.exit()
            if o['type']==kind: return o
            if o['type']=='user': back.append(o)
            elif o['type']=='control_request' and o['request'].get('subtype')=='interrupt': note('interrupt'); return 'stop'
    def call(name,args):
        global n; n+=1
        w({"type":"control_request","request_id":"a%d"%n,"request":{"subtype":"mcp_message","server_name":"jarvis","message":{"jsonrpc":"2.0","id":n,"method":"tools/call","params":{"name":name,"arguments":args}}}})
        while True:
            r=get('control_response')
            if r in (None,'stop'): return r
            return r['response']['response']['mcp_response']['result']['content'][0]['text']
    def click(*l): return [{"do":"click","label":x} for x in l]
    while True:
        o=back.pop(0) if back else get('user',60)
        if o in (None,'stop'): continue
        t=[c['text'] for c in o['message']['content'] if c['type']=='text'][0]; t=''.join(l for l in t.splitlines(True) if not l.startswith('[What the microphone hears')); t=t.split('[End of screen')[-1]; ask=t.split(']\n',1)[-1]; note('asked '+ask.replace('\n','|'))
        def has(s): return s in ask
        late=1.0; said='Here is a long story about what I did.'; then='done'; steps=click('Door')
        if has('beta'): steps=click('Lamp')
        if has('look'): then='more'
        if has('dead'): steps=click('Dead')
        if has('box'): steps=click('Box')
        if has('fault'): steps=click('Fault')
        if has('rules'): steps=click('Rules')
        if has('missing'): steps=click('Door','Nowhere')
        if has('skip'): steps=[{"do":"click","label":"Not now","optional":True}]+steps
        if has('forever'): late=30
        r=call('steps',{"steps":steps,"then":then}); note('got '+str(r).split('\n')[0])
        if has('again'): note('late '+str(call('steps',{"steps":click('Lamp'),"then":"done"})).split('\n')[0])
        x=get('nothing',late)
        if back: note('MIXED')
        w({"type":"assistant","message":{"id":"m","content":[{"type":"text","text":said}]}}); w({"type":"result","is_error":False,"result":said}); note('over')
    """#
    static func run(_ t: (String, Bool) -> Void) {
        if let o = ProcessInfo.processInfo.environment["JARVIS_ONLY"], o != "trips-rule" { PhoneTests.run(t) }
        let quick = ProcessInfo.processInfo.environment["JARVIS_ONLY"] == "trips-rule"        // only the judgement, in seconds
        if !quick { FixesTests.run(t); FixesVideo.run(t); FixesUpdate.run(t); FixesControl.run(t); FixesRest.run(t); FixesSafety.run(t); FixesOn.run(t); FixesMore.run(t); ShellTests.run(t); PetTests.run(t); TourTests.run(t); ChessTests.run(t); TeachTests.run(t); BackTests.run(t) }
        func S(_ l: [String], title: String = "Hall", dialog: Bool = false) -> Look { var k = FakeScreen.page(l, title: title); k.pid = NSRunningApplication.current.processIdentifier; k.dialog = dialog; return k }
        // The judgement on its own.
        func plain(_ from: Look, _ to: Look, _ kind: String = "click", say: String = "Clicked \"A\".", first: String? = nil) -> Bool {
            var p = Proof(from); if let first { p.next(["do": "click", "label": "A"], nil); p.did("click", .init("Clicked \"A\". Nothing visible changed.", from)); p.next(["do": "click", "label": first], from) } else { p.next(["do": kind, "label": "A"], nil) }
            p.did(kind, .init(say, to)); return p.holds([say])
        }
        let a = S(["A", "B"]), b = S(["A", "C"], title: "Room")
        t("trip plain", plain(a, b)); t("trip nothing changed", !plain(a, a, say: "Clicked \"A\". Nothing visible changed."))
        t("trip dialog", !plain(a, S(["C"], dialog: true))); var l = b; l.loading = true; t("trip loading", !plain(a, l)); l = b; l.busy = true; t("trip busy", !plain(a, l))
        for s in ["Something went wrong", "Couldn’t save", "Message not sent", "Error 12", "No results for cats", "Please enter a name", "This server is full", "Sign in to go on", "Can't connect", "You are offline"] { t("trip trouble: \(s)", !plain(a, S(["A", s]))) }
        t("trip old trouble", plain(S(["A", "Error log"]), S(["C", "Error log"])))
        for s in ["Submit", "Continue", "I agree", "Join Server", "Next"] { t("trip more: \(s)", !plain(a, S(["C", s]))) }
        t("trip own words", !plain(a, b, say: "Notes was opened, but its window isn't in front yet.") && plain(a, b, say: "Clicked \"Don't disturb\"."))
        t("trip unsure middle", !plain(a, b, first: "B")); t("trip slow middle", plain(a, b, first: "New here"))
        // A full new web page mentions errors and signing in all the time. It only counts if the page itself is the trouble.
        let shop = (0..<45).map { "Thing \($0)" }
        func W(_ l: [String], _ title: String = "Shop", role: String? = nil) -> Look { var k = S(l, title: title); k.bundle = "com.google.Chrome"; k.page = true; if let role { for n in k.items.indices where k.items[n].label == l.last { k.items[n].role = role } }; return k }
        let web = W(["A", "B"], "Start")
        for s in ["Sign in", "Log in or sign up", "Study finds errors in old maps", "What went wrong at the bank", "They can't stop winning", "Create", "Save", "Join us", "Next"] { t("trip full page: \(s)", plain(web, W(shop + [s]))) }
        for s in ["Page not found", "Error 404", "Something went wrong", "No results for zzq", "Access denied", "Sign in to continue", "Please try again later", "This video isn't available", "Wikipedia does not have an article with this exact name.", "Verify you are human"] { t("trip broken page: \(s)", !plain(web, W(shop + [s]))) }
        t("trip sign-in page", !plain(web, W(shop, "Sign in - Shop")) && !plain(web, W(shop + ["Password"], role: "AXSecureTextField"))); t("trip error page", !plain(web, W(shop, "Error")))
        t("trip page goes on", !plain(web, W(shop + ["Continue"], role: "AXButton")) && !plain(web, W(shop + ["I agree"], role: "AXButton")))
        t("trip same page", !plain(W(shop, "Shop"), W(shop + ["Couldn't add this: error"], "Shop")) && !plain(W(shop, "Shop"), W(shop + ["Join Server"], "Shop")))
        t("trip thin page", !plain(web, W(["Sign in"])))
        if let f = ProcessInfo.processInfo.environment["JARVIS_PAGES"], let d = FileManager.default.contents(atPath: f), let all = try? JSONSerialization.jsonObject(with: d) as? [String: [String: Any]] {
            for (n, p) in all.sorted(by: { $0.key < $1.key }) {
                let it = (p["items"] as? [[String]] ?? []); var k = S(it.map { $0[1] }, title: p["title"] as? String ?? ""); k.bundle = "com.google.Chrome"
                for i in k.items.indices where i < it.count { k.items[i].role = ["a": "AXLink", "button": "AXButton", "field": "AXTextField"][it[i][0]] ?? "AXStaticText" }
                var q = Proof(web); q.next(["do": "open_url"], nil); q.did("open_url", .init("Opened it in the browser.", k)); print("PAGE", n, q.holds(["Opened it in the browser."]) ? "finishes" : "asks (\(q.why.prefix(90)))")
            }
        }
        t("trip scroll", plain(W(shop), W(shop + ["Error log", "Sign in"]), "scroll")); t("trip app redraws", plain(S(["A", "B"]), S(shop + ["Sign in"], title: "Hall")) && !plain(S(["A", "B"]), S(shop + ["Something went wrong"], title: "Hall")))
        func M(_ w: String, _ l: [String]) -> String? { Match.many(w, l.enumerated().map { FakeScreen.item($0.offset, "Link", $0.element) }, bundle: "com.google.Chrome")?.label }
        t("trip one or many", M("volcano", ["Home", "How volcanoes work", "Learn chess"]) == "How volcanoes work" && M("blue hoodies", ["Blue hoodie", "Red hoodie"]) == "Blue hoodie" && M("story", ["Stories", "Home"]) == "Stories")
        t("trip one or many, someone else", M("Sam Smith", ["Sam Lee Smith"]) == nil && M("gym playlist", ["Playlist: my gym"]) == nil)
        t("trip one or many, unsure", M("volcano", ["Volcanoes", "Volcanoes near me"]) == nil && M("volcano", ["Volcanic rock"]) == nil && M("save files", ["Don't save files"]) == nil && M("delete photo", ["Delete photos"]) == nil && M("buy ticket", ["Buy tickets"]) == nil && M("glass", ["Glas"]) == nil && M("level 5", ["Levels 6"]) == nil)
        func two(_ next: String) -> Bool { var p = Proof(a); let s1 = "Clicked \"A\". Nothing visible changed.", s2 = "Clicked \"\(next)\"."; p.next(["do": "click", "label": "A"], nil); p.did("click", .init(s1, a)); p.next(["do": "click", "label": next], a); p.did("click", .init(s2, b)); return p.holds([s1, s2]) }
        t("trip slow first step", two("New here") && !two("B"))
        if quick { return }
        // A switch nobody had seen may have been on already.
        func flip(_ from: Look) -> Bool { var i = FakeScreen.item(9, "CheckBox", "Dark mode"); i.on = true; var to = b; to.items.append(i); var p = Proof(from); p.next(["do": "click", "label": "Dark mode"], a); p.did("click", .init("Clicked.", to)); return p.holds(["Clicked."]) }
        var seen = a; var off = FakeScreen.item(9, "CheckBox", "Dark mode"); off.on = false; seen.items.append(off); t("trip switch", flip(seen) && !flip(a))
        let ok: [String: Any] = ["_meta": ["eve/plain": 1], "isError": false], plan: [String: Any] = ["steps": [["do": "click"]], "then": "done"]
        t("trip ends", Brain.ends("steps", plan, ok, ask: "open the door") && !Brain.ends("steps", plan, ok, ask: "what's behind the door") && !Brain.ends("steps", plan, ok, ask: "open the door\nhow many are there?") && !Brain.ends("steps", plan, ok, ask: "open the door and tell me who is there"))
        t("trip needs all steps", !Brain.ends("steps", ["steps": [["do": "click"], ["do": "click"]], "then": "done"], ok, ask: "open") && !Brain.ends("steps", ["steps": [["do": "click"]]], ok, ask: "open") && !Brain.ends("steps", plan, ["isError": false], ask: "open") && !Brain.ends("steps", plan, ["_meta": ["eve/plain": 1], "isError": true], ask: "open"))

        // The whole way, with a pretend Claude that is slow to say its last word.
        let f = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("eve-trip-\(getpid()).py"), log = f.path + ".log"
        try? script.write(to: f, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        let was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], practice = Screen.practice; setenv("JARVIS_CLAUDE", f.path, 1); Screen.practice = true
        defer { if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; Screen.practice = practice; try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(atPath: log) }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
        let base = ["Door", "Lamp", "Dead", "Box", "Fault", "Rules", "Wall"]; var page = "", clicks: [String] = [], moved = Date()
        let m = Model(); m.tools.screen.fake = { _ in AX.hop {
            switch page { case "Door": return S(["Garden", "Lamp"], title: "Garden"); case "Lamp": return S(base + ["The lamp is on"]); case "Box": return S(["Which box?"], title: "Box", dialog: true)
            case "Fault": return S(base + ["Something went wrong"]); case "Rules": return S(["House rules", "I agree"], title: "Rules"); default: return S(base) } } }
        m.tools.screen.fakeClick = { _, i in AX.hop { clicks.append(i?.label ?? "?"); moved = Date(); if i?.label != "Dead" { page = i?.label ?? "" } } }
        m.tools.screen.live.fakeMoved = { AX.hop { moved } }; m.tools.screen.live.fakeDrawn = { AX.hop { moved } }; m.tools.screen.fakeDo = { _, _ in nil }
        func logged() -> String { (try? String(contentsOfFile: log, encoding: .utf8)) ?? "" }
        func begin() { m.fresh(); wait(0.2); Memory.shared.wipe(); page = ""; clicks = []; try? FileManager.default.removeItem(atPath: log); m.brain.warm(); wait(0.5) }
        /// How long until Eve was free, and what was shown.
        func go(_ s: String) -> (Double, String) { let t0 = Date(); m.submit(s); wait(8) { !m.busy }; return (Date().timeIntervalSince(t0), m.note ?? "") }

        if ProcessInfo.processInfo.environment["JARVIS_ONLY"] == "trips-real" {        // the same with the real Claude: three requests in one conversation
            unsetenv("JARVIS_CLAUDE"); m.brain.forget(); m.brain.warm(); wait(2.5)
            for s in ["the lamp is off, sort that out for me", "good, and now let the dog out through the door", "which two things did I ask you for?"] { let r = go(s); print("REAL", s, String(format: "%.1f", r.0), clicks, "note:", r.1, "closing:", m.brain.closing) }
            m.fresh(); return
        }
        begin(); let one = go("alpha"); let early = m.brain.closing; wait(1.6)
        t("trip ends at once \(String(format: "%.1f", one.0))", early && one.0 < 1.0 && clicks == ["Door"]); t("trip late words unseen", (m.note ?? "").isEmpty && !m.busy && !m.brain.closing && logged().contains("over"))
        let two = go("beta"); t("trip next works", clicks == ["Door", "Lamp"] || clicks == ["Door"] && two.0 < 9)

        begin(); _ = go("alpha"); let t0 = Date(); m.submit("beta please"); t("trip busy again", m.busy && m.brain.taken); wait(0.3); t("trip new one waits", clicks == ["Door"] && m.busy)
        wait(6) { !m.busy }; let took = Date().timeIntervalSince(t0); wait(0.1)
        t("trip straight after \(String(format: "%.1f", took))", clicks == ["Door", "Lamp"] && (m.note ?? "").isEmpty && took < 2.5); t("trip never mixed", !logged().contains("MIXED") && logged().contains("asked beta")); wait(1.2)

        begin(); _ = go("alpha again"); wait(1.6); t("trip nothing after the end", clicks == ["Door"] && logged().contains("late The user pressed Stop") && !m.busy && (m.note ?? "").isEmpty)
        // A click that did nothing, on a screen whose picture is the same afterwards: the job ends there, with a note.
        begin(); m.tools.screen.fakePrint = { Screen.Print(px: .init(repeating: 90, count: 288 * 180), w: 288, h: 180, mouse: .zero) }
        m.tools.screen.live.fakeDrawn = { .distantPast }
        let dead = go("dead"); let told = m.note ?? ""
        t("trip nothing changed ends at once \(String(format: "%.1f", dead.0)) \(told)", clicks == ["Dead"] && told == "Nothing changed." && dead.0 < 3)
        m.tools.screen.fakePrint = nil; m.tools.screen.live.fakeDrawn = { AX.hop { moved } }
        begin(); _ = go("alpha"); m.submit("beta please"); wait(0.1); m.stop(); wait(2); t("trip stop while waiting", clicks == ["Door"] && !m.busy && !logged().contains("asked beta"))
        let after = go("beta now"); t("trip after stop", clicks == ["Door", "Lamp"] && after.0 < 2)
        begin(); _ = go("alpha"); m.submit("beta please"); wait(0.1); m.submit("no, look instead"); wait(6) { !m.busy }; t("trip two while waiting", logged().contains("asked beta please|no, look instead") && !logged().contains("MIXED") && clicks == ["Door", "Lamp"] && !m.busy)
        // The next sentence was already being guessed at while the last job's words were still on their way.
        begin(); _ = go("alpha"); m.brain.headStart("beta now", "beta now"); wait(1.6); let held = clicks == ["Door"]; m.submit("beta now"); wait(6) { !m.busy }; t("trip head start", held && clicks == ["Door", "Lamp"] && logged().components(separatedBy: "asked beta").count == 2 && !logged().contains("MIXED"))
        begin(); _ = go("alpha"); m.brain.headStart("dead", "dead"); wait(0.1); m.brain.drop(); m.submit("beta now"); wait(6) { !m.busy }; t("trip head start dropped", clicks == ["Door", "Lamp"] && !logged().contains("MIXED"))
        begin(); _ = go("alpha forever"); m.submit("beta please"); wait(6) { !m.busy }; t("trip Claude never ends", clicks == ["Door", "Lamp"])

        for s in ["alpha look", "dead", "box", "fault", "rules", "missing", "what is alpha", "skip alpha"] { begin(); let r = go(s); t("trip waits for Claude: \(s) \(String(format: "%.1f", r.0))", r.0 > 1.0 && logged().contains("over") && !m.brain.closing) }
        // Opening the page is not the job: the button that was asked for must have been pressed.
        for (ask, said, names, want) in [("find Blue Skies and play it", "Clicked \"Blue Skies\".", ["Home", "Play song"], "Play song"), ("find Blue Skies and play it", "Clicked \"Play song\".", ["Home", "Play song"], nil), ("play the volcano one", "Clicked \"How volcanoes work\".", ["Pause", "Play next"], nil),
            ("put the receipt photo in the bin", "Pressed cmd+delete.", ["Move to bin", "Share"], "Move to bin"), ("put the receipt photo in the bin", "Clicked \"Move to bin\".", ["Move to bin"], nil), ("open my albums", "Clicked \"Albums\".", ["Play", "Delete", "Add to library"], nil), ("join the chess club", "Clicked \"Chess club\".", ["Join Server"], "Join Server"),
            ("add it to my basket", "Clicked \"Hoodie\".", ["Add to basket"], "Add to basket"), ("follow Sam", "Clicked \"Sam\".", ["Follow"], "Follow"), ("follow Sam", "Clicked \"Follow\".", ["Following", "Unfollow"], nil), ("launch Kart Heroes", "Clicked \"Kart Heroes\".", ["Launch", "Uninstall"], "Launch"), ("delete the old note", "Clicked \"Old note\".", ["Delete note"], "Delete note")] as [(String, String, [String], String?)] {
            t("done? \(ask) / \(said)", Proof.undone(ask, ["1. " + said], FakeScreen.page(names)) == want) }
        do {        // Play is pressed once in a job, and again in the next
            let f = FakeScreen("play the song") { _, _ in FakeScreen.page(["Play song", "Next page"]) }; let a = f.steps([["do": "click", "label": "Play song"]]), b = f.steps([["do": "click", "label": "Play song"]])
            t("play once", f.clicks == ["Play song"] && !a.bad && !b.bad && b.text.contains("already") && !a.text.contains("Nothing visible")); f.k.begin(); _ = f.steps([["do": "click", "label": "Play song"]]); t("play next time", f.clicks.count == 2)
            _ = f.steps([["do": "click", "label": "Next page"]]); _ = f.steps([["do": "click", "label": "Next page"]]); t("others twice", f.clicks.count == 4) }
        do {        // The map of an app: made from clicks, only for that app, never for chats or the web
            let m = Atlas(), top = FakeScreen.page(["Home", "Settings"]), set = FakeScreen.page(["Home", "Settings", "Playback", "Card 4242 4242 4242 4242"]), back = FakeScreen.page(["Home", "Settings", "Crossfade"])
            func at(_ l: Look, _ b: String) -> Look { var x = l; x.bundle = b; return x }; func click(_ l: Look, _ n: String) -> Item { l.items.first { $0.label == n }! }
            m.learn(click(top, "Settings"), top, set); m.learn(click(set, "Playback"), set, back); let w = m.ways(top) ?? ""
            t("map leads on: \(w)", w.contains("\"Settings\" leads to: Playback") && w.contains("\"Playback\" leads to: Crossfade") && !w.contains("4242")); t("map other app", m.ways(at(top, "other.app")) == nil)
            for b in ["net.whatsapp.WhatsApp", "com.apple.MobileSMS", "com.google.Chrome", "com.apple.mail"] { let n = Atlas(); n.learn(click(top, "Settings"), at(top, b), at(set, b)); t("no map of \(b)", n.ways(at(top, b)) == nil) }
            m.wipe(); t("map wiped", m.ways(top) == nil) }
        do {
            let i = Intent("find the cheapest blue hoodie here and put a medium in my basket"); func v(_ l: String, _ d: String, _ a: String? = nil) -> Verdict { Safety.click(bundle: "com.google.Chrome", label: l, described: d, role: "AXButton", alert: a, intent: i) }
            for d in ["Add the hoodie, size M, $19, to the basket", "Adds it for £19.99", "Add it"] { t("basket is no purchase: \(d)", v("Add to basket", d) == .allow) }
            for l in ["Buy now", "Checkout", "Pay $19", "Place order", "Add to basket and pay", "Add to cart $19.99 one-click"] { t("still money: \(l)", v(l, "Buys the hoodie for $19") != .allow) } }
        do {        // A switch the user wants on, that the click turned off
            func end(_ on: Bool, _ ask: String) -> Bool { var p = Proof(FakeScreen.page(["Settings"]), ask); var l = FakeScreen.page(["Home"]); var i = FakeScreen.item(77, "CheckBox", "Crossfade"); i.on = on; l.items.append(i); p.next(["do": "click", "label": "Crossfade"], l); p.did("click", Tools.Done("Clicked \"Crossfade\".", l)); return p.holds(["1. Clicked \"Crossfade\"."], request: ask) }
            t("switch the right way", end(true, "turn on crossfade") && end(false, "turn off crossfade")); t("switch the wrong way", !end(false, "turn on crossfade") && !end(true, "turn crossfade off") && !end(true, "change crossfade")) }
        do { var l = FakeScreen.page(["Send"]); var b = FakeScreen.item(5000, "TextField", "Message"); b.value = "I'm late"; b.focused = true; l.items.append(b)
            t("done? words still in the box", Proof.undone("tell Sam I'm late", ["1. Typed."], l) == "Send" && Proof.undone("tell Sam I'm late", ["1. Clicked \"Send\"."], l) == nil); l.items.removeLast(); t("done? sent", Proof.undone("tell Sam I'm late", ["1. Pressed return."], l) == nil) }
        begin(); _ = go("missing"); t("trip failure is told", !(m.note ?? "").isEmpty || m.hint != "Done")
        m.fresh()
    }
}
#endif
