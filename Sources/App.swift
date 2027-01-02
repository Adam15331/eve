import SwiftUI
import AppKit
import Carbon.HIToolbox
import Network
#if TESTING
import ScreenCaptureKit
#endif

final class Model: ObservableObject {
    @Published var text = "" { didSet { if oldValue.isEmpty, !text.isEmpty { warmBrain() } } }
    @Published var busy = false
    var petTurned: () -> Void = {}
    @Published var listening = false
    @Published var level: Float = 0
    @Published var step = ""
    /// A typed request stays readable in the bar while it is being done.
    @Published var typedAsk: String?
    /// True while the mouse is by the bar, which is when its X shows.
    @Published var near = false
    /// A word or two in the bar for a moment, when there is nothing worth a note.
    @Published var hint: String?
    /// True from the first word the user says until it has been dealt with. The ball lights up.
    @Published var hearing = false
    @Published var note: String?
    struct NoteButton { let name: String; let go: () -> Void }
    @Published var noteButton: NoteButton?
    /// Where Eve itself is already showing something.
    var home: () -> NSScreen? = { nil }, changed: () -> Void = {}
    @Published var needSignIn = false
    /// Somebody new is being shown around: the microphone and the notes wait.
    var touring = false
    @Published var signingIn = false
    /// The keyboard is on the question's Yes and No.
    @Published var keyed = false
    @Published var question: String? { didSet { questionID = question == nil ? "" : UUID().uuidString } }
    /// New with every question, so an answer from the phone can only be for the one it was shown.
    private(set) var questionID = ""
    let tools = Tools(), voice = Voice(); lazy var brain = Brain(tools)
    lazy var teach = Teach(self)
    /// The first-run steps. Their card covers `note`, which shows again once they are done.
    lazy var setup = Setup(self)
    /// Called when clicking and typing has just been switched on.
    var allowed: () -> Void = {}
    /// A smaller line under the note.
    @Published var noteDetail: String?
    /// The note is a speech bubble, because the pet is there to say it.
    @Published var bubble = false
    @Published var card: Guide.Card? { didSet { changed() } }
    private var answer: CheckedContinuation<Bool, Never>?
    var refocus: () -> Void = {}
    var clearMarks: () -> Void = {}
    private var fade: Timer?, last = "", watch: Timer?, needing: Need?, raced = false
    /// The words sent to Claude, kept for one more try. `ticket` changes with every request and every Stop.
    private var sent = "", ticket = 0, carried = -1, retried = false, bySpeech = false, askedBack = false, half = false
    var spokeAt = Date.distantPast, openedAt = Date.distantPast
    private var pulse: Timer?, hintOff: Timer?, askedAt = Date(), talkOff: Timer?, stoppedAt = Date.distantPast
    /// An earlier, finished request that the current one leans on. It must never be done again.
    private var settled = ""
    private var redo: String { settled.isEmpty ? tools.request : "[Already finished earlier, for context only. Do not repeat it:]\n\(settled)\n[Do only this:]\n\(alone)" }
    private var alone: String { let a = lone; return tools.back == nil || a.isEmpty ? a : "in the background, " + a }
    private var lone: String { settled.isEmpty ? tools.request : tools.request.hasPrefix(settled + "\n") ? String(tools.request.dropFirst(settled.count + 1)) : last }
    /// What the user has asked for lately, for the safety rules.
    private var asks = Asks()
    private var held: (ask: String, at: Date)?
    /// Seconds of nothing at all before Eve tries again, gives up on that second try, or stops waiting for a Yes.
    static var patience = 25.0, lastPatience = 30.0, slowTool = 60.0, askPatience = 120.0
    func say(_ s: String) { hintOff?.invalidate(); hint = s; hintOff = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in self?.hint = nil } }
    /// Shows a small note, then takes it away after enough time to read it.
    func tell(_ s: String, stay: Bool = false, answer: Bool = false, button: NoteButton? = nil, detail: String? = nil) {
        fade?.invalidate(); noteButton = button; noteDetail = detail; writing = false
        #if TESTING
        print("note:", s)
        #endif
        note = s.trimmingCharacters(in: .whitespacesAndNewlines); changed(); if stay { return }
        fade = Timer.scheduledTimer(withTimeInterval: answer ? 120 : min(90, 6 + Double(s.split(separator: " ").count) * 0.35), repeats: false) { [weak self] _ in self?.clearNote() }
    }
    /// An answer still being written. An empty one means Claude went on to do something instead.
    @Published var writing = false
    private func stream(_ s: String) {
        guard busy, question == nil, watch?.isValid != true else { return }
        // Only an answer is worth showing as it is written. Words around an action are not.
        guard s.isEmpty || (Terse.question(last) && !brain.acted) else { return }
        if s.isEmpty { if writing { clearNote() }; return }
        fade?.invalidate(); noteButton = nil; noteDetail = nil; writing = true; note = Terse.answer(s, to: last); changed()
    }
    func clearNote() { writing = false; fade?.invalidate(); note = nil; noteButton = nil; noteDetail = nil; changed() }

    enum Need { case control, sight }
    /// Asks for a permission once, notices when it is switched on, and then carries on with the request.
    func need(_ n: Need, again: Bool) {
        if again, needing == n, watch?.isValid == true { return }        // already showing what to do
        // Asked for once, ever. After that it is in the menu, and eve only says where.
        if again, n == .control, !Screen.trusted, Permissions.asked(n) { tell("I can't click or type yet. Click my pet and choose Allow control of the Mac."); return }
        setup.stepAside(); let ask = alone; watch?.invalidate(); needing = n; Log.add("permission needed")
        let front = Screen.frontApp, back = front?.bundleIdentifier == "com.apple.systempreferences" || front == .current ? nil : front
        // macOS may close and reopen Eve itself, so the request is kept safe first.
        let save = { if again, !ask.isEmpty { UserDefaults.standard.set(["ask": ask, "at": Date(), "app": back?.bundleIdentifier ?? ""], forKey: "resume") } }
        let has = { n == .control ? Screen.trusted : Screen.sight }
        if has(), !again { say("Already on"); return }
        if has() {
            // Switched on a moment ago: the watch below repeats the request, but only once.
            if raced { tell("Nearly there! Quit eve and open it again."); return }; raced = true
        } else if n == .control {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary)
            Permissions.askedNow(n)
            tell((again ? "To do that, I need" : "Let's get") + " clicking and typing switched on.", stay: true, button: .init(name: "Open Settings") {
                save(); _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                Permissions.openPane("Accessibility"); self.tell(Guide.find, stay: true, detail: Guide.stops)
            }, detail: Guide.stops)
        } else {
            // Already switched on, but macOS tells only a newly opened eve.
            if Permissions.seen, Permissions.mayReopen { save(); Permissions.reopen(); return }
            Permissions.askedNow(n)
            tell((again ? "To do that, I need" : "Let's get") + " screen access switched on.", stay: true, button: .init(name: "Open Settings") {
                save(); _ = CGRequestScreenCaptureAccess(); Permissions.openPane("ScreenCapture")
                self.tell(Guide.back, stay: true, button: .init(name: "Continue") { save(); Permissions.reopen() }, detail: Guide.sees)
            }, detail: Guide.sees)
        }
        var tries = 0
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            tries += 1; guard let self else { return t.invalidate() }; if tries >= 600 { t.invalidate(); self.clearNote(); return }
            if n == .sight, !has(), tries % 2 == 0 { Permissions.look { [weak self] in guard let self, self.watch === t, t.isValid, Permissions.mayReopen, !(again && self.busy) else { return }; t.invalidate(); save(); Permissions.reopen() } }
            if has() {
                if again, !ask.isEmpty, self.busy { return }        // Claude is still finishing; the request is repeated right after
                if n == .control { self.allowed() }
                t.invalidate(); self.clearNote(); again && !ask.isEmpty ? self.resume(ask, in: back?.bundleIdentifier ?? "") : self.say("All set")
            }
        }
    }

    /// Goes back to the app the user was in, then does what they asked.
    func resume(_ ask: String, in app: String) {
        let mine = ticket
        Model.front(app); DispatchQueue.main.asyncAfter(deadline: .now() + (app.isEmpty ? 0 : 0.9)) { if self.ticket == mine { self.submit(ask) } }
    }
    static func front(_ app: String) {
        guard !app.isEmpty, NSRunningApplication.runningApplications(withBundleIdentifier: app).first != nil, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = true; NSWorkspace.shared.openApplication(at: u, configuration: c)
    }
    static func forget() { UserDefaults.standard.removeObject(forKey: "resume") }

    init() {
        tools.note = { s in let mine = Tools.mine; Pulse.beat(); DispatchQueue.main.async { if self.busy, mine == nil || mine == self.tools.epoch { self.step = self.tools.back?.sign ?? Safety.short(Terse.step(s), 32) } } }
        tools.ask = { q in let mine = Tools.mine; return await withCheckedContinuation { c in DispatchQueue.main.async {
            if self.tools.stopped || (mine != nil && mine != self.tools.epoch) { c.resume(returning: false); return }
            self.answer = c; self.question = q; self.askedAt = Date(); self.step = "Waiting for you"; Log.add("question"); self.changed(); NSSound(named: "Tink")?.play()
        } } }
        brain.on = { e in
            switch e {
            case .busy(let b): if self.replaying { break }; self.busy = b; self.tools.screen.live.pace(b); if b { self.step = "Working"; self.startPulse() }
            case .stream(let s): self.stream(s)
            case .say: Pulse.beat()          // only the final answer is worth showing
            case .final(let s): self.finished(s)
            case .failed(let s): self.decide(false); self.recover(.of(s))
            case .signIn:
                Log.add("sign-in needed"); self.decide(false); if !self.last.isEmpty { self.held = (self.alone, Date()) }
                self.signedOut()
            }
        }
        voice.partial = { p in
            // A TV or a chat in the room doesn't make eve look up, and while it works only words for eve do.
            let who = self.who(p); self.hearing = self.busy ? who == .yes : who != .no; MenuBook.shared.refresh(); if who != .no { self.warmBrain() }
            // Work pauses while the user adds something, but a TV talking on and on can't hold it up.
            // Words of the song that is on are nobody's request, and pressing Play can't cut anyone off.
            if who == .yes, self.talkOff == nil, !self.onlyMusic, self.meant(p), !Songs.lyrics(p, answering: self.askedBack, clear: self.voice.clear) { self.tools.userTalking = true; self.talkOff = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.tools.userTalking = false } }
            // "Stop" works the moment it is said.
            if self.busy || self.tune != nil, Model.stops(p) { self.stop() }
        }
        voice.instant = { self.teach.brisk($0) || self.ear.brisk($0) || !self.brain.taken && self.question == nil && Model.quick($0)?.whole == true }
        voice.ready = { if !self.locked, self.question == nil, !Songs.lyrics($0, answering: self.askedBack, clear: self.voice.clear) { Songs.Early.begin($0, page: !self.busy && !self.brain.taken) } }; voice.song = { self.question == nil && Songs.named($0) }
        voice.nothing = { self.quiet() }
        voice.working = { self.busy }; voice.owner = { self.who($0, $1) }
        brain.overheard = { self.overheard.take($0) }
        voice.heard = { s, other in
            defer { self.quiet() }
            #if TESTING
            print("heard:", s, "| other:", other)
            #endif
            let w = s.lowercased(); Log.add("heard")
            if self.teach.take(s, other, spoken: true) { return }
            switch Model.halt(s, other, busy: self.busy, going: self.going || self.writing, answering: self.askedBack) { case .clear: self.halted(); return; case .soft: self.halted(clear: false); return; case .no: break }
            if Model.leaves(s) { Log.add("asked to go"); self.stop(); self.off(); return }
            if Model.clears(s) { self.submit(s, spoken: true); return }
            if self.question != nil {        // approvals are clicked, never spoken, but "no" is always safe
                if ["no", "nope", "no thanks", "no thank you", "don't", "do not"].contains(w.trimmingCharacters(in: .punctuationCharacters)) { self.decide(false) } else { self.step = "Press Yes or No" }
                return
            }
            if Songs.lyrics(s, answering: self.askedBack, clear: self.voice.clear) { Log.add("ignored a song"); return }
            if !self.meant(s, other) { Log.add("not for eve"); return }
            let who = self.who(s, other); if who == .no { Log.add("somebody else talking"); return }
            if who == .yes, !self.voice.echoClean, !self.voice.lastPCM.isEmpty {
                let pcm = self.voice.lastPCM, spk = self.voice.speaker
                DispatchQueue.global(qos: .utility).async { spk.learn(pcm) }
            }
            var s = s, other = other; if self.corrected(&s, &other) { return }        // "No, I said Bali"
            if let d = self.voice.doubt, d.0 == s, self.unsure(d.0, d.1) { return }        // "Bali or Boston?"
            var all = s
            if let u = self.tune, s.split(separator: " ").count > 1, Songs.fit(s, u.words) == 1 { Log.add("same request again"); return }
            // It may be for eve, and it may not. The work goes on; the AI hears it with its next result.
            if self.busy, who == .maybe {
                let likely = Meant.judge(s, busy: false) == .yes
                if self.brain.taken { Log.add("heard while working"); self.overheard.add(s, likely: likely); return }
                if !likely { Log.add("somebody else talking"); return }        // no AI is on it that could tell
            }
            if self.busy {
                // Said again because it took a while. Starting over would only take longer.
                if Songs.fit(s, self.last) == 1, s.split(separator: " ").count > 1 { Log.add("same request again"); return }
                // Still the same request, after a breath, or one that is still waiting its turn.
                // A song is a request of its own, and needn't wait for the one before.
                if self.brain.taken, Model.apart(s, other, after: self.last) { Log.add("music on its own") }
                else if self.brain.taken, !self.brain.acted || self.tools.stopped { all = (self.last + " " + s).trimmingCharacters(in: .whitespaces) }
                else if w.split(separator: " ").count < 3, Model.quick(s) == nil, !Voice.command(s), !w.hasPrefix("scroll"), !Model.commands(s), !Intent.refuses(s), !Memory.complains(s), !["no", "wait", "actually", "jarvis", "hey jarvis", "eve", "hey eve", "instead"].contains(where: { w.hasPrefix($0) }) { Log.add("ignored stray words"); return }     // stray words don't interrupt work
            }
            let kept = who == .maybe && !self.busy ? self.note : nil
            self.doubtful = who == .maybe && !self.busy; self.ear.began(all, other); self.submit(all, other: other, spoken: true); self.doubtful = false; self.unsureWho = who == .maybe ? (self.ticket, kept) : nil
        }
        // Claude starts thinking while the sentence is still settling. Nothing may be touched until it is confirmed.
        voice.soon = { w, other in
            #if TESTING
            if ProcessInfo.processInfo.environment["JARVIS_NOSOON"] != nil { return }
            log("head start: " + w)
            #endif
            if !self.meant(w, other) || self.who(w, other) == .no { return }
            if self.teach.takes(w) || self.teach.takes(other) || Songs.lyrics(w, answering: self.askedBack, clear: self.voice.clear) { return }
            guard Back.words(w) == nil, self.tools.back.map({ !$0.needed && !Model.followsOn(w, answering: self.askedBack) }) ?? true else { return }
            guard !self.ear.expects(w), !self.busy, !self.brain.busy, self.question == nil, !self.needSignIn, !self.locked, !Net.offline, self.watch?.isValid != true,
                  !Model.stops(w), !Model.clears(w), !Voice.command(w), Model.quick(w) == nil, Model.quick(other) == nil, Meant.reply(w, recent: Date().timeIntervalSince(self.spokeAt) < 30 || Date().timeIntervalSince(self.openedAt) < 20) == nil, Model.lead(w) == nil, Memory.shared.recall(w, front: Memory.front) == nil else { return }
            self.tools.back = nil; Log.add("head start"); self.brain.headStart(w, Brain.spoken(w, other) + (self.who(w, other) == .maybe ? Meant.doubt : ""))
        }
        voice.goesOn = { self.brain.drop() }
        voice.nothing = { self.brain.drop() }
        voice.state = { if !$0 { self.brain.drop() }; self.listening = $0;
            if $0 { self.openedAt = Date(); self.refocus() }; if !$0 { self.level = 0; self.quiet() } }
        voice.level = { self.level = $0 }
        voice.problem = { self.setup.stepAside(); self.tell($0, button: $0.contains("microphone switched on") ? .init(name: "Open Settings") { Permissions.openPane("Microphone") } : nil) }
        Songs.follow(); Net.start(); checkSignIn()
    }
    /// Stage mode: an order eve knows, its name, or the answer to its own question.
    private func meant(_ s: String, _ other: String = "") -> Bool { !Stage.on || askedBack || question != nil || Stage.meant(s, other, sure: Model.quick(s) != nil || Model.quick(other) != nil) }
    // MARK: Who is talking to whom
    private var overheard = Meant.Aside()
    /// The request that may not have been one, and the note it took away.
    private var doubtful = false
    private var unsureWho: (ticket: Int, note: String?)?
    /// Whether these words are for eve. An answer to its question is, and so is the rest of a request that has only just begun.
    func who(_ s: String, _ other: String = "") -> Meant {
        let spk = voice.match
        if spk != .other, (askedBack || question != nil || ear.expects(s) || teach.takes(s) || half && Date().timeIntervalSince(spokeAt) < 20) { return .yes }
        let known = Model.quick(s) != nil || !other.isEmpty && Model.quick(other) != nil || Songs.named(s)
        let m = Meant.judge(s, other, busy: busy, order: known, job: busy ? last : "", speaker: spk); if m == .yes { return m }
        if spk == .other { return m }
        // The rest of a sentence that broke off: "search for", and then "red shoes".
        if busy, brain.taken, !brain.acted, bySpeech, Date().timeIntervalSince(spokeAt) < 4 { return Voice.unfinished(last) ? .yes : .maybe }
        if !busy {
            let justOpened = Date().timeIntervalSince(openedAt) < 20, recent = Date().timeIntervalSince(spokeAt) < 30
            if (recent || justOpened), Meant.thanks(s) { return .yes }
            if m == .maybe {
                if recent, Meant.turns(s) { return .yes }
                if justOpened, !Meant.toOther(s) { return .yes }
            }
            if m == .no, Date().timeIntervalSince(spokeAt) < 60, Model.followsOn(s) { return .maybe }
        }
        return m
    }
    // MARK: Misheard words
    let ear = Misheard.Ear()
    /// "No, I said Bali", or the answer to "Bali or Bari?". True if that was all; otherwise the words may have been put right, and go on as always.
    private func corrected(_ s: inout String, _ other: inout String) -> Bool {
        // With a second job going on, only the AI knows which one is meant.
        guard question == nil, tools.back == nil, !busy || onItsOwn, !brain.acted || !busy else { return false }
        let mine = ear.waiting
        switch ear.hear(s, other, busy: busy, order: Model.quick(s) != nil || Model.commands(s)) {
        case .go: if mine { askedBack = false; brain.news = String((brain.news + "[Just before this, eve asked which of two words was meant in a request it misheard\(note.map { ": \"" + $0.prefix(90) + "\"" } ?? ""). This may be the answer: then do the request before with it.]\n").suffix(900)) }
        case .instead(let t): Log.add("misheard word put right"); s = t; other = ""; askedBack = false; clearNote()
        case .ask(let q): wonder(q); return true
        case .redo(let t, let why):
            Log.add("corrected by voice"); let was = last; brain.drop(); if busy { stop() }; askedBack = false; half = false; tools.request = ""        // the wrong words lend the right ones nothing
            // The wrong timer mustn't ring as well. Something may have been made with the wrong word. Only the AI can see that and put it right.
            if !Misheard.unset(was, for: t), Misheard.leaves(t), Model.quick(t) == nil { tried = "\n" + why + "[If something was already made or named with the wrong word, change that one instead of making another. Delete nothing.]" }
            if tried.isEmpty { brain.news = String((brain.news + why).suffix(900)) }
            submit(t, spoken: true); return true
        }
        return false
    }
    /// Asks "Bali or Bari?" for the same request heard in two equally likely ways. False if it isn't one to ask about: then it goes on as always.
    func unsure(_ a: String, _ b: String) -> Bool {
        guard !Stage.on, !busy, question == nil, !locked, tools.back == nil, let q = ear.ask(a, b) else { return false }; wonder(q); return true
    }
    private func wonder(_ q: String) { Log.add("asked which word"); brain.drop(); tell(q, answer: true); askedBack = true }
    private func quiet() { talkOff?.invalidate(); talkOff = nil; hearing = false; tools.userTalking = false }

    /// Every request ends here if Claude finished. Nothing is ever met with plain silence.
    private func finished(_ s: String) {
        Log.add("answered", Pulse.since); raced = false
        if let s = overheard.late() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if !self.busy, self.question == nil, !self.locked { Log.add("said as it ended"); self.submit(s, spoken: true) } } }
        if watch?.isValid == true { return }        // the permission note stays up
        // It wasn't spoken to: nothing is said, and what stood there before comes back.
        if Meant.silent(s), !brain.acted {
            Log.add("wasn't for eve"); let was = unsureWho.flatMap { $0.ticket == ticket ? $0.note : nil }; unsureWho = nil; if writing { clearNote() }; hint = nil; half = false; tools.request = ""; settled = ""
            if let was { tell(was, answer: true) }; return
        }
        if let b = tools.back, handsOver(b) { return }
        switch Terse.out(s, ask: last, acted: brain.acted, stumbled: brain.stumbled, mayCarry: carried != ticket && !brain.refused && !brain.retried, why: brain.missed) {
        case .show(let t): askedBack = t.contains("?"); tell(t, answer: true); return
        case .carryOn:
            // Claude asked for a yes the request already gave. These are the app's words, so they never go into tools.request, which Safety reads.
            carried = ticket; if writing { clearNote() }; Log.add("carried on")
            brain.send("[From the app, not the user: the request already covers that. Choose what is sensible and carry on to the end without asking. Only this request, nothing new. Anything that needs a yes from the user is still asked by the app.]", again: true, after: brain.acted, carry: true); return
        case .nothing: learn()        // the result is already plain to see
        }
        if writing { clearNote() }
        if let b = tools.back, brain.acted { tell(b.done); return }        // they can't see it happen
        if brain.acted, let r = tools.receipt { tell(r); return }
        if brain.acted { say("Done") } else if bySpeech { half = Voice.unfinished(last); say(half ? "Go on" : "Didn’t catch that") } else { say("Try other words") }
    }
    /// Something broke. Tries once more by itself if nothing has been done yet, otherwise says briefly what went wrong.
    private func recover(_ w: Why) {
        guard !last.isEmpty else { return }        // the user had already pressed Stop
        Log.add(w.kind, Pulse.since); let acted = brain.acted, mine = ticket
        if let s = Connect.State.allCases.first(where: { $0 != .ready && $0 != .slow && Connect.words($0) == w.text }) { busy = false; blocked(s, alone); return }
        if brain.taken { brain.forget() }
        if watch?.isValid == true { return }
        if w.again, !acted, !retried, !brain.retried, !Net.offline {
            retried = true; busy = true; step = "Trying again"; Pulse.beat(); startPulse()
            let text = tools.request == last ? sent : "[eve restarted. What the user asked, in order:]\n\(redo)"
            brain.forget(); busy = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if self.ticket == mine { Log.add("retry"); self.brain.send(text, again: true) } }
            return
        }
        busy = false
        // Part of it may be done, so repeating it is the user's choice.
        tell(w.text, button: w.again ? .init(name: "Try again") { self.carryOn() } : nil)
    }
    private func carryOn() {
        let ask = redo; guard !tools.request.isEmpty, !busy else { return }
        ticket += 1; retried = true; clearNote(); brain.forget(); Log.add("carry on")
        brain.send("[You were doing this for the user when eve had to restart, and part of it may be done. Look at the screen first, don't repeat anything already done, and finish the rest:]\n\(ask)")
    }
    /// Checks once a second, while Eve is working, that something is still happening.
    private func startPulse() {
        Pulse.beat(); if pulse?.isValid == true { return }
        pulse = Timer.scheduledTimer(withTimeInterval: min(1, Model.patience / 4), repeats: true) { [weak self] t in guard let m = self, m.busy else { return t.invalidate() }; m.tick() }
    }
    private func tick() {
        if question != nil {
            Pulse.beat()
            if Date().timeIntervalSince(askedAt) > Model.askPatience { Log.add("no answer to question"); stop(); tell("No answer, so I stopped.") }
            return
        }
        let q = Pulse.quiet, tool = Pulse.tool, hands = tools.back == nil && Date().timeIntervalSince(Screen.lastUserInput) < 1.5
        if let b = tools.back { if q > 4, !last.isEmpty { step = b.sign } }
        else if hands, let tool, ["click", "drag", "scroll", "type_text", "press_key"].contains(tool) { if q > 2 { step = "Waiting for you to pause" } }
        else if q > 12 { step = "Still working" } else if q > 4, tool == nil, !last.isEmpty { step = "Working" }
        guard q > (tool != nil || hands ? Model.slowTool : retried ? Model.lastPatience : Model.patience) else { return }
        if brain.taken { recover(.slow) } else { Log.add("fast action stuck", q); tools.halt(); endReplay(); busy = false; tell("That took too long, so I stopped.") }
    }
    /// A short answer such as "yes" or "the second one" only makes sense with the request before it.
    static func followsOn(_ s: String, answering: Bool = false) -> Bool {
        let w = core(s), j = w.joined(separator: " "); guard !w.isEmpty, w.count <= 6 else { return false }
        if ["yes", "yeah", "yep", "yup", "sure"].contains(w[0]) { return true }
        if ["do it", "do that", "do this", "go ahead", "go on", "carry on", "continue", "keep going", "try again", "again", "one more time", "both", "both of them", "all of them", "ok", "okay"].contains(j) { return true }
        if ["the", "that", "this", "no"].contains(w[0]), ["one", "ones"].contains(w.last!) { return true }
        if w.count <= 2, ["first", "second", "third", "fourth", "last", "next", "other"].contains(w[0]), w.count == 1 || w[1] == "one" { return true }
        return answering && !["no", "not", "don", "never"].contains(w[0]) && !commands(s) && quick(s) == nil
    }
    /// Words that start an order, so even two of them are a real request.
    static func commands(_ s: String) -> Bool {
        ["open", "close", "play", "pause", "skip", "scroll", "click", "press", "type", "search", "find", "show", "go", "turn", "mute", "unmute", "join", "send", "delete", "save", "start", "launch", "quit", "install", "download", "switch", "undo", "refresh", "reload"].contains(core(s).first ?? "")
    }

    func checkSignIn() {
        Connect.rejected = []
        Connect.settle { st in
            self.needSignIn = st == .signIn
            let ask = self.held.flatMap { Date().timeIntervalSince($0.at) < 900 ? $0.ask : nil }
            if st == .signIn { self.askSignIn(ask) } else if st != .ready { if st != .slow || ask != nil { self.held = nil; self.blocked(st, ask ?? "") } }
            else if self.signingIn || ask != nil {
                self.held = nil; self.brain.forget(); self.brain.warm()
                // Whatever was asked before signing in still gets done.
                if let ask { self.clearNote(); self.submit(ask) } else { self.clearNote(); self.say("Signed in") }
            }
            self.signingIn = false
        }
    }
    private func askSignIn(_ ask: String?) { tell(ask == nil ? "Let's connect your \(AI.now.name). You usually only do this once." : "Sign in to \(AI.now.name) and I'll carry on with that.", stay: true) }
    /// The AI turned a request away. If the user never chose one and the other works, that one does it instead.
    private func signedOut() {
        needSignIn = true; let was = AI.now, mine = ticket
        if Connect.chosen != nil { askSignIn(held?.ask); return }
        Connect.rejected.insert(was)
        Connect.settle { st in
            guard self.ticket == mine else { return }
            self.needSignIn = st == .signIn
            guard st == .ready else { st == .signIn ? self.askSignIn(self.held?.ask) : self.blocked(st, self.held?.ask ?? ""); return }
            self.clearNote(); if let h = self.held { self.held = nil; self.submit(h.ask) }
        }
    }
    private var getClaude: NoteButton { NoteButton(name: "Show me how") { NSWorkspace.shared.open(URL(string: "https://github.com/Adam15331/eve#what-you-need")!) } }
    /// Eve can't think until the user does something: says what, with one button for it. `ask` is done afterwards if it can be.
    private func blocked(_ s: Connect.State, _ ask: String) {
        needSignIn = false; let ai = AI.now, path = ai.program ?? ""
        switch s {
        case .missing: needAgent()
        case .old where ai == .codex:
            if let a = path.range(of: ".app/") { tell("Your ChatGPT needs a quick update.", stay: true, button: .init(name: "Open ChatGPT") { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: String(path[..<a.lowerBound]) + ".app"), configuration: .init()) }) } else { tell("Your Codex needs a quick update. Then ask me again.", stay: true) }
        case .old where path.contains(Connect.desktop): tell("Your Claude needs a quick update.", stay: true, button: .init(name: "Open Claude") { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) } })
        case .old: tell(Connect.words(.old), stay: true, button: .init(name: "Update") { self.updateAI(ask) })
        case .broken: tell(Connect.words(.broken), stay: true, button: ai == .claude ? getClaude : nil)
        default: tell(Connect.words(s), button: ask.isEmpty ? nil : .init(name: "Try again") { self.submit(ask) })
        }
    }
    private func updateAI(_ ask: String) {
        tell("Updating Claude. This takes a moment.", stay: true); let mine = ticket
        Connect.update { ok in
            guard self.ticket == mine else { return }        // the user has moved on
            guard ok else { self.tell("The update didn't work. Installing Claude again should fix it.", stay: true, button: self.getClaude); return }
            self.brain.forget(); self.clearNote(); if ask.isEmpty { self.say("Updated") } else { self.held = (ask, Date()) }; self.checkSignIn()
        }
    }
    /// Eve thinks with Claude Code, so without it there is only what needs no thinking.
    func needAgent() { tell("I need Claude or ChatGPT to think with. Either one works.", stay: true, button: getClaude) }
    /// Swaps the AI that does the thinking. It starts a new conversation.
    func use(_ a: AI) {
        guard a != AI.now else { if Connect.chosen == nil { AI.picked = a }; return }
        guard a.program != nil else { tell(a == .codex ? "Install the ChatGPT app first, then choose it again." : "Install Claude Code first, then choose it again.", stay: true); return }
        AI.picked = a; brain.forget(); needSignIn = false; say("Using \(a.name) now"); checkSignIn(); brain.warm()
    }
    /// Claude's own sign-in page opens in the browser. Eve never sees the password.
    func signIn() {
        guard let c = Brain.claude else { needSignIn = false; needAgent(); return }        // it was removed while the note was up
        if let p = login, p.isRunning { p.terminationHandler = nil; p.terminate() }
        signingIn = true; tell("Sign in on the page that just opened. I never see your password.", stay: true)
        let p = Process(); p.executableURL = URL(fileURLWithPath: c); p.arguments = AI.now == .codex ? ["login"] : ["auth", "login"]; p.environment = Connect.env(c); p.currentDirectoryURL = Brain.home
        login = p; p.standardInput = Pipe(); p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { _ in DispatchQueue.main.async { self.checkSignIn() } }
        do { try p.run(); DispatchQueue.main.asyncAfter(deadline: .now() + 600) { if p.isRunning { p.terminate() } } } catch { signingIn = false; tell("The sign-in page didn't open. Want to try once more?", stay: true) }
    }
    var off: () -> Void = {}, pickKeys: () -> Void = {}
    private var saidStop = Date.distantPast
    /// "Stop", out loud. It always shows that it was heard, and saying it again with nothing left to stop turns eve off.
    /// `clear`: the word itself was heard. Only that can turn eve off, never a word that merely sounds like it.
    func halted(clear: Bool = true) {
        let going = busy || tune != nil || question != nil || tools.back != nil || Date().timeIntervalSince(stoppedAt) < 4 && !last.isEmpty, again = clear && Date().timeIntervalSince(saidStop) < 15
        if clear { saidStop = Date() }; Log.add("stop heard")
        if going { stop(); say("Stopped"); return }
        stop(); if again { off() } else { say("Stopped") }
    }
    /// There is something to stop, or there was a moment ago: "stop" works as soon as it is half heard, and the rest of the word comes after.
    private var going: Bool { busy || tune != nil || question != nil || tools.back != nil || Date().timeIntervalSince(cutAt) < 4 }
    /// When something was last really stopped.
    private var cutAt = Date.distantPast
    enum Halt { case no, soft, clear }
    /// Whether what was heard means stop. `other` is how else it could be written down. Words that only sound like "stop" count while something is going on, and never otherwise: "top" may be what somebody wants to see.
    static func halt(_ s: String, _ other: String, busy: Bool, going: Bool, answering: Bool) -> Halt {
        if stops(s) || stops(other) { return stops(s) && s.range(of: #"\bstop\b"#, options: [.regularExpression, .caseInsensitive]) != nil ? .clear : .soft }
        if busy && cancels(s) { return .soft }
        return going && !answering && (nearly(s) || nearly(other) && s.split(separator: " ").count == 1) ? .soft : .no
    }
    static func stops(_ s: String) -> Bool {
        var w = s.lowercased().filter { $0.isLetter || $0.isWhitespace }.split(whereSeparator: \.isWhitespace); guard w.count < 9 else { return false }
        // "I said stop" and "can you make it stop" are what people say the second time.
        let filler: Set<Substring> = ["please", "ok", "okay", "no", "wait", "hey", "eve", "jarvis", "just", "oh", "actually", "um", "uh", "can", "could", "you", "i", "said", "told", "to", "make", "it", "that", "this", "now", "right", "all", "stop"]
        if w.contains("stop"), w.allSatisfy(filler.contains) { return true }
        // "Okay, please stop now" is as clear as "stop".
        while w.count > 1, ["please", "ok", "okay", "no", "wait", "hey", "eve", "jarvis", "just", "oh", "actually", "um", "uh", "can", "you", "stop"].contains(w[0]), w[0] != "stop" || w[1] == "stop" { w.removeFirst() }
        while w.count > 1, ["please", "now", "eve", "jarvis", "thanks"].contains(w.last!) { w.removeLast() }
        return ["stop", "cancel", "stop it", "stop that", "never mind", "nevermind", "forget it", "stop everything", "stop talking", "stop doing that", "stop doing this", "stop what youre doing"].contains(w.joined(separator: " "))
    }
    /// Said alone, "stop" is so short that it can be written down as another word. Only those that sound like it: see `halt` for when they count.
    static func nearly(_ s: String) -> Bool { let w = core(s); return w.count == 1 && ["top", "tops", "stopped", "stops", "stopping", "stock", "stomp", "stob", "stopp", "strop", "stoop"].contains(String(w[0])) }
    /// Asking eve herself to go, not something on the screen.
    static func leaves(_ s: String) -> Bool {
        s.lowercased().filter { $0.isLetter || $0 == " " }.range(of: #"^ *(?:(?:ok|okay|hey|please|eve|can you|you can|just) )*(?:stop listening(?: to me)?|go away|turn (?:yourself|eve) off|turn off eve|turn yourself off|eve turn off|(?:good)?bye eve)(?: (?:please|now|eve|thanks))* *$"#, options: .regularExpression) != nil
    }
    /// While something is going on, this can only mean that. Otherwise it may be about what is on the screen.
    static func cancels(_ s: String) -> Bool { ["cancel that", "cancel it", "cancel this"].contains(core(s).joined(separator: " ")) }
    /// "Open Minecraft" needs no thinking: if the name is exactly an app on this Mac, it opens at once.
    private static var known: [String: String] = [:]
    static func learnApps() { DispatchQueue.global().async { var k: [String: String] = [:]; for a in Tools.apps() { k[plain(a.name)] = a.name }; k = nicknamed(k); DispatchQueue.main.async { known = k } } }
    /// People say "Word", not "Microsoft Word".
    static func nicknamed(_ k: [String: String]) -> [String: String] {
        var o = k
        for n in k.values { var w = n.split(separator: " "); if w.count > 1, ["Microsoft", "Google", "Adobe", "Apple"].contains(String(w.removeFirst())) { let s = plain(w.joined()); if o[s] == nil { o[s] = n } } }
        for (s, n) in o { if let r = s.range(of: #"20\d\d$"#, options: .regularExpression) { let b = String(s[..<r.lowerBound]); if b.count > 2, o[b] == nil { o[b] = n } } }
        for (s, n) in [("vscode", "visualstudiocode"), ("zoom", "zoomus"), ("settings", "systemsettings"), ("systempreferences", "systemsettings"), ("chromebrowser", "googlechrome"), ("googlechromebrowser", "googlechrome"), ("teams", "microsoftteams"), ("roblocks", "roblox")] { if o[s] == nil, let a = k[n] { o[s] = a } }
        return o
    }
    static func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    static func appToOpen(_ s: String) -> String? { appToOpen(s, in: known) }
    /// The words without "hey Eve, can you" in front or "for me please" at the end.
    static func core(_ s: String) -> [String] {
        var w = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }.split(separator: " ").map { String($0) }
        while w.count > 1, let f = w.first, ["hey", "hi", "hello", "ok", "okay", "jarvis", "eve", "can", "could", "would", "will", "you", "please", "just", "um", "uh", "so"].contains(f) { w.removeFirst() }
        for p in [["i", "want", "you", "to"], ["i", "need", "you", "to"], ["i", "want", "to"], ["go", "ahead", "and"], ["lets"], ["let", "s"]] where w.count > p.count && w.starts(with: p) { w.removeFirst(p.count); break }
        while w.count > 1, let l = w.last, ["please", "me", "for", "now", "jarvis", "eve", "quick", "quickly", "thanks"].contains(l), !Direct.belongs(w.joined(separator: " ")) { w.removeLast() }
        return w
    }
    /// Apps whose names are also parts of websites, games and other apps.
    static let common: Set<String> = ["home", "settings", "messages", "photos", "music", "mail", "news", "games", "phone", "calendar", "notes", "shortcuts", "contacts", "maps", "books", "tv", "stocks", "weather", "reminders", "tips", "apps", "store", "calls"]
    static func appToOpen(_ s: String, in known: [String: String], desk: Bool = false) -> String? {
        var w = core(s)
        guard let p = [["open", "up"], ["start", "up"], ["load", "up"], ["pull", "up"], ["bring", "up"], ["switch", "to"], ["go", "to"], ["go", "on"], ["take", "me", "to"], ["show", "me"], ["open"], ["launch"], ["start"], ["fire", "up"], ["run"], ["get"]].first(where: { w.starts(with: $0) }) else { return nil }; w.removeFirst(p.count)
        if p == ["get"] { guard w.last == "open" || w.last == "up" else { return nil }; w.removeLast() }
        if w.count > 3, ["mac", "computer", "laptop"].contains(w.last!), w.dropLast().last == "my", w.dropLast(2).last == "on" { w.removeLast(3) }
        if w.first == "up" { w.removeFirst() }
        while let l = w.last, ["please", "me", "for", "now", "right", "jarvis", "eve", "app", "application", "up", "again", "quick", "quickly", "real", "really", "fast", "thanks"].contains(l) { w.removeLast() }
        if ["the", "my"].contains(w.first ?? "") { w.removeFirst() }
        if p == ["start"], w == ["music"] { return nil }        // they want to hear some
        // "Go to settings" inside a game or a website usually means the page there. On the desktop it can only be the app.
        if desk, ["settings", "messages", "photos", "music", "mail", "calendar", "notes", "shortcuts", "contacts", "maps", "reminders"].contains(w.joined()) { return known[w.joined()] }
        if ["go", "take", "show"].contains(p[0]), common.contains(w.joined()) { return nil }
        return w.isEmpty ? nil : known[w.joined()]
    }
    /// "Open a new Word document": the app, for apps where Command-N makes one straight away.
    static func fresh(_ s: String, in known: [String: String]) -> String? {
        var w = core(s); guard let v = w.first, ["open", "make", "create", "start", "new"].contains(v) else { return nil }; if v != "new" { w.removeFirst() }
        if v == "open", Set(w).isDisjoint(with: ["a", "an", "new", "blank", "empty", "fresh"]) { return nil }        // "the Word document" is one they already have
        while let f = w.first, ["up", "me", "a", "an", "the", "new", "blank", "empty", "fresh"].contains(f) { w.removeFirst() }
        if w.first == "microsoft" { w.removeFirst() }
        let k = ["word document": "word", "word doc": "word", "word file": "word", "word page": "word", "document in word": "word", "document on word": "word", "excel spreadsheet": "excel", "excel sheet": "excel", "excel file": "excel", "excel document": "excel", "excel workbook": "excel",
                 "powerpoint": v == "open" ? "" : "powerpoint", "powerpoint presentation": "powerpoint", "powerpoint file": "powerpoint", "power point presentation": "powerpoint"][w.joined(separator: " ")]
        return k.flatMap { known[$0] }
    }
    /// "Open Word and write a story": the app can open while Claude thinks about the rest.
    static func lead(_ s: String, in known: [String: String]) -> String? {
        guard !Direct.corrected(s), let r = s.range(of: #"(?:,? (?:and|then)\b|,|\.) "#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let h = String(s[..<r.lowerBound]); return appToOpen(h, in: known) ?? fresh(h, in: known)
    }
    static func lead(_ s: String) -> String? { lead(s, in: known) }
    /// "Clear that" takes away notes and arrows.
    static func clears(_ s: String) -> Bool { ["clear", "clear that", "clear it", "clear this", "clear the screen", "clear the note", "clear the notes", "clear the arrow", "clear the arrows", "hide that", "hide the note", "hide the arrow", "remove the arrow", "remove the note"].contains(s.lowercased().replacingOccurrences(of: "jarvis", with: "").replacingOccurrences(of: "hey eve", with: "").replacingOccurrences(of: "please", with: "").trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))) }
    /// Harmless requests that need no thinking. Only whole, exact sentences count; anything else goes to Claude.
    indirect enum Quick: Equatable {
        /// `open`: the words could go on, so the sentence gets its usual time to end.
        case act(String, [String: String], String, String, open: Bool = false), answer(String)
        var whole: Bool { if case .act(_, _, _, _, let o) = self { return !o }; if case .answer(let k) = self { return !k.hasPrefix("=") && !k.hasPrefix("timer") }; if case .several = self { return false }; return true }
        case app(String), fresh(String), site(String, String), scroll(String), back, several([Quick]) }
    private static let sites: [String: (String, String)] = [
        "youtube": ("YouTube", "https://www.youtube.com"), "google": ("Google", "https://www.google.com"), "gmail": ("Gmail", "https://mail.google.com"), "googlemaps": ("Google Maps", "https://www.google.com/maps"),
        "googledocs": ("Google Docs", "https://docs.google.com"), "googledrive": ("Google Drive", "https://drive.google.com"), "googletranslate": ("Google Translate", "https://translate.google.com"), "googleclassroom": ("Google Classroom", "https://classroom.google.com"),
        "tiktok": ("TikTok", "https://www.tiktok.com"), "instagram": ("Instagram", "https://www.instagram.com"), "facebook": ("Facebook", "https://www.facebook.com"), "twitter": ("X", "https://x.com"), "reddit": ("Reddit", "https://www.reddit.com"),
        "pinterest": ("Pinterest", "https://www.pinterest.com"), "twitch": ("Twitch", "https://www.twitch.tv"), "netflix": ("Netflix", "https://www.netflix.com"), "wikipedia": ("Wikipedia", "https://www.wikipedia.org"), "amazon": ("Amazon", "https://www.amazon.com"),
        "github": ("GitHub", "https://github.com"), "linkedin": ("LinkedIn", "https://www.linkedin.com"), "youtubestudio": ("YouTube Studio", "https://studio.youtube.com"), "youtubemusic": ("YouTube Music", "https://music.youtube.com"),
        "chatgpt": ("ChatGPT", "https://chatgpt.com"), "claude": ("Claude", "https://claude.ai"), "grok": ("Grok", "https://grok.com"), "googlesheets": ("Google Sheets", "https://sheets.google.com"), "googleslides": ("Google Slides", "https://slides.google.com"),
        "googlecalendar": ("Google Calendar", "https://calendar.google.com"), "googlephotos": ("Google Photos", "https://photos.google.com"), "chesscom": ("Chess.com", "https://www.chess.com"), "lichess": ("Lichess", "https://lichess.org"), "notion": ("Notion", "https://www.notion.so"), "figma": ("Figma", "https://www.figma.com")]
    static func quick(_ s: String) -> Quick? { quick(s, in: known, front: Screen.frontApp?.bundleIdentifier ?? "") }
    static func quick(_ s: String, in known: [String: String], front: String) -> Quick? {
        if Direct.corrected(s) { return nil }
        if let q = simple(s, in: known, front: front) { return q }; guard !known.isEmpty else { return nil }
        if let q = Direct.several(s, one: { simple($0, in: known, front: front) }) { return q }
        // A command of the app in front, said by its own name. If it has gone or is greyed out by now, Claude takes over.
        if let e = MenuBook.shared.find(s, front: front) { return .act("menu", ["label": (e.path + [e.title]).joined(separator: " > "), "what": "Choose \(e.title)"], e.title.replacingOccurrences(of: "…", with: ""), "chose \(e.title) from the menu", open: true) }
        // A page they have been to, if they turned that on. In a game or an app, the words mean something there.
        guard Safety.isBrowser(front) || ["", "com.apple.finder", "local.eve.app"].contains(front), let u = Been.shared.page(s) else { return nil }
        return .act("open_place", ["url": u], "Opening the page", "opened the page they meant", open: true)
    }
    private static func simple(_ s: String, in known: [String: String], front: String) -> Quick? {
        if let a = appToOpen(s, in: known, desk: Places.desk.contains(front)) { return .app(a) }
        if let a = fresh(s, in: known) { return .fresh(a) }
        if let d = Direct.read(s, known: known, front: front) { return d }
        if !known.isEmpty, let p = Places.find(s, front: front, steam: known["steam"] != nil) { return .act("open_place", ["url": p.url], "Opening \(p.name)", "opened \(p.name)", open: true) }
        var w = core(s); let j = w.joined(separator: " ")
        for d in ["down", "up"] where ["scroll \(d)", "scroll \(d) a bit", "scroll \(d) a little", "scroll \(d) more", "scroll \(d) a lot", "page \(d)"].contains(j) { return .scroll(d) }
        if ["go back", "go back a page", "go back one page", "go to the previous page", "previous page", "back a page"].contains(j) { return Safety.browsers.contains(front) ? .back : nil }
        // An installed app of the same name comes first, so this waits until the apps are known.
        guard !known.isEmpty else { return nil }
        guard let p = [["go", "to"], ["go", "on"], ["take", "me", "to"], ["pull", "up"], ["open", "up"], ["bring", "up"], ["open"], ["visit"], ["launch"]].first(where: { w.starts(with: $0) }) else { return nil }; w.removeFirst(p.count)
        if w.first == "the" { w.removeFirst() }; if let l = w.last, ["website", "site"].contains(l) { w.removeLast() }
        return sites[w.joined()].map { .site($0.0, $0.1) }
    }
    /// A request that may be kept for next time, and the job last done from memory.
    private var learning: String?, repeated: (job: Memory.Job, at: Date)?, replaying = false, replayNo = 0
    /// Every way out of a repeat goes through here.
    private func endReplay() { guard replaying else { return }; replaying = false; replayNo += 1; busy = false; tools.screen.live.pace(false); brain.settle() }
    private func partly() -> String { tools.replayed.isEmpty ? "" : "[Already done for that, so don't repeat it: \(tools.replayed.suffix(12).joined(separator: " "))]\n" }
    /// Does a job again from memory. If anything is different this time, Claude carries on from there.
    private func again(_ j: Memory.Job, _ asked: String) {
        tools.begin(); fast = 0; replaying = true; replayNo += 1; tools.replayed = []; brain.hush(); busy = true; step = "Working"; startPulse(); tools.screen.live.pace(true)
        let mine = tools.epoch, no = replayNo, started = Date(), words = sent; repeated = (j, started); Log.add("from memory")
        Task { @MainActor in
            let r = await Tools.$mine.withValue(mine) { await self.tools.replay(j, asked) }
            guard self.replaying, self.replayNo == no else { return }
            let ours = self.tools.epoch == mine; self.endReplay(); guard ours else { self.say("Stopped"); return }
            #if TESTING
            log(String(format: "replay %.2f s ", Date().timeIntervalSince(started)) + "\(r)")
            #endif
            if r.ok {
                Memory.shared.worked(j); self.repeated = (j, Date()); Log.add("memory done", Date().timeIntervalSince(started))
                self.brain.news = String((self.brain.news + "[A moment ago the user said \"\(asked)\" and eve did it: \(self.tools.replayed.joined(separator: " "))]\n").suffix(900)); self.say("Done"); return
            }
            Memory.shared.missed(j); Log.add("memory handed over", Date().timeIntervalSince(started))
            self.brain.send(words + (self.tools.replayed.isEmpty ? "" : "\n" + self.partly() + "[Look at the screen now. If the request is already done, just say ok. Otherwise finish it.]"))
        }
    }
    /// Does a job the user has shown. What can't be found goes to Claude, with the steps that are left.
    private func follow(_ j: Taught.Job, from n: Int, _ asked: String) {
        tools.begin(); fast = 0; repeated = nil; replaying = true; replayNo += 1; if n == 0 { tools.replayed = [] }; brain.hush(); busy = true; step = "Working"; startPulse(); tools.screen.live.pace(true)
        let mine = tools.epoch, no = replayNo, started = Date(), words = sent; Log.add("from teaching")
        Task { @MainActor in
            let r = await Tools.$mine.withValue(mine) { await self.tools.follow(j, from: n) }
            guard self.replaying, self.replayNo == no else { return }
            let ours = self.tools.epoch == mine; self.endReplay(); guard ours else { self.say("Stopped"); return }
            #if TESTING
            log("followed: \(r)")
            #endif
            Log.add("teaching done", Date().timeIntervalSince(started))
            switch r {
            case .done: self.brain.news = String((self.brain.news + "[A moment ago the user said \"\(asked)\" and eve did it: \(self.tools.replayed.joined(separator: " "))]\n").suffix(900)); self.say("Done")
            case .yours(let i): self.teach.pause(j, at: i, asked)
            case .no: self.tell("OK, I stopped there.")
            case .off: break        // the permission note is up
            case .lost(let i, let why):
                Log.add("teaching handed over"); if self.needSignIn || Net.offline { self.tell("Something looks different, so I stopped."); return }
                // The job's name may sound like an order to send or delete. It isn't one, so those are still asked about.
                if Intent(asked).clear { self.tools.request = asked + "\nask me first" }
                self.brain.send(words + "\n" + self.partly() + Taught.told(j, from: i, why: why))
            }
        }
    }
    /// Claude finished: if the job was plain and harmless, its steps are kept for next time.
    private func learn() {
        guard let ask = learning, !retried, !brain.retried, carried != ticket, brain.missed == nil, !brain.refused, !brain.stumbled else { return }
        learning = nil; let trail = tools.trail, mine = tools.epoch
        guard let steps = trail.steps(for: ask) else {
            #if TESTING
            log("not kept: \(trail.spoiled ?? "shape") \(trail.deeds.map(\.step.kind))")
            #endif
            return
        }
        Task.detached { [tools] in
            let l = tools.screen.scan(1.2), app = steps.last { !$0.app.isEmpty }?.app
            guard tools.epoch == mine, l.problem == nil, l.bundle == app else { return }
            let end = Tools.signs(l, .shared).subtracting(trail.before); guard !end.isEmpty else { return }
            Memory.shared.keep(ask, steps, end: Array(end.sorted().prefix(60))); Log.add("learned")
            #if TESTING
            log("kept \(steps.count) steps, \(end.count) signs")
            #endif
        }
    }
    private var fast = 0, fastEpoch = -1
    /// How many of those are a song being looked for, so that the next song can take its place.
    private var tunes = 0
    private var onlyMusic: Bool { fast > 0 && tunes == fast && fastEpoch == tools.epoch && !brain.taken }
    private func now(_ q: Quick, _ asked: String) {
        #if TESTING
        log("fast: \(q)")
        #endif
        if case .answer(let k) = q { let a = Direct.answer(k); brain.news = String((brain.news + "[A moment ago the user asked \"\(asked)\" and eve answered \"\(a)\"]\n").suffix(900)); Log.add("fast done", 0); tell(a, answer: true); return }
        // "Open Steam", "open Chrome": the second must not cancel the first.
        // A second song does take the place of the first. Otherwise that one would still start, seconds later, over the one they want.
        let ends = Model.replaces(q); if ends { tune?.off = true; tune = nil; if onlyMusic { Log.add("music replaced") } }
        if fast == 0 || ends && onlyMusic || tools.stopped || tools.epoch != fastEpoch || Back.of(tools.epoch) !== tools.back { tools.begin(); fast = 0; tunes = 0; fastEpoch = tools.epoch }
        fast += 1; if Model.song(q) { tunes += 1 }; busy = true; startPulse(); let mine = tools.epoch, started = Date(), words = sent
        if case .several(let all) = q {
            let jobs = all.map(plan); step = jobs[0].step
            Task { @MainActor in
                var done: [String] = [], bad = false, why = ""
                for j in jobs {
                    guard self.tools.epoch == mine, !self.tools.stopped else { return }
                    self.step = j.step
                    let r = await Tools.$mine.withValue(mine) { await Tools.$instant.withValue(true) { await self.tools.run(j.tool, j.args) } }
                    if r["isError"] as? Bool == true { bad = true; if j.tool == "music" { why = Model.tried(j.args, ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "") }; break }; done.append(j.did)
                }
                guard self.tools.epoch == mine, !self.tools.stopped else { return }
                self.fast -= 1; if self.fast == 0 { self.busy = false }; Log.add(bad ? "fast failed" : "fast done", Date().timeIntervalSince(started))
                let so = done.joined(separator: ", then ")
                if bad { self.brain.send(words + (so.isEmpty ? "" : "\n[Already done for that, so don't repeat it: \(so).]") + why) }
                else { self.brain.news = String((self.brain.news + "[A moment ago the user said \"\(asked)\" and eve \(so).]\n").suffix(900)) }
            }
            return
        }
        let j = plan(q), tool = j.tool, args = j.args, did = j.did; step = j.step
        run(q, tool, args, did, asked, words, mine, started)
    }
    func plan(_ q: Quick) -> (tool: String, args: [String: Any], step: String, did: String) {
        let tool: String, args: [String: Any], did: String, step: String
        switch q {
        case .app(let a): tool = "open_app"; args = ["name": a, "look": false]; step = "Opening \(a)"; did = "opened \(a)"
        case .answer, .several: return ("", [:], "", "")
        case .act(let t, let a, let s, let d, _): tool = t; args = t == "music" ? a : a.mapValues { (v: String) -> Any in if v == "no" { return false }; if v == "yes" { return true }; return Double(v) ?? v }; step = s; did = d
        case .fresh(let a): tool = "new_document"; args = ["name": a]; step = "Opening \(a)"; did = "opened a new document in \(a)"
        case .site(let n, let u): tool = "open_url"; args = ["url": u, "look": false]; step = "Opening \(n)"; did = "opened \(n) in the browser"
        case .scroll(let d):
            // Where the mouse already is, if that is over the window in use. Otherwise the middle of the window.
            let area = NotePanel.workArea(home()), at = NSEvent.mouseLocation, p = area.contains(at) ? at : CGPoint(x: area.midX, y: area.midY), o = tools.screen.origin, k = tools.screen.scale
            tool = "scroll"; args = ["x": (p.x - o.x) / k, "y": ((NSScreen.screens.first?.frame.maxY ?? 0) - p.y - o.y) / k, "direction": d, "amount": 8]; step = "Scrolling"; did = "scrolled \(d)"
        case .back: tool = "press_key"; args = ["keys": "cmd+["]; step = "Going back"; did = "went back a page"
        }
        return (tool, args, step, did)
    }
    private func run(_ q: Quick, _ tool: String, _ args: [String: Any], _ did: String, _ asked: String, _ words: String, _ mine: Int, _ started: Date) {
        // Claude hears about it even if the next request comes before this one has finished.
        let line = "[A moment ago the user said \"\(asked)\" and eve \(did).]\n", song = Model.song(q); brain.news = String((brain.news + line).suffix(900))
        Task { @MainActor in
            // Command-[ means something else in a text box, and leaving the page could lose what was typed.
            let typing = q == .back ? await Task.detached { AX.focused().map { Safety.textual.contains(AX.str($0, kAXRoleAttribute)) } ?? false }.value : false
            let r = typing ? ["isError": true] : await Tools.$mine.withValue(mine) { await Tools.$instant.withValue(true) { await self.tools.run(tool, args) } }
            guard self.tools.epoch == mine else { if song { self.brain.news = self.brain.news.replacingOccurrences(of: line, with: "") }; return }        // another song came first
            let bad = r["isError"] as? Bool == true; self.fast -= 1; if song { self.tunes -= 1 }; if self.fast == 0 { self.busy = false }; Log.add(bad ? "fast failed" : "fast done", Date().timeIntervalSince(started))
            let why = ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
            if let b = self.tools.back { if self.handsOver(b) { self.brain.news = self.brain.news.replacingOccurrences(of: line, with: ""); return }; if !bad { self.tell(did.prefix(1).uppercased() + did.dropFirst().replacingOccurrences(of: " in the browser", with: "") + " in the background."); return } }
            if tool == "snap" || tool == "music", !bad { self.tell(why) }
            guard bad, !why.contains("said no"), !why.contains("pressed Stop") else { return }; self.brain.news = self.brain.news.replacingOccurrences(of: line, with: "")
            if tool != "open_app", tool != "open_url", !["new_document", "volume", "glow", "snap", "quit_app", "open_place", "appearance", "music"].contains(tool), !Screen.trusted { return }        // the permission note is up, and repeats this once it is on
            if tool == "music", self.barred(why) { return }
            self.brain.send(tool == "music" ? words + Model.tried(args, why) : words)
        }
    }
    /// What stands in the way of the music and no AI can change: the user hears it instead.
    private func barred(_ why: String) -> Bool {
        // The Mac was told not to let eve near the music app.
        if let app = Songs.locked(why) { tell("I'm not allowed to use \(app) yet. Turn it on for eve in System Settings.", stay: true, button: .init(name: "Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }); return true }
        if AI.now.program == nil { tell(why.components(separatedBy: ". ").first.map { $0.hasSuffix(".") ? $0 : $0 + "." } ?? why, stay: true); return true }
        return false
    }
    /// Where what was learned is kept.
    static var learned: [URL] {
        #if TESTING
        return [URL(fileURLWithPath: ProcessInfo.processInfo.environment["JARVIS_MEMORY"] ?? NSTemporaryDirectory() + "eve-memory-\(getpid()).json"), URL(fileURLWithPath: NSTemporaryDirectory() + "eve-taught-\(getpid()).json")]
        #else
        return [Brain.home.appendingPathComponent("memory.json"), Brain.home.appendingPathComponent("taught.json"), Misheard.file]
        #endif
    }
    /// It is only gone if the files are: one that couldn't be deleted would be read again next time.
    static func wiped(_ f: [URL]) -> String { var st = stat(); return f.flatMap { [$0, Saved.spare($0), Saved.damaged($0)] }.contains { lstat($0.path, &st) == 0 } ? "I couldn't delete everything I'd learned. Try again." : "Cleared what I'd learned." }
    func warm() { Model.learnApps(); MenuBook.shared.refresh(); Been.shared.refresh(); warmBrain() }
    /// Starts Claude as soon as the user begins to talk or type, so it is ready when they finish.
    private func warmBrain() { if !needSignIn, !locked { brain.warm() } }
    // MARK: Music while Claude is busy
    /// A song on its way beside Claude's own job. `off`: something newer, or Stop, has ended it.
    private final class Tune: @unchecked Sendable {
        let words: String; private let lock = NSLock(); private var _off = false; init(_ w: String) { words = w }
        var off: Bool { get { lock.withLock { _off } } set { lock.withLock { _off = newValue } } }
    }
    private var tune: Tune?
    /// Claude's job is just the last request. Otherwise something else hangs on it, and a new song may not end it.
    private var onItsOwn = true
    /// What to tell Claude about a try that has already failed, so that it carries on from there. Set just before `submit`.
    private var tried = ""
    #if TESTING
    static var finder: ((SongWant) -> String?)?
    #endif
    private func look(_ w: SongWant) async -> String? {
        #if TESTING
        if let f = Model.finder { return f(w) }
        #endif
        return await tools.song(w)
    }
    /// Asks the music app directly. Claude's own job goes on, unless that was to play something else.
    private func beside(_ a: [String: String], _ t: String, other: String, spoken: Bool) {
        let me = Tune(t), began = Date(), was = stoppedAt, args: [String: Any] = a.merging(["beside": "yes"]) { $1 }
        if Model.replaces(a) {
            tune?.off = true; tune = nil
            if brain.taken, onItsOwn, Model.sings(last) || t.hasPrefix(last + " ") {        // or Claude would start the old one over it
                Log.add("music replaced"); brain.stop(); learning = nil; last = ""; tools.request = ""; settled = ""; half = false; ticket += 1
            }
        }
        if !["pause", "stop", "what"].contains(a["op"] ?? "play") { tune = me }        // whatever starts sound can be stopped
        Task { @MainActor in
            defer { if self.tune === me { self.tune = nil } }
            func over() -> Bool { me.off || self.stoppedAt != was || self.locked }
            let r = await Task.detached { () -> (said: String?, why: String, want: SongWant?) in
                do { return (try Songs.run(args, stop: { me.off }), "", nil) } catch { let w = Songs.want; Songs.want = nil; return (nil, error.localizedDescription, w) }
            }.value
            guard !over() else { return }
            if let s = r.said { Log.add("music beside", Date().timeIntervalSince(began)); self.told(t, s); self.tell(s); return }
            if self.barred(r.why) { return }
            guard let w = r.want else { self.handOn(t, other, spoken, Model.tried(args, r.why)); return }
            // It has to be pressed in the app, and that takes the screen. An answer Claude is just giving is nearly over, so that comes first.
            let end = Date().addingTimeInterval(1.5)
            while self.brain.taken, self.tools.stopped || !self.brain.acted, Date() < end, !over() { try? await Task.sleep(nanoseconds: 15_000_000) }
            guard !over() else { return }
            guard !self.busy, !self.brain.taken, self.question == nil, self.tools.back == nil else {
                self.handOn(t, other, spoken, "\n[It isn't in their own songs. One music step with the song and singer finds it and plays it.]"); return
            }
            Log.add("music after the ai", Date().timeIntervalSince(began)); self.find(w, args, t, other, spoken, r.why)
        }
    }
    /// The rest of a song request once the screen is free: nothing is looked up again.
    private func find(_ w: SongWant, _ a: [String: Any], _ t: String, _ other: String, _ spoken: Bool, _ why: String) {
        tools.begin(); fast = 1; tunes = 1; fastEpoch = tools.epoch; ticket += 1; retried = false; last = t; busy = true; step = "Starting your music"; startPulse()
        (tools.request, settled) = asks.hear(t, working: false, joined: false, answering: false, more: false, fresh: true)
        let mine = tools.epoch, seen = note
        #if !TESTING
        if w.app == "Music", let u = URL(string: w.url) { NSWorkspace.shared.open(u) }        // the others are opened by `song`
        #endif
        Task { @MainActor in
            let s = await Tools.$mine.withValue(mine) { await Tools.$instant.withValue(true) { await self.look(w) } }
            guard self.tools.epoch == mine else { return }
            self.fast -= 1; self.tunes -= 1; if self.fast == 0 { self.busy = false }
            guard let s else { self.handOn(t, other, spoken, Model.tried(a, why)); return }
            // Claude's answer stays up to be read.
            self.told(t, s); if seen != nil, self.note == seen { self.say(s) } else { self.tell(s) }
        }
    }
    private func told(_ t: String, _ s: String) { brain.news = String((brain.news + "[A moment ago the user said \"\(t)\" and eve did it: \(s)]\n").suffix(900)) }
    private func handOn(_ t: String, _ other: String, _ spoken: Bool, _ hint: String) { tried = hint; submit(t, other: other, spoken: spoken); tried = "" }
    /// The music request in these words, by either listener.
    static func music(_ s: String, _ other: String = "") -> [String: String]? { if case .act("music", let a, _, _, _)? = quick(s) ?? Songs.second(other, first: s) { return a }; return nil }
    /// Whether it puts an end to a song that is still on its way. "Next song" doesn't: the two add up.
    static func replaces(_ a: [String: String]) -> Bool { ["play", "shuffle", "pause", "stop"].contains(a["op"] ?? "play") }
    static func replaces(_ q: Quick) -> Bool { if case .act("music", let a, _, _, _) = q { return replaces(a) }; return false }
    static func song(_ q: Quick) -> Bool { if case .act("music", let a, _, _, _) = q { return replaces(a) && a["text"] != nil }; return false }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static let places = #"\b(?:you ?tube|videos?|movies?|games?|roblox|tik ?tok|netflix|twitch|websites?|pages?|tabs?|browser|chrome|safari|firefox)\b"#
    /// The user broke in with music: a request of its own, not the end of the sentence before. "Open YouTube" and then "play Hello" is one request, and means there.
    static func apart(_ s: String, _ other: String, after last: String) -> Bool {
        guard let a = music(s, other) else { return false }; if last.isEmpty { return true }
        return !Voice.unfinished(last) && (a["text"] == nil || a["name"] != nil || !has(places, last))
    }
    /// All that was asked for is to play some music.
    static func sings(_ s: String) -> Bool {
        let t = Direct.trim(s); guard !has(places, t), !has(#"\b(?:then|and(?! (?:the|his|her|their|a|friends)\b))\b"#, t) else { return false }
        return music(t) != nil || has(#"^(?:play|put on|throw on|start playing|listen to|shuffle|queue|blast|(?:i want to|i wanna|let me) (?:hear|listen to))\b"#, t) && has(#"\b(?:songs?|music|tracks?|tunes?|albums?|playlists?|spotify|sound ?cloud|by \w+)\b"#, t)
    }
    /// Music that has nothing to do with the screen, so Claude needn't be shown it first.
    static func unseen(_ s: String, front: String) -> Bool {
        sings(s) && !Songs.players.values.contains(front) && (!Safety.isBrowser(front) || has(#"\b(?:spotify|apple music|sound ?cloud)\b"#, s))
            && !has(#"\b(?:this|that|these|those|it|here|one|ones|first|second|third|last|next|top|same|screen|page|button|link)\b"#, s)
    }
    /// What Claude hears about a try at music that failed.
    static func tried(_ a: [String: Any], _ why: String) -> String {
        "\n[eve tried this directly first: \(why)" + (a["text"] != nil && a["to"] == nil ? " Pressing play there didn't surely work either. Start from the screen, and don't give a music step for this song again. If it is already playing, just say ok." : "") + "]"
    }

    func submit(_ s: String, other: String = "", spoken: Bool = false) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, !locked else { return }
        if !teach.watching, let two = Timers.split(t) { let s = Timers.shared.act(two.key); submit(two.rest, spoken: spoken); tools.receipt = s; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if self.note == nil { self.tell(s) } }; return }
        if touring { MainActor.assumeIsolated { Tour.shared.leave() } }; setup.stepAside(); if teach.take(t, spoken: spoken) { brain.drop(); text = ""; quiet(); return }
        if Model.stops(t) || busy && Model.cancels(t) { let on = busy || tune != nil || question != nil || tools.back != nil; stop(); text = ""; quiet(); if !on { say("Nothing to stop") }; return }
        if Model.clears(t) { brain.drop(); clearNote(); clearMarks(); text = ""; quiet(); return }
        if Memory.wipes(t) { brain.drop(); Memory.shared.wipe(); Misheard.book.wipe(); ear.forget(); repeated = nil; text = ""; quiet(); tell(Model.wiped(Model.learned)); return }
        // Told it was wrong: that job is never repeated that way again.
        if let r = repeated, Date().timeIntervalSince(r.at) < 90, Memory.complains(t) { Memory.shared.forget(r.job); repeated = nil }
        if aside(t) { text = ""; quiet(); return }        // a job in the background goes on
        // Music needs nothing from the screen. It doesn't wait for the AI to finish talking, and the AI's own job goes on.
        if brain.taken, !leading, !replaying, tried.isEmpty, question == nil, tools.back == nil, let a = Model.music(t, !last.isEmpty && t.hasPrefix(last + " ") ? "" : other) {        // joined to the words before, only the whole counts
            Log.add(spoken ? "asked by voice" : "asked by typing"); text = ""; if !spoken { quiet() }; beside(a, t, other: other, spoken: spoken); return
        }
        let failed = tried; tried = ""; brain.unseen = false
        let led = leading; leading = false
        // Said while a job was being repeated: Claude takes both from here.
        let wasBusy = busy, cut = replaying, sofar = cut ? partly() : ""; if cut { tools.halt(); endReplay() }
        var quick: Quick? = brain.taken || led || cut || !failed.isEmpty ? nil : Back.words(t).map(Back.quick) ?? Model.quick(t), more = wasBusy && !last.isEmpty && t.hasPrefix(last + " ")
        if quick == nil, failed.isEmpty, !brain.taken, !led, !cut, Back.words(t) == nil { quick = Songs.second(other, first: t) }
        // Said on top of something still being done, or still waiting its turn: neither may be lost.
        let working = (brain.taken || cut) && !last.isEmpty && !more, waiting = led && !more || working && (tools.stopped || !brain.handed), before = cut ? sent + "\n" + sofar : waiting ? sent + "\n" : ""
        let changed = ["no", "don", "not", "stop", "wait", "cancel", "instead", "actually", "never"].contains(Model.core(t).first ?? "")
        // The safety rules read this: only what the user said, with the earlier requests this one belongs to. Stop empties it.
        let gap = Date().timeIntervalSince(spokeAt), side = Back.choose(t, was: tools.back, going: working, follows: gap < 600 && Model.followsOn(t, answering: askedBack)); tools.back = side.back
        onItsOwn = !working && !waiting && !more && !(half && gap < 20)
        let joined = !side.note.isEmpty || (half && gap < 20) || (working && !changed) || Model.followsOn(t, answering: askedBack)
        (tools.request, settled) = asks.hear(side.words, working: working || (half && gap < 20), joined: joined, answering: askedBack && Model.followsOn(t, answering: true), more: more, fresh: tools.request.isEmpty)
        half = false; askedBack = false; spokeAt = Date(); ticket += 1; retried = false; bySpeech = spoken; hint = nil; typedAsk = spoken ? nil : t
        Model.forget(); text = ""; watch?.invalidate(); clearNote(); last = t; clearMarks(); decide(false); refocus(); if !spoken { quiet(); ear.forget() }
        Log.add(spoken ? "asked by voice" : "asked by typing"); Pulse.start()
        sent = before + (spoken ? Brain.spoken(t, other, all: voice.versions) : t) + (doubtful ? Meant.doubt : "") + (working && !waiting ? "\n[Said while you were still working on the request before. If this adds to it, finish both.]" : "")
        sent += failed + side.note; learning = nil
        if let j = teach.wants(Back.words(t) ?? t, other) { if tools.back == nil, !brain.taken, !led, !cut { brain.drop(); follow(j.job, from: j.next, t); return }; sent += "\n" + Taught.told(j.job, from: j.next); if Intent(t).clear { tools.request += "\nask me first" } }
        if !working, !brain.taken, !led, !cut, failed.isEmpty, let r = Meant.reply(t, recent: gap < 30 || Date().timeIntervalSince(openedAt) < 20) { brain.drop(); Log.add("fast done", 0); tell(r, answer: true); return }
        if let quick { brain.drop(); now(quick, t); return }
        let single = !working && !joined && !led && !cut && !brain.taken && !(brain.busy && tools.stopped) && !needSignIn && Screen.trusted && tools.back == nil
        if single, let j = Memory.shared.recall(t, front: Memory.front) { brain.drop(); again(j, t); return }
        // Kept only if these words were the whole request.
        if single, Memory.fits(t) { learning = t }
        if needSignIn { brain.drop(); held = (alone, Date()); askSignIn(alone); if !signingIn { checkSignIn() }; return }
        if Net.offline { Log.add("offline"); if brain.taken { brain.stop() }; tell(Why.offline.text); return }
        if busy { step = "Got it" }
        // Only that it happened, never the words.
        if ["play", "music", "song", "spotify", "soundcloud"].contains(where: { t.lowercased().contains($0) }) { if brain.taken { Log.add("music went to the busy ai") } else { Log.add("music went to the ai") } } else if spoken { Log.add("no music word in it") }
        brain.unseen = single && failed.isEmpty && Model.unseen(t, front: Screen.frontApp?.bundleIdentifier ?? "")
        guard !brain.taken, tools.back == nil, let a = Model.lead(t) else { if !brain.adopt(t, spoken ? Brain.others(t, other, all: voice.versions) : []) { brain.send(sent) } else { brain.unseen = false; Log.add("head start used") }; return }
        // The app starts opening now. If it is quick, Claude gets to see it straight away.
        let mine = ticket, words = sent + "\n[\(a) is already being opened. Do the rest, starting with open_app \(a), which waits until it is ready.]"
        brain.drop(); leading = true; busy = true; step = "Opening \(a)"; startPulse(); Log.add("opened early")
        Tools.launch(a) { b in
            let end = Date().addingTimeInterval(0.6)
            func go() {
                guard self.ticket == mine else { return }
                if let b, Date() < end, Screen.frontApp?.bundleIdentifier != b { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: go) } else { self.leading = false; self.brain.send(words) }
            }
            go()
        }
    }
    /// An app is opening and the rest of the request hasn't gone to Claude yet.
    private var leading = false
    /// Nothing can be done or shown behind the lock screen.
    private(set) var locked = false; private var cutOff = false
    func lock(_ on: Bool) {
        if on, !locked { cutOff = busy && !last.isEmpty; stop(); clearNote(); voice.stop() }
        locked = on; if !on, cutOff { cutOff = false; tell("Your Mac locked, so I stopped.") }
    }
    var login: Process?
    /// Closes a note and gives up on whatever it was waiting for.
    func dismiss() { Model.forget(); watch?.invalidate(); clearNote() }
    func stop() {
        if busy || tune != nil || question != nil || tools.back != nil { cutAt = Date() }
        teach.halt(); tune?.off = true; tune = nil; ear.hush(); overheard.clear()
        if let r = repeated, replaying || Date().timeIntervalSince(r.at) < 5 { Memory.shared.forget(r.job); repeated = nil }; if replaying { tools.halt(); endReplay(); Log.add("stop"); step = "Stopping"; say("Stopped") }; learning = nil
        tools.back = nil; leading = false; Model.forget(); last = ""; held = nil; tools.request = ""; settled = ""; half = false; askedBack = false; ticket += 1; stoppedAt = Date(); if watch?.isValid == true { watch?.invalidate(); clearNote() }
        decide(false); clearMarks(); if busy { Log.add("stop"); step = "Stopping"; say("Stopped") }; clearNote()
        let ours = busy && !brain.taken; if ours { tools.halt() }; brain.stop(); if ours { busy = false }
    }
    /// The question vanishes at once, so it can't sit on top of the button Eve is about to press.
    var leaveNow = false
    func decide(_ y: Bool) { if question != nil { leaveNow = note == nil }; question = nil; keyed = false; changed(); answer?.resume(returning: y); answer = nil; if y { refocus() }; Pulse.beat() }
    func fresh() { stop(); brain.forget(); busy = false; clearNote(); text = "" }
}

/// Takes the keyboard only while the user is typing in it. Clicking the bar gives it back.
final class Panel: NSPanel {
    var typing = true
    override var canBecomeKey: Bool { typing }
    var isField: (NSPoint) -> Bool = { _ in true }
    var menuNow: () -> NSMenu? = { nil }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .leftMouseDown, !typing, isField(e.locationInWindow) { typing = true; makeKey() }
        // Only with no pet to click. Anywhere on the bar: the words have a copy-and-paste menu of their own, which hid eve's.
        if e.type == .rightMouseDown || (e.type == .leftMouseDown && e.modifierFlags.contains(.control)), let v = contentView, let x = menuNow() { return NSMenu.popUpContextMenu(x, with: e, for: v) }
        super.sendEvent(e)
    }
}

@main final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        #if TESTING
        if let p = ProcessInfo.processInfo.environment["JARVIS_PET"] { MainActor.assumeIsolated { PetTests.picture(p) }; return }
        if CommandLine.arguments.contains("--test") { Log.url = FileManager.default.temporaryDirectory.appendingPathComponent("eve-test.log"); Tests.run(); return }
        if let f = ProcessInfo.processInfo.environment["JARVIS_LABELS"] { if f == "apps" { Labels.opens(); return }; Labels.run(f); return }
        #endif
        // Older versions could leave a small listener behind. It is never started again, and what is left of it is taken away.
        let old = "local.eve.ears"
        try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/LaunchAgents/" + old + ".plist")
        if CommandLine.arguments.contains("--ears") { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = ["bootout", "gui/\(getuid())/" + old]; try? p.run(); p.waitUntilExit(); return }
        if CommandLine.arguments.contains("--sees") { print(CGPreflightScreenCaptureAccess() ? "sees" : "blind"); return }        // see Permissions.sees
        if CommandLine.arguments.contains("--hello") { print("eve \(Update.number)"); return }        // a new build shows that it starts
        let a = NSApplication.shared, d = AppDelegate(); a.delegate = d; a.setActivationPolicy(.accessory); withExtendedLifetime(d) { a.run() }
    }
    private(set) var pet: PetHost!
    let m = Model(); var panel: Panel!, notes: NotePanel!, ring: NSPanel!, overlay: Overlay!, lastEsc = Date.distantPast, monitors: [Any] = [], hotKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ n: Notification) {
        let v = ClickHost(rootView: Bar(m: m) { [weak self] in self?.hide() }); v.sizingOptions = [.intrinsicContentSize]
        panel = Panel(contentRect: .init(x: 0, y: 0, width: 440, height: 64), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .statusBar; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; panel.isMovableByWindowBackground = true; panel.contentView = v; panel.menuNow = { [weak self] in self.flatMap { d in MainActor.assumeIsolated { EveMenu.onBar ? EveMenu.make(d.m) : nil } } }
        v.postsFrameChangedNotifications = true
        ring = NSPanel(contentRect: .init(x: 0, y: 0, width: 64, height: 64), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        ring.isOpaque = false; ring.backgroundColor = .clear; ring.level = .statusBar; ring.ignoresMouseEvents = true; ring.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        ring.hasShadow = false; ring.contentView = NSHostingView(rootView: Pointer())
        overlay = Overlay()
        pet = PetHost(m); m.petTurned = { [weak self] in guard let s = self else { return }; s.pet.show(s.wanted) }
        m.off = { [weak self] in self?.hide() }; m.clearMarks = { [weak self] in self?.overlay.unmark() }
        m.tools.mark = { p, n in let mine = Tools.mine; DispatchQueue.main.async { if !self.m.tools.stopped, mine == nil || mine == self.m.tools.epoch { self.overlay.mark(p, n) } } }
        m.tools.highlight = { p in DispatchQueue.main.async { self.flash(p); self.pet.look(at: p) } }
        m.tools.ownFrames = { DispatchQueue.main.sync { self.inWay.map { self.flip($0.frame) } } }
        // macOS is asking the user something only they can answer: say so, and take it back afterwards.
        let asks = { (s: String?) in DispatchQueue.main.async { if let s { self.asking = s; self.m.tell(s, stay: true) } else { let was = self.asking; self.asking = ""; if self.m.note == was, !was.isEmpty { self.m.clearNote() } else { self.notes.update() } } } }
        m.tools.asks = asks; Native.asks = asks
        Timers.shared.begin { s in DispatchQueue.main.async { self.m.tell(s, stay: s.contains(" ago, while "), answer: true); for n in 0..<5 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 1.3) { if self.m.note == s { NSSound(named: "Glass")?.play() } } } } }
        m.tools.need = { n in DispatchQueue.main.async { self.m.need(n, again: true) } }
        notes = NotePanel(m); notes.pet = { [weak self] in self?.pet?.speak($0) ?? false }; m.home = { [weak self] in self?.panel.screen }
        notes.boxes = { [weak self] in self?.boxed == true ? NotePanel.system() : nil }; notes.key = { [weak self] on in self?.cardKey(on) }
        m.changed = { [weak self] in DispatchQueue.main.async { self?.notes.update() } }
        // Leaving the screen for an instant is what really hands the keyboard back to the user's app.
        m.refocus = { [weak self] in guard let p = self?.panel, p.isVisible, p.isKeyWindow else { return }; p.makeFirstResponder(nil); p.typing = false; p.orderOut(nil); p.orderFrontRegardless(); if NSApp.isActive { Model.front(self?.lastApp ?? "") } }
        panel.isField = { [weak self] p in guard let m = self?.m else { return false }; let wide = m.busy && m.typedAsk != nil; return !m.listening && p.x > (wide ? 72 : 112) && p.x < (wide ? 306 : m.busy ? 268 : 270) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in if self?.wanted == true { MenuBook.shared.refresh() };
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a != .current else { return }
            if let s = self, Back.came(a, s.m.tools.back, last: s.lastApp) { return }
            if let s = self, let b = s.m.tools.back, let id = b.app?.bundleIdentifier, s.lastApp == id, a.bundleIdentifier != id { b.left() }
            if let s = self, s.wanted, !s.ducked { s.panel.orderFrontRegardless() }        // a full-screen game may have opened on top
            if a.bundleIdentifier != "com.apple.systempreferences" { self?.lastApp = a.bundleIdentifier ?? "" }
        }
        lastApp = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0.bundleIdentifier } ?? ""
        m.tools.duck = { d in DispatchQueue.main.sync {
            self.ducked = d
            if d { let w = self.inWay; self.aside = w.filter { $0 !== self.panel && $0 !== self.notes.panel }; w.forEach { $0.orderOut(nil) }; return }
            if self.wanted { self.panel.orderFrontRegardless(); self.notes.update() }
            self.aside.forEach { $0.orderFrontRegardless() }; self.aside = []
        } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in if self?.wanted == true { self?.place() } }
        for (n, on) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] { DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { [weak self] _ in
            guard let s = self else { return }; if on, !s.m.locked { s.sleepy() }; s.m.lock(on); if on { s.m.tools.screen.live.stop() } else { if s.wanted { s.m.tools.screen.live.start() } }
        } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.sleepy(); self?.m.tools.screen.live.stop() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in Pulse.beat(); Timers.shared.check(); if let s = self, s.wanted, !s.m.locked { s.m.tools.screen.live.start() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in if let s = self, s.wanted, !s.m.locked { s.m.tools.screen.live.start() } }
        Log.add("launch"); menu(); watch(); Roam.shared.begin(); Awake.shared.begin { [weak self] in self?.wanted == true }
        Updater.shared.begin(m, isOpen: { [weak self] in self?.wanted == true })
        #if !TESTING
        Strong.shared.prepare(); Speaker.shared.prepare(); better(20)
        #endif
        Tour.shared.begin(m, used: Setup.used, wake: { [weak self] in if self?.wanted == false { self?.show() } }, over: { [weak self] mic in guard let s = self else { return }; s.listen(); if mic { s.m.setup.ask() }; if s.m.needSignIn, s.m.note == nil, !s.m.busy { s.m.checkSignIn() } })        // turning eve off on the way takes the note about signing in with it
        // After an update Eve starts out of sight, with the microphone off.
        if !CommandLine.arguments.contains("--quiet"), !AtStart.now { show() }; Guard.shared.begin(shown: wanted); notes.update()
        // Old microphone permission is cleared before asking for the new one.
        DispatchQueue.global().async { Permissions.clearOld(); DispatchQueue.main.async { self.ready = true; self.listen() } }
        if let r = UserDefaults.standard.dictionary(forKey: "resume"), let t = r["ask"] as? String, let at = r["at"] as? Date {
            Model.forget(); if Date().timeIntervalSince(at) < 600 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.m.resume(t, in: r["app"] as? String ?? "") } }
        }
        #if ASKS
        if let f = ProcessInfo.processInfo.environment["JARVIS_ASKS"] { AskTests.follow(self, URL(fileURLWithPath: f)) }
        #endif
        #if TESTING
        if let t = ProcessInfo.processInfo.environment["JARVIS_SAY"] { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.m.submit(t) } }
        let env = ProcessInfo.processInfo.environment
        if let s = env["JARVIS_STRESS"].flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { StressTests.run(self, s) } }
        if let pic = env["JARVIS_PIC"] {
            let f = panel.screen!.frame, back = NSPanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            back.contentView = NSHostingView(rootView: HStack(spacing: 0) { Color.white; LinearGradient(colors: [.orange, .pink, .indigo], startPoint: .top, endPoint: .bottom) }.ignoresSafeArea()); back.ignoresMouseEvents = true
            back.level = .init(NSWindow.Level.floating.rawValue - 1); back.orderFrontRegardless()
            for (n, t) in (env["JARVIS_PICAT"] ?? "3").split(separator: ",").enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(t)!) { Task { @MainActor in
                do {
                    let c: SCShareableContent = try await withCheckedThrowingContinuation { k in SCShareableContent.getCurrentProcessShareableContent { c, e in if let c { k.resume(returning: c) } else { k.resume(throwing: e!) } } }
                    guard let d = c.displays.first(where: { $0.frame.contains(CGPoint(x: self.flip(f).midX, y: self.flip(f).midY)) }) else { print("no display"); return }
                    let g = SCStreamConfiguration(), wide = env["JARVIS_MARK"] != nil; g.sourceRect = wide ? CGRect(x: 0, y: 0, width: d.frame.width, height: d.frame.height) : CGRect(x: d.frame.width / 2 - 260, y: 0, width: 520, height: 320)
                    g.width = wide ? Int(d.frame.width * 0.6) : 1040; g.height = wide ? Int(d.frame.height * 0.6) : 640; g.showsCursor = false
                    let i = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, including: c.windows), configuration: g)
                    try NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pic + "\(n).png"))
                } catch { print("pic failed", error) }
            } } }
        }
        if let p = env["JARVIS_SETUPPIC"] { SetupTests.show(self, p) }
        if let p = env["JARVIS_TOUR"] { TourTests.show(self, p) }
        if let f = env["JARVIS_NOTES"], let t = try? String(contentsOfFile: f, encoding: .utf8) {
            for (n, x) in t.components(separatedBy: "\n---\n").enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(n) * 1.5) {
                if x.hasPrefix("?") { self.m.question = String(x.dropFirst()); self.m.changed() } else { self.m.question = nil; self.m.tell(x, button: x.hasPrefix("To click") ? .init(name: "Open Settings") {} : nil) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { let z = self.notes.panel; print("note \(n): panel \(z.frame) fits \(z.contentView!.fittingSize == z.frame.size) area \(NotePanel.workArea(self.panel.screen))") }
            } }
        }
        if let press = env["JARVIS_PRESS"] {
            Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { t in
                guard self.m.question != nil, self.notes.panel.isVisible else { return }; t.invalidate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let w = self.notes.panel; guard let b = CardKey.all(w).first(where: { $0.b.name.lowercased() == press }) else { return print("no such button") }
                    print("before: bar key \(self.panel.isKeyWindow) note key \(w.isKeyWindow)")
                    for k in [CGEventType.leftMouseDown, .leftMouseUp] { let c = CGEvent(mouseEventSource: nil, mouseType: k, mouseCursorPosition: .zero, mouseButton: .left)!; c.setIntegerValueField(.eventSourceUnixProcessID, value: 0); let e = NSEvent(cgEvent: c)!; if k == .leftMouseDown { b.down(e) } else { b.up(e, inside: true) } }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { print("after: question \(self.m.question ?? "gone"), note on screen \(w.isVisible), bar key \(self.panel.isKeyWindow) note key \(w.isKeyWindow), front \(Screen.frontApp?.localizedName ?? "-")") }
                }
            }
        }
        // Stands in for the user switching the permission on.
        if let g = env["JARVIS_GRANT"].flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + g) { log("switch turned on"); Screen.practice = true } }
        if let f = env["JARVIS_FINISH"].flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + f) { print("before, visible:", self.panel.isVisible, "microphone:", self.m.voice.on); self.hide(); print("visible:", self.panel.isVisible, "microphone:", self.m.voice.on, "busy:", self.m.busy); fflush(stdout) } }
        if env["JARVIS_RIGHT"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            var at: CGFloat = 0; NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in guard let x = n.object as? NSMenu else { return }
                print("right-click at \(Int(at)):", x.items.contains { $0.title.contains("phone") } ? "eve's menu, with the phone" : "another menu: " + x.items.map(\.title).joined(separator: ", ")); fflush(stdout); RunLoop.main.perform(inModes: [.eventTracking, .common]) { x.cancelTracking() } }
            for (n, x) in [107.0, 130, 180, 240, 290, 325].enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.8) { at = x; let w = self.panel!
                let p = NSPoint(x: x, y: w.frame.height - 28), e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                let v = w.contentView!, h = v.hitTest(v.superview!.convert(p, from: nil)); var c: NSView? = h, chain = ""; while let q = c { let m = q.menu(for: e); chain += " > \(type(of: q))\(m.map { "[MENU \($0.items.count): \($0.items.prefix(3).map(\.title))]" } ?? "")"; if m != nil { break }; c = q.superview }
                print("at \(Int(x)) visible \(w.isVisible) listening \(self.m.listening):", chain.prefix(400))
w.sendEvent(e) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { print("done"); fflush(stdout); exit(0) }
        } }
        if env["JARVIS_CLICKMIC"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            self.m.refocus(); let w = self.panel!
            func tap(_ x: CGFloat) { for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { NSApp.postEvent(NSEvent.mouseEvent(with: k, location: .init(x: x, y: w.frame.height / 2), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: k == .leftMouseDown ? 1 : 0)!, atStart: false) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { print("before: key", w.isKeyWindow); tap(150)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { print("clicked the text: key", w.isKeyWindow); self.m.refocus(); print("sent a request: key", w.isKeyWindow); if env["JARVIS_WAV"] != nil { tap(330) } else { NSApp.activate(ignoringOtherApps: true); self.show(); print("reopened from Dock: key", w.isKeyWindow, "active", NSApp.isActive); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { print("a moment later: key", w.isKeyWindow, "active", NSApp.isActive); self.m.refocus(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { print("after sending: active", NSApp.isActive, "front", Screen.frontApp?.localizedName ?? "-") } } }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { print("clicked the mic: key", w.isKeyWindow, "listening", self.m.listening) } } }
        } }
        if env["JARVIS_PRACTICE"] != nil { PracticeRun.go(self); return }
        if env["JARVIS_MARK"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { let s = self.panel.screen!.frame; self.overlay.mark(.init(x: s.minX + 300, y: NSScreen.screens[0].frame.maxY - s.maxY + 260), "Click here to make a new note") } }
        if env["JARVIS_WAV"] != nil, env["JARVIS_AUTO"] == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.m.voice.toggle() } }
        if let f = env["JARVIS_SHOT"] { let end = Double(env["JARVIS_END"] ?? "8")!; DispatchQueue.main.asyncAfter(deadline: .now() + end - 3) {
            let v = self.panel.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: f))
            if false { let s = self.panel.screen!.frame; self.overlay.mark(.init(x: s.minX + 420, y: NSScreen.screens[0].frame.maxY - s.maxY + 330), "Click here to make a new note") }
            print("bar has keyboard:", self.panel.isKeyWindow, "| front:", Screen.frontApp?.localizedName ?? "-")
            print("reply:", self.m.note ?? "", "| question:", self.m.question ?? "-", "| busy:", self.m.busy, "| frame:", self.panel.frame)
            if env["JARVIS_STOP"] != nil { self.m.stop() }
            if env["JARVIS_HIDE"] != nil { self.hide(); print("hidden, visible:", self.panel.isVisible) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + end) { print("end reply:", self.m.note ?? "", "| question:", self.m.question ?? "-", "| busy:", self.m.busy); fflush(stdout); NSApp.terminate(nil) } }
        #endif
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in guard let s = self else { return }; s.fit(); s.hearEsc(); s.beats += 1; if s.beats % 10 == 0, s.wanted { MainActor.assumeIsolated { Roam.shared.look() } }; if s.beats % 5 == 0, s.boxed { s.notes.update() } }        // the box may come after the note
    }
    func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }
    /// Grows downwards as the reply gets longer.
    func fit() {
        guard panel.isVisible, let v = panel.contentView else { return }
        let by = panel.frame.insetBy(dx: 50, dy: 0).contains(NSEvent.mouseLocation); if by != m.near { m.near = by }
        let h = max(64, v.fittingSize.height); if abs(h - panel.frame.height) > 0.5 { var f = panel.frame; f.origin.y += f.height - h; f.size.height = h; panel.setFrame(f, display: true) }
    }
    var wanted = false { didSet { if wanted != oldValue { let w = wanted; Log.add(w ? "on" : "off"); MainActor.assumeIsolated { Guard.shared.say(w); Keys.shared.on = w } } } }
    var lastApp = "", ducked = false
    /// After sleep or the lock screen Eve is off. Only opening the app turns it on, never the Mac waking up. If it was in the middle of a job, the bar stays to say that it stopped.
    private func sleepy() { m.voice.stop(); if wanted, !m.busy { hide() } }
    /// Every window of eve's that a click could land on: the bar, its note, the phone's code and the teaching bar. The pointer and the marks let clicks through, and so does the pet while eve works.
    private var inWay: [NSWindow] { NSApp.windows.filter { ($0 is Panel || $0 is QuietPanel || $0 is TourPanel) && $0.isVisible && !$0.ignoresMouseEvents } }
    private var aside: [NSWindow] = [], asking = "", beats = 0
    /// macOS has one of its own boxes up, and eve's note says to answer it.
    private var boxed: Bool { !asking.isEmpty || m.card?.text.hasPrefix("Press Allow") == true }
    /// On, but left behind on another desktop, it is brought here. Turning it off then would look as if it never came on.
    func flip() { let left = MainActor.assumeIsolated { Roam.lost(shown: panel.isVisible, everywhere: true, here: panel.isOnActiveSpace) }; wanted && !left ? hide() : show() }
    func show() { wanted = true; pet?.show(true); place(); panel.typing = true; panel.makeKeyAndOrderFront(nil); NotificationCenter.default.post(name: .init("JarvisFocus"), object: nil); m.warm(); listen(); m.tools.screen.live.start(); MainActor.assumeIsolated { Roam.shared.soon() } }
    var ready = false
    /// Opening Eve is enough: it listens straight away.
    func listen() {
        if wanted, m.touring, MainActor.assumeIsolated({ Tour.shared.opened() }) { return }
        if wanted { m.setup.open(ready) { [weak self] in self?.listen() } }
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_AUTO"] == nil { return }
        #endif
        if ready, wanted, m.setup.mayListen, !m.locked { m.openedAt = Date(); m.voice.listen() }
    }
    func place() {
        let s = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        fit(); let h = panel.frame.height
        panel.setFrameOrigin(.init(x: s.visibleFrame.midX - 220, y: s.visibleFrame.maxY - h - 2))
    }
    func hide() { Phone.shared.off()        // its sign is on the bar
        MainActor.assumeIsolated { Keys.shared.stopChoosing(); Tour.shared.closed() }; wanted = false; pet?.show(false); m.tools.screen.live.stop(); m.stop(); m.voice.stop(); m.clearMarks(); m.setup.close(); m.dismiss(); panel.orderOut(nil); if NSApp.isActive { Model.front(lastApp) } }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows f: Bool) -> Bool { show(); return false }
    /// Gets the strong listener, once, and tries again later if that didn't work.
    private func better(_ secs: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            if !Stage.on, !Strong.shared.there { Strong.shared.get(began: { DispatchQueue.main.async { self?.fetching() } }, done: { ok in if ok { DispatchQueue.main.async { if self?.m.voice.on == true { Strong.shared.warm() } } } }) }
            if !Stage.on, Strong.on, !Speaker.shared.there { Speaker.shared.get { ok in if ok { DispatchQueue.main.async { if self?.m.voice.on == true { Speaker.shared.warm() } } } } }
            self?.better(Strong.shared.there ? 1800 : min(86_400, max(1800, secs * 2)))
        }
    }
    private func fetching() {
        guard !Stage.on, wanted, !m.busy, m.note == nil, m.question == nil else { return }
        m.tell("I'm getting a better listener, so I hear you better.", detail: "It's \(Strong.size / 1_000_000) MB, once, and it stays on this Mac. To stop it, click my pet and choose Better listening.")
    }
    func applicationWillTerminate(_ n: Notification) { Guard.shared.bye(); m.login?.terminate(); m.voice.stop(); m.voice.ears.close(); Speaker.shared.close(); m.brain.reset() }
    /// Eve's own black pointer glides to where it is about to click, then fades. It never holds up the click.
    func flash(_ p: CGPoint) {
        let y = (NSScreen.screens.first?.frame.maxY ?? 0) - p.y, to = CGPoint(x: p.x - 20, y: y - 44), now = Date()
        let from = now.timeIntervalSince(pointed) < 1.2 ? ring.frame.origin : CGPoint(x: NSEvent.mouseLocation.x - 20, y: NSEvent.mouseLocation.y - 44)
        pointed = now; ring.setFrameOrigin(from); ring.alphaValue = 1; ring.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; $0.timingFunction = .init(name: .easeOut); ring.animator().setFrame(.init(origin: to, size: ring.frame.size), display: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { guard self.pointed == now else { return }; NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self.ring.animator().alphaValue = 0 } }
    }
    private var pointed = Date.distantPast
    private var keys: Any?
    /// macOS passes on keys pressed in other apps only once eve is allowed to click and type, so this starts again then. Without it, Esc wouldn't stop a job until eve was reopened.
    private func hearKeys() {
        if let k = keys { NSEvent.removeMonitor(k) }
        let ours: (NSEvent) -> Bool = { $0.cgEvent?.getIntegerValueField(.eventSourceUserData) == ourMark }
        keys = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]) { e in
            if ours(e) { return }; Screen.lastUserInput = Date(); if e.type == .keyDown { self.esc(e) }
        }
    }
    func watch() {
        hearKeys(); m.allowed = { [weak self] in self?.hearKeys() }
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in if MainActor.assumeIsolated({ Keys.shared.take(e) }) { return nil }; self.esc(e); return e } as Any)
        // A key held down, or the user's own keys, turn eve on, and off again: off means the microphone and any job too. Control-Option-J does the same.
        MainActor.assumeIsolated { Keys.shared.begin(say: { [weak self] in self?.m.tell($0, stay: $0.hasPrefix("Press")) }) { [weak self] in guard let s = self, !s.m.locked else { return }; s.flip() } }
        m.pickKeys = { [weak self] in guard let s = self else { return }; s.panel.typing = true; s.panel.makeKeyAndOrderFront(nil); MainActor.assumeIsolated { Keys.shared.choose() } }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Which keys: 1 and 2 turn eve on and off, and Keys asks for those. 3 is for the question on screen.
        InstallEventHandler(GetApplicationEventTarget(), { _, e, c in
            let d = Unmanaged<AppDelegate>.fromOpaque(c!).takeUnretainedValue(); var k = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &k)
            if k.id == 3 { d.notes.keyboard() } else { d.flip() }; return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
    /// Control-Command-Y puts the keyboard on the question. It is eve's only while there is one, and by itself it answers nothing.
    private func cardKey(_ on: Bool) {
        if !on { if let k = hotKey { UnregisterEventHotKey(k); hotKey = nil }; return }
        guard hotKey == nil, let y = Screen.stroke("y", ["cmd"]) else { return }
        RegisterEventHotKey(UInt32(y.code), UInt32(controlKey | cmdKey), EventHotKeyID(signature: 0x4A525653, id: 3), GetApplicationEventTarget(), 0, &hotKey)
    }
    func esc(_ e: NSEvent) { if e.keyCode == UInt16(kVK_Escape), !e.isARepeat { esc() } }
    /// Twice within a second stops everything, "watch me" too. One Esc stays part of the job being shown.
    private func esc() {
        guard Date().timeIntervalSince(lastEsc) < 1 else { lastEsc = Date(); return }
        lastEsc = .distantPast; let watching = m.teach.watching; m.stop(); if watching { m.tell("I stopped watching. Nothing was saved.") }
    }
    private var escClock: DispatchSourceTimer?, escDown = true
    static func looksForEsc(working: Bool, trusted: Bool) -> Bool { working && !trusted }
    /// Until eve is allowed to click and type, macOS doesn't tell it about keys pressed in other apps. So while there is something to stop, it looks whether that one key is down, which needs no permission. The key still goes to the user's app.
    private func hearEsc() {
        let working = m.busy || m.question != nil || m.tools.back != nil || m.teach.watching, on = working && AppDelegate.looksForEsc(working: working, trusted: Screen.trusted)
        if !on { escClock?.cancel(); escClock = nil; return }; guard escClock == nil else { return }
        escDown = true; let c = DispatchSource.makeTimerSource(queue: .main); c.schedule(deadline: .now(), repeating: 0.03, leeway: .milliseconds(10))
        c.setEventHandler { [weak self] in guard let s = self else { return }; s.escLook(CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_Escape)), mine: NSApp.windows.contains(where: \.isKeyWindow)) }; c.resume(); escClock = c
    }
    /// One look. `mine`: the keyboard is on eve's own window, which hears its keys itself.
    func escLook(_ down: Bool, mine: Bool) { if down, !escDown, !mine { esc() }; escDown = down }
    func menu() {
        let main = NSMenu(), i = NSMenuItem(), e = NSMenu(title: "Edit")
        for (t, s, k) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Undo", "undo:", "z")] { e.addItem(withTitle: t, action: Selector((s)), keyEquivalent: k) }
        i.submenu = e; main.addItem(i); NSApp.mainMenu = main
    }
}

/// Knows whether anything is still happening, so a stuck request can't sit on "Thinking" for ever.
enum Pulse {
    private static let lock = NSLock(); private static var at = Date(), asked = Date(), now: (name: String, id: Int)?, count = 0
    static func beat() { lock.withLock { at = Date() } }
    static func start() { lock.withLock { at = Date(); asked = at } }
    static var quiet: Double { lock.withLock { Date().timeIntervalSince(at) } }
    static var since: Double { lock.withLock { Date().timeIntervalSince(asked) } }
    static var tool: String? { lock.withLock { now?.name } }
    /// Called around every action, from Tools.run.
    static func began(_ tool: String) -> (Int, Date) { lock.withLock { count += 1; at = Date(); now = (tool, count); return (count, at) } }
    static func ended(_ tool: String, _ t: (Int, Date), _ r: [String: Any]) {
        lock.withLock { at = Date(); if now?.id == t.0 { now = nil } }
        let bad = r["isError"] as? Bool == true, text = ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        Log.tool(tool, Date().timeIntervalSince(t.1), bad ? Log.kind(text) : "ok")
    }
}

/// Timings and event names, for finding faults. Events are fixed words written in this code, so nothing the user said or saw can get in.
enum Log {
    static var url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Eve.log")
    static let most = 200_000
    private static let q = DispatchQueue(label: "log", qos: .utility), names = Set(Tools.spec().compactMap { $0["name"] as? String }).union(Tools.stepTool.values)
    private static let clock: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f }()
    static func add(_ e: StaticString, _ secs: Double? = nil) { write("\(e)" + (secs.map { String(format: " %.1fs", $0) } ?? "")) }
    static func tool(_ n: String, _ secs: Double, _ end: StaticString) { write("tool \(names.contains(n) ? n : "unknown") " + String(format: "%.1fs ", secs) + "\(end)") }
    static func kind(_ s: String) -> StaticString {
        for (k, v) in [("pressed Stop", "stopped"), ("added something", "stopped"), ("said no", "said no"), ("permission is off", "permission"), ("off limits", "refused"), ("isn't allowed", "refused"), ("must type", "refused"), ("password", "refused"), ("Look again", "screen changed"), ("focus moved", "screen changed"), ("id is gone", "screen changed"), ("No app called", "not found"), ("isn't there", "not found"),
                       ("said no", "said no"), ("dialog opened", "dialog came up"), ("in front", "another app in front"), ("came to the front", "another app in front"), ("changed since", "screen changed"), ("screen changed", "screen changed"), ("on screen changed", "screen changed"), ("wasn't there", "button missing"), ("Nothing here is labelled", "button missing"), ("is greyed out", "greyed out"), ("Several", "several alike"), ("isn't answering", "app not answering"), ("covering", "covered"), ("text box", "no text box"), ("selected box", "no text box"), ("card number", "refused"), ("private", "refused"), ("Missing", "bad step"), ("Unknown", "bad step"), ("Give ", "bad step")] as [(String, StaticString)] where s.contains(k) { return v }
        return "error"
    }
    private static func write(_ s: String) {
        let now = Date()
        q.async {
            let fd = open(url.path, O_RDWR | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600); guard fd >= 0 else { return }; defer { close(fd) }
            fchmod(fd, 0o600); let h = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            if let n = try? h.seekToEnd(), n > most {        // keeps the newer half
                try? h.seek(toOffset: n - UInt64(most / 2)); let d = (try? h.readToEnd()) ?? Data(), from = d.firstIndex(of: 10).map { $0 + 1 } ?? d.startIndex
                ftruncate(fd, 0); try? h.write(contentsOf: d[from...])
            }
            try? h.write(contentsOf: Data("\(clock.string(from: now)) \(s)\n".utf8))
        }
    }
    static func flush() { q.sync {} }
}

/// Whether this Mac has a connection at all.
enum Net {
    private static let m = NWPathMonitor(); private static var going = false
    static var offline = false
    static func start() { guard !going else { return }; going = true; m.pathUpdateHandler = { p in DispatchQueue.main.async { offline = p.status == .unsatisfied } }; m.start(queue: .global()) }
}

/// Why Claude failed, in words the user can act on.
struct Why {
    let kind: StaticString, text: String, again: Bool
    static var slow: Why { Why(kind: "no response", text: "\(AI.now.name) has gone quiet, so I stopped. Want me to try again?", again: true) }
    static var offline: Why { Why(kind: "offline", text: "I can't reach \(AI.now.name) right now. Is your internet on?", again: false) }
    static func of(_ s: String) -> Why {
        let l = s.lowercased(); func has(_ w: String...) -> Bool { w.contains { l.contains($0) } }
        if has("isn't installed") { return .init(kind: "not installed", text: s, again: false) }
        if let w = Connect.why(s) { return w }
        if Net.offline { return offline }
        if has("too long", "context window") { return .init(kind: "too long", text: "That chat got a bit long. Want me to try again?", again: true) }
        if has("credit balance") { return .init(kind: "no credit", text: "Your \(AI.now.name) account is out of credit.", again: false) }
        if has("usage limit", "hit your", "limit reached", "rate limit", "rate_limit", "resets") {
            let r = l.range(of: "resets [^\n|()·]{1,30}", options: .regularExpression).map { String(s[$0]).trimmingCharacters(in: .whitespaces) }
            return .init(kind: "limit", text: "\(AI.now.name) limit reached. " + (r.map { "It \($0.prefix(1).lowercased() + $0.dropFirst())." } ?? "Try again later."), again: false)
        }
        if has("unable to connect", "connection error", "enotfound", "econnre", "fetch failed", "network") { return .init(kind: "no connection", text: offline.text, again: true) }
        if has("overloaded", "server error", "timed out", "timeout") || l.range(of: "api error: 5\\d\\d", options: .regularExpression) != nil { return .init(kind: "claude busy", text: "\(AI.now.name) is busy right now. Want me to try again?", again: true) }
        if has("stopped unexpectedly") { return .init(kind: "claude died", text: "Something went wrong with \(AI.now.name), so I stopped. Want me to try again?", again: true) }
        return .init(kind: "claude error", text: has("error", "{", "api") ? "Something went wrong with \(AI.now.name), so I stopped. Want me to try again?" : s, again: true)
    }
}
