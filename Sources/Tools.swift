import AppKit
import Carbon.HIToolbox

/// The only things the model can do. There is no shell and no way to read file contents.
final class Tools {
    let screen = Screen()
    var ask: (String) async -> Bool = { _ in false }
    var note: (String) -> Void = { _ in }
    var highlight: (CGPoint) -> Void = { _ in }
    var mark: (CGPoint, String) -> Void = { _, _ in }
    var ownFrames: () -> [CGRect] = { [] }
    var need: (Model.Need) -> Void = { _ in }
    /// Says that macOS is waiting for the user, or takes that back.
    var asks: (String?) -> Void = { _ in }
    /// The app this job is going on in.
    private var work: (pid: pid_t, epoch: Int) = (0, -1)
    private func worked(_ l: Look?) { if Back.here == nil, let l, l.pid != 0, l.pid != getpid(), l.bundle != Native.asker { lock.withLock { work = (l.pid, _epoch) } } }
    /// Whether the user, and not the job itself, brought another app forward since eve last did something.
    static func strayed(front: pid_t, work: pid_t, own: pid_t, user: Date, eve: Date) -> Bool { work != 0 && front != 0 && front != work && front != own && user > eve }
    /// The user went to another app halfway. Nothing may be typed or clicked in there: eve waits until they pause, then goes back to where the job is.
    func regain() async throws {
        #if TESTING
        if screen.fakeDo != nil || Screen.practice { return }
        #endif
        let w = lock.withLock { work.epoch == _epoch ? work.pid : 0 }
        guard Back.here == nil, w != 0, let app = NSRunningApplication(processIdentifier: w), !app.isTerminated, let id = app.bundleIdentifier, Screen.frontApp?.bundleIdentifier != Native.asker,
              Tools.strayed(front: Screen.frontApp?.processIdentifier ?? 0, work: w, own: getpid(), user: Screen.lastUserInput, eve: screen.touched) else { return }
        Log.add("user went elsewhere"); note("Waiting for you"); let end = Date().addingTimeInterval(120)
        while Date().timeIntervalSince(Screen.lastUserInput) < 2.5 { try live(); if Date() > end { throw Fail("The user is busy in another app. Stop here, and say it can go on when they're ready.") }; try? await Task.sleep(nanoseconds: 100_000_000) }
        if Screen.frontApp?.processIdentifier == w { return }
        DispatchQueue.main.async { Model.front(id) }; let by = Date().addingTimeInterval(3)
        while Screen.frontApp?.processIdentifier != w { try live(); if Date() > by { throw Fail("\(app.localizedName ?? "The app") didn't come back to the front. Open it again first.") }; try? await Task.sleep(nanoseconds: 40_000_000) }
        try? await Task.sleep(nanoseconds: 200_000_000); _ = screen.scan()
    }
    /// Which of the user's three everyday folders eve can't see into. The first time, the Mac asks the user.
    private func folders() async -> [String] {
        #if ASKS
        if ProcessInfo.processInfo.environment["JARVIS_FOLDERS"] == nil { return ["Desktop", "Documents", "Downloads"] }        // nobody is there to press Allow
        #endif
        let job = Task.detached { () -> [String] in ["Desktop", "Documents", "Downloads"].filter { guard let d = opendir(NSHomeDirectory() + "/" + $0) else { return errno == EPERM || errno == EACCES }; closedir(d); return false } }
        let done = DispatchSemaphore(value: 0); Task.detached { _ = await job.value; done.signal() }
        let end = Date().addingTimeInterval(90); var told = false; defer { if told { asks(nil) } }
        while done.wait(timeout: .now()) == .timedOut {
            if stopped || Date() > end { return [] }
            if !told, Native.asking { told = true; asks("Press Allow so I can find your files.") }; try? await Task.sleep(nanoseconds: 40_000_000)
        }
        return await job.value
    }
    /// A question from macOS is in front. Nobody but the user may answer it, so eve says so, waits, and then goes on.
    func macAsks() async throws {
        #if TESTING
        if !Native.pretendAsk { return }        // whatever is really on this Mac's screen has nothing to do with the checks
        #endif
        guard Back.here == nil, Screen.frontApp?.bundleIdentifier == Native.asker else { return }
        asks("Your Mac is asking you something. Answer it and I'll carry on."); defer { asks(nil) }; let end = Date().addingTimeInterval(90)
        while Screen.frontApp?.bundleIdentifier == Native.asker { try live(); if Date() > end { throw Fail("A question from the Mac is still waiting for the user. Only they can answer it.") }; try? await Task.sleep(nanoseconds: 150_000_000) }
    }
    private let lock = NSLock(); private var _stopped = false
    /// Each request has a number. An action left over from an older request counts as stopped, however late it wakes up.
    @TaskLocal static var mine: Int?
    private var _epoch = 0, _acted = false
    var epoch: Int { lock.withLock { _epoch } }
    var acted: Bool { lock.withLock { _acted } }
    var stopped: Bool { let m = Tools.mine; return lock.withLock { _stopped || (m != nil && m != _epoch) } }
    func begin() { lock.withLock { _epoch += 1; _stopped = false; _acted = false; typed = []; _trail = Trail(); Back.bind(_epoch, _back) } }
    /// Where the next request is to be done, if not in front.
    private var _back: Back?
    var back: Back? { get { lock.withLock { _back } } set { lock.withLock { _back = newValue } } }
    /// What has been done for this request, in case it can be repeated from memory next time.
    private var _trail = Trail()
    var trail: Trail { get { lock.withLock { _trail } } set { lock.withLock { _trail = newValue } } }
    private func keep(_ s: Memory.Step, label: String = "", typed: String = "", _ before: Look?) {
        guard !Tools.replaying, !Tools.instant else { return }
        lock.withLock { _trail.deeds.append(.init(step: s, label: label, typed: typed)); if let before { _trail.last = before } }
    }
    func spoil(_ why: String) { lock.withLock { _trail.spoil(why) } }
    func halt() { lock.withLock { _epoch += 1; _stopped = true } }
    /// Moves Eve's own windows out of the way of a click.
    var duck: (Bool) -> Void = { _ in }
    /// What was put away where the user can't see it, such as a reminder. Shown when the job is done.
    private var _receipt: (job: Int, text: String)?
    var receipt: String? { get { lock.withLock { _receipt?.job == _epoch ? _receipt?.text : nil } } set { lock.withLock { _receipt = newValue.map { (_epoch, $0) } } } }
    var typed: [String] = []        // the last few things typed, so a card number can't be typed in pieces

    /// True while the user is mid-sentence. Eve waits, so it doesn't act on half a request.
    private var _talking = false
    /// True while a head start waits for the sentence to be confirmed. No action may start.
    private var _hold = false
    var hold: Bool { get { lock.withLock { _hold } } set { lock.withLock { _hold = newValue } } }
    /// Set only for requests Eve handles without Claude.
    @TaskLocal static var instant = false
    /// Press and go on, without waiting to see what changes.
    @TaskLocal static var brisk = false
    var userTalking: Bool { get { lock.withLock { _talking } } set { lock.withLock { _talking = newValue } } }

    /// The user's own words for this request, set by the app just before begin(). Safety's `intent:` comes from here, never from the model.
    private var _request = ""
    var request: String { get { lock.withLock { _request } } set { lock.withLock { _request = newValue; _intent = Intent(newValue) } } }
    private var _intent = Intent.none
    var intent: Intent { Tools.taught ? Tools.shown : Tools.replaying ? Intent.none : lock.withLock { _intent } }

    static func spec() -> [[String: Any]] {
        func t(_ n: String, _ d: String, _ p: [String: String] = [:], _ req: [String] = []) -> [String: Any] {
            ["name": n, "description": d, "inputSchema": ["type": "object", "properties": p.mapValues { ["type": $0] }, "required": req] as [String: Any]]
        }
        let step: [String: Any] = ["type": "object", "required": ["do"], "properties": [
            "do": ["type": "string", "enum": Array(Tools.stepKinds).sorted()], "id": ["type": "integer"], "label": ["type": "string"], "x": ["type": "number"], "y": ["type": "number"], "what": ["type": "string"], "count": ["type": "integer"],
            "text": ["type": "string"], "keys": ["type": "string"], "direction": ["type": "string"], "amount": ["type": "integer"], "seconds": ["type": "number"], "name": ["type": "string"], "url": ["type": "string"], "optional": ["type": "boolean"], "right": ["type": "boolean"], "when": ["type": "string"], "until": ["type": "string"], "to": ["type": "string"], "op": ["type": "string"], "path": ["type": "string"], "files": ["type": "array", "items": ["type": "string"]] as [String: Any], "edits": ["type": "array", "items": ["type": "object"]] as [String: Any]] as [String: Any]]
        // Single clicks, typing and keys are not offered: given the choice, Claude used them one at a time, a second each.
        return [
            ["name": "steps", "description": "Everything you do on the Mac goes through this. Give all the steps to the end of the job in one call, also those on screens you haven't seen, by likely label. They run in order, each waits for the screen and for its button, and they stop at the first problem and show you the screen. Each step has 'do': open_app (name), open_url (url), click (label, or id, or x,y from the latest picture; right=true for a right click, count=2 for a double click), type (text, one line, into the focused field; never passwords, codes or payment details), key (keys, like return or cmd+t), scroll (direction, over a label, id, x,y or the middle), menu (label, such as File > Export as PDF…: a command from the front app's own menus, in one go; quicker and surer than clicking whenever the app has one), remind (text, when), event (text, when, until), note (text; its first line is the title), appearance (to: dark or light), music (op: play, pause, next, previous, shuffle or what; text: a song, artist or playlist, or nothing for whatever they last had on; always this for music, never clicking around in Music or Spotify first), file (op: rename, move, copy or new_folder; path; to: the new name or the folder), \(Edits.guide), or wait_for (text that will appear; hardly ever needed, as clicks wait for their button). remind, event, note, appearance, file and video work at once in any app: open nothing for them. Times look like 2026-12-28T17:00. 'what' says plainly what a click does; needed for x,y, for anything without a clear label, and for a click in a dialog or one that sends, buys, deletes or changes something. Leave it out for the rest. Give a click optional=true only if it closes a pop-up that may not be there: it is skipped if missing. Never mark a person, chat, file or item optional. Returns the final screen.\n'then' says what is left once every step has worked. done: nothing, the last step completes the request, so the job ends there without waiting for your reply. Say done even if labels are guesses or you aren't sure it will work: if a step fails or the screen shows trouble, you are asked again. more: the plan stops short, because the rest depends on what the screen will show, such as which is cheapest. answer: the user is owed words.",
             "inputSchema": ["type": "object", "required": ["steps", "then"], "properties": ["steps": ["type": "array", "maxItems": 12, "items": step] as [String: Any], "then": ["type": "string", "enum": ["done", "more", "answer"]]]] as [String: Any]],
            t("find_files", "Find files by name in the user's home folder. Set inside=true to match text inside files.", ["words": "string", "inside": "boolean"], ["words"]),
            t("open_file", "Open a document, picture, song, video or folder.", ["path": "string"], ["path"]),
            t("show_in_finder", "Show a file in Finder.", ["path": "string"], ["path"]),
            t("read_screen", "List the buttons, fields and text in the front window, with ids and positions. Only needed for a first look: every action already returns the new screen. 'find' lists only what contains those words.", ["find": "string"]),
            t("screenshot", "Take a picture of the screen. Use for pictures, or when a list shows too little. With x and y: a close-up of that spot, for reading small print only.", ["x": "number", "y": "number"]),
            t("point_out", "Draw an arrow to a spot on the user's screen with a short note, without clicking. Only for \"where is it?\" and \"how do I?\". To find, show or go to something, open it instead.", ["label": "string", "id": "integer", "x": "number", "y": "number", "note": "string"], ["note"]),
            t("drag", "Drag from one point to another. Returns the new screen.", ["x1": "number", "y1": "number", "x2": "number", "y2": "number", "what": "string"], ["x1", "y1", "x2", "y2", "what"]),
            t("chess_move", chessTool, ["rows": "string", "me": "string", "below": "string", "left": "number", "top": "number", "right": "number", "bottom": "number", "against": "string", "fresh": "boolean"], ["rows", "me", "below", "left", "top", "right", "bottom", "against"]),
        ]
    }
    /// What a step may do, and the single tool that does it.
    static let stepTool = ["open_app": "open_app", "open_url": "open_url", "click": "click", "type": "type_text", "key": "press_key", "scroll": "scroll", "wait_for": "wait", "menu": "menu", "remind": "remind", "event": "event", "note": "note", "appearance": "appearance", "file": "file", "video": "video", "music": "music"]
    static var stepKinds: [String] { Array(stepTool.keys) }

    static func text(_ s: String, error: Bool = false) -> [String: Any] { ["content": [["type": "text", "text": s]], "isError": error] }

    static let blind = "Screen access is off, and the user has been asked once already. Never ask for it again. Do the job with read_screen and the other tools. Only if it truly can't be done without a picture, say in one short line that it needs screen access, which is under Allow seeing the screen when they click eve's pet."
    static let wait = "A Mac permission is off. eve is already showing the user what to do and will repeat this request once it is on. Try nothing else. Reply only: ok"
    /// "Open Chrome", "can you open my downloads please": done once it is open, so it is no reason to ask for a permission.
    static func onlyOpens(_ s: String) -> Bool {
        s.range(of: #"^\W*(?:(?:hey|ok|okay|hi|eve|please|just|now)\W+)*(?:(?:can|could|will|would) you (?:please |just )?|i want (?:you )?to |i need (?:you )?to |go ahead and )?(?:open|launch|start|bring up|pull up|show me|go to|take me to)\b(?:(?!\b(?:and|then|also|play|search|find|click|type|write|send|read|tell|summar\w+|what\w*)\b)[^,;\n]){1,60}$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    static let enough = "eve can't see the screen on this Mac yet, and this request doesn't need it. If it was opened, that is all: say ok. Don't look or click."
    static let halted = "The user pressed Stop. Do nothing more."
    func live() throws { if stopped { throw Fail(Tools.halted) } }
    private var answered = Answered()
    func passes(_ v: Verdict) async throws {
        switch v {
        case .allow: return
        case .refuse(let why): throw Fail(why)
        case .ask(let q):
            if Tools.replaying, !Tools.taught { throw Fail("it needs a yes") }
            spoil("asked"); try live()
            // Asked and answered in this job already: don't ask twice.
            let job = "\(epoch)"        // a new number with every request, even one in the same words
            if let was = answered.recall(q, job: job) { if was { return }; throw Fail("The user said no to this already. Do not try another way to do it.") }
            let yes = await ask(q)
            if !stopped { answered.note(q, yes, job: job) }
            _ = ownFrames()                       // the question leaves the screen first
            let end = Date().addingTimeInterval(0.25)       // then the app takes the keyboard back
            while Date() < end, !stopped, AX.focused().map({ AX.pid($0) == getpid() && AX.bundle($0) != "test.practice" }) ?? false { try? await Task.sleep(nanoseconds: 20_000_000) }
            try live()
            if !yes { throw Fail("The user said no. Do not try another way to do this.") }
        }
    }
    private func needControl() throws {
        guard Screen.trusted else {
            need(.control); throw Fail(Tools.wait)
        }
    }
    func ready() async throws {
        try needControl()
        if let b = Back.here { try live(); try await b.turn(self); return }
        try await macAsks()
        #if TESTING
        if screen.fakeDo != nil { return try live() }        // the real mouse has nothing to do with a pretend screen
        #endif
        await screen.waitForUser { self.stopped }
        try live()
    }

    /// What one action did, and the screen after it.
    /// What a step may know about its neighbours: the step after it, and the screen before the step ahead of it.
    struct Hint {
        var next: () -> [String: Any]? = { nil }, was: Look?
        /// What an earlier step looked for and didn't find. Whatever comes next may be about the wrong thing.
        var lacks: String?
        /// What the step before clicked, and whether a dialog's box has just been filled in.
        var clicked: Item?, filled = false
        /// Nothing comes after this step, and the request was only to go somewhere.
        var over: () -> Bool = { false }
        /// The button the next step will click, if it goes by label.
        var button: String? { next().flatMap { $0["do"] as? String == "click" && $0["id"] == nil ? $0["label"] as? String : nil } }
        /// Whether the next step types into whatever has the keyboard.
        var types: Bool { next()?["do"] as? String == "type" }
        /// Where the next step's button is, if it can be used and wasn't there before the action. A button that was there already could be the old one.
        func spot(_ l: Look, since before: Look?) -> CGRect? {
            guard let b = button, let before, case .one(let i) = Match.find(b, l.items), i.enabled, case .none = Match.find(b, before.items) else { return nil }; return i.frame
        }
        /// That button, if it has only just come up. Whatever was waited for has then happened.
        func arrived(_ l: Look) -> String? {
            guard let b = button, let was, !l.loading, Safety.acts(b, bundle: l.bundle).isEmpty, !Tools.commits(b, carryOn: true), case .none = Match.find(b, was.items), case .one(let i) = Match.find(b, l.items), i.enabled, Safety.acts(i.label, role: i.role, bundle: l.bundle).isEmpty else { return nil }
            return i.label
        }
    }
    /// `hold`: done, but not quite as planned, so nothing planned after it may run until Claude has seen the screen.
    struct Done { var say: String, look: Look?, raw: [String: Any]?, there = true, hold = false, plain = 0; init(_ say: String, _ look: Look? = nil, raw: [String: Any]? = nil) { self.say = say; self.look = look; self.raw = raw } }

    func run(_ name: String, _ a: [String: Any]) async -> [String: Any] {
        let t = Pulse.began(name), r = await act(name, a); Pulse.ended(name, t, r)
        #if ASKS
        AskTests.put("   did \(name) \(((a["_feed"] as? Feed)?.whole ?? String(describing: a["steps"] ?? a)).prefix(700)) => \((((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "").prefix(500))")
        #endif
        #if TESTING
        tally += 1
        log("RESULT " + String((((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "").prefix(400)).replacingOccurrences(of: "\n", with: " / "))
        #endif
        return r
    }
    private func act(_ name: String, _ a: [String: Any]) async -> [String: Any] {
        do {
            if !Tools.instant { try await macAsks(); if !["steps", "open_app", "open_url", "wait"].contains(name), !Native.kinds.contains(name) { try await regain() } }
            let d = name == "steps" ? try await steps(a) : try await one(name, a)
            worked(d.look)
            if let r = d.raw { return r }
            guard let l = d.look else { return Tools.text(d.say) }
            try live()
            // Marked like an error, so that Brain holds back what was planned after it, and shown to Claude as an ordinary result.
            return d.hold ? await report(d.say, l, error: true).merging(["_meta": ["eve/soft": true, "eve/did": true]]) { $1 } : d.plain > 0 ? await report(d.say, l).merging(["_meta": ["eve/plain": d.plain]]) { $1 } : await report(d.say, l)
        } catch {
            let f = error as? Fail; if f?.soft != true { spoil("a step failed") }        // it may have been a wrong turn
            // A wait that ran out is marked as news, not a fault. It stays an error here so that actions planned after it are held back.
            if f?.look == true, !stopped, Screen.trusted { if name == "steps" || f?.missing == true { screen.relist() }; let r = await report(error.localizedDescription, screen.scan(), error: true, picture: f?.picture == true); return f?.soft == true ? r.merging(["_meta": ["eve/soft": true, "eve/did": f?.did == true]]) { $1 } : r }
            return Tools.text(error.localizedDescription, error: true)
        }
    }

    /// Every action goes through here, alone or as part of steps: Stop, the request number, and waiting while the user talks.
    func one(_ name: String, _ a: [String: Any], _ hint: Hint = Hint()) async throws -> Done {
        try live()
        let end = Date().addingTimeInterval(12)
        while userTalking || hold, !stopped, Date() < end { try? await Task.sleep(nanoseconds: 15_000_000) }
        if hold { throw Fail("The user isn't finished. Wait for their next message.") }
        if stopped { throw Fail("The user added something. Wait for their next message.") }
        #if ASKS
        // This test may open and read web pages, but never touch them.
        if ["click", "type_text", "press_key", "drag", "menu"].contains(name), Safety.isBrowser(Screen.frontApp?.bundleIdentifier ?? "") { throw Fail("Not in the browser: this is only a test. Do nothing more, and say so.") }
        #endif
        if !["read_screen", "screenshot", "wait", "find_files"].contains(name) { lock.withLock { _acted = true } }
        // No box has the keyboard, but there is just one the text can be meant for.
        if name == "type_text", let i = try await takeBox(a, hint) { var d = try await perform(name, a, hint); d.say = "Selected \"\(Safety.short(i.label))\" first. " + d.say; return d }
        return try await perform(name, a, hint)
    }

    private func steps(_ a: [String: Any]) async throws -> Done {
        let live = a["_feed"] as? Feed, given = a["steps"] as? [[String: Any]] ?? []
        guard live != nil || (1...12).contains(given.count) else { throw Fail("Give 1 to 12 steps.") }
        let feed = live ?? Feed(given, done: a["then"] as? String == "done"), quit = { self.stopped }
        for s in given where Tools.stepTool[s["do"] as? String ?? ""] == nil { throw Fail("Unknown step \"\(s["do"] ?? "")\". Use: " + Tools.stepKinds.sorted().joined(separator: ", ") + ".") }
        var said: [String] = [], last: Look?, surprise = false, n = 0, lacks: String?, skips = 0, row = false, before = "", final = (kind: "", label: "")
        var proof = Proof(screen.latest, request); let goes = Proof.goes(request)
        ahead = nil; hit = nil
        while n < 12, let s = await feed.next(n, stop: quit) {
            let kind = s["do"] as? String ?? "", opens = kind.hasPrefix("open_") || Native.kinds.contains(kind)
            // In small steps on purpose: as one expression, Xcode 26.3 gives up on it.
            func stop(_ why: String, look: Bool = true, picture: Bool = false, soft: Bool = false) async -> Fail {
                let of: Int = max(n + 1, await feed.total(stop: quit)), more: Bool = look && n + 1 < of
                var text: String = said.isEmpty ? "" : said.joined(separator: "\n") + "\n"
                text += "Stopped at step \(n + 1) of \(of) (\(kind)): \(why)"
                if more {
                    var left: [String] = []
                    for i in (n + 1)..<of { if let next = feed.peek(i) { left.append("\(i + 1) \(Mend.brief(next))") } }
                    text += " Not done yet: " + left.joined(separator: "; ") + "."
                }
                return Fail(text, look: look, soft: soft, picture: picture, did: soft)
            }
            guard let tool = Tools.stepTool[kind] else { throw await stop("Unknown step. Use: " + Tools.stepKinds.sorted().joined(separator: ", ") + ".") }
            // Something the plan didn't expect: another app came forward, or a dialog would take the typing.
            if !opens { try await macAsks(); try await regain() }
            if let l = last, !opens, kind != "wait_for" {
                if let now = Screen.frontApp, now.processIdentifier != l.pid { throw await stop("\(now.localizedName ?? "Another app") is now in front.") }
                if surprise, ["type", "key"].contains(kind), !((kind == "type" || (s["keys"] as? String)?.lowercased().replacingOccurrences(of: " ", with: "") == "cmd+a") && lacks == nil && Mend.form(l, was: ahead, clicked: hit, intent: intent)) { throw await stop("a dialog opened.") }
            }
            proof.next(s, last); shot = nil
            do {
                let next = feed.kind(n + 1) ?? (live == nil ? "" : "type")        // not known yet: be ready for typing
                let was = last?.dialog ?? (["type", "key"].contains(next) && !opens && Screen.trusted ? screen.before().dialog : true)
                var b = s; if kind == "click" || kind == "scroll" { b["patience"] = 2.0 }
                let named = s["label"] as? String ?? "", k = n + 1
                // A pop-up button the user didn't speak of is only there in case, and so may be missing. Anything else only if marked so, and never where the exact thing matters.
                let closer = kind == "click" && Tools.popup(named) && !intent.speaks(of: named), flagged = kind == "click" && s["optional"] as? Bool == true
                var maybe = flagged && (closer || Tools.shuts(named) || intent.wanted.isDisjoint(with: Tools.exact) && !intent.pays)
                if closer, !maybe { maybe = await feed.has(k, stop: quit) }
                // The step before has let the screen settle, so what isn't here by now is not coming.
                if maybe { b["patience"] = row ? 0.0 : 0.3; b["brief"] = closer || Tools.shuts(named); b["strict"] = true }
                if let gone = lacks, let why = Tools.blind(s, dialog: (last ?? screen.latest).dialog) { throw await stop("\"\(Safety.short(gone))\" wasn't there, so this could be about the wrong thing (\(why)). Not done. Find the right one first.", soft: true) }
                let hint = Hint(next: { feed.peek(k) }, was: ahead, lacks: lacks, clicked: hit, filled: before == "type" && last?.dialog == true, over: { goes && feed.closes(k - 1) })
                let t0 = Date(), d: Done
                do { d = try await one(tool, b, hint) } catch let f as Fail where f.missing && maybe {
                    // It never showed up, so there was nothing to close.
                    try self.live(); Log.tool(tool, Date().timeIntervalSince(t0), "in steps"); said.append("\(n + 1). \"\(Safety.short(named))\" wasn't there, so it was skipped."); last = screen.latest; n += 1; skips += 1; row = true
                    if !closer, !Tools.shuts(named) { lacks = lacks ?? named }
                    continue
                }
                row = false; before = kind; final = (kind, kind == "click" ? hit?.label ?? named : named); if kind != "click" { hit = nil }
                Log.tool(tool, Date().timeIntervalSince(t0), "in steps"); said.append("\(n + 1). \(d.say)" + (last?.dialog == true && d.look?.dialog == false && !opens ? " The dialog closed." : "")); proof.did(kind, d, left: hint.over())
                if !d.there, await feed.has(n + 1, stop: quit) { throw Fail("it isn't in front yet. Wait for it, then carry on.", look: true) }
                if let l = d.look {
                    worked(l); surprise = l.dialog && !was
                    if let o = last, o.pid != l.pid, !opens, await feed.has(n + 1, stop: quit) { last = l; throw Fail("\(l.app) came to the front.", look: true) }
                    last = l
                }
                if d.hold, await feed.has(n + 1, stop: quit) { throw Fail("the rest was planned for \"\(Safety.short(named))\". Check that this is the right one, then carry on.", look: true, soft: true, did: true) }
                if d.hold { lacks = lacks ?? named }
            } catch { let f = error as? Fail; if let f, f.m.contains("Stopped at step \(n + 1) of ") { throw f }; throw await stop(error.localizedDescription, look: !stopped && f?.m != Tools.wait, picture: f?.picture == true, soft: f?.did == true) }
            n += 1
        }
        // The last step shows nothing yet, or its page is only just on the way. It gets a little longer: another trip to Claude costs more, and Claude may well do it twice.
        // Not if the screen hasn't stirred at all since: that click did nothing.
        if proof.still, let l = last, !quit(), l.loading || screen.live.drawn(Screen.home()).map({ $0 >= proof.at }) ?? true {
            let end = Date().addingTimeInterval(l.loading ? 2.5 : 0.9); var now = l
            while !quit(), Date() < end, now.gist == l.gist { try? await Task.sleep(nanoseconds: 60_000_000); now = screen.scan() }
            if now.gist != l.gist, now.problem == nil {
                now = await screen.settle(from: l, grace: 0, cap: 1.5, stop: quit); last = now; proof.moved(now); surprise = now.dialog && !l.dialog
                said[said.count - 1] = said[said.count - 1].replacingOccurrences(of: " Nothing visible changed.", with: "") + (l.dialog && !now.dialog ? " The dialog closed." : "")
            }
        }
        try self.live()
        if said.isEmpty { throw Fail("Give 1 to 12 steps.") }
        if n == 12, await feed.has(12, stop: quit) { throw Fail(said.joined(separator: "\n") + "\nOnly 12 steps fit in one call. Carry on from here.", look: true) }
        if skips == n { throw Fail(said.joined(separator: "\n") + "\nNothing was done.", look: true) }
        var done = Done(said.joined(separator: "\n"), last); done.hold = lacks != nil; if skips == 0, lacks == nil, !surprise, proof.holds(said, request: request) { done.plain = n }
        if done.plain == 0, said.last?.hasSuffix("Nothing visible changed.") == true { done.say += unmade(final.kind, final.label) }
        #if TESTING
        if done.plain == 0 { log("not plain: \(proof.why)") }
        #endif
        // The last step changed nothing, the screen is as before the job, and the picture agrees: asking Claude again would only cost seconds.
        let noSkips = skips == 0 && lacks == nil && !surprise
        let stuck = done.plain == 0 && noSkips && feed.closes(n - 1) && proof.why == "nothing changed" && proof.nowhere && samePicture
        if stuck { done.plain = n; receipt = "Nothing changed."; Log.add("nothing changed, stopped") }
        if done.plain == 0, feed.closes(n - 1) { let w = proof.why        // the kind of reason only, never what the screen says
            if skips > 0 { Log.add("not sure: a step was left out") } else if lacks != nil || w.hasPrefix("a step") { Log.add("not sure: a step may have missed") } else if surprise { Log.add("not sure: a dialog came up") }
            else if w.hasPrefix("trouble") { Log.add("not sure: trouble") } else if w.hasPrefix("more") { Log.add("not sure: more to do") } else if w.hasPrefix("not pressed") { Log.add("not sure: not pressed") } else if w.hasPrefix("nothing") { Log.add("not sure: nothing changed") } else if w == "a picture" { Log.add("not sure: a picture") } else { Log.add("not sure: not at rest") } }
        return done
    }

    private static let popups = try! NSRegularExpression(pattern: #"^(?:not now|maybe later|no,? thanks|no thank you|skip(?: for now| intro| tour| tutorial)?|got it|dismiss|remind me later|(?:accept|reject|allow|decline)(?: all)?(?: cookies)|(?:accept|reject|decline) all|close (?:the )?(?:pop-?up|banner|ad|cookie banner))$"#, options: .caseInsensitive)
    /// Buttons that only belong to pop-ups. A plan often includes one just in case.
    static func popup(_ s: String) -> Bool { popups.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    private static let closers = try! NSRegularExpression(pattern: #"^(?:x|×|ok|okay|done|close|cancel|hide|later|no|dismiss|i understand|understood|continue without \w[\w ]{0,30}|stay signed out|not interested|close (?:this |the )?(?:dialog|message|notice|tour|welcome|welcome screen|tip|tips|overlay|modal|prompt|offer|promo|sign.?up|newsletter)|(?:dismiss|hide|skip) (?:this |the )?(?:pop-?up|banner|ad|notice|message|tip|tips|dialog|prompt|offer|video|intro|tour)|(?:welcome|product|quick|guided) tour)$"#, options: .caseInsensitive)
    /// Buttons that get something out of the way. If one is missing, nothing after it changes its meaning.
    static func shuts(_ s: String) -> Bool { popup(s) || closers.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    private static let commit = try! NSRegularExpression(pattern: #"^(?:(?:yes|ok|okay|and|please|click to|tap to|press to|now)\b[, ]*)*(?:join|accept|agree|confirm|apply|save|submit|connect|disconnect|pair|mute|unmute|archive|unarchive|pin|unpin|hide|rename|move|merge|add|remove|clear|reset|restore|stop|end|kick|promote|demote|make|set|turn|switch|enable|disable|toggle|mark|rate|like|unlike|vote|star|unstar|save|copy|duplicate|replace|create|start|launch|run|restart|eject|unmount|format|sync|export|import|print|approve|deny|decline|reject|block|leave|exit|quit|log|sign|update|assign|transfer|claim|redeem|request|invite|react|apply|book|reserve|schedule|publish|proceed|finish|complete|done|yes|ok|okay|give|let|put|empty|close|lock|unlock|ban|unfriend|snooze|forward|retry|upgrade|downgrade|cancel)\b"#, options: .caseInsensitive)
    private static let onward = try! NSRegularExpression(pattern: #"^(?:next|continue|go|proceed|done|finish|close|start|save)\b"#, options: .caseInsensitive)
    /// A button that acts on whatever is chosen, rather than showing something. `carryOn`: words that only lead to the next page don't count.
    static func commits(_ s: String, carryOn: Bool = false) -> Bool {
        let all = NSRange(s.startIndex..., in: s), on = onward.firstMatch(in: s, range: all) != nil
        return commit.firstMatch(in: s, range: all) != nil && !(carryOn && on) || !carryOn && on
    }
    private static let calm: Set<String> = ["escape", "esc", "up", "down", "left", "right", "pageup", "pagedown", "home", "end", "cmd+f", "cmd+l", "cmd+t", "command+f", "command+l", "command+t"]
    /// Why a step can't be trusted once something before it was missing, as far as the plan's own words tell. Nil if it only looks or goes somewhere.
    static func blind(_ s: [String: Any], dialog: Bool) -> String? {
        switch s["do"] as? String ?? "" {
        case "open_app", "open_url", "scroll", "wait_for": return nil
        case "type": return "typing"
        case "menu": return weighty((s["label"] as? String ?? "").components(separatedBy: ">").last!.trimmingCharacters(in: .whitespaces), what: s["what"] as? String ?? "", role: "", bundle: "", dialog: dialog)
        case "remind", "event", "note", "appearance", "video", "music": return nil
        case "key": let k = (s["keys"] as? String ?? "").lowercased().replacingOccurrences(of: " ", with: ""); return calm.contains(k) && !(dialog && k != "escape" && k != "esc") ? nil : "pressing \(k)"
        case "click":
            if s["id"] == nil, (s["label"] as? String ?? "").isEmpty { return "a click by position" }
            return weighty(s["label"] as? String ?? "", what: s["what"] as? String ?? "", role: "", bundle: "", dialog: dialog)
        default: return "unknown"
        }
    }
    /// The same for one button, by its label and what Claude says it does.
    static func weighty(_ label: String, what: String, role: String, bundle: String, dialog: Bool) -> String? {
        if shuts(label), !["ok", "okay", "done"].contains(label.lowercased()) { return nil }
        let heavy = dialog || commits(label) || !Safety.acts(label, role: role, bundle: bundle).isEmpty || !what.isEmpty && !Safety.said(what, unlabelled: true, bundle: bundle).isEmpty || ["AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider"].contains(role)
        return heavy ? "\"\(Safety.short(label.isEmpty ? what : label))\"" : nil
    }

    /// Pictures sent for this request. Once Claude has needed one in an app, later results there bring their own, which saves it asking each time.
    private var pictured: (request: Int, pid: pid_t, count: Int, at: Date, print: Screen.Print?) = (-1, 0, 0, .distantPast, nil)
    private func sent(_ pid: pid_t) { let p = screen.imprint(); lock.withLock { pictured = (_epoch, pid, (pictured.request == _epoch ? pictured.count : 0) + 1, Date(), p) } }
    /// How often a picture click was held back in this request. Something that keeps moving is let through after one fresh look, and then no longer checked.
    private var stale = (request: -1, held: false, moving: false)
    /// Stops a click by position if that spot has changed since the picture it was chosen from.
    private func fresh(_ p: CGPoint) throws {
        let was = lock.withLock { pictured }, e = epoch; if stale.request != e { stale = (e, false, false) }
        guard !stale.moving, was.request == e, was.pid == Screen.frontApp?.processIdentifier, let a = was.print, let b = screen.imprint(), Screen.differs(a, b, at: screen.toPicture(p)) else { stale.held = false; return }
        if stale.held { stale.moving = true; return }
        stale.held = true; throw Fail("Not clicked: that spot has changed since your picture. This is the screen now; click again from it.", look: true, picture: true)
    }
    private func unchanged(_ was: Screen.Print?) -> Bool { if let was, let now = screen.imprint() { return Screen.same(was, now) }; return false }
    private func wantsPicture(_ l: Look) -> Bool {
        let p = lock.withLock { pictured }, mine = p.request == epoch
        guard l.thin || mine && p.pid == l.pid, !mine || p.count < 8 else { return false }
        return !mine || p.pid != l.pid || !unchanged(p.print)       // not the same picture again
    }

    /// The result of an action: what it did, then the new screen as a list, or as a picture where nothing can be read.
    /// A quick look at the front window, sent along with a request. Nil if there is nothing useful to read.
    func glance() -> (text: String, picture: String?)? {
        guard Screen.trusted else { return nil }
        // Opened from the Dock, Eve may still be in front for a moment. Its own bar is not worth reading.
        #if TESTING
        let real = !Screen.practice
        #else
        let real = true
        #endif
        if real { let end = Date().addingTimeInterval(0.4); while Screen.frontApp == .current { if Date() > end || stopped { return nil }; usleep(20_000) } }
        let l = screen.scan(0.35); guard l.problem == nil else { return nil }
        if !l.sparse, !(l.thin && Screen.sight) { return l.window ? (screen.describe(l, request: epoch) + (Atlas.shared.ways(l).map { "\nBehind these buttons, as seen earlier:\n" + $0 } ?? "") + told(l), nil) : nil }
        // A game or a drawing: the live view shows what the text can't.
        guard l.pid != 0, l.window || l.bundle != "com.apple.finder", Screen.sight, !stopped, let (d, w, h) = screen.glimpse() else { return l.sparse || !l.window ? nil : (screen.describe(l, request: epoch), nil) }
        sent(l.pid); return (screen.describe(l, request: epoch) + "\nLittle can be read as text, so a \(w)x\(h) picture of the screen comes with this. Click with x,y in it.", d.base64EncodedString())
    }
    private func report(_ say: String, _ l: Look, full: Bool = false, find: String = "", error: Bool = false, picture: Bool = false) async -> [String: Any] {
        let t = say + (say.isEmpty ? "" : "\n") + screen.describe(l, request: epoch, full: full, find: find)
        guard l.sparse || Screen.sight && (picture || wantsPicture(l)), find.isEmpty else { return Tools.text(t, error: error) }
        guard Screen.sight, !stopped else { return Tools.text(t + "\n(Little can be read here. Use screenshot.)", error: error) }
        await screen.still(l.sparse ? 0.6 : 0.3) { self.stopped }
        guard !stopped, let (d, w, h) = try? await screen.screenshot() else { return Tools.text(t, error: error) }
        sent(l.pid)
        return ["content": [["type": "text", "text": t + (l.sparse || l.thin ? "\nLittle can be read as text, so here is a \(w)x\(h) picture. Click with x,y in it." : "\nHere is a \(w)x\(h) picture too.")], ["type": "image", "data": d.base64EncodedString(), "mimeType": "image/jpeg"]], "isError": error]
    }
    /// The screen just before the last action, to tell what has come up since.
    var ahead: Look?
    /// What the last step clicked, while the next one may still be about it.
    private var hit: Item?
    /// What Eve has typed since the last Return, and in which app.
    var written = "", writtenIn = ""
    private var played: (request: Int, mark: String) = (-1, "")
    /// The picture just before the last action, if the screen was still then. Nil if there is none to compare.
    private var shot: (print: Screen.Print, calm: Bool)?
    func snap() { shot = nil; guard Back.here == nil, Screen.sight, let p = screen.imprint() else { return }; shot = (p, calm) }
    /// The picture is the same as before the last action, and was still before it: nothing at all happened.
    private var samePicture: Bool {
        guard Back.here == nil, let s = shot, s.calm, Screen.sight, let now = screen.imprint() else { return false }
        return Screen.same(s.print, now)
    }
    /// The request in which a menu command that makes a file was chosen. The "Export" button that shows up after it belongs to that.
    var exported = -1
    /// Buttons that act on the spot and often show nothing that can be read.
    static let local: Set<String> = ["play", "pause", "stop", "mute", "unmute", "like", "dislike", "shuffle", "repeat", "bold", "italic", "underline", "copy", "small", "medium", "large"]
    private static func enters(_ k: String, _ mods: Set<String>) -> Bool { ["return", "enter"].contains(k) && mods.isEmpty }
    /// Whether nothing on the screen has moved for a moment.
    private var calm: Bool { screen.live.drawn(Screen.home()).map { Date().timeIntervalSince($0) > 0.3 } ?? false }
    /// `on` is what was clicked, `leads` whether that should bring up something else, `calm` whether the screen was still before.
    func settle(_ before: Look, grace: Double, cap: Double, _ hint: Hint = Hint(), on: Item? = nil, leads: Bool = false, calm: Bool = false) async -> Look {
        ahead = before
        if Tools.replaying { return before }        // the next step looks for its own button
        // The next step waits for its own button, unless that button is already here and could be the old one.
        var known: (label: String, absent: Bool)?
        func brisk() -> Bool {
            guard let b = hint.button else { return false }; if let known, known.label == b { return known.absent }
            var absent = false; if case .none = Match.find(b, before.items) { absent = true }; known = (b, absent); return absent
        }
        let field = on.map { Safety.textual.contains($0.role) } ?? false
        var p = Screen.Pace(brisk: brisk, calm: calm); if leads { p.idle = 1.0 }
        p.spot = { l in
            if brisk() { if let b = hint.button, case .one(let i) = Match.find(b, l.items), i.enabled { return i.frame }; return nil }
            return field ? l.items.first { $0.id == on?.id && $0.focused }?.frame : nil        // a text box only has to get the keyboard
        }
        // Typing goes to whatever has the keyboard, so a new box gets a moment to take it.
        if Safety.isBrowser(before.bundle), leads || on?.role == "AXLink" { p.leave = { hint.over() && $0.pid == before.pid && $0.loading && !before.loading } }
        if !field { p.need = { !hint.types || $0.sparse || $0.items.contains { $0.focused && Safety.textual.contains($0.role) } ? 0 : 0.35 } }
        return await screen.settle(from: before, grace: grace, cap: max(cap, grace + 0.7), pace: p) { self.stopped }
    }
    func effect(_ s: String, _ before: Look, _ after: Look) -> String { !after.sparse && before.mark == after.mark ? s + " Nothing visible changed." : s }

    func str(_ a: [String: Any], _ k: String) throws -> String {
        guard let s = a[k] as? String, !s.isEmpty else { throw Fail("Missing \(k).") }; return s
    }
    func num(_ a: [String: Any], _ k: String) throws -> Double {
        guard let n = a[k] as? NSNumber ?? (a[k] as? String).flatMap(Double.init).map({ $0 as NSNumber }), n.doubleValue.isFinite, abs(n.doubleValue) < 20000 else { throw Fail("Missing or bad \(k).") }; return n.doubleValue
    }
    /// Item ids keep growing while Eve is open, so they have no low limit as positions do.
    static func whole(_ v: Any?) -> Int? { (v as? NSNumber ?? (v as? String).flatMap(Double.init).map { $0 as NSNumber }).flatMap { let d = $0.doubleValue; return d.isFinite && abs(d) < 2_000_000_000 ? Int(d) : nil } }
    func int(_ a: [String: Any], _ k: String) -> Int? { k == "id" ? Tools.whole(a[k]) : (try? num(a, k)).map { Int($0) } }

    /// Where an action should land: an id, a visible label, or x,y. `aside` tells Claude if it isn't quite what it named.
    func target(_ a: [String: Any], near: Bool = false, _ hint: Hint = Hint()) async throws -> (point: CGPoint, item: Item?, aside: String, near: Bool) {
        let label = (a["label"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let id = int(a, "id") {
            do { let i = try screen.item(id); return (i.center, i, "", false) } catch { if label == nil { throw error } }
        }
        guard let label else {
            guard a["x"] != nil else { throw Fail(a["id"] != nil ? "That id isn't on screen. Use one from the latest list, or a label." : "Give a label, an id, or x and y.") }
            return (screen.toScreen(try num(a, "x"), try num(a, "y")), nil, "", false)
        }
        // It may still be loading, so it gets a moment to appear, and longer while the page is plainly not finished.
        var began = Date(); let patience = min(3, a["patience"] as? Double ?? 0.7)
        let brief = a["brief"] as? Bool == true; var first = true, looked = false, last = "", since = began, closed = ""
        while true {
            let l = first ? screen.before() : screen.scan(); first = false; if let p = l.problem { throw Fail(p) }
            switch Match.find(label, l.items.filter { !Tools.heading($0, label) }) {
            case .one(let i): return (i.center, i, closed, false)
            case .many(let h):
                if Screen.sameLink(h) { return (h[0].center, h[0], closed, false) }
                if near, a["strict"] == nil, hint.lacks == nil, let i = Mend.pick(h, label, l, was: hint.was, clicked: hint.clicked, intent: intent) { return (i.center, i, closed + " There were \(h.count); this is the one that goes with the step before.", false) }
                throw Fail(closed + "\(h.count) things here match \"\(label)\": " + h.prefix(8).map { "\($0.id) \($0.body)" }.joined(separator: ", ") + ". Click one by id.", look: true)
            case .none:
                if near, !l.loading, let i = Mend.size(label, l) { return (i.center, i, closed + " That is \"\(Safety.short(label))\" here.", false) }
                let now = Date(), m = l.gist; if m != last { last = m; since = now }
                let took = now.timeIntervalSince(began), quiet = now.timeIntervalSince(since), working = l.loading || l.busy
                func none() -> Fail { Fail((closed.isEmpty ? "" : closed.dropFirst() + " ") + "Nothing here is labelled \"\(label)\".", look: true, missing: true) }
                if l.sparse && !working { throw none() }
                if near, !working, quiet >= 0.2, a["strict"] == nil, hint.lacks == nil, intent.wanted.isDisjoint(with: Tools.exact), !intent.pays, !Safety.messaging.contains(l.bundle), let i = Match.many(label, l.items, bundle: l.bundle) { return (i.center, i, closed, false) }
                // Scrolled out of sight, perhaps. Nothing that spends or deletes is ever hunted for.
                if !looked, !brief, quiet >= 0.25, !working, Safety.acts(label, bundle: l.bundle).isDisjoint(with: Tools.grave) {
                    looked = true; try live()
                    if let i = await screen.fetch(label, stop: { self.stopped }) { try live(); return (i.center, i, closed + " It was further down, so the window was scrolled.", false) }
                    try live()
                }
                if near, !working, quiet >= 0.5, a["strict"] == nil, hint.lacks == nil {
                    if let i = Mend.twin(label, l, intent: intent) ?? (hint.filled ? Mend.finish(label, l, intent: intent) : nil) { return (i.center, i, closed + " That is what \"\(Safety.short(label))\" is called here.", false) }
                    // A pop-up nobody asked for may be hiding it. It is turned down once, and then the button is looked for again.
                    if closed.isEmpty, !Tools.replaying, !Tools.instant, let x = Mend.inTheWay(l, want: label, clicked: hint.clicked, intent: intent) {
                        try await tap(x.center, x, "Close the pop-up", count: 1, right: false); spoil("a pop-up")
                        closed = " Closed a pop-up with \"\(Safety.short(x.label))\"."; looked = false; since = Date(); began = since; last = ""; continue
                    }
                }
                if took >= (working && !brief ? patience + 2.5 : patience) || quiet >= (screen.live.drawn(Screen.home()).map { now.timeIntervalSince($0) >= 0.6 } ?? false ? 0.55 : 1) && !working {
                    if near, a["strict"] == nil, intent.wanted.isDisjoint(with: Tools.exact), !intent.pays, !Safety.messaging.contains(l.bundle), let i = Match.near(label, l.items, bundle: l.bundle) { return (i.center, i, closed + " Nothing says \"\(Safety.short(label))\", and this was the closest.", true) }
                    throw none()
                }
            }
            try live(); try? await Task.sleep(nanoseconds: 40_000_000)
        }
    }
    /// "Results for road trip" is only the title over the results, not the thing itself.
    static func heading(_ i: Item, _ want: String) -> Bool { let p = Match.plain(i.label); return !i.active && p != Match.plain(want) && ["results for ", "search results", "showing results"].contains { p.hasPrefix($0) } }
    /// What a terminal says, which the list of buttons can't show.
    private func told(_ l: Look) -> String {
        guard Shell.terminals.contains(l.bundle), let e = (l.items.first { $0.role == "AXTextArea" && $0.focused } ?? l.items.first { $0.role == "AXTextArea" })?.el else { return "" }
        let t = Shell.tail(AX.str(e, kAXValueAttribute)); return t.isEmpty ? "" : "\nThe terminal says:\n" + t
    }
    static let grave: Set<Act> = [.money, .erase, .trash, .uninstall, .discard]
    /// When the user asked for anything but looking and opening, only the very thing named will do: a near match could be another person or file.
    static let exact: Set<Act> = Set(Act.allCases).subtracting([.pages, .open, .run])

    /// Used when repeating a job: the usual checks, with a new look at the screen.
    /// Each step is written down before it is done, so that whoever takes over knows of it even if it was cut short.
    func fresh(_ name: String, _ a: [String: Any], _ say: String) async throws {
        if stopped { throw Fail(Tools.halted) }
        try lock.withLock { if _stopped || Tools.mine != nil && Tools.mine != _epoch { throw Fail(Tools.halted) }; _replayed.append(say + " (just now; check whether it worked)") }
        let d = try await one(name, a); if !d.there { throw Fail("it isn't in front") }
        lock.withLock { if !_replayed.isEmpty, !_stopped, Tools.mine == nil || Tools.mine == _epoch { _replayed[_replayed.count - 1] = say } }
    }
    private var _replayed: [String] = []
    var replayed: [String] { get { lock.withLock { _replayed } } set { lock.withLock { _replayed = newValue } } }
    /// Notes a click, if the same click can be found again and only leads somewhere.
    private func remember(_ i: Item?, near: Bool, times: Int, right: Bool, _ before: Look, changed: Bool) {
        guard !Tools.replaying, !Tools.instant else { return }
        guard before.bundle != "com.apple.Home" else { return spoil("a home control") }        // every tile there is a switch
        guard let i, !Match.plain(i.label).isEmpty else { return spoil("no name") }
        guard !near, times == 1, !right else { return spoil("not a plain click") }
        guard i.on == nil, !["AXCheckBox", "AXSwitch", "AXSlider", "AXIncrementor", "AXMenuItem", "AXRadioButton"].contains(i.role), !["0", "1"].contains(i.value) else { return spoil("a switch") }
        guard changed || Safety.textual.contains(i.role) else { return spoil("no effect") }
        guard Safety.textual.contains(i.role) || !Tools.commits(i.label) && !Memory.changes(i.label) && Safety.acts(i.label, role: i.role, bundle: before.bundle).isSubset(of: Memory.calm) else { return spoil("a commitment") }
        let n = Match.plain(i.label), same = before.items.filter { $0.role == i.role && !$0.frill && !$0.label.isEmpty && Match.plain($0.label) == n }
        guard same.count == 1 || Screen.sameLink(same) else { return spoil("more than one") }
        keep(.init(kind: "click", print: Memory.shared.label(i.label), role: i.role, app: before.bundle), label: i.label, before)
    }
    #if TESTING
    /// How many times Claude has used a tool: each is one trip.
    var tally = 0
    #endif
    private func perform(_ name: String, _ a: [String: Any], _ hint: Hint = Hint()) async throws -> Done {
        let steps = hint        // "press_key" has a hint of its own
        if let b = Back.here, let d = try await behind(b, name, a, hint) { return d }
        #if TESTING
        if let f = screen.fakeDo {        // a pretend screen takes the typing, keys and pages, so nothing reaches the real Mac
            let before = screen.before()
            if let s = try await MainActor.run(body: { try name == "type_text" ? nil : f(name, a) }) { note(s); let enters = name == "press_key" && Tools.enters((a["keys"] as? String ?? "").lowercased(), []); return Done(s, await settle(before, grace: name == "open_url" ? 1.2 : enters ? 1.1 : 0.25, cap: name == "open_url" ? 5 : 1.5, hint, leads: enters || name == "open_url")) }
            if name == "type_text", let s = try f(name, a) { note(s); return Done(s, await settle(before, grace: 0.18, cap: 0.65)) }
        }
        #endif
        switch name {
        case "open_app":
            let want = try str(["name", "app", "label", "text"].first { a[$0] is String }.map { ["name": a[$0]!] } ?? a, "name"); let apps = Tools.apps()
            guard let app = Tools.match(want, apps.map(\.name)).flatMap({ n in apps.first { $0.name == n } }) else {
                throw Fail("No app called \(want). Installed: " + apps.map(\.name).joined(separator: ", "))
            }
            note("Opening \(app.name)"); ahead = nil; keep(.init(kind: "app", name: app.name), nil)
            #if TESTING
            if app.name != "Calculator" { print("(pretending to open \(app.name))"); return Done("\(app.name) was opened.") }
            #endif
            let c = NSWorkspace.OpenConfiguration(); c.activates = true
            let done = DispatchSemaphore(value: 0); var bad: Error?, opened: NSRunningApplication?
            NSWorkspace.shared.openApplication(at: app.url, configuration: c) { r, e in opened = r; bad = e; done.signal() }
            let end = Date().addingTimeInterval(8)
            while done.wait(timeout: .now()) == .timedOut { try live(); if Date() > end { var d = Done("\(app.name) is still opening. macOS may be asking the user something."); d.there = false; return d }; try? await Task.sleep(nanoseconds: 30_000_000) }
            if let bad { throw Fail("\(app.name) didn't open: \(bad.localizedDescription)") }
            // look=false: the user only wanted it open, so nobody needs the screen.
            guard a["look"] as? Bool != false, Screen.trusted else { return Done("\(app.name) was opened.") }
            let front = Date().addingTimeInterval(7)
            while !stopped, Date() < front, let o = opened, !o.isTerminated, Screen.frontApp?.processIdentifier != o.processIdentifier { try? await Task.sleep(nanoseconds: 40_000_000) }
            let l = await screen.settle(from: nil, grace: 0, cap: 3, until: { $0.window }) { self.stopped }
            let there = opened == nil || opened?.isTerminated == true || l.pid == opened?.processIdentifier
            var d = Done(there && l.window ? "\(app.name) is open." : "\(app.name) was opened, but its window isn't in front yet.", l); d.there = there; return d
        case "open_place" where Tools.instant:        // only the fixed addresses in Places
            guard let u = URL(string: try str(a, "url")), Places.all.contains(u.absoluteString) || u.isFileURL || Been.shared.found(u.absoluteString) else { throw Fail("Not a known place.") }
            #if TESTING
            print("(pretending to open \(u))")
            #else
            guard NSWorkspace.shared.open(u) else { throw Fail("That didn't open.") }
            #endif
            return Done("Opened.")
        case "snap" where Tools.instant:
            // Goes where the user's own screenshots go.
            let p = UserDefaults(suiteName: "com.apple.screencapture"), clip = p?.string(forKey: "target") == "clipboard", f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            var dir = ((p?.string(forKey: "location") ?? "~/Desktop") as NSString).expandingTildeInPath; if !FileManager.default.fileExists(atPath: dir) { dir = NSHomeDirectory() + "/Desktop" }
            let to = dir + "/Screenshot \(f.string(from: Date())).png"
            #if !TESTING
            _ = Tools.output("/usr/sbin/screencapture", clip ? ["-c"] : [to]); guard clip || FileManager.default.fileExists(atPath: to) else { throw Fail("The screenshot didn't save.") }
            #endif
            return Done(clip ? "Screenshot copied. Paste it anywhere." : "Screenshot saved to \((dir as NSString).lastPathComponent).")
        case "glow" where Tools.instant:
            let v = Float(try num(a, "to"))
            #if !TESTING
            guard Glow.set(v) else { throw Fail("This screen's brightness can't be set from here.") }
            #endif
            return Done("Changed the brightness.")
        case "volume" where Tools.instant:
            note("Changing the volume")
            let s = a["mute"] is Bool ? "set volume output muted \(a["mute"] as! Bool)" : a["to"] != nil ? "set volume output volume \(min(100, max(0, Int(try num(a, "to"))))) \(Int(try num(a, "to")) > 0 ? "without output muted" : "")" : "set volume output volume ((output volume of (get volume settings)) + (\(Int(try num(a, "by"))))) \(Int(try num(a, "by")) > 0 ? "without output muted" : "")"
            #if TESTING
            print("(pretending: \(s))")
            #else
            _ = Tools.output("/usr/bin/osascript", ["-e", s])
            #endif
            return Done("Changed the volume.")
        case "quit_app" where Tools.instant:
            // The same as choosing Quit: the app still asks about unsaved work itself.
            let n = try str(a, "name"), id = Tools.apps().first { $0.name == n }.flatMap { Bundle(url: $0.url)?.bundleIdentifier }; note("Closing \(n)")
            guard let id, let r = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == id }) else { throw Fail("\(n) isn't open.") }
            #if TESTING
            print("(pretending to quit \(r.localizedName ?? ""))")
            #else
            _ = r.terminate()
            #endif
            return Done("Closed \(n).")
        case "new_document" where Tools.instant:        // only for the instant route; Claude isn't offered it
            _ = try await perform("open_app", ["name": try str(a, "name"), "look": false]); try needControl()
            let id = Tools.apps().first { $0.name == a["name"] as? String }.flatMap { Bundle(url: $0.url)?.bundleIdentifier }, end = Date().addingTimeInterval(10)
            while Screen.frontApp?.bundleIdentifier != id || Screen.frontApp?.isFinishedLaunching != true { try live(); if Date() > end { throw Fail("It isn't in front yet.") }; try? await Task.sleep(nanoseconds: 30_000_000) }
            try? await Task.sleep(nanoseconds: 150_000_000); try await ready(); guard Screen.frontApp?.bundleIdentifier == id else { throw Fail("Another app came to the front.") }
            screen.press("n", ["cmd"]); return Done("Made a new document.")
        case "open_url":
            var s = try str(a, "url")
            if Safety.email(s) {
                if Safety.hasCardNumber(s) { throw Fail("That looks like a card number. The user must type payment details.") }
                guard let u = URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)) else { throw Fail("Bad address. Encode the spaces and new lines.") }
                try live(); note("Writing an email"); spoil("an email"); let before = Screen.trusted ? screen.scan() : nil, home = NSWorkspace.shared.urlForApplication(toOpen: u).flatMap { Bundle(url: $0)?.bundleIdentifier }
                #if !TESTING
                NSWorkspace.shared.open(u)
                #endif
                guard Screen.trusted, a["look"] as? Bool != false else { return Done("The email is open, filled in and not sent.") }
                let l = await screen.settle(from: before, grace: 1.5, cap: 5, until: { ($0.bundle == home || home == nil) && !$0.blankPage }) { self.stopped }
                var d = Done("The email is open, filled in and not sent.", l); d.there = home == nil || l.bundle == home; return d
            }
            if !s.contains("://") { s = "https://" + s }
            try await passes(Safety.url(s, intent: intent))
            guard let u = URL(string: s) else { throw Fail("Bad web address.") }
            let before = Screen.trusted && Safety.isBrowser(Screen.frontApp?.bundleIdentifier ?? "") ? screen.scan() : nil
            ahead = before
            try live(); note("Opening \(u.host ?? "a page")"); if let p = Memory.plain(s) { keep(.init(kind: "url", name: p), before) } else { spoil("address") }
            NSWorkspace.shared.open(u)
            guard Screen.trusted, a["look"] as? Bool != false else { return Done("Opened \(u.host ?? s) in the browser.") }
            let home = NSWorkspace.shared.urlForApplication(toOpen: u).flatMap { Bundle(url: $0)?.bundleIdentifier }
            var p = Screen.Pace(idle: 1.5); p.spot = { hint.spot($0, since: before) }; p.leave = { hint.over() && home != nil && $0.bundle == home && $0.loading && before?.loading != true }
            let l = await screen.settle(from: before, grace: 1.5, cap: 5, pace: p, until: { ($0.bundle == home || home == nil) && !$0.blankPage }) { self.stopped }
            var d = Done("Opened \(u.host ?? s) in the browser.", l); d.there = home == nil || l.bundle == home; return d
        case "find_files":
            spoil("files")
            let w = try str(a, "words"); note("Looking for “\(Safety.short(w, 30))”")
            var args = ["-onlyin", NSHomeDirectory()]
            if a["inside"] as? Bool != true { args.append("-name") }
            args.append(w.hasPrefix("-") ? " " + w : w)
            #if TESTING
            if Native.fake != nil { let all = (FileManager.default.enumerator(atPath: Native.home)?.compactMap { $0 as? String } ?? []).filter { f in w.lowercased().split(separator: " ").contains { f.lowercased().contains($0) } }.sorted(); return Done(all.isEmpty ? "Nothing found." : "\(all.count) found:\n" + all.map { Native.home + "/" + $0 }.joined(separator: "\n")) }
            #endif
            func look() -> [String] { Tools.output("/usr/bin/mdfind", args).split(separator: "\n").map(String.init).filter { !Safety.privatePath(String($0.dropFirst(NSHomeDirectory().count))) } }
            var hits = look(), shut: [String] = []
            // The Mac leaves out, without a word, whatever is in a folder eve may not see. Only when nothing was found is it worth asking, and the Mac asks just once for each.
            if hits.isEmpty { shut = await folders(); try live(); hits = look() }
            // Something saved a moment ago may not be in the Mac's own list yet.
            if hits.isEmpty, a["inside"] as? Bool != true { hits = Tools.walk(w, ["Desktop", "Documents", "Downloads"].filter { !shut.contains($0) }.map { NSHomeDirectory() + "/" + $0 }) }
            if hits.isEmpty, !shut.isEmpty { return Done("Nothing found, but the Mac doesn't let eve see inside \(shut.joined(separator: ", ")), so it may be there. The user can allow it in System Settings > Privacy & Security > Files & Folders > eve. If they need the file, say so in a few words.") }
            return Done(hits.isEmpty ? "Nothing found." : "\(hits.count) found:\n" + hits.prefix(20).map { h in
                var d: ObjCBool = false; let folder = FileManager.default.fileExists(atPath: h, isDirectory: &d) && d.boolValue && (h as NSString).pathExtension.isEmpty
                return h + (folder ? "  (folder)" : "")
            }.joined(separator: "\n"))
        case "open_file", "show_in_finder":
            spoil("files")
            let u = URL(fileURLWithPath: (try str(a, "path") as NSString).expandingTildeInPath).resolvingSymlinksInPath()
            var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { throw Fail("That file isn't there.") }
            if name == "open_file" { try await passes(Safety.file(u, isDirectory: dir.boolValue, intent: intent)); try live(); note("Opening \(u.lastPathComponent)"); guard NSWorkspace.shared.urlForApplication(toOpen: u) != nil else { throw Fail("No app on this Mac opens that kind of file. Tell the user.") }
                #if TESTING
                print("(pretending to open \(u.lastPathComponent))")
                #else
                guard NSWorkspace.shared.open(u) else { throw Fail("The Mac couldn't open that file.") }
                #endif
            }
            else { if Safety.privatePath(u.path) { throw Fail("That looks private.") }; note("Showing \(u.lastPathComponent)"); NSWorkspace.shared.activateFileViewerSelecting([u]) }
            return Done("Done.")
        case "read_screen":
            if !Screen.trusted, Tools.onlyOpens(request) { throw Fail(Tools.enough) }
            try needControl(); note("Looking at \(Screen.frontApp?.localizedName ?? "the screen")")
            var l = screen.scan(1.2)
            if l.loading { l = await screen.settle(from: nil, grace: 0, cap: 1.5) { self.stopped } }
            try live(); return Done("", raw: await report("", l, full: true, find: a["find"] as? String ?? ""))
        case "screenshot":
            try live(); guard Screen.sight else {
                if Tools.onlyOpens(request) { throw Fail(Tools.enough) }
                if !Permissions.sees(), Permissions.asked(.sight) { throw Fail(Tools.blind) }
                need(.sight); throw Fail(Tools.wait)
            }
            note("Looking at your screen")
            if a["x"] != nil {
                let (d, r) = try await screen.closeUp(try num(a, "x"), try num(a, "y"))
                return Done("", raw: ["content": [["type": "image", "data": d.base64EncodedString(), "mimeType": "image/jpeg"], ["type": "text", "text": "A close-up of x \(Int(r.minX))-\(Int(r.maxX)), y \(Int(r.minY))-\(Int(r.maxY)), enlarged 3 times. For reading only: click with positions from the full picture."]], "isError": false])
            }
            let front = Screen.frontApp?.processIdentifier ?? 0, p = lock.withLock { pictured }
            if p.request == epoch, p.pid == front, Date().timeIntervalSince(p.at) < 20, unchanged(p.print) { return Done("The screen hasn't changed since the last picture you were given. Use that one.") }
            let (d, w, h) = try await screen.screenshot(); sent(front)
            return Done("", raw: ["content": [["type": "image", "data": d.base64EncodedString(), "mimeType": "image/jpeg"], ["type": "text", "text": "\(w)x\(h). Front app: \(Screen.frontApp?.localizedName ?? "none")."]], "isError": false])
        case "click":
            try await ready()
            if let s = surer(a, hint) { hit = nil; var d = try await menu(["label": (s.entry.path + [s.entry.title]).joined(separator: " > "), "what": a["what"] as? String ?? ""]); d.say = "The app has its own command for this, surer than \"\(Safety.short(s.label))\". " + d.say; return d }
            let to = try await target(a, near: true, hint), before = to.item == nil ? screen.before() : screen.latest
            let named = to.item.map(\.label) ?? ""
            guard let what = (a["what"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? (named.isEmpty ? to.item.flatMap { Safety.textual.contains($0.role) ? "Put the cursor in the text box" : nil } : "Click \(named)") else { throw Fail("Say in 'what' what this click does.") }
            if to.item == nil { try fresh(to.point) }
            let times = int(a, "count") ?? 1, right = a["right"] as? Bool == true
            // An earlier step was missing, so this is judged again by what is really there.
            if let gone = hint.lacks, let i = to.item, !Safety.textual.contains(i.role), i.label.isEmpty || Tools.weighty(i.label, what: a["what"] as? String ?? "", role: i.role, bundle: screen.latest.bundle, dialog: screen.latest.dialog) != nil { throw Fail("\"\(Safety.short(gone))\" wasn't there, so \"\(Safety.short(i.label))\" could be about the wrong thing. Not done. Find the right one first.", look: true, soft: true, did: true) }
            // Play pressed twice is a pause, and it often shows nothing the first time.
            let once = to.item != nil && !right && times == 1 && Proof.acts(named), mark = "\(before.pid)|\(before.title)|\(named)"
            if once, played.request == epoch, played.mark == mark { return Done("Clicked \"\(Safety.short(named))\" already, so it wasn't pressed again.", before) }
            let still = calm; snap(); try await tap(to.point, to.item, what, count: times, right: right); hit = to.item; if once { played = (epoch, mark) }
            if Tools.brisk { return Done("Clicked.", before) }        // the player itself says when it plays
            // On a web page the answer comes over the internet, so it gets longer to show.
            let role = to.item?.role ?? "", field = Safety.textual.contains(role), web = before.page && to.item?.page != false && !field
            // A link or button should lead somewhere, and a little patience costs far less than asking Claude again. Switches and boxes answer at once.
            // If the next step's button is here already, the plan most likely stays on this page, unless this is a link or the same button again.
            let presses = !right && !field && to.item?.on == nil && ["AXLink", "AXButton", "AXTab", "AXCell", "AXRow"].contains(role) && !Tools.local.contains(Match.plain(named)) && !Proof.acts(named)
            let stays = role != "AXLink" && hint.button.map { b in if case .none = Match.find(b, before.items) { return false }; return Match.plain(b) != Match.plain(named) } ?? false
            let leads = presses && !stays
            let l = await settle(before, grace: leads ? 1.3 : web ? 1.05 : presses ? 0.65 : 0.35, cap: 1.5, hint, on: to.item, leads: leads, calm: still), did = (named.isEmpty ? "Clicked." : "Clicked \"\(Safety.short(named))\".") + to.aside
            remember(to.item, near: to.near || !to.aside.isEmpty, times: times, right: right, before, changed: l.sparse || before.gist != l.gist)
            if let i = to.item, !right, before.gist != l.gist { Atlas.shared.learn(i, before, l) }
            var d = Done(!l.sparse && before.gist == l.gist && !(field && l.items.contains { $0.id == to.item?.id && $0.focused }) ? did + (once ? " It was pressed; such buttons often show nothing." : " Nothing visible changed.") : did, l); d.hold = to.near; return d
        case "point_out":
            try needControl(); let to = try await target(a); try live(); spoil("pointed")
            mark(to.point, Safety.short(try str(a, "note"), 50)); return Done("Shown.")
        case "menu": return try await menu(a)
        case let n where Native.kinds.contains(n): return try await native(n, a)
        case "chess_move": return try await chess(a)
        case "drag":
            spoil("dragged"); try await ready(); let what = try str(a, "what"), before = screen.before()
            let p = screen.toScreen(try num(a, "x1"), try num(a, "y1")), q = screen.toScreen(try num(a, "x2"), try num(a, "y2"))
            try fresh(p)
            do {
                let hid = clear(p) || clear(q); defer { if hid { usleep(80_000); duck(false) } }
                try await mouse(p, what); try await mouse(q, what); note(what); highlight(p); try live(); snap(); screen.drag(p, q)
            }
            let l = await settle(before, grace: 0.35, cap: 1.5); return Done(effect("Dragged.", before, l), l)
        case "scroll":
            try await ready()
            let to = a["x"] == nil && a["id"] == nil && a["label"] == nil ? nil : try await target(a), before = screen.before()
            let p = to?.point ?? screen.middle()
            if Safety.offLimits.contains(try screen.under(p).bundle) { throw Fail("That app is off limits.") }
            let n = min(20, max(1, int(a, "amount") ?? 5)) * 80
            let d = [ "up": (0, n), "down": (0, -n), "left": (n, 0), "right": (-n, 0) ][try str(a, "direction").lowercased()] ?? (0, -n)
            try live(); note("Scrolling"); if to == nil { keep(.init(kind: "scroll", name: try str(a, "direction").lowercased(), app: before.bundle, count: n / 80), before) } else { spoil("scrolled at a spot") }; snap(); screen.scroll(p, dx: d.0, dy: d.1)
            let l = await settle(before, grace: 0.3, cap: 1); return Done(effect("Scrolled.", before, l), l)
        case "type_text":
            try await ready(); let s = try str(a, "text"); let f = try AX.focus()
            if let f, AX.pid(f) == getpid(), AX.bundle(f) != "test.practice" { throw Fail("The keyboard is still in eve's own bar. Click the right field first.", look: true) }
            guard s.count <= 6000 else { throw Fail("Too long. Type at most 6000 letters at a time.") }
            let feed = a["_feed"] as? Feed; var all = s
            // In a document a line break is just that. Anywhere else it could send or press something, and is still refused.
            let slide = Screen.frontApp?.bundleIdentifier == "com.microsoft.Powerpoint" && !AX.dialog() || Screen.frontApp?.bundleIdentifier == "com.apple.mail" && !AX.dialog() && f.flatMap(AX.facts)?.role == "AXWebArea"        // a new line is the next bullet in a slide, and just that in an email
            let paper = slide || Mend.paper(f.map(AX.bundle) ?? "", role: f.flatMap(AX.facts)?.role ?? "")
            let sheet = (s.contains("\t") || s.contains("\n") || feed != nil) && Mend.sheet(f.map(AX.bundle) ?? Screen.frontApp?.bundleIdentifier ?? "", dialog: AX.dialog())
            func plain(_ t: String) -> String { let l = t.replacingOccurrences(of: "\n", with: " "); return sheet ? t.replacingOccurrences(of: "\n", with: ";").replacingOccurrences(of: "\t", with: ";") : l }        // cells side by side are not one number
            func check() throws -> Verdict {
                let f = try AX.focus(), x = try f.map(facts)
                return Safety.typing(paper || sheet ? plain(all) : all, bundle: f.map(AX.bundle) ?? Screen.frontApp?.bundleIdentifier ?? "", secure: IsSecureEventInputEnabled() || x?.secure ?? false, role: x?.role ?? "", box: f.map { "\(x?.name ?? "") \(AX.str($0, "AXPlaceholderValue"))" } ?? "", intent: intent)
            }
            guard !Safety.completesCard(sheet ? [] : typed, sheet ? plain(s) : s) else { throw Fail("That looks like a card number. The user must type payment details.") }
            try await passes(try check())
            if let f, Shell.answers(s, bundle: AX.bundle(f), title: screen.before().title, focus: AX.str(f, kAXDescriptionAttribute) + " " + AX.str(f, kAXTitleAttribute), screen: AX.str(f, kAXValueAttribute), typed: written) { throw Fail(Shell.yours) }
            let before = screen.before(), now = try AX.focus()
            if (f == nil) != (now == nil) || (f != nil && !CFEqual(f!, now!)) { throw Fail("The focus moved.", look: true) }
            if case .refuse(let why) = try check() { throw Fail(why) }
            try live()
            typed = (typed + [s]).suffix(24)
            note("Typing"); let b = f.map(AX.pid)
            // Stops at once if focus moves to a password field or another app.
            var cut = false
            let halt = { cut = self.stopped || IsSecureEventInputEnabled() || (b != nil && AX.focused().map(AX.pid) != b); return cut }
            var onSlide = false
            func put(_ t: String) throws {
                if sheet {
                    for c in Mend.cells(t) { if halt() { return }; screen.type(c.text, stop: halt); if !c.key.isEmpty { if halt() { return }; usleep(20_000); screen.press(c.key, []); usleep(35_000) } }
                    return
                }
                for (n, line) in (paper ? t.components(separatedBy: "\n") : [t]).enumerated() {
                    if n > 0 {
                        guard !halt() else { return }
                        // These don't say reliably which box has the keyboard. What counts is that the app is still in front, with no window over it.
                        if slide { guard Screen.frontApp?.bundleIdentifier == before.bundle, !AX.dialog() else { throw Fail("Typing stopped at a line break, because something came to the front.", look: true) }; screen.press("return", []); onSlide = true }
                        if onSlide { onSlide = false; screen.type(line, stop: halt); continue }
                        let g = try AX.focus()
                        guard let g, let f, CFEqual(g, f), Safety.key("return", mods: [], bundle: AX.bundle(g), focusIsSearch: false, focusIsText: true, draft: "", role: "AXTextArea", dialog: AX.dialog(), intent: intent) == .allow else { throw Fail("Typing stopped at a line break, because the focus moved.", look: true) }
                        screen.press("return", [])
                    }
                    screen.type(line, stop: halt)
                }
            }
            let here = "\(b ?? 0)"; if writtenIn != here { written = ""; writtenIn = here }; written += s
            try put(s)
            // Still being written: the rest is typed as it arrives.
            if let feed, let n = a["_n"] as? Int {
                var idle = Date()
                while !cut, !stopped {
                    let (t, over) = feed.text(n), part = String(t.dropFirst(all.count))
                    if !part.isEmpty {
                        idle = Date(); let was = all; all = t
                        func halted(_ why: String) -> Fail { Fail("Typing stopped after \"\(Safety.short(String(was.suffix(50))))\". \(why)", look: true) }
                        guard t.hasPrefix(was), t.count <= 6000 else { throw halted("The text was too long.") }
                        if Safety.completesCard(sheet ? [] : typed, sheet ? plain(part) : part) { throw halted("That looks like a card number. The user must type payment details.") }
                        if case .refuse(let why) = try check() { throw halted(why) }
                        typed = (typed + [part]).suffix(24); written += part; try put(part)
                    }
                    if over { if feed.broken { throw Fail("The connection dropped while typing.", look: true) }; break }
                    if Date().timeIntervalSince(idle) > 20 { throw Fail("The rest of the text never came.", look: true) }
                    if part.isEmpty { try? await Task.sleep(nanoseconds: 12_000_000) }
                }
            }
            if sheet, !cut, all.contains("\t") || all.contains("\n"), !all.hasSuffix("\n") { screen.press("return", []) }        // the last cell is entered too
            try live()
            let l = await settle(before, grace: 0.25, cap: 0.8)
            if Shell.covers(before.bundle) { spoil("a terminal or another AI") } else { keep(.init(kind: "type", app: before.bundle), typed: all, before) }; if all.contains("\n") || all.contains("\t") { spoil("several lines") }
            if cut { throw Fail("Typing stopped part way, because the focus moved.", look: true) }
            return Done(effect("Typed.", before, l), l)
        case "press_key":
            try await ready()
            var parts = try str(a, "keys").lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init)
            let alias = ["command": "cmd", "option": "alt", "opt": "alt", "control": "ctrl", "esc": "escape", "backspace": "delete"]
            parts = parts.map { alias[$0] ?? $0 }
            guard let k = parts.last, Screen.stroke(k, Set(parts.dropLast())) != nil else { throw Fail(Screen.missing(parts.last ?? "")) }
            let mods = Set(parts.dropLast()); guard mods.isSubset(of: ["cmd", "alt", "ctrl", "shift"]) else { throw Fail("Unknown shortcut.") }
            let before = screen.before(), f = try AX.focus(), x = try f.map(facts), role = x?.role ?? ""
            let hint = f.map { [x!.sub, AX.str($0, kAXDescriptionAttribute), AX.str($0, kAXTitleAttribute), AX.str($0, "AXPlaceholderValue")].joined(separator: " ").lowercased() } ?? ""
            let secure = IsSecureEventInputEnabled() || x?.secure ?? false, draft = x?.value ?? ""
            if k.count == 1, k.first!.isNumber { if Safety.completesCard(typed, k) { throw Fail("That looks like a card number. The user must type payment details.") }; typed = (typed + [k]).suffix(24) }
            if secure || k.count == 1 && mods.isDisjoint(with: ["cmd", "ctrl"]) && Safety.exposed("\(x?.name ?? "") \(f.map { AX.str($0, "AXPlaceholderValue") } ?? "")", role: role) { throw Fail("That is a password field. Leave it to the user.") }
            let front = AX.alert(), inText = Safety.textual.contains(role)
            let shell = Shell.key(k, mods: mods, bundle: f.map(AX.bundle) ?? Screen.frontApp?.bundleIdentifier ?? "", title: before.title, focus: hint + " " + (x?.label ?? ""), isText: inText, screen: draft, typed: written, intent: intent)
            try await passes(shell != nil && front == nil ? shell! : Safety.key(k, mods: mods, bundle: f.map(AX.bundle) ?? Screen.frontApp?.bundleIdentifier ?? "", focusIsSearch: hint.contains("search") || (hint.contains("address") && !(f.map(AX.inPage) ?? true)),
                                        focusIsText: inText, draft: draft, role: role, dialog: front != nil, alert: front?.text, focus: front?.main ?? (inText ? hint : x?.label ?? ""), intent: intent))
            let g = try AX.focus()
            if (f == nil) != (g == nil) || (f != nil && !CFEqual(f!, g!)) || (g.map { AX.str($0, kAXValueAttribute) } ?? "") != draft { throw Fail("What's on screen changed.", look: true) }
            try live()
            note("Pressing \(Safety.name(k, mods))"); if ["return", "enter"].contains(k) || mods.contains("ctrl") || ["up", "down", "escape"].contains(k) { written = "" }; let combo = (["ctrl", "alt", "shift", "cmd"].filter(mods.contains) + [k]).joined(separator: "+")
            if Shell.covers(before.bundle) { spoil("a terminal or another AI") } else if Memory.keys.contains(combo) { keep(.init(kind: "key", name: combo, app: before.bundle), before) } else { spoil("key " + combo) }
            let still = calm, enters = Tools.enters(k, mods) && inText; snap(); screen.press(k, mods)
            // Return in a box often brings up a page, and shortcuts such as cmd+n a window.
            let l = await settle(before, grace: enters ? 1.4 : mods.contains("cmd") && ["n", "t", "o", "f", "p", "s", ","].contains(k) ? 0.7 : 0.35, cap: 1.5, enters ? steps : Hint(), leads: enters, calm: still); return Done(effect("Pressed \(Safety.name(k, mods)).", before, l), l)
        case "wait":
            let secs = try? num(a, "seconds")
            if let t = (a["text"] as? String) ?? (a["for"] as? String), !Match.plain(t).isEmpty { try needControl(); return try await wait(for: t, secs, hint) }
            guard let secs else { throw Fail("Give a text or a number of seconds.") }
            return try await wait(min(5, max(0.1, secs)), hint)
        default: throw Fail("No such tool.")
        }
    }

    /// The screen a wait last gave up on. Waiting for it again means something slow is going on, so that wait runs its full time.
    private var gaveUp: (request: Int, gist: String)?
    private func again(_ l: Look) -> Bool { gaveUp.map { $0.request == epoch && $0.gist == l.gist } ?? false }

    /// Waits for some words, or for something that says the same. Once the screen has settled without them, there is no point in waiting on.
    private func wait(for t: String, _ secs: Double?, _ hint: Hint) async throws -> Done {
        let w = Match.plain(t), began = Date(), most = min(10, max(0.5, secs ?? 10)), home = Screen.home()
        let sure = began.addingTimeInterval(screen.live.moved(home) == nil ? 2.5 : 8)
        var last = "", since = began, first = true, patient = false
        while true {
            let l = screen.scan(); try live(); if let p = l.problem { throw Fail(p) }
            if ([l.title] + l.items.flatMap { [$0.label, $0.value] }).contains(where: { Match.has(Match.plain($0), w) }) { return Done("\"\(Safety.short(t))\" is there.", l) }
            if let b = hint.arrived(l) { return Done("\"\(Safety.short(b))\" is there.", l) }
            let now = Date(), m = l.gist; if first { first = false; patient = again(l) } else if m != last { since = now }
            last = m
            let took = now.timeIntervalSince(began), quiet = now.timeIntervalSince(since), moved = screen.live.moved(home)
            func over(_ why: String) -> Fail { gaveUp = (epoch, m); return Fail(why, look: true, soft: true) }
            // Where nothing can be read, the live view tells when something new has come up and settled.
            if l.sparse, l.window || l.pid == 0, !l.loading, moved.map({ $0 > began && now.timeIntervalSince($0) > 0.4 }) ?? false || now > sure { throw over("The text here can't be read.") }
            if !l.loading, quiet >= 0.5, let c = Match.close(t, l) { return Done("\"\(Safety.short(c))\" is there, though not word for word.", l) }
            // With a picture that keeps changing, something may be on its way. Where not a dot moves, a long wait is not worth it.
            let alive = screen.live.drawn(home).map { now.timeIntervalSince($0) < 1 } ?? true
            let need = patient ? most : alive ? min(3, max(1.5, (secs ?? 0) / 2)) : min(2, max(1.5, (secs ?? 0) / 2))
            // A page that says it is loading, or a spinner, may never stop. If its words have long been the same, it is worth showing.
            let endless = (l.loading || l.busy) && !patient && quiet >= (l.busy || !l.usable ? 5 : need + 1.5)
            if took >= most { throw over("\"\(Safety.short(t))\" didn't appear. This is the screen now; carry on from it.") }
            // Still: the words have stopped changing, and so has the picture, unless something like a video keeps it moving.
            if l.window, !l.sparse, endless { throw over("\"\(Safety.short(t))\" isn't there. The screen still says it is loading, but its words have stopped changing. Carry on from it, or wait again.") }
            if l.window, !l.sparse, !l.loading, !l.busy, quiet >= need, moved.map({ now.timeIntervalSince($0) >= 0.5 }) ?? true || quiet >= need + 1 { throw over("\"\(Safety.short(t))\" isn't there, and the screen has stopped changing. Carry on from it, or wait again if something is still working.") }
            try? await Task.sleep(nanoseconds: UInt64(min(0.12, max(0.05, screen.cost)) * 1e9))
        }
    }
    /// Waits a number of seconds at most. It ends once something has come up and settled, or when plainly nothing is going on.
    private func wait(_ most: Double, _ hint: Hint) async throws -> Done {
        let began = Date()
        guard Screen.trusted, most > 0.5 else {
            while Date().timeIntervalSince(began) < most { try live(); try? await Task.sleep(nanoseconds: 50_000_000) }
            return Screen.trusted ? Done("Waited.", screen.scan()) : Done("Waited.")
        }
        let home = Screen.home(); var start = "", last = "", since = began, changed = false, full = false
        while true {
            let l = screen.scan(); try live(); let now = Date(), m = l.gist, took = now.timeIntervalSince(began)
            if start.isEmpty { start = m; last = m; full = again(l) }
            if m != last { last = m; since = now; changed = true }
            let moved = screen.live.moved(home); if let moved, moved > began { changed = true }
            let quiet = min(now.timeIntervalSince(since), moved.map { now.timeIntervalSince($0) } ?? .infinity), working = l.loading || l.busy || !l.window
            // A video never stops moving, and some spinners never stop. Then the words decide.
            let words = now.timeIntervalSince(since), calm = !l.sparse && l.window && (working ? l.usable && words >= 2.5 : words >= 1.5)
            if !full, let b = hint.arrived(l) { return Done("\"\(Safety.short(b))\" is there.", l) }
            let done = !full && (calm || !working && (changed ? quiet >= 0.5 : took >= (l.sparse ? 3 : 1.5)))
            if done || took >= most { if !changed { gaveUp = (epoch, m) }; return Done(took < most - 0.2 ? "Waited until the screen was still." : "Waited.", l) }
            try? await Task.sleep(nanoseconds: UInt64(min(max(0.12, screen.cost), max(0.02, most - took)) * 1e9))
        }
    }

    /// Puts the keyboard in the one box that the text can be meant for, if nothing that takes text has it. Nil if there is any doubt.
    private func takeBox(_ a: [String: Any], _ hint: Hint) async throws -> Item? {
        guard !Tools.replaying, !Tools.instant, Back.here == nil, hint.lacks == nil else { return nil }
        try await ready(); guard try idle(), case .allow = Safety.typing((a["text"] as? String ?? "").replacingOccurrences(of: "\n", with: " "), bundle: Screen.frontApp?.bundleIdentifier ?? "", secure: IsSecureEventInputEnabled(), intent: intent) else { return nil }
        // They clicked the box itself. Its app just doesn't say so.
        if let c = hint.clicked, Safety.textual.contains(c.role) { return nil }
        let began = Date(); var last = "", since = began, seen: Item?
        while true {
            let l = screen.scan(); try live(); if l.problem != nil || !l.window || hint.was.map({ $0.pid != l.pid }) ?? false { return nil }
            let now = Date(), m = l.gist; if m != last { last = m; since = now; seen = nil }
            let quiet = now.timeIntervalSince(since), working = l.loading || l.busy, boxes = l.items.contains { Safety.textual.contains($0.role) }
            if !working, let i = Mend.box(l, was: hint.was, clicked: hint.clicked, intent: intent) {
                // Seen twice in the same place, so it has stopped moving and nothing else is taking the keyboard.
                if let s = seen, s.id == i.id, s.frame == i.frame, try idle() {
                    try await tap(i.center, i, "Put the cursor in the box", count: 1, right: false)
                    remember(i, near: false, times: 1, right: false, l, changed: true)
                    let end = Date().addingTimeInterval(0.6); while try idle(), Date() < end { try live(); try? await Task.sleep(nanoseconds: 20_000_000) }
                    if let f = try AX.focus(), let e = i.el, !AX.related(f, e) { throw Fail("\"\(Safety.short(i.label))\" didn't take the keyboard. Click the right box first.", look: true) }
                    if try idle() { throw Fail("No text box has the keyboard. Click the right one first.", look: true) }
                    return i
                }
                seen = i
            } else { seen = nil }
            // Nothing to click before it, so nothing more is coming. Otherwise the page may still be on its way.
            let changed = hint.was.map { $0.gist != m } ?? false
            if now.timeIntervalSince(began) >= (hint.clicked == nil ? 0.3 : 1.6) + (working ? 1.5 : 0) || !working && !boxes && (hint.clicked == nil || changed && quiet >= 0.6) { return nil }
            if try !idle() { return nil }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
    }
    private static let mute: Set<String> = ["AXWindow", "AXSheet", "AXApplication", "AXList", "AXTable", "AXOutline", "AXRow", "AXCell", "AXScrollArea", "AXToolbar", "AXSplitGroup", "AXStaticText"]
    /// True if the keyboard is plainly not in anything that takes text. Where it can't be told, the answer is no and nothing is clicked.
    private func idle() throws -> Bool {
        #if TESTING
        if screen.fake != nil { return screen.fakeDo != nil && !screen.scan().items.contains { $0.focused && Safety.textual.contains($0.role) } }
        #endif
        guard let f = try AX.focus() else { return true }
        guard let x = AX.facts(f), AX.pid(f) == Screen.frontApp?.processIdentifier, AX.pid(f) != getpid() || AX.bundle(f) == "test.practice" else { return false }
        return Safety.pressable.contains(x.role) || Tools.mute.contains(x.role) || x.role == "AXWebArea" && Safety.isBrowser(AX.bundle(f)) && AX.el(f, "AXEditableAncestor") == nil
    }
    private func facts(_ e: AXUIElement) throws -> AX.Facts { guard let f = AX.facts(e) else { throw Fail("The selected box can't be read right now.", look: true) }; return f }

    /// Clicks one thing. A known button in a normal app is pressed directly, which can't miss. Everything else gets a real click.
    /// Either way the safety check runs on the very thing about to be clicked.
    private func tap(_ p: CGPoint, _ i: Item?, _ what: String, count: Int, right: Bool) async throws {
        if let b = Back.here { return try await tapBehind(b, p, i, what, count: count, right: right) }
        #if TESTING
        if let f = screen.fakeClick {        // a pretend screen: the same judgement, on the label of what is really there
            try await passes(Safety.click(bundle: screen.latest.bundle, label: i?.label ?? "", described: what, role: i?.role ?? "", count: count, right: right, alert: screen.latest.dialog ? screen.latest.items.filter { $0.role == "AXStaticText" }.map(\.label).joined(separator: "\n") : nil, intent: intent)); try live(); f(p, i); return
        }
        #endif
        let direct = count == 1 && !right && i.map(Screen.pressable) == true
        var covered = false
        if let i, let e = i.el, let hit = try AX.at(p), AX.pid(hit) != getpid() || AX.bundle(hit) == "test.practice" {
            covered = !AX.related(hit, e) && (AX.facts(hit)?.label ?? "") != i.label
            // Browsers answer "what is at this point" roughly, so only elsewhere is a mismatch sure to be something in the way.
            if covered, !(i.page && AX.pid(hit) == AX.pid(e)) { throw Fail("Something is covering \"\(Safety.short(i.label))\".", look: true) }
        }
        if let i, let e = i.el, direct, !i.page || covered {
            try await allowed(e, what); note(what); highlight(p); try live()
            if screen.press(e) { return }
        }
        let hid = clear(p); defer { if hid { usleep(80_000); duck(false) } }
        try await mouse(p, what, count: count, right: right, on: i?.el); note(what)
        highlight(p); screen.move(to: p)
        try live()
        screen.click(p, right: right, count: count)
    }
    /// The words of a dialog in the app being clicked, or nil if there is none.
    func alert(_ bundle: String) -> String? { bundle == Screen.frontApp?.bundleIdentifier ? AX.warning() : nil }
    private func allowed(_ e: AXUIElement, _ what: String) async throws {
        let u = try screen.name(e, insides: true), v = Safety.click(bundle: u.bundle, label: u.label, described: what, role: u.role, count: 1, alert: alert(u.bundle), intent: intent)
        try await passes(v); if v == .allow { return }
        // The screen may have changed while the user was deciding.
        let w = try screen.name(e, insides: true); if w.bundle != u.bundle || w.label != u.label { throw Fail("The screen changed.", look: true) }
    }
    /// `on` is the element the click is meant for. It is checked as well as whatever is at the point, and the stricter answer counts.
    private func mouse(_ p: CGPoint, _ what: String, count: Int = 1, right: Bool = false, on e: AXUIElement? = nil) async throws {
        let u = try screen.under(p), x = try e.map { try screen.name($0, insides: true) }
        let words = alert(u.bundle), asked = intent
        let verdicts = ([u] + (x.map { [$0] } ?? [])).map { Safety.click(bundle: $0.bundle, label: $0.label, described: what, role: $0.role, count: count, right: right, alert: words, intent: asked) }
        try await passes(Tools.strictest(verdicts))
        // The screen may have changed while the user was deciding.
        let v = try screen.under(p); if v.bundle != u.bundle || v.label != u.label { throw Fail("The screen changed.", look: true) }
        try live()
    }
    static func strictest(_ v: [Verdict]) -> Verdict {
        v.first { if case .refuse = $0 { return true }; return false } ?? v.first { if case .ask = $0 { return true }; return false } ?? .allow
    }
    /// Eve never clicks its own buttons: anything of its own in the way is hidden first.
    private func clear(_ p: CGPoint) -> Bool {
        guard ownFrames().contains(where: { $0.contains(p) }) else { return false }
        duck(true); let end = Date().addingTimeInterval(0.12); usleep(20_000)
        while Date() < end, let e = try? AX.at(p), AX.pid(e) == getpid() { usleep(10_000) }
        return true
    }

    static func apps() -> [(name: String, url: URL)] {
        var out: [(String, URL)] = []; let fm = FileManager.default
        for d in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications", NSHomeDirectory() + "/Applications/Chrome Apps.localized", "/System/Library/CoreServices/Finder.app"] {
            if d.hasSuffix(".app") { out.append(("Finder", URL(fileURLWithPath: d))); continue }
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") && !["jarvis.app", "eve.app"].contains(f.lowercased()) { out.append((String(f.dropLast(4)), URL(fileURLWithPath: d + "/" + f))) }
        }
        return out
    }
    /// Starts an app without waiting for it. Hands back its bundle id.
    static func launch(_ name: String, _ then: @escaping (String?) -> Void) {
        #if TESTING
        print("(pretending to launch \(name))"); then(nil); return
        #else
        guard let a = apps().first(where: { $0.name == name }) else { return then(nil) }
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        NSWorkspace.shared.openApplication(at: a.url, configuration: c) { _, _ in }; then(Bundle(url: a.url)?.bundleIdentifier)
        #endif
    }
    static func match(_ want: String, _ names: [String]) -> String? {
        func n(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let w = n(want); guard !w.isEmpty else { return nil }
        if let e = names.first(where: { n($0) == w }) { return e }
        if let e = names.first(where: { $0.lowercased().split(separator: " ").contains(Substring(want.lowercased())) }) { return e }
        if let e = names.filter({ n($0).contains(w) || (w.contains(n($0)) && n($0).count > 3) }).min(by: { abs(n($0).count - w.count) < abs(n($1).count - w.count) }) { return e }
        let near = names.map { ($0, distance(w, n($0))) }.min { $0.1 < $1.1 }
        return near.flatMap { $0.1 <= max(1, w.count / 4) ? $0.0 : nil }
    }
    static func distance(_ a: String, _ b: String) -> Int {
        let b = Array(b); var row = Array(0...b.count)
        for (i, x) in a.enumerated() { var last = i; row[0] = i + 1
            for j in b.indices { let c = min(row[j + 1] + 1, row[j] + 1, last + (x == b[j] ? 0 : 1)); last = row[j + 1]; row[j + 1] = c } }
        return row[b.count]
    }
    /// Files whose names have all these words, by looking in the folders themselves. Stops after a moment.
    static func walk(_ words: String, _ dirs: [String], most: TimeInterval = 1.5) -> [String] {
        let w = Match.plain(words).split(separator: " ").map(String.init), end = Date().addingTimeInterval(most); guard !w.isEmpty else { return [] }; var o: [String] = []
        for d in dirs {
            guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in e { if Date() > end || o.count > 40 { return o }; if e.level > 4 { e.skipDescendants(); continue }; let n = Match.plain(u.lastPathComponent); if w.allSatisfy(n.contains), !Safety.privatePath(String(u.path.dropFirst(NSHomeDirectory().count))) { o.append(u.path) } }
        }
        return o
    }
    static func output(_ exe: String, _ args: [String]) -> String {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
    }
}

#if TESTING
/// A pretend screen that changes with time, for checking waits and clicks without any window, mouse or permission.
final class FakeScreen {
    let k = Tools(); var t0 = Date(), clicks: [String] = [], asked: [String] = [], world: (Double, FakeScreen) -> Look = { _, _ in Look() }
    static func item(_ id: Int, _ r: String, _ l: String, y: Double = 0, on: Bool = true, page: Bool = true) -> Item { Item(id: id, role: "AX" + r, label: l, enabled: on, frame: CGRect(x: 100, y: y == 0 ? Double(id) * 24 : y, width: 90, height: 20), page: page) }
    /// A page with the given buttons, and filler text so it counts as readable.
    static func page(_ names: [String], filler: Int = 14, title: String = "Page", loading: Bool = false, busy: Bool = false, bundle: String = "some.app") -> Look {
        var l = Look(); l.app = "Fake"; l.bundle = bundle; l.pid = NSRunningApplication.current.processIdentifier; l.window = true; l.page = true; l.title = title; l.loading = loading; l.busy = busy
        l.items = names.enumerated().map { item(abs($1.hashValue % 1900) * 10 + 1 + $0, "Button", $1, y: Double($0) * 24 + 24) } + (0..<filler).map { item(900_000_000 + $0, "StaticText", "Line " + String(UnicodeScalar(97 + UInt8($0 % 26))) + " " + title, y: 700 + Double($0) * 20) }
        return l
    }
    init(_ request: String, _ w: @escaping (Double, FakeScreen) -> Look) {
        Screen.practice = true; k.request = request; k.begin(); world = w
        k.ask = { [unowned self] q in self.asked.append(q); return false }
        k.screen.fake = { [unowned self] _ in self.world(Date().timeIntervalSince(self.t0), self) }
        k.screen.fakeClick = { [unowned self] _, i in self.clicks.append(i?.label ?? "xy"); self.t0 = Date() }
        k.screen.live.fakeMoved = { nil }
    }
    func go(_ n: String, _ a: [String: Any]) -> (text: String, bad: Bool, took: Double) {
        let d = DispatchSemaphore(value: 0), s = Date(); var r: [String: Any] = [:]; let e = k.epoch; t0 = s
        Task.detached { [k] in r = await Tools.$mine.withValue(e) { await k.run(n, a) }; d.signal() }
        while d.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }
        plain = ((r["_meta"] as? [String: Any])?["eve/plain"] as? Int ?? 0) > 0
        return ((((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""), r["isError"] as? Bool == true, Date().timeIntervalSince(s))
    }
    private(set) var plain = false
    func steps(_ s: [[String: Any]]) -> (text: String, bad: Bool, took: Double) { go("steps", ["steps": s]) }
}
#endif

#if TESTING
/// Waits, near matches and plans, on pretend screens. Takes about half a minute.
enum FlowTests {
    static func run(_ t: (String, Bool) -> Void) {
        defer { Screen.practice = false }
        func P(_ n: [String], _ k: Int = 14, _ title: String = "Home", loading: Bool = false, busy: Bool = false, app: String = "some.app") -> Look { FakeScreen.page(n, filler: k, title: title, loading: loading, busy: busy, bundle: app) }
        func S(_ d: String, _ k: String, _ v: Any, _ o: Bool = false) -> [String: Any] { ["do": d, k: v, "optional": o] }
        func near(_ w: String, _ n: [String]) -> String { Match.near(w, P(n).items, bundle: "some.app")?.label ?? "none" }
        for (w, n, want) in [("Discover servers", ["Discover", "Library"], "Discover"), ("gym playlist", ["Playlist: my Gym", "Home"], "Playlist: my Gym"), ("Explore servers", ["Explore public servers"], "Explore public servers"), ("Save changes", ["Don't Save changes yet"], "none"), ("Level 1 start", ["Level 2 start"], "none"),
                             ("Open world one", ["Open", "Open"], "none"), ("Delete photo", ["Photo", "Delete"], "none"), ("Buy sword", ["Buy", "Sword"], "none"), ("Continue shopping", ["Continue to Pay $5"], "none"), ("Edit profile", ["Profile"], "none"), ("Follow Sam", ["Unfollow Sam", "Sam"], "none"), ("Bananas", ["Discover"], "none"), ("Next page", ["Next: place order"], "none")] { t("near \(w) -> \(near(w, n))", near(w, n) == want) }
        func close(_ w: String, _ n: String) -> Bool { Match.close(w, P([n], 0, "")) != nil }
        t("close words", close("featured communities", "Communities that are featured") && close("Upload complete", "Upload completed") && !close("Upload complete", "Upload not complete") && !close("Upload 100 complete", "Upload 50 complete") && !close("Saved", "Saving") && !close("Send", "Sent to"))
        t("pop-up words", ["Not now", "No thanks", "Accept all cookies", "Skip"].allSatisfy(Tools.popup) && !["Close", "Cancel", "Don't Save", "Accept", "Allow", "Skip and pay", "OK"].contains(where: Tools.popup))
        t("waiting signs", Look.waits("Loading…") && !Look.waits("Home") && !Look.waits("Loading docks of the world, a very long history of them"))

        let many = (0..<20).map { "Item " + String(UnicodeScalar(97 + UInt8($0))) }
        var f = FakeScreen("show me servers") { t, f in f.clicks.isEmpty || t < 0.8 ? P(["Discover"]) : t < 1.7 ? P([], 2, "Servers", loading: true) : P(many, 14, "Servers") }
        var r = f.go("click", ["label": "Discover"]); t("a slow page comes back with its contents", r.text.contains("Item c") && r.took < 2.6 && f.clicks == ["Discover"])
        f = FakeScreen("x") { _, _ in P(many) }; r = f.go("wait", ["seconds": 5]); t("nothing going on: a short wait \(r.took)", !r.bad && r.took < 2)
        r = f.go("wait", ["seconds": 3]); t("asked again: the full wait \(r.took)", r.took > 2.8)
        f = FakeScreen("x") { t, _ in P(["A"], busy: t < 2.5) }; r = f.go("wait", ["seconds": 4]); t("a spinner is waited for \(r.took)", r.took > 2.4)
        f = FakeScreen("x") { _, _ in P(many) }; r = f.go("wait", ["text": "Never here"]); t("words that never come: the screen, and later actions held back", r.bad && r.took < 2.2 && r.text.contains("Item c") && r.text.contains("Carry on"))
        f = FakeScreen("x") { t, _ in t < 3 ? P(["A"], busy: true) : P(["All done"]) }; r = f.go("wait", ["text": "all done"]); t("words behind a spinner", !r.bad)

        f = FakeScreen("open discover") { _, _ in P(["Discover", "Library"]) }; r = f.go("click", ["label": "Discover servers"]); t("near click says so", f.clicks == ["Discover"] && r.text.contains("closest"))
        for (ask, l, n, app) in [("message Sam Smith hi", "Sam Smith", "Sam", "some.app"), ("open chat", "Sam Smith", "Sam", "com.hnc.Discord"), ("delete it", "Draft page two", "Draft", "some.app"), ("open it", "Remove photo", "Photo", "some.app")] {
            f = FakeScreen(ask) { _, _ in P([n], app: app) }; r = f.go("click", ["label": l]); t("no near click: \(ask), \(l)", f.clicks.isEmpty && r.bad)
        }
        f = FakeScreen("open it") { _, _ in P(["Start game for $5"]) }; r = f.go("click", ["label": "start game"]); t("the real label is judged", f.clicks.isEmpty && f.asked.count == 1 && f.asked[0].contains("$5"))

        // Scrolled out of sight.
        func far(_ ask: String, _ l: String) -> FakeScreen { let f = FakeScreen(ask) { _, _ in P(["Top"]) }; var shown = false
            f.k.screen.fake = { all in P(all || shown ? ["Top", l] : ["Top"]) }; f.k.screen.fakeFetch = { _ in shown = true }; return f }
        f = far("open it", "Privacy page"); r = f.go("click", ["label": "Privacy page"]); t("scrolls to find it", f.clicks == ["Privacy page"] && r.text.contains("further down") && r.took < 2.2)
        f = far("delete it", "Delete file"); r = f.go("click", ["label": "Delete file"]); t("never hunts for a delete", f.clicks.isEmpty && r.bad)

        f = FakeScreen("play it") { _, f in P(f.clicks.contains("Play") ? ["Pause"] : ["Play"]) }; r = f.go("steps", ["steps": [S("click", "label", "Not now"), S("click", "label", "Big offer", true), S("click", "label", "Play")]])
        t("missing pop-ups are skipped", f.clicks == ["Play"] && r.text.contains("skipped"))
        f = FakeScreen("play it") { _, _ in P(["Play"]) }; r = f.go("steps", ["steps": [S("click", "label", "Setup"), S("click", "label", "Play")]]); t("other missing steps still stop the plan", f.clicks.isEmpty && r.bad)
        f = FakeScreen("play it") { _, _ in P(["Buy now", "Play"]) }; r = f.go("steps", ["steps": [S("click", "label", "Buy now", true), S("click", "label", "Play")]]); t("a no is never skipped over", f.clicks.isEmpty && r.bad && f.asked.count == 1)
        f = FakeScreen("open it") { t, f in f.clicks.isEmpty || t < 0.7 ? P(["Open"]) : P(["Next"], 14, "Two") }; r = f.go("steps", ["steps": [S("click", "label", "Open"), S("wait_for", "text", "Welcome aboard"), S("click", "label", "Next")]])
        t("wrong words, but the next button came: \(r.took)", f.clicks == ["Open", "Next"] && !r.bad && r.took < 2.6)
        f = FakeScreen("upload and open it") { t, f in P(["Start", "Next"]) }; r = f.go("steps", ["steps": [S("click", "label", "Start"), S("wait_for", "text", "Upload complete"), S("click", "label", "Next")]]); t("a button that was there all along proves nothing", f.clicks == ["Start"] && r.bad)
        f = FakeScreen("post it") { t, f in f.clicks.isEmpty ? P(["Start"]) : P(["Post"]) }; r = f.go("steps", ["steps": [S("click", "label", "Start"), S("wait_for", "text", "Upload complete"), S("click", "label", "Post")]]); t("a Post button doesn't stand in for the wait", f.clicks == ["Start"] && r.bad)
        f = FakeScreen("x") { _, _ in P(many) }; r = f.go("steps", ["steps": [S("wait_for", "text", "Never here"), S("key", "keys", "return")]]); t("no key after a missed wait", r.bad && r.text.contains("Stopped at step 1"))

        for (l, sec) in [("Later", 0.4), ("Discover servers", 0.5)] {
            f = FakeScreen("open it") { t, _ in t > 1.2 ? P(["Later", "Discover"]) : P(["Discover"]) }; let k = f.k; DispatchQueue.global().asyncAfter(deadline: .now() + sec) { k.halt() }
            r = f.go("click", ["label": l]); t("Stop while looking for \(l)", f.clicks.isEmpty && r.text.contains("Stop") && r.took < 1.2)
        }

        // Pictures: a click by position is held back once if that spot has changed.
        func shade(_ box: UInt8, _ far: UInt8 = 0, mouse: CGPoint = .init(x: 1000, y: 600)) -> Screen.Print { var p = Screen.Print(px: .init(repeating: 90, count: 288 * 180), w: 288, h: 180, mouse: mouse); for y in 45..<55 { for x in 65..<85 { p.px[y * 288 + x] = box } }; if far > 0 { for y in 150..<170 { for x in 200..<250 { p.px[y * 288 + x] = far } } }; return p }
        let at = CGPoint(x: 300, y: 200)
        t("spot changed", Screen.differs(shade(90), shade(200), at: at) && !Screen.differs(shade(200), shade(200), at: at)); t("changed elsewhere only", !Screen.differs(shade(200), shade(200, 250), at: at) && !Screen.same(shade(200), shade(200, 250)))
        var held = shade(200); for y in 48..<54 { for x in 74..<78 { held.px[y * 288 + x] = 0 } }; held.mouse = CGPoint(x: 296, y: 192); t("the pointer isn't a change", !Screen.differs(shade(200), held, at: at) && Screen.same(shade(200), held))
        func game(_ shades: @escaping (Int) -> UInt8) -> FakeScreen { let f = FakeScreen("play it") { _, _ in P(["A"]) }; var n = 0; f.k.screen.fakePrint = { n += 1; return shade(shades(n)) }; f.k.screen.live.fakeMoved = { .distantPast }; return f }
        let spot: [String: Any] = ["x": 300, "y": 200, "what": "Press the play button"]
        f = game { _ in 200 }; _ = f.go("screenshot", [:]); r = f.go("click", spot); t("still picture: clicked at once", f.clicks == ["xy"])
        t("the same picture isn't sent twice", f.go("screenshot", [:]).text.contains("hasn't changed"))
        var now: UInt8 = 200; f = game { _ in now }; _ = f.go("screenshot", [:]); now = 90; r = f.go("click", spot); let first = f.clicks; _ = f.go("click", spot); t("changed spot: held back, then clicked", first.isEmpty && r.text.contains("Not clicked") && f.clicks == ["xy"])
        f = game { $0 % 2 == 0 ? 20 : 220 }; _ = f.go("screenshot", [:]); var tries = 0; for _ in 0..<4 { _ = f.go("click", spot); tries += 1 }; t("a moving spot is held back once at most: \(f.clicks.count) of \(tries)", f.clicks.count >= 3)
        t("edges of the picture", !Screen.differs(shade(200), shade(200), at: .init(x: -50, y: 9000)) && !Screen.differs(shade(200), shade(200), at: .zero))
    }
}
#endif

extension Intent {
    /// True if the user's own words ask about this button: for "skip the ad", Skip is the job and not a pop-up in the way.
    func speaks(of label: String) -> Bool { let w = Set(words.split(separator: " ").map(String.init)); return Match.plain(label).split(separator: " ").first.map { w.contains(String($0)) || w.contains($0 + "ing") } ?? false }
}
