import AVFoundation
import Speech
import AppKit
import CoreAudio

/// Listens only between the user switching the mic on and off. Speech is turned into words on this Mac.
final class Voice {
    var partial: (String) -> Void = { _ in }, heard: (String, String) -> Void = { _, _ in }, nothing: () -> Void = {}, state: (Bool) -> Void = { _ in }, level: (Float) -> Void = { _ in }, problem: (String) -> Void = { _ in }
    /// The sentence is probably over, so thinking can start; nothing may be done yet. Always followed by `heard`, `goesOn`, `nothing` or `state(false)`.
    var soon: (String, String) -> Void = { _, _ in }
    /// Set just before `heard`: every way this sentence was understood, the one handed over first.
    var versions: [String] = []
    /// The user carried on talking: forget what `soon` said.
    var goesOn: () -> Void = {}
    /// While Eve is busy, silence doesn't switch the mic off.
    var working: () -> Bool = { false }
    /// Whether words are meant for eve. Only the voice of somebody talking to it says how loud the user is: a TV that goes on and on must not lower the bar until it gets through.
    var owner: (String, String) -> Meant = { _, _ in .yes }
    private(set) var on = false
    /// Set just before `heard`: two versions with a different place in them, when it could be either. The first is what `heard` gets. Worth asking about.
    private(set) var doubt: (String, String)?
    let ears = Ears()
    var speaker = Speaker.shared
    /// Speaker-isolation verdict and cleaned 16 kHz PCM for the current or last finished sentence.
    private(set) var match: Speaker.Match = .uncertain
    private(set) var lastPCM = Data()
    /// True while macOS's own echo cancellation is active.
    var echoClean: Bool { cleanSince != nil }
    /// One sentence: its own recogniser, and its own queue of sound.
    private final class Turn {
        let t: SpeechTranscriber, a: SpeechAnalyzer, feed: AsyncStream<AnalyzerInput>.Continuation, stream: AsyncStream<AnalyzerInput>
        var sure = "", guess = "", changed = Date(), sound = Data(), reader: Task<Void, Error>?, start: Task<Void, Error>?
        /// The recording without the silence in front, which only takes up room and time.
        var said: Data { let n = sound.prefix { $0 == 0 }.count & ~1; return n < sound.count ? Data(sound.dropFirst(n)) : sound }
        var words: String { let w = (sure + " " + guess).split(separator: " ").joined(separator: " "); return w.contains(where: \.isLetter) || w.contains(where: \.isNumber) ? w : "" }
        /// Keeps the last 30 seconds, and only six seconds from before any words, since the words come late.
        func add(_ d: Data) { sound.append(d); let most = heardAny ? 960_000 : 192_000; if sound.count > most { sound = Data(sound.suffix(most)) } }
        var heardAny = false, top: Float = 0
        /// What both listeners make of the whole sentence, started during the pause so it is ready when the sentence ends. `whisper` is how the first of them wrote it, which comes sooner and says how finished it sounds; `both` is what they made of it together.
        var early: (mark: Date, words: String, answer: Task<Ears.Final?, Never>, ask: Ears.Ask)?, whisper: String?, both: Ears.Final?, told = false, primed = "", seen = "", song = false, nudged = Date.distantPast, trace = ""
        /// Seconds of real sound so far. Apple's words can come a second late; this doesn't.
        var voiced = 0.0
        var match: Speaker.Match = .uncertain, cleanPCM: Data?
        init(_ l: Locale) {
            t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            a = SpeechAnalyzer(modules: [t]); (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
        }
    }
    private var engine: AVAudioEngine?, turn: Turn?, session = 0, clock: Timer?, quiet: Timer?
    private var restarts: [Date] = [], closing: Date?, ended = false, pending = 0, watching: [NSObjectProtocol] = []
    private var loud = Date.distantPast, peak: Float = 0, lastSound = Date(), kept = Set<Int>(), room: [(Date, Float)] = []
    private var waiting: [AVAudioPCMBuffer] = []
    /// How loudly the user has been talking. Speech far quieter than that is a TV or someone across the room.
    private var usual: Float = 0
    /// Remembered from one time to the next, for each microphone. Only this one number, never any sound.
    private static var mic: String { "voiceLevel2." + (AVCaptureDevice.default(for: .audio)?.uniqueID ?? "") }
    private static func level(_ clean: Bool = false) -> Float {
        #if TESTING
        return ProcessInfo.processInfo.environment["JARVIS_USUAL"].flatMap(Float.init) ?? 0
        #else
        let d = UserDefaults.standard; if clean { return max(0, min(0.3, d.float(forKey: mic + ".echo"))) }; if d.object(forKey: mic) != nil { return max(0, min(0.3, d.float(forKey: mic))) }
        return max(0, min(0.3, d.float(forKey: mic.replacingOccurrences(of: "voiceLevel2", with: "voiceLevel")) * boost()))        // from before the microphone's own setting counted
        #endif
    }
    private static func keep(_ v: Float, _ clean: Bool) {
        #if !TESTING
        UserDefaults.standard.set(v, forKey: mic + (clean ? ".echo" : ""))
        #endif
    }
    /// A microphone turned down in System Settings makes everybody quieter, the user too. This undoes that, so that loud enough means the same distance on every Mac. A microphone turned up stays as it is.
    static func boost(_ db: Float) -> Float { db.isFinite ? min(4, max(1, pow(10, -db / 20))) : 1 }
    /// The same, for the microphone in use. Only reads its setting.
    private static func boost() -> Float {
        #if TESTING
        return ProcessInfo.processInfo.environment["JARVIS_MICDB"].flatMap(Float.init).map(boost) ?? 1
        #else
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), d = AudioObjectID(0), n = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &d) == noErr else { return 1 }
        var db: Float32 = 0; n = 4; a.mSelector = kAudioDevicePropertyVolumeDecibels; a.mScope = kAudioObjectPropertyScopeInput
        return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &db) == noErr ? boost(db) : 1
        #endif
    }
    static func distant(_ top: Float, usual: Float, _ words: String) -> Bool { top < usual / Near.first && !Model.stops(words) && words.lowercased().range(of: "jarvis|\\b(hey|hi|hello|ok|okay),? eve\\b", options: .regularExpression) == nil }
    private let lock = NSLock(); private var sink: AsyncStream<AnalyzerInput>.Continuation?, current: Turn?

    init() {
        // New headphones, an unplugged mic, or waking from sleep all break the sound silently.
        watching.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
            guard let v = self, v.on, let e = v.engine, n.object as? AVAudioEngine === e else { return }
            // Changing over closes the old microphone, and that stops the new one too. It only has to be started again; the second recorder is still there.
            if v.bridge != nil { v.revive(e, 3); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if v.on, v.engine === e, !e.isRunning { v.again() } }
        })
        watching.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in if self?.on == true { self?.stop() } })
    }
    /// Starts listening again after the sound broke. Keeps whatever was already said, and doesn't switch back on if the user had just switched it off.
    private func again() {
        let old = session, off = closing != nil, t = turn; turn = nil
        stop(); kept = [old]; t?.feed.finish()
        // The sentence it broke off is worked out and delivered too.
        if let t { Task { @MainActor in if t.words.isEmpty, t.voiced < 0.12 { t.reader?.cancel(); await t.a.cancelAndFinishNow() } else { self.settle(t, old, t.early?.mark == self.loud ? t.early?.answer : nil) } } }
        if off { return }
        restarts = restarts.filter { Date().timeIntervalSince($0) < 30 } + [Date()]
        restarts.count > 3 ? problem("The microphone keeps cutting out. Press it again.") : begin()
    }
    #if TESTING
    static let nudge = ProcessInfo.processInfo.environment["JARVIS_NONUDGE"] == nil
    #else
    static let nudge = true
    #endif
    #if TESTING
    static let before = ProcessInfo.processInfo.environment["JARVIS_OLDWAIT"] != nil        // how it was until 30 December 2026, to compare
    /// Seconds since the last loud moment.
    var hushed: Double { Date().timeIntervalSince(loud) }
    func breakNow() { again() }
    var level0: Float { usual }
    func log2() -> String { String(format: "%.1f s after it took over, last sound %.1f s ago, last buffer %.1f s ago", cleanSince.map { Date().timeIntervalSince($0) } ?? -1, Date().timeIntervalSince(alive.last), Date().timeIntervalSince(lastSound)) }
    /// As if macOS's own way had just taken over.
    func pretendClean() { cleanSince = Date(); alive = Echo.Alive() }
    var isClean: Bool { cleanSince != nil }
    /// Gives sound to the change-over, and says which of the three it comes from afterwards.
    func pretend(_ l: [(String, Float)]) -> [String] {
        let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false)!, t = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!, c = AVAudioConverter(from: f, to: t)!
        source = .plain; return l.map { n, v in
            let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 2048)!; b.frameLength = 2048; for i in 0..<2048 { b.floatChannelData![0][i] = i % 2 == 0 ? v : -v }
            from(n == "bridge" ? .bridge : n == "clean" ? .clean : .plain, b, c, t, -1); return "\(source)"
        }
    }
    #endif
    /// The user pressed the square: finish the sentence they just said, then switch off.
    func finish() { guard on, clock != nil, closing == nil else { stop(); return }; closing = Date() }
    func toggle() { on ? stop() : begin() }
    func listen() { if !on { begin() } }
    /// Says whether these words are already a whole request that can be done at once, such as "open Steam".
    var instant: (String) -> Bool = { _ in false }
    /// It has just gone quiet after these words: whatever only looks things up may start.
    var ready: (String) -> Void = { _ in }
    /// Whether these words ask for a song by its name.
    var song: (String) -> Bool = { _ in false }
    /// The silence after such a request. Long enough for the breath before "by Drake".
    static let songWait = 0.6
    /// How long to wait in silence before a sentence counts as finished.
    static func patience(_ w: String) -> Double {
        if unfinished(w) { return 3.2 }
        return w.split(separator: " ").count > 12 ? 1.6 : 0.95        // long, rambling sentences get more time
    }
    /// The same, once the final listeners have heard the sentence too. It ends a whole sentence with a full stop or question mark.
    static func patience(_ w: String, whisper: String?) -> Double {
        guard let h = whisper, !h.isEmpty, h.split(separator: " ").count >= w.split(separator: " ").count - 1 else { return patience(w) }
        let l = h.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init), n = l.count, whole = ".?!".contains(h.last!) && !h.hasSuffix("..")
        if command(h) { return 0.5 }
        if unfinished(h) { return !whole || never.contains(l.last ?? "") ? 3.2 : hangs(l) ? 2.4 : 1.3 }
        if !whole { return n > 12 ? 1.6 : 0.95 }
        if n > 12 { return 1.5 }
        return ["so", "um", "uh", "like", "well", "basically", "i"].contains(l.first ?? "") ? 1.25 : n < 4 ? 0.7 : Model.commands(h) ? 0.8 : 1       // a whole order needs less time than somebody still working out what to say
    }
    /// "What's the weather in" still needs its place, while "What are you looking at" is whole.
    static func hangs(_ l: [String]) -> Bool {
        guard l.count > 1, let e = l.last, ["in", "at", "for", "from", "with", "about", "by", "on", "called"].contains(e) else { return ["open", "find", "search", "play", "call", "show"].contains(l.last ?? "") && l.count == 1 }
        if e == "on", Model.commands(l.joined(separator: " ")) { return false }        // "turn the lights on"
        let b = l[l.count - 2]; if b == "it", e == "in" || e == "at" { return true }        // "what time is it in"
        return !(["i", "we", "you", "it", "this", "that", "he", "she", "they", "them", "me"].contains(b) || b.hasSuffix("ing"))
    }
    /// Words a sentence never ends with.
    private static let never: Set<String> = ["and", "or", "but", "the", "a", "an", "to", "of", "my", "your", "then", "so", "if", "because", "like", "um", "uh", "er", "can", "just", "i", "i'm", "it's", "wanna", "gonna", "our", "their", "into", "than", "every"]
    /// Whole requests in a word or two. Nobody needs more time after these.
    static func command(_ s: String) -> Bool {
        ["yes", "yeah", "yep", "no", "nope", "ok", "okay", "stop", "next", "back", "pause", "continue", "enter", "undo", "close", "go back", "scroll down", "scroll up", "go on", "do it", "skip", "mute", "unmute"].contains(s.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")) || Model.stops(s)
    }
    private func begin() {
        session += 1; let s = session; on = true; usual = missed ? 0 : Voice.level(); anew = missed; missed = false; match = .uncertain; lastPCM = Data(); lock.withLock { near = Near(usual: usual); held = Held() }; room = []; first = (0, 0); closing = nil; ended = false; pending = 0; ears.warm(); speaker.warm()
        #if TESTING
        if let f = ProcessInfo.processInfo.environment["JARVIS_WAV"] { Task { @MainActor in await self.open(s, file: f) }; return }
        #endif
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async {
            guard self.session == s else { return }
            guard ok else { self.stop(); self.problem("To hear you, I need the microphone switched on."); return }
            Task { @MainActor in await self.open(s, file: nil) }
        } }
    }
    func stop() {
        if on { missed = lock.withLock { !near.sure && near.others > 0.8 } }
        on = false; session += 1; kept = []; clock?.invalidate(); quiet?.invalidate(); give = nil; bridge?.stop(); bridge = nil; cleanSince = nil; crossing = nil; clear = false
        if let e = engine { e.stop(); e.inputNode.removeTap(onBus: 0); engine = nil }
        lock.withLock { sink = nil; current = nil; waiting = [] }
        if let t = turn { turn = nil; t.feed.finish(); t.reader?.cancel(); Task { await t.a.cancelAndFinishNow() } }
        match = .uncertain; lastPCM = Data(); ears.rest(); speaker.rest(); level(0); state(false)
    }

    @MainActor private func open(_ s: Int, file: String?) async {
        guard session == s else { return }        // closed in the same instant: the microphone stays off
        do {
            // The microphone goes first. Getting the recogniser ready can take over a second, and what is said meanwhile waits for it.
            guard var fmt = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true) else { throw Fail("Voice isn't available on this Mac. You can type instead.") }
            if let file { play(file, fmt, s) } else { try microphone(s, fmt) }
            state(true); rest()
            guard SpeechTranscriber.isAvailable, let loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { throw Fail("Voice isn't available on this Mac. You can type instead.") }
            let first = Turn(loc)
            if let get = try await AssetInventory.assetInstallationRequest(supporting: [first.t]) {
                let slow = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.problem("Getting voice ready. This happens once.") }
                defer { slow.invalidate() }; try await get.downloadAndInstall()
            }
            guard session == s, let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [first.t]), session == s else { return }
            if best.sampleRate != fmt.sampleRate || best.commonFormat != fmt.commonFormat || best.channelCount != 1, file == nil {
                fmt = best; engine?.stop(); engine?.inputNode.removeTap(onBus: 0); lock.withLock { waiting = [] }; try microphone(s, fmt)
            }
            use(first, s)
            try await first.start?.value
            guard session == s else { return }
            rest()
            clock = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check(loc, s) } }
        } catch { if session == s { stop(); problem((error as? Fail)?.m ?? "Voice didn't start. Try again, or type instead.") } }
    }
    /// Points the microphone at a sentence. Sound waits in its queue until the recogniser is ready, so no words are lost.
    @MainActor private func use(_ t: Turn, _ s: Int) {
        // The last quarter second goes along too, in case the next word had just begun.
        let tail = Date().timeIntervalSince(loud) < 0.4 ? nil : turn.flatMap { o in Voice.buffer(lock.withLock { Data(o.sound.suffix(8000)) }) }
        if turn == nil { (t.top, t.voiced) = first; first = (0, 0) }        // said while the recogniser was still getting ready
        turn = t; peak = 0; lock.withLock { near.next() }
        lock.withLock {
            for b in (tail.map { [$0] } ?? []) + waiting { t.feed.yield(AnalyzerInput(buffer: b)); if let c = b.int16ChannelData { t.add(Data(bytes: c[0], count: Int(b.frameLength) * 2)) } }
            waiting = []; sink = t.feed; current = t
        }
        t.reader = Task { @MainActor [weak self] in
            do { for try await r in t.t.results {
                let w = String(r.text.characters), old = t.words
                if r.isFinal { t.sure += " " + w; t.guess = "" } else { t.guess = w }
                if t.words != old { t.changed = Date(); self?.lock.withLock { t.heardAny = true } }
                if let v = self, v.session == s, v.turn === t, !t.words.isEmpty, t.words != old, !Voice.distant(t.top, usual: v.usual, t.words) { v.clear = v.theirs(t); let w = Voice.tidy(t.words); v.partial(w); Ears.expect(w); v.rest() }
                if let v = self, v.turn === t, t.words.isEmpty, !old.isEmpty { v.nothing() }
            } } catch { self?.broke(t, s); throw error }
        }
        t.start = Task { @MainActor [weak self] in do { try await t.a.start(inputSequence: t.stream) } catch { self?.broke(t, s); throw error } }
    }
    @MainActor private func broke(_ t: Turn, _ s: Int) { guard session == s, turn === t, !Task.isCancelled else { return }; again() }
    #if TESTING
    static func sure(_ w: String, _ apple: String) -> Double { before ? 0 : Ahead.sure(w, apple) }
    #else
    static func sure(_ w: String, _ apple: String) -> Double { Ahead.sure(w, apple) }
    #endif
    /// A sentence is over when something was said and the room is quiet again. The final listeners hear it during the pause, and says how finished it sounds.
    @MainActor private func check(_ loc: Locale, _ s: Int) {
        guard session == s, let t = turn else { return }
        // Now and then a microphone stays on but goes silent for good.
        if engine != nil || bridge != nil, Date().timeIntervalSince(lastSound) > 4 { again(); return }
        // On some Macs that way may give nothing at all. Then the ordinary microphone comes back.
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_OLDSILENCE"] != nil { if let c = cleanSince, Date().timeIntervalSince(c) > 8, peak < 1e-7 { Echo.silent(); print("SILENCE old way", log2()); again(); return } }
        #endif
        // `peak` says nothing about that: it starts from zero with every sentence.
        if cleanSince != nil && alive.dead() && Date().timeIntervalSince(lastSound) < 1 || crossing.map({ Date().timeIntervalSince($0) > Echo.Alive.patience }) == true {
            #if TESTING
            print("SILENCE new way", log2())
            #endif
            Echo.silent(); Log.add("the mac's way gives silence"); again(); return
        }
        // Something began to play while eve was listening. Asked twice, as a short sound is over by then.
        if cleanSince == nil, give != nil, Date().timeIntervalSince(asked) > 1 { asked = Date(); let p = Echo.playing(); if p, played { clean(s) }; played = p }
        let still = Date().timeIntervalSince(t.changed), hush = Date().timeIntervalSince(loud), spoke = !t.words.isEmpty || t.voiced > 0.12
        if let c = closing {
            let waited = Date().timeIntervalSince(c)
            if waited > 8 || (pending == 0 && (ended || !spoke)) { stop(); return }
            if ended { return }
        }
        // Somebody spoke and then waited, far quieter than the user was last time, and nobody else has been heard: that may be another person at this Mac. From now on they count.
        if !spoke, usual > 0, cleanSince == nil, !Stage.on, Date().timeIntervalSince(strangers) > 120, lock.withLock({ !near.sure && near.others > 0.8 && near.calm > 0.9 }) { let least = lock.withLock { near.least }; bar = usual; usual = 0; anew = true; lock.withLock { near = Near(); near.least = least }; Log.add("somebody quieter"); return }
        guard spoke else { return }; clear = theirs(t)
        if t.told, t.early?.mark != loud { t.told = false; goesOn() }
        let quick = instant(Voice.tidy(t.words)) || (t.early?.mark == loud && t.whisper.map(instant) == true)
        if hush > 0.12, !t.words.isEmpty, t.seen != t.words { t.seen = t.words; t.primed = t.words; let w = Voice.tidy(t.words); t.song = song(w) && !Voice.unfinished(w); ready(w) }
        // Apple gives its last words only once it has heard enough silence. A bit of silence in advance brings them about 0.3 s sooner.
        if hush > 0.2, t.nudged != loud, spoke, Voice.nudge, let b = Voice.buffer(Data(count: 19200)) { t.nudged = loud; lock.withLock { _ = t.feed.yield(AnalyzerInput(buffer: b)) } }
        if t.early?.mark != loud, hush > 0.20 || (still > 0.8 && !t.words.isEmpty && t.early?.words != t.words) {
            let d = lock.withLock { t.said }, ask = Ears.Ask(), mark = loud
            t.early?.ask.end(); t.whisper = nil; t.both = nil; t.match = .uncertain; t.cleanPCM = nil
            let live = Voice.tidy(t.words), spk = self.speaker
            let answer = Task.detached(priority: .userInitiated) { () -> Ears.Final? in
                let iso = spk.isolate(d)
                await MainActor.run { if t.early?.ask === ask { t.match = iso.match; t.cleanPCM = iso.pcm } }
                if iso.match == .other, !Model.stops(live) { return nil }
                let pcm = iso.pcm.isEmpty ? d : iso.pcm
                return await self.ears.hear(pcm, live: live, ask) { w in Task { @MainActor in if t.early?.ask === ask { t.whisper = Voice.tidy(w) } } }
            }
            t.early = (mark, t.words, answer, ask)
            Task { @MainActor in let f = await answer.value.map { Voice.known($0, self.instant) }; if t.early?.ask === ask { t.both = f; if t.whisper == nil { t.whisper = Voice.tidy(f?.best ?? "") } } }
        }
        let fresh = t.early?.mark == loud ? t.whisper : nil, known = !t.words.isEmpty || fresh?.isEmpty == false
        // Apple's last words can come a second late. When the final listeners already have the whole request for a song, that is enough to go by; the words themselves are still checked at the end.
        let named = t.song && t.primed == t.words || fresh.map { song($0) && !Voice.unfinished($0) && (t.words.isEmpty || Voice.trust($0, t.words)) } == true
        if named, !t.song, let w = fresh, t.primed != w + t.words { t.primed = w + t.words; ready(w) }
        // People pause to think. Wait longer if the sentence sounds unfinished.
        let usually = quick ? 0.5 : Voice.patience(t.words, whisper: fresh), sure = fresh.map { Voice.sure($0, Voice.tidy(t.words)) } ?? 0
        let need = named ? min(usually, Voice.songWait) : min(usually, sure < Ahead.over ? usually : fresh.flatMap { Ahead.wait($0, Voice.tidy(t.words)) } ?? usually)
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_TRACE"] != nil { let l = "need \(need) named \(named) apple [\(t.words)] whisper [\(fresh ?? "-")]"; if l != t.trace { t.trace = l; print(String(format: "T %.2f still %.2f ", hush, still) + l) } }
        #endif
        if !t.told, closing == nil, !quick, fresh != nil, let f = t.both, case let w = Voice.tidy(f.best), need < 1.6, hush > (sure >= Ahead.start ? 0.15 : 0.32), !t.words.isEmpty, Voice.trust(w, t.words), !Voice.distant(t.top, usual: usual, w), t.match != .other || Model.stops(w) { t.told = true; match = t.match; soon(w, Voice.second(f, w, Voice.tidy(t.words))) }
        guard (known && hush > need) || (!t.words.isEmpty && still > need + 1.5) || (closing.map { hush > 0.35 || Date().timeIntervalSince($0) > 1 } ?? false) else { return }
        if closing != nil { ended = true }; pending += 1
        #if TESTING
        log("sentence over (quiet for \(String(format: "%.1f", hush))s)")
        #endif
        let early = t.early?.mark == loud ? t.early?.answer : nil
        if early == nil { t.early?.ask.end() }
        use(Turn(loc), s); t.feed.finish(); settle(t, s, early)
    }
    /// Gets the final words of a finished sentence from both listeners, and hands them over.
    @MainActor private func settle(_ t: Turn, _ s: Int, _ early: Task<Ears.Final?, Never>?) {
        Task { @MainActor in
            defer { if session == s { pending -= 1 } }
            do { try await t.start?.value; try await t.a.finalizeAndFinishThroughEndOfInput(); try await t.reader?.value } catch {}
            guard session == s || kept.contains(s) else { return }
            let apple = Voice.tidy(t.words)
            let rawPCM = self.lock.withLock { t.said }
            let iso: Speaker.Result
            if let clean = t.cleanPCM {
                iso = Speaker.Result(pcm: clean, match: t.match, score: 0)
            } else {
                let spk = self.speaker
                iso = await Task.detached(priority: .userInitiated) { spk.isolate(rawPCM) }.value
            }
            guard session == s || kept.contains(s) else { return }
            self.match = iso.match
            let heardPCM = iso.pcm.isEmpty ? rawPCM : iso.pcm
            self.lastPCM = iso.match == .other ? Data() : heardPCM
            func hand(_ a: String, _ b: String, _ f: Ears.Final? = nil) {
                let more = f ?? (early == nil ? nil : t.both); clear = theirs(t); doubt = f?.maybe.map { (a, Voice.tidy($0)) }
                var l: [String] = []; for x in [a, b, more?.best ?? "", more?.maybe ?? ""] + (more?.all ?? []) + [apple] { let y = Voice.tidy(x); if !y.isEmpty, !l.contains(y) { l.append(y) } }
                versions = l; heard(a, b)
            }
            func hand(_ g: Ears.Final) { let f = Voice.known(g, instant), w = Voice.tidy(f.best); hand(w, Voice.second(f, w, apple), f) }
            guard !apple.isEmpty else {
                // Apple can miss a single short word. The final one alone is trusted only with the few it can't have made up from noise.
                if iso.match == .other { nothing(); return }
                var g = await early?.value; if g == nil, !ears.there { g = await ears.hear(heardPCM, live: "") }; let w = Voice.tidy(g?.first ?? ""), two = !ears.there || !Voice.murmur(w) || (g?.all.filter { Ahead.same($0, w) }.count ?? 0) > 1; two && Voice.command(w) && !Voice.distant(t.top, usual: usual, w) ? hand(w, "") : nothing(); return
            }
            // If the user really has gone quieter, this soon lets them through again.
            let whose = owner(apple, ""), forEve = whose == .yes
            // They got their chance, and weren't talking to eve: back to how loud the user is, for a while.
            if whose == .no, bar > 0, usual == 0 { usual = bar; bar = 0; strangers = Date(); lock.withLock { near.usual = usual }; Log.add("not the user") }
            if iso.match == .other, !Model.stops(apple), !Meant.named(apple) { Log.add("other voice ignored"); nothing(); return }
            if forEve { bar = 0 }
            if Voice.distant(t.top, usual: usual, apple) { if forEve { usual *= 0.9; lock.withLock { near.usual = usual } }; nothing(); return }
            if forEve { usual = max(min(t.top, 0.3), usual * 0.8); lock.withLock { near.usual = usual; near.sure = true }; Voice.keep(usual, cleanSince != nil) }
            #if TESTING
            log("apple done")
            #endif
            // One or two words are where the fast guesses go wrong. Unless it is a word eve knows, it is heard again before anything is done.
            // What it surely knows is done at once. Only when both of the others are there already, and agree on something else it knows, do they win.
            let done = early == nil ? nil : t.both, better = done.flatMap { f -> Ears.Final? in let w = Voice.tidy(f.best); return f.agreed && !Ahead.same(w, apple) && Voice.trust(w, apple) && Ears.calm(w, apple) && (Voice.command(w) || instant(w)) ? f : nil }
            if !ears.there, Voice.command(apple) { if let better { hand(better) } else { hand(apple, "") }; return }        // a word it knows, heard as such
            if !ears.there, apple.split(separator: " ").count < 3 {
                var f = await early?.value; if f == nil { f = await ears.hear(heardPCM, live: apple) }
                guard session == s || kept.contains(s) else { return }
                if let f, Voice.trust(f.best, apple) { Voice.hum(f.best) ? nothing() : hand(f); return }
            }
            if instant(apple) { if let better { hand(better) } else { hand(apple, "") }; return }
            if early != nil, let w = t.both.map({ Voice.tidy($0.best) }) ?? t.whisper, instant(w), Voice.trust(w, apple), t.both != nil || Ears.calm(w, apple) { hand(w, apple); return }
            // A song by its name: both versions are looked at later, so nothing is listened to a second time.
            if song(apple), !Voice.unfinished(apple) {
                let w = t.both.map { Voice.tidy($0.best) } ?? t.whisper
                if let w, song(w), Voice.trust(w, apple), Voice.plain(w).last == Voice.plain(apple).last { hand(w, apple) } else { hand(apple, w ?? "") }; return
            }
            // Whisper can be slow to wake up. After three seconds, Apple's words are good enough.
            let last = Voice.plain(apple).last, slow = Task { () -> Ears.Final? in
                // A sentence can end so quietly that the early answer missed it. Then none of them has the last word, and they listen again.
                if let f = await early?.value, f.all.contains(where: { Voice.plain(Voice.tidy($0)).last == last }) { return f }
                return await ears.hear(heardPCM, live: apple)
            }
            let f = await Ears.within(3, slow)
            guard session == s || kept.contains(s) else { return }
            if let f, Voice.trust(f.best, apple) { hand(f) } else { Voice.hum(apple) ? nothing() : hand(apple, "") }
        }
    }
    /// The other version to go by: another listener's, or else what was understood while the user talked.
    private static func second(_ f: Ears.Final, _ best: String, _ apple: String) -> String { let o = tidy(f.other); return o.isEmpty || o == best ? apple : o }
    private static func plain(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    /// A hum, not a request.
    static func hum(_ s: String) -> Bool { plain(s).allSatisfy { ["mhm", "hmm", "hm", "mm", "mmm", "um", "uh", "uhm", "ah", "oh", "er"].contains($0) } }
    /// Whisper can invent a sentence out of noise, so it must roughly match how much was really said.
    /// "Turn on live mode" is nothing eve can do, and "Turn on light mode" is. When one listener heard something eve knows and the chosen version is nearly that, it was that.
    static func known(_ f: Ears.Final, _ instant: (String) -> Bool) -> Ears.Final {
        let b = tidy(f.best), n = Ears.plain(b); guard n.count > 1, n.count < 14, !instant(b) else { return f }
        for v in f.all.prefix(5) where !Ahead.same(v, b) {
            let w = tidy(v), m = Ears.plain(w), close = Ears.close(m, n), heard = f.all.prefix(5).filter { Ahead.same($0, v) }.count
            guard m.count == n.count && close >= 0.6 || heard > 1 && close >= 0.5 && abs(m.count - n.count) < 2, Ears.calm(w, b), Ears.calm(b, w), instant(w) else { continue }
            var g = f; g.best = v; g.other = f.best; return g
        }
        return f
    }
    /// What the strong listener writes for a hum or for nothing at all. "Stop" and "pause" it never makes up.
    static func murmur(_ s: String) -> Bool { ["yeah", "yes", "yep", "yup", "okay", "ok", "no", "right", "so", "well", "oh", "hey", "hello", "hi", "thanks", "thank you", "sure", "bye", "good", "cool", "alright", "all right"].contains(plain(s).joined(separator: " ")) || hum(s) }
    static func trust(_ w: String, _ apple: String) -> Bool {
        let a = apple.split(separator: " ").count, b = w.split(separator: " ").count, l = w.lowercased()
        if b == 0 || b > a * 2 + 3 || a > b * 2 + 3 { return false }
        // From a cough or a hum it can make up a whole request, so one of the few words heard must match.
        if a < 3, b > a + 1, Set(plain(w)).isDisjoint(with: plain(apple)) { return false }
        return !["thanks for watching", "thank you very much", "thank you for watching", "subscribe", "mac assistant", "welcome to my channel"].contains { l.contains($0) && !apple.lowercased().contains($0.prefix(5)) }
    }
    static func unfinished(_ s: String) -> Bool {
        if s.split(separator: " ").last?.contains(where: \.isNumber) == true { return false }
        // "Hello Eve" and "open it please" are finished; "Hey Eve" is only the start.
        let all = s.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" })
        if all.count > 1, all.last == "please" || (["jarvis", "eve"].contains(all.last) && !["hey", "ok", "okay", "so", "um", "yo"].contains(all[all.count - 2])) || command(s) { return false }
        if all.count == 1, command(s) { return false }
        if all.count == 1, all[0] == "call" { return true }
        if all.count > 1, all.last == "called" { return !["what", "what's", "whats", "how", "who", "who's", "is", "was"].contains(all[0]) }        // "make a folder called"
        guard let l = s.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).last else { return false }
        // "tell me what you find" is finished; "open" or "can you find" is not.
        if ["open", "find", "search", "play", "make", "show", "tell", "put", "know", "said", "called", "need", "want", "have", "are", "is"].contains(String(l)), s.split(separator: " ").count > 4 { return false }
        return ["and", "or", "but", "the", "a", "an", "to", "of", "in", "on", "for", "with", "my", "your", "then", "so", "if", "because", "like", "um", "uh", "er", "can", "please", "i", "it's", "is", "that", "open", "find", "search", "play", "jarvis", "eve", "hey",
                "just", "maybe", "about", "from", "at", "as", "when", "where", "which", "who", "how", "want", "wanna", "gonna", "need", "have", "thinking", "actually", "basically", "called", "some", "any", "every", "was", "were", "are", "i'm", "there's", "could", "would", "should", "will", "make", "show", "tell", "put", "than", "into", "by", "also", "okay", "well", "literally", "really", "said", "know", "mean", "we", "they", "he", "she", "its", "our", "their"].contains(String(l))
    }
    private func push(_ b: AVAudioPCMBuffer) {
        guard let c = b.int16ChannelData, b.format.sampleRate == 16000 else { lock.withLock { sink == nil ? waiting.append(b) : (_ = sink?.yield(AnalyzerInput(buffer: b))) }; return }
        let d = Data(bytes: c[0], count: Int(b.frameLength) * 2)
        lock.withLock {
            guard let k = sink else { waiting.append(b); if waiting.count > 700 { waiting.removeFirst() }; return }
            k.yield(AnalyzerInput(buffer: b)); current?.add(d)
        }
    }
    static func buffer(_ d: Data) -> AVAudioPCMBuffer? {
        guard d.count > 1, let f = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true), let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(d.count / 2)) else { return nil }
        b.frameLength = b.frameCapacity; d.withUnsafeBytes { _ = memcpy(b.int16ChannelData![0], $0.baseAddress!, d.count / 2 * 2) }; return b
    }
    /// Every bit of sound comes through here, always from one thread: cleaned, then only the user let through.
    private var cleaner: Cleaner?, near = Near(), held = Held(), gain: Float = 1
    /// How loud it was, and for how long, before there was a sentence to put it with.
    private var first: (top: Float, voiced: Double) = (0, 0)
    /// Keeps the last moments before the user got loud enough. A sentence often starts softly, like the "pl" of "play", and those moments go in front of it.
    /// While they talk nothing waits here, so the recogniser gets every sound at once. Anybody else becomes silence, just as `Near` has it.
    struct Held {
        static let before = 0.35
        private var line: [(b: AVAudioPCMBuffer, secs: Double)] = [], open = 0.0
        mutating func take(_ b: AVAudioPCMBuffer, _ talking: Bool) -> [AVAudioPCMBuffer] {
            let secs = Double(b.frameLength) / b.format.sampleRate; open = talking ? Near.hang : max(0, open - secs)
            if open > 0 { defer { line = [] }; return line.map(\.b) + [b] }
            line.append((b, secs)); while line.count > 1, line.reduce(0, { $0 + $1.secs }) - line[0].secs >= Held.before { line.removeFirst() }
            guard let q = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength), let p = q.floatChannelData else { return [] }
            q.frameLength = b.frameLength; memset(p[0], 0, Int(b.frameLength) * 4); return [q]
        }
    }
    /// The same sound again, for `Near`, which wipes what isn't the user.
    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let o = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength), let p = o.floatChannelData, let q = b.floatChannelData else { return nil }
        o.frameLength = b.frameLength; memcpy(p[0], q[0], Int(b.frameLength) * 4); return o
    }
    /// Nothing the user said got through last time. They may have moved away or speak softly now, so the next time starts without knowing how loud they are.
    private var missed = false, anew = false
    /// How loud the user was before somebody quieter got a chance, and when those turned out to be talking to somebody else.
    private var bar: Float = 0, strangers = Date.distantPast
    private func take(_ raw: AVAudioPCMBuffer, _ conv: AVAudioConverter, _ fmt: AVAudioFormat, _ s: Int) {
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_OLDEARS"] != nil {        // how it was before, to compare
            var q: Float = 0; for i in 0..<Int(raw.frameLength) { q += raw.floatChannelData![0][i] * raw.floatChannelData![0][i] }
            if let c = Voice.convert(raw, conv, fmt) { push(c) }; measure(sqrt(q / Float(max(1, raw.frameLength))), Double(raw.frameLength) / raw.format.sampleRate, s, true); return
        }
        #endif
        if gain != 1, let p = raw.floatChannelData?[0] { for i in 0..<Int(raw.frameLength) { p[i] = max(-1, min(1, p[i] * gain)) } }
        let b = cleaner?.clean(raw) ?? raw, n = Int(b.frameLength); guard n > 0, let p = b.floatChannelData?[0] else { return }
        var sum: Float = 0; for i in 0..<n { sum += p[i] * p[i] }
        let v = sqrt(sum / Float(n)), spare = Voice.copy(b) ?? b, sound = Echo.sounds(raw)
        #if TESTING
        let old = ProcessInfo.processInfo.environment["JARVIS_OLDHOLD"] != nil
        #else
        let old = false
        #endif
        let got = lock.withLock { () -> (out: [AVAudioPCMBuffer], talking: Bool) in let g = near.take(spare, v); return old ? g : (held.take(raw, g.talking), g.talking) }        // the filter says who is talking; the recogniser gets the sound as it was, which it understands better
        for o in got.out { if let c = Voice.convert(o, conv, fmt) { push(c) } }
        measure(v, Double(n) / raw.format.sampleRate, s, got.talking, sound)
    }
    private func measure(_ v: Float, _ secs: Double, _ s: Int, _ talking: Bool, _ sound: Bool = true) {
        DispatchQueue.main.async {
            guard self.session == s else { return }
            self.lastSound = Date(); self.alive.hear(sound); self.peak = max(v, self.peak * 0.995)
            // The quietest moment of the last three seconds is the room itself: a fan is not speech.
            self.room.append((Date(), v)); self.room.removeAll { $0.0.timeIntervalSinceNow < -3 }
            let hum = min((self.room.map(\.1).min() ?? 0) * 2, self.peak * 0.4)
            if talking, v > max(0.004, self.peak * 0.15, hum) { self.loud = Date(); if v > 0.006 { if let t = self.turn { t.voiced += secs } else { self.first.voiced += secs } } }
            if let t = self.turn { t.top = max(v, t.top) } else { self.first.top = max(v, self.first.top) }
            self.level(talking ? min(1, v * 9) : 0)
        }
    }

    private func microphone(_ s: Int, _ fmt: AVAudioFormat) throws {
        // With no microphone, macOS still gives a normal-looking format. Listening to it fails in a way Swift can't catch, and the next key press then stops the whole app.
        guard AVCaptureDevice.default(for: .audio) != nil else { throw Fail("I can't find a microphone. You can type instead.") }
        let e = AVAudioEngine(), node = e.inputNode, f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0, let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: f.sampleRate, channels: 1, interleaved: false), let conv = AVAudioConverter(from: mono, to: fmt) else { throw Fail("I can't find a microphone.") }
        conv.primeMethod = .none; gain = Voice.boost(); lock.withLock { near.least = 0.004 * gain }
        node.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in
            guard let v = self, let c = b.floatChannelData, b.frameLength > 0, let m = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: b.frameLength) else { return }
            m.frameLength = b.frameLength; memcpy(m.floatChannelData![0], c[0], Int(b.frameLength) * 4)
            v.from(.plain, m, conv, fmt, s)
        }
        cleaner = Cleaner(mono); engine = e; lastSound = Date(); e.prepare(); do { try e.start() } catch { throw Fail("The microphone didn't start. Try again.") }
        give = { [weak self] m, from in self?.from(from, m, conv, fmt, s) }; way = mono; asked = Date(); played = false; line.sync { source = .plain }
        if Echo.playing() { clean(s) }
    }

    // MARK: Over the Mac's own sound
    /// The faintest sound that counts then. A person at the Mac has measured 0.017, and what is left of a song mostly under 0.005.
    static let faint: Float = 0.005
    private enum Source { case plain, bridge, clean }
    /// Where the sound comes from right now. Only ever one of them, and only looked at in `line`.
    private var source = Source.plain; private let line = DispatchQueue(label: "eve.mic")
    private var give: ((AVAudioPCMBuffer, Source) -> Void)?, way: AVAudioFormat?, bridge: Echo.Bridge?, asked = Date.distantPast, played = false
    /// Since when the Mac's own sound is taken out.
    private var cleanSince: Date?
    /// Since when macOS's own way has been running without a sound from it. The second recorder goes on until there is one.
    private var crossing: Date?
    private var alive = Echo.Alive()
    /// What was heard last was surely the user, and not a song from this Mac.
    private(set) var clear = false
    private func theirs(_ t: Turn) -> Bool { Echo.theirs(since: cleanSince, top: t.top, usual: usual) }
    /// Changes over, without missing a word: first the second recorder, then macOS's own way of taking the sound out.
    private func clean(_ s: Int) {
        guard session == s, bridge == nil, cleanSince == nil, !Echo.broken, let give, let way, way.sampleRate == 48000 else { return }
        bridge = Echo.Bridge(way) { give($0, .bridge) }
        guard let bridge else { Echo.broken = true; return }; bridge.start()
    }
    private func from(_ f: Source, _ b: AVAudioPCMBuffer, _ conv: AVAudioConverter, _ fmt: AVAudioFormat, _ s: Int) {
        line.sync {
            if f != source {
                switch (source, f) {
                case (.plain, .bridge): source = f; DispatchQueue.main.async { self.crossed(s) }
                case (.bridge, .clean) where !Echo.sounds(b): return
                case (.bridge, .clean):
                    // How loud people come out this way differs a lot, so there is a level of its own for it, and until that is known nearly everything counts.
                    let u = anew ? 0 : Voice.level(true); source = f; gain = 1; lock.withLock { near.usual = u; near.sure = false; near.least = Voice.faint }
                    DispatchQueue.main.async { guard self.session == s else { return }; self.bridge?.stop(); self.bridge = nil; self.cleanSince = Date(); self.crossing = nil; self.alive = Echo.Alive(); self.usual = u; self.peak = 0; self.room = []; Log.add("hears past the mac's sound") }
                default: return
                }
            }
            take(b, conv, fmt, s)
        }
    }
    private func revive(_ e: AVAudioEngine, _ left: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard self.on, self.engine === e, self.bridge != nil, !e.isRunning else { return }
            if (try? e.start()) != nil { return }
            if left > 0 { self.revive(e, left - 1) } else { e.inputNode.removeTap(onBus: 0); self.engine = nil; self.missed(self.session) }
        }
    }
    /// It couldn't be started just now. The second recorder goes on listening, and a little later it is tried again.
    private func missed(_ s: Int) {
        Echo.broken = true; Log.add("can't take out the mac's sound yet")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { guard self.session == s, self.bridge != nil, self.engine == nil, self.cleanSince == nil, !Echo.broken else { return }; self.crossed(s) }
    }
    private func crossed(_ s: Int) {
        guard session == s, let give, let way else { return }
        if let e = engine { engine = nil; e.stop(); e.inputNode.removeTap(onBus: 0) }
        DispatchQueue.global(qos: .userInitiated).async {
            let e = try? Echo.microphone(way) { give($0, .clean) }
            DispatchQueue.main.async {
                guard self.session == s else { e?.stop(); e?.inputNode.removeTap(onBus: 0); return }
                // The second recorder is a microphone too, so it simply goes on.
                if e == nil { self.missed(s) } else if self.cleanSince == nil { self.crossing = Date() }; self.engine = e; if let e, !e.isRunning { self.revive(e, 3) }
            }
        }
    }
    private static func convert(_ b: AVAudioPCMBuffer, _ c: AVAudioConverter, _ fmt: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * fmt.sampleRate / b.format.sampleRate) + 64) else { return nil }
        var given = false
        c.convert(to: o, error: nil) { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return b }
        return o.frameLength > 0 ? o : nil
    }

    /// Fixes names the recogniser is known to get wrong.
    static func tidy(_ s: String) -> String {
        // A breath before "by Drake" becomes a full stop, and then it no longer reads as one request.
        var o = s.replacingOccurrences(of: #"^((?:(?:hey|hi|ok|okay),? )?(?:(?:eve|jarvis),? )?(?:please )?(?:play|put on)\b[^.?!]*[^.?!,\s])\s*[.,?!…]+ by (?=\w)"#, with: "$1 by ", options: [.regularExpression, .caseInsensitive])
        for (bad, good) in [("(stig|stag|steg) ?man\\b", "stickman"), ("stick man", "stickman"), ("(jervis|jarvis's|jarvus)(?=[ ,.!?]|$)", "Jarvis"), ("^(hey|hi|hello|okay|ok),? travis(?=[ ,.!?]|$)", "$1 Jarvis"), ("they,? jarvis", "Hey Jarvis"), ("^(hey|hi|hello|okay|ok),? (eves|ev|ive|heave|eave|eeve)(?=[ ,.!?]|$)", "$1 Eve"), ("^(hey|hi|hello|ok|okay),? (steve|eva|yves)(?=[ .!?]*$|,? (?:open|play|what|what's|who|how|when|where|why|can|could|turn|set|find|search|show|stop|close|please|make|tell|send|call|remind)\\b)", "$1 Eve"), ("(roadblocks?|row ?blocks?|robloks)(?= (?:studio|games?|videos?|avatars?|gift cards?)\\b)", "Roblox"), ("(?<=^|\\b(?:open|play|launch|start|close|quit|install|download|update|on|in|up|youtube for) )(roadblocks?|row ?blocks?|robloks)\\b(?! (?:near|ahead|around|between|today|along|at|and|on|to|in|example|examples|meeting)\\b)", "Roblox"), ("geometry (dish|-?dashed|cash)", "Geometry Dash"), ("geometry ?[-–—]+(?=\\s*[.!?]?$)", "Geometry Dash"), ("mine craft\\b", "Minecraft"), ("(mino|mini|minor ?)(craft|crat|graft)\\b", "Minecraft"), ("ja(vez|vis|rvez)", "Jarvis"), ("(roblex|roblic|roblick?s?|robnett?|roblett)(?= studio)", "Roblox")] {
            o = o.replacingOccurrences(of: "\\b" + bad, with: good, options: [.regularExpression, .caseInsensitive])
        }
        return o
    }
    /// Switches the mic off after a minute of silence.
    private func rest() { quiet?.invalidate(); quiet = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.working() == true ? self?.rest() : self?.stop() } }

    private func play(_ path: String, _ fmt: AVAudioFormat, _ s: Int) {
        #if TESTING
        // Plays a recording through the same steps as the microphone, at real speed.
        gain = Voice.boost(); lock.withLock { near.least = 0.004 * gain }
        Task.detached {
            let f = try! AVAudioFile(forReading: URL(fileURLWithPath: path)), c = AVAudioConverter(from: f.processingFormat, to: fmt)!; c.primeMethod = .none; self.cleaner = Cleaner(f.processingFormat)
            while f.framePosition < f.length, self.session == s {
                let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 2048)!; try! f.read(into: b, frameCount: 2048)
                self.take(b, c, fmt, s)
                try? await Task.sleep(nanoseconds: UInt64(2048 / f.processingFormat.sampleRate * 0.97e9))
            }
        }
        #endif
    }
}
