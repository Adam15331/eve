import SwiftUI
import AppKit

/// "Watch me": the user does a job once, gives it a name, and Eve can repeat it.
final class Teach: ObservableObject {
    private unowned let m: Model
    init(_ m: Model) { self.m = m }
    private(set) var eyes: Eyes?
    @Published private(set) var name: String?
    /// Shown, but not named yet. And the last one named, in case the name was misheard.
    private var kept: (steps: [Taught.Step], at: Date)?, fresh: (name: String, at: Date)?
    /// A job that waits for the user to do a part of it, and one about to go on.
    private var waiting: (job: Taught.Job, next: Int, ask: String, at: Date)?, resuming: (job: Taught.Job, next: Int)?
    private var sign: NSPanel?, idle: Timer?
    static let patience = 300.0
    var watching: Bool { eyes != nil }
    private var store: Taught { .shared }

    // What the user says.
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let begins = rx(#"^(watch me|(?:(?:let me|i'?ll|i will|i'?m going to|i'?m gonna|i wanna) )?(?:show|teach) you|watch (?:this|and learn|closely|what i do|how i do (?:this|it))|learn (?:this|from me|what i do|how i do (?:this|it)))(?: (?:this|something(?: new)?|a (?:new )?(?:job|trick|thing)))?(?:[,.:]* (?:and )?(.+))?$"#)
    private static let leads = rx(#"^(?:how (?:to|i|you)|to|do|doing|(?:call|name) (?:it|this)|it'?s called|called)(?: (.+))?$"#)
    private static let names = rx(#"^(.*?)[,. ]*\b(?:and |so |now |you can |please )*(?:(?:call|name) (?:it|this|that)|save (?:it|this|that) as|it'?s called|this (?:is called|one'?s)) (.+)$"#)
    private static let lists = rx(#"^(?:what (?:have you learn(?:ed|t)|did you learn|do you know how to do|jobs do you know|have i (?:taught|shown) you)(?: so far)?|(?:show me |tell me |list )(?:what (?:you'?ve|you have) learn(?:ed|t)|(?:the |your |my )?jobs(?: you know)?))$"#)
    private static let drops = rx(#"^(?:(?:forget|unlearn)(?: about| how to(?: do)?)?|(?:delete|remove) (?=.* job$))(?: the| my)? (.+?)$"#)
    private static func bare(_ s: String) -> String { Match.plain(Direct.trim(s)) }
    private static let overs: Set<String> = ["done", "all done", "im done", "i am done", "were done", "its done", "ok done", "okay done", "and done", "done now", "im done now", "thats it", "that is it", "and thats it", "ok thats it", "thats all", "thats everything", "finished", "im finished", "i am finished", "all finished", "stop", "stop watching", "stop watching me", "stop recording", "done watching", "the end", "end", "save it", "save that", "thats how you do it", "thats how i do it", "thats the job"]
    private static let cancels: Set<String> = ["cancel", "cancel it", "cancel that", "cancel this", "cancel watching", "never mind", "nevermind", "forget it", "forget that", "forget this", "scrap that", "scrap it", "dont save it", "dont save that", "dont save this"]
    private static let goes: Set<String> = overs.union(["continue", "carry on", "go on", "keep going", "go ahead", "next", "ok", "okay", "ready", "im ready", "did it", "i did it", "i did that", "yes"]).subtracting(["stop", "stop watching", "stop watching me", "stop recording", "end", "the end"])

    /// Plainly something to do for someone or with money, not a name. "Call it" still makes it one.
    static func orders(_ s: String) -> Bool { ["text", "message", "tell", "email", "mail", "call", "ring", "phone", "facetime", "ask", "reply", "send", "post", "remind", "buy", "order", "pay", "delete", "remove", "book"].contains(Teach.bare(s).split(separator: " ").first.map(String.init) ?? "") }
    /// Not a name, and not worth asking about again.
    private static let nos: Set<String> = ["no", "nope", "nah", "no thanks", "no thank you", "nothing", "none", "dont", "do not", "wait", "hold on", "hang on", "skip", "skip it", "leave it", "no name", "dont name it", "not now", "later", "yes", "yeah", "yep", "sure", "what", "huh", "hello", "hey", "eve"]
    private static let mine = rx(#"^\W*(?:(?:hey|hi|ok|okay)\W+)?eve\b"#)
    /// Videos and people nearby say "watch this" and "let me show you how to" all the time. Out loud, only "watch me", or Eve's name in front, starts it.
    static func meant(_ raw: String) -> Bool {
        guard start(raw) != nil else { return false }; if mine.hits(raw) { return true }
        guard let g = Taught.take(begins, Direct.trim(raw)), g[1].lowercased() == "watch me" else { return false }; return g[2].isEmpty || leads.hits(g[2])
    }
    /// Words that would start, end or name a lesson, and everything while one goes on. The phone may not say those: whoever shows the job is at the Mac.
    func own(_ s: String) -> Bool { watching || Teach.start(s) != nil || kept.map { Teach.recent($0.at) } ?? false || fresh.map { Teach.recent($0.at, 120) } ?? false && Teach.end(s)?.name != nil }

    /// "Watch me", with the name if they gave it. Nil if they said something else.
    static func start(_ raw: String) -> (name: String?, Bool)? {
        let s = Direct.trim(raw); guard s.count < 90, let g = Taught.take(begins, s) else { return nil }
        if g[2].isEmpty { return (nil, true) }
        if let l = Taught.take(leads, g[2]) { return (tidy(l[1]), true) }
        return g[1].lowercased() == "watch me" ? (tidy(g[2]), true) : nil         // "watch this video", "learn this song"
    }
    /// The end of the job, a name for it, or both.
    static func end(_ raw: String) -> (over: Bool, name: String?)? {
        if overs.contains(bare(raw)) { return (true, nil) }
        guard let g = Taught.take(names, Direct.trim(raw)) else { return nil }; let head = bare(g[1])
        guard let n = tidy(g[2]) else { return overs.contains(head) ? (true, nil) : nil }        // over, though that can't be the name
        return head.isEmpty ? (false, n) : overs.contains(head) ? (true, n) : nil
    }
    /// A name as it should be kept. Nil if it isn't one.
    static func tidy(_ s: String) -> String? {
        var w = Direct.trim(s).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'")).split(whereSeparator: \.isWhitespace).map(String.init)
        while w.count > 1, let f = w.first?.lowercased(), ["do", "the", "a", "an", "my"].contains(f) { w.removeFirst() }
        let n = String(w.prefix(8).joined(separator: " ").prefix(50)), p = Match.plain(n)
        return p.filter { $0 != " " }.count < 2 || ["this", "that", "it", "something", "this job", "do"].contains(p) || overs.contains(p) || cancels.contains(p) || goes.contains(p) || nos.contains(p) || Intent.refuses(n) || Model.stops(n) || Model.followsOn(n) || Safety.hasCardNumber(n) ? nil : n
    }
    private static func recent(_ d: Date, _ s: Double = 600) -> Bool { Date().timeIntervalSince(d) < s }

    /// Deals with what was said if it is about teaching. While watching, nothing said goes anywhere else.
    func take(_ raw: String, _ other: String = "", spoken: Bool = false) -> Bool {
        guard m.question == nil, resuming == nil else { return false }
        if watching {
            for s in [raw, other] where !s.isEmpty {
                if Memory.wipes(s) { cancel(); return false }
                if Teach.cancels.contains(Teach.bare(s)) { cancel(); m.say("Forgotten"); return true }
                if let e = Teach.end(s) { if let n = e.name { name = n }; if e.over || eyes?.acted == true { finish() }; return true }
            }
            m.say("Watching you"); return true
        }
        if Memory.wipes(raw) { kept = nil; fresh = nil; waiting = nil; return false }
        let b = Teach.bare(raw), called = Teach.end(raw).flatMap { $0.name }
        if let k = kept, Teach.recent(k.at) {
            if m.busy, Model.stops(raw) { return false }        // the job going on is what should stop
            if Teach.cancels.contains(b) || Model.stops(raw) || Teach.nos.contains(b) || Intent.refuses(raw) { kept = nil; m.clearNote(); m.say("Forgotten"); return true }
            if Teach.overs.contains(b) { m.tell("What should I call it?", stay: true); return true }
            // A few words by themselves are the name, if they come soon. Later on they could be an order.
            if let n = called ?? (Teach.start(raw) == nil && !Teach.lists.hits(Direct.trim(raw)) && !Memory.wipes(raw) && !Terse.question(raw) && (Teach.recent(k.at, 25) && !Teach.orders(raw) || Teach.recent(k.at, 120) && !Model.commands(raw) && !Intent(raw).clear) && Model.quick(raw) == nil && b.split(separator: " ").count <= 5 ? Teach.tidy(raw) : nil) { save(n, k.steps); return true }
            // They did give a name, but one that can't be said later.
            if let g = Taught.take(Teach.names, Direct.trim(raw)), Teach.bare(g[1]).isEmpty { m.tell("I can't use that name. What else should I call it?", stay: true); return true }
        }
        if let f = fresh, let n = called, Teach.recent(f.at, 120), var j = store.exact(f.name) {
            if let o = store.exact(n), o.name != j.name { m.tell("You already have a job called “\(o.name)”. Pick another name."); return true }        // never lose the other one
            let old = j; store.forget(j.name); j.name = n; if !store.keep(j) { store.forget(n); store.keep(old); m.tell("I couldn't save that name."); return true }; fresh = (n, Date()); m.tell("Changed to “\(n)”."); return true }
        if let w = waiting, Teach.recent(w.at, 900), !m.busy {
            if Teach.cancels.contains(b) || Model.stops(raw) { waiting = nil; m.clearNote(); m.say("Stopped"); return true }
            if Teach.goes.contains(b) { goOn(); return true }
        }
        if let w = Teach.start(raw) ?? Teach.start(other), !spoken || Teach.meant(raw) || Teach.meant(other) {
            // A voice in the room can't end a job that is going on. Eve's name in front can.
            if spoken, m.busy, !m.tools.stopped, !Teach.mine.hits(raw), !Teach.mine.hits(other) { m.say("Let me finish this first"); return true }
            begin(w.name); return true
        }
        if Teach.lists.hits(Direct.trim(raw)) { let n = store.names; m.tell(n.isEmpty ? "Nothing yet. Say “watch me” and show me a job." : "I can do: " + n.joined(separator: ", ") + ".", answer: true); return true }
        if let j = dropped(raw) { guard store.forget(j.name) else { store.keep(j); m.tell("I couldn't forget “\(j.name)”, because its file can't be changed."); return true }; if fresh?.name == j.name { fresh = nil }; m.tell("Forgot “\(j.name)”."); return true }
        return false
    }
    private func dropped(_ raw: String) -> Taught.Job? { Taught.take(Teach.drops, Direct.trim(raw)).flatMap { store.exact($0[1]) } }
    /// Whether these words are for Teach, so that Claude doesn't get a head start on them.
    func takes(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }; let b = Teach.bare(s)
        return watching || kept.map { Teach.recent($0.at) } ?? false || waiting != nil && (Teach.goes.contains(b) || Teach.cancels.contains(b)) || fresh != nil && Teach.end(s)?.name != nil
            || Teach.start(s) != nil || Teach.lists.hits(Direct.trim(s)) || dropped(s) != nil || job(s) != nil
    }
    /// Whether the sentence is plainly over, so there is no need to wait for more.
    func brisk(_ s: String) -> Bool {
        let b = Teach.bare(s); if watching { return Teach.overs.contains(b) || Teach.cancels.contains(b) }
        return waiting != nil && Teach.goes.contains(b) || Teach.lists.hits(Direct.trim(s))
    }
    private func job(_ s: String) -> Taught.Job? { store.asked(s) { Model.quick(s) != nil } }
    /// The job these words ask for, and the step to start from.
    func wants(_ t: String, _ other: String = "") -> (job: Taught.Job, next: Int)? {
        if let r = resuming { resuming = nil; return r }
        if Model.quick(t) == nil { waiting = nil }        // turning the volume up doesn't end the pause
        return (job(t) ?? (other.isEmpty ? nil : job(other))).map { ($0, 0) }
    }

    // Watching.
    func begin(_ n: String?) {
        guard !watching else { return }; m.brain.drop(); if m.busy { m.stop() }
        guard Screen.trusted else { m.need(.control, again: false); return }
        kept = nil; fresh = nil; waiting = nil; name = n; m.clearNote(); m.clearMarks(); m.refocus(); let e = Eyes(m.tools.screen); eyes = e; Log.add("watching"); e.start(); show()
        idle = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in if let s = self, let e = s.eyes, Date().timeIntervalSince(e.stirred) > Teach.patience { s.finish() } }
    }
    private func close() -> Eyes? { let e = eyes; eyes = nil; idle?.invalidate(); sign?.orderOut(nil); sign = nil; return e }
    func cancel() { guard let e = close() else { return }; name = nil; e.stop { _ in }; Log.add("watching cancelled") }
    /// Stop was pressed, the bar was closed, or the Mac was locked.
    func halt() { cancel(); if !(resuming != nil) { waiting = nil } }
    func finish() {
        guard let e = close() else { return }; let n = name; name = nil; Log.add("watched")
        e.stop { [self] steps in
            if e.lesson.tooLong { m.tell("That was too long for me to learn. Show me a shorter job."); return }
            guard steps.contains(where: { $0.kind != "gap" }) else { m.tell("I didn't see you do anything, so I kept nothing."); return }
            if let n { save(n, steps) } else { kept = (steps, Date()); m.tell("Got it. What should I call it?", stay: true) }
        }
    }
    private func save(_ n: String, _ steps: [Taught.Step]) {
        kept = nil; let again = store.exact(n) != nil; guard store.keep(.init(name: n, steps: steps)) else { m.tell("I couldn't save that."); return }
        fresh = (n, Date()); Log.add("taught"); let g = steps.filter { $0.kind == "gap" }.count
        m.tell((again ? "Learned. This replaces the old one. " : "Learned. ") + "Say “do \(n)” any time." + (g == 0 ? "" : g == 1 ? " One part stays with you." : " \(g) parts stay with you."))
    }

    // Repeating.
    /// The job got as far as a part that only the user does.
    func pause(_ j: Taught.Job, at n: Int, _ ask: String) {
        waiting = (j, n + 1, ask, Date()); if n + 1 >= j.steps.count { waiting = nil; m.tell("The last part is yours: \(j.steps[n].name)."); return }
        m.tell("Your turn: \(j.steps[n].name). Then say “done”.", stay: true, button: .init(name: "Done") { [weak self] in self?.goOn() })
    }
    private func goOn() { guard let w = waiting else { return }; waiting = nil; resuming = (w.job, w.next); m.clearNote(); m.submit(w.ask, spoken: true); resuming = nil }

    /// Stays up the whole time Eve is watching.
    private func show() {
        #if TESTING
        if Screen.practice || CommandLine.arguments.contains("--test") { return }
        #endif
        let v = ClickHost(rootView: WatchSign(t: self)); v.sizingOptions = [.intrinsicContentSize]
        let p = QuietPanel(contentRect: .init(x: 0, y: 0, width: 260, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.hidesOnDeactivate = false; p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; p.contentView = v; v.layoutSubtreeIfNeeded()
        let z = v.fittingSize, s = (m.home() ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        p.setFrame(.init(x: (s.midX - z.width / 2).rounded(), y: s.maxY - 112 - z.height, width: z.width, height: z.height), display: true); p.orderFrontRegardless(); sign = p
    }
}

/// "Watching you", with a red light, and the way to end it.
struct WatchSign: View {
    @ObservedObject var t: Teach
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 10, height: 10).opacity(dim && !calm ? 0.35 : 1).animation(WatchSign.blink(calm), value: dim)
            Text("Watching you").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            button("Done", main: true) { t.finish() }; button("Cancel", main: false) { t.cancel() }
        }.padding(.leading, 14).padding(.trailing, 8).frame(height: 42).background(Capsule().fill(.black)).shadow(color: .black.opacity(0.25), radius: 8, y: 3).padding(14).fixedSize().onAppear { dim = !calm }.onChange(of: calm) { dim = !calm }
    }
    /// With Reduce Motion the light stays on.
    static func blink(_ calm: Bool) -> Animation? { calm ? nil : .easeInOut(duration: 0.8).repeatForever() }
    private func button(_ s: String, main: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(main ? .black : .white).padding(.horizontal, 12).frame(height: 26).background(Capsule().fill(main ? .white : .white.opacity(0.2))) }.buttonStyle(.plain)
    }
}
