import AVFoundation
import Speech

/// Listens to each finished sentence again, with everything this Mac has: the strong listener once it is there, and Apple's two.
final class Ears {
    private let strong = Strong.shared
    /// The strong listener is ready to answer. Until then, and on a Mac without it, Apple's own two do it.
    var there: Bool {
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_NOEARS"] != nil { return false }
        #endif
        return strong.ready
    }
    /// What one listener made of a recording: its words, its other guesses as whole sentences, and how sure it was, from 0 to 1: of the word it doubted most, and on average.
    struct Take: Sendable { var words = "", others: [String] = [], sure = 0.0, mean = 0.0, from = "" }
    /// What all of them made of it together. `first`: how the strong listener, or Apple's usual one, wrote it. `agreed`: two different listeners wrote the same.
    /// `maybe`: it could also be this place; worth asking before going by it. Nothing is changed to it.
    struct Final: Sendable { var best = "", other = "", first = "", all: [String] = [], agreed = false, maybe: String? }
    private struct Piece: Sendable { let words: String, others: [String], sure: [Double] }

    // MARK: Apple's two listeners
    /// While someone talks, the recogniser guesses fast, and makes "Back" out of "next". Given the whole recording at once it is right far more often, in about a tenth of a second.
    static func speech(_ pcm: Data) async -> Take? {
        guard let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return nil }
        let t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [.transcriptionConfidence])
        return await listen(t, pcm, nil, "speech") { var o: [Piece] = []; for try await r in t.results where r.isFinal { o.append(piece(r.text, r.alternatives)) }; return o }
    }
    /// The Mac's dictation is another model with other mistakes, better at names and accents, and it can be told which words to expect.
    static func dictation(_ pcm: Data, _ words: [String]) async -> Take? {
        guard let l = await extra.ready() else { return nil }
        let set = extra.take(words) ?? Primed(l, words), t = set.t
        let r = await listen(t, pcm, set, "dictation") { var o: [Piece] = []; for try await r in t.results where r.isFinal { o.append(piece(r.text, r.alternatives)) }; return o }
        if r != nil { extra.worked(true) }; return r        // what wasn't there in time is counted where it was waited for
    }
    /// Taking in the words to expect is the slow part, about a quarter of a second for sixty. So it is done while the user is still talking, and hearing the sentence then takes 0.2 s.
    private final class Primed: @unchecked Sendable {
        let words: [String], t: DictationTranscriber, a: SpeechAnalyzer; private(set) var done: Task<Void, Error>!
        init(_ l: Locale, _ w: [String]) {
            words = w; t = DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [.transcriptionConfidence]); a = SpeechAnalyzer(modules: [t], options: Ears.stay)
            done = Task { [a] in
                if !w.isEmpty { let x = AnalysisContext(); x.contextualStrings[.general] = w; try await a.setContext(x) }
                try await a.prepareToAnalyze(in: AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true))
            }
        }
        func drop() { done.cancel(); Task { [a] in await a.cancelAndFinishNow() } }
    }
    /// What was understood so far says which words may come. Called while the user talks; returns at once.
    static func expect(_ live: String) { extra.expect(Hints.words(for: live)) }
    private static func piece(_ t: AttributedString, _ a: [AttributedString]) -> Piece { Piece(words: String(t.characters), others: a.map { String($0.characters) }, sure: t.runs.compactMap(\.transcriptionConfidence)) }
    /// Keeps the model in memory for a while, as macOS sees fit, so the next sentence needn't wait for it.
    private static let stay = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering)
    private static func listen(_ m: any SpeechModule, _ pcm: Data, _ set: Primed?, _ from: String, _ read: @escaping @Sendable () async throws -> [Piece]) async -> Take? {
        guard pcm.count > 3200, pcm.count <= 640_000, !Task.isCancelled else { return nil }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [m]), f.sampleRate == 16000, f.commonFormat == .pcmFormatInt16, f.channelCount == 1, let b = Voice.buffer(Data(count: 8000) + pcm + Data(count: 48_000)) else { return nil }        // a word needs quiet around it
        let a = set?.a ?? SpeechAnalyzer(modules: [m], options: stay), (s, c) = AsyncStream<AnalyzerInput>.makeStream()
        return await withTaskCancellationHandler {
            let reader = Task { try await read() }
            do {
                try await set?.done.value
                try await a.start(inputSequence: s); c.yield(AnalyzerInput(buffer: b)); c.finish(); try await a.finalizeAndFinishThroughEndOfInput()
                let p = try await reader.value; return Take(words: neat(p.map(\.words).joined()), others: Rescore.versions(p.map { [$0.words] + $0.others }).map(neat), sure: p.flatMap(\.sure).min() ?? 0, mean: p.flatMap(\.sure).reduce(0, +) / Double(max(1, p.flatMap(\.sure).count)), from: from)
            } catch { reader.cancel(); await a.cancelAndFinishNow(); return nil }
        } onCancel: { Task { await a.cancelAndFinishNow() } }
    }
    private static func neat(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    static func plain(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }

    /// Whether the dictation model is on this Mac. If not, macOS fetches it quietly (Apple's own download, no account and nothing to press), and until then eve hears as she always did.
    private final class Extra: @unchecked Sendable {
        private let l = NSLock(); private var loc: Locale?, busy = false, last = Date.distantPast, fails = 0
        func ready() async -> Locale? {
            #if TESTING
            if ProcessInfo.processInfo.environment["JARVIS_NODICT"] != nil { return nil }
            #endif
            let known = l.withLock { () -> (Locale?, Bool) in fails > 2 ? (nil, true) : (loc, false) }
            if known.1 { return nil }; if let k = known.0 { return k }
            guard let x = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return nil }
            guard await DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == x.identifier(.bcp47) }) else { return nil }
            l.withLock { loc = x }; return x
        }
        private var next: Primed?
        func take(_ w: [String]) -> Primed? { l.withLock { guard let n = next, n.words == w else { return nil }; next = nil; return n } }
        func expect(_ w: [String]) {
            let old = l.withLock { () -> Primed? in guard let x = loc, fails < 3, next?.words != w else { return nil }; let o = next; next = Primed(x, w); return o }; old?.drop()
        }
        func rest() { let o = l.withLock { () -> Primed? in defer { next = nil }; return next }; o?.drop() }
        /// Three times nothing in a row: leave it be until the next time eve starts listening.
        func worked(_ ok: Bool) { l.withLock { fails = ok ? 0 : fails + 1 } }
        /// Called when listening starts. Never waited for.
        func prepare() {
            guard l.withLock({ () -> Bool in if busy { return false }; busy = true; fails = 0; return true }) else { return }
            Task.detached(priority: .utility) { [self] in
                defer { l.withLock { busy = false } }
                if let x = await ready() {
                    let t = DictationTranscriber(locale: x, contentHints: [], transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [.transcriptionConfidence]), a = SpeechAnalyzer(modules: [t], options: Ears.stay)
                    try? await a.prepareToAnalyze(in: AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)); await a.cancelAndFinishNow(); return
                }
                #if !TESTING
                guard l.withLock({ () -> Bool in guard Date().timeIntervalSince(last) > 900 else { return false }; last = Date(); return true }), let x = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return }
                let t = DictationTranscriber(locale: x, contentHints: [], transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
                do { try await AssetInventory.assetInstallationRequest(supporting: [t])?.downloadAndInstall(); Log.add("second listener ready") } catch { Log.add("second listener not there yet") }
                #endif
            }
        }
    }
    private static let extra = Extra()
    /// Gets the lists of places and words ready, once, before the first sentence needs them.
    private static let lists: Void = { DispatchQueue.global(qos: .utility).async { Cities.ready(); _ = Rescore.best([("open mail", "speech"), ("open nail", "dictation")]) } }()

    // MARK: One answer out of several
    /// Puts the versions together. `a`: the strong listener or Apple's usual one, `b`: dictation, `c`: Apple's usual listener next to the strong one, `live`: what was understood while the user talked.
    static func join(_ a: Take, _ b: Take?, _ c: Take? = nil, live: String) -> Final {
        let x = lone(a.words), b = b.map { b in var o = b; o.words = tail(b.words, c.map { $0.words.lowercased().hasSuffix("don't.") || $0.words.lowercased().hasSuffix("don't") } == true ? "" : x); o.others = b.others.map { tail($0, x) }; return o }, y = lone(b?.words ?? ""), base = pick(x, a, y, b, c?.words ?? live)
        var all: [(words: String, from: String)] = [(base, base == x ? a.from : "dictation")]
        for v in [(x, a.from), (y, "dictation"), (c?.words ?? "", "speech"), (live, "live")] + a.others.map({ ($0, a.from + "-alt") }) + (b?.others ?? []).map({ ($0, "dictation-alt") }) where !v.0.isEmpty && !all.contains(where: { $0.words == v.0 && $0.from == v.1 }) { all.append(v) }
        var f = Final(best: base, first: x, all: all.map(\.words), agreed: !y.isEmpty && Ahead.same(x, y))
        guard !base.isEmpty else { return f }
        // Nothing to repair in a word or two that eve knows.
        if !Voice.command(base) {
            // With the strong one, choosing again made more of them wrong than right.
            if !f.agreed, (a.from != "strong" || (a.sure > 0 && a.sure < 0.65)), let r = Rescore.best(all), calm(r, base) { f.best = r }
            if let p = Cities.fix(f.best, others: f.all.filter { $0 != f.best }) { if p.sure { if calm(p.text, f.best) { f.best = p.text } } else if !Ahead.same(p.text, f.best) { f.maybe = p.text } }
        }
        f.best = ended(f.best, as: x)
        f.other = ([f.maybe ?? "", y, x, c?.words ?? ""].first { !$0.isEmpty && !Ahead.same($0, f.best) }) ?? ""; return f
    }
    /// The better of the two whole versions. Measured on 1600 recordings: dictation is right more often, except in the cases below. Mixing them word by word, or voting with all the guesses, did worse.
    private static func pick(_ x: String, _ a: Take, _ y: String, _ b: Take?, _ third: String) -> String {
        if x.isEmpty { return y.isEmpty || !third.isEmpty && !calm(y, third) ? third : y }
        guard let b, !y.isEmpty else { return a.from == "strong" && plain(third).count >= max(1, plain(x).count - 1) && !calm(x, third) && calm(third, x) ? third : x }        // no dictation: the strong one alone deletes nothing
        if Ahead.same(x, y) { return x }        // the same words: with its commas and capitals
        if Voice.command(x), plain(y).count == 1 || calm(x, y) || Model.stops(x) { return x }; if Voice.command(y), plain(x).count < 3, calm(y, x) || Model.stops(y) { return y }
        if !calm(y, x) { return x }; if !calm(x, y) { return y }        // never the version that deletes, sends or buys when the other doesn't
        // The strong one is right far more often, and knows when it isn't sure. Then Apple's two win if they wrote the same, or else the version that is closest to what all three heard.
        if a.from == "strong" {
            if a.mean < 0.93, Ahead.same(third, y) { return y }; guard a.mean < 0.9, !third.isEmpty else { return x }
            let all = [x, y, third], w = all.map(plain), votes = w.indices.map { i in w.reduce(0) { $0 + close(w[i], $1) } + (i == 1 ? 0.1 : 0) }        // dictation knew which names to expect
            let best = all[votes.indices.max { votes[$0] < votes[$1] }!]; return calm(best, x) && calm(best, y) ? best : x
        }
        if Ahead.same(third, y) { return y }
        let n = plain(x), m = plain(y)
        if m.count < n.count - 1 || m.count == n.count - 1 && b.mean <= a.mean { return x }        // it often leaves words out
        // It often loses the s at the end of a word.
        let had = Set(n); return y.split(separator: " ").map { w in let l = w.lowercased(); return !had.contains(l) && had.contains(l + "s") ? w + "s" : String(w) }.joined(separator: " ")
    }
    /// How much of two sentences is the same, from 0 to 1, word by word.
    static func close(_ a: [String], _ b: [String]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }; var d = Array(0...b.count)
        for (i, x) in a.enumerated() { var p = d[0]; d[0] = i + 1; for (j, y) in b.enumerated() { let q = d[j + 1]; d[j + 1] = min(q + 1, d[j] + 1, p + (x == y ? 0 : 1)); p = q } }
        return 1 - Double(d[b.count]) / Double(max(a.count, b.count))
    }
    /// Words that do something for good, and words that forbid it. Where the listeners don't agree on one of these, the careful version counts.
    private static let grave = Set("delete remove erase empty trash clear wipe send reply post publish share submit buy order pay purchase transfer book install uninstall format reset confirm accept approve".split(separator: " ").map(String.init))
    private static let stops = Set("don't dont cannot not never no cancel stop without except undo".split(separator: " ").map(String.init))
    static func calm(_ new: String, _ old: String) -> Bool {
        let a = plain(new), b = plain(old), n = Set(a), o = Set(b)
        return n.intersection(grave).isSubset(of: o) && Rescore.risks(a).isSubset(of: Rescore.risks(b)) && o.filter { stops.contains($0) || $0.hasSuffix("n't") }.isSubset(of: n)
    }
    /// Dictation writes no full stop or question mark, and those say whether the sentence was whole.
    private static func ended(_ s: String, as x: String) -> String { guard let e = x.last, ".?!".contains(e), let l = s.last, l.isLetter || l.isNumber else { return s }; return s + String(e) }

    /// Dictation sometimes hears a "don't" in the quiet after a sentence, and a "don't" is never dropped later.
    static func tail(_ y: String, _ x: String) -> String {
        func bare(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .init(charactersIn: " .?!,")) }
        guard bare(y).hasSuffix(" don't"), !x.isEmpty, !bare(x).hasSuffix("don't"), let r = y.range(of: " ", options: .backwards) else { return y }
        return String(y[..<r.lowerBound]).trimmingCharacters(in: .init(charactersIn: " ,"))
    }
    /// Words it keeps mistaking when they are said alone. Nobody says these to eve by themselves.
    static func lone(_ s: String) -> String {
        ["cause": "Pause", "paws": "Pause", "pours": "Pause", "muse": "Mute", "mude": "Mute", "nude": "Mute", "moot": "Mute", "on mute": "Unmute", "unmoot": "Unmute", "and mute": "Unmute", "and do": "Undo", "on do": "Undo", "claws": "Close"][s.lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)] ?? s
    }
    func warm() { strong.warm(); Ears.extra.prepare(); Ears.lists; DispatchQueue.global(qos: .utility).async { Hints.warm() } }
    /// Lets go of the memory a minute after listening stops.
    func rest() { Ears.extra.rest(); strong.rest() }
    func close() { strong.close() }
    /// One recording being listened to. Switched off when the user talks on, so old questions don't hold up the next.
    final class Ask: @unchecked Sendable {
        private let l = NSLock(); private var o = false, stop: (() -> Void)?
        var off: Bool { l.withLock { o } }
        func end() { let s = l.withLock { () -> (() -> Void)? in o = true; defer { stop = nil }; return stop }; s?() }
        fileprivate func onEnd(_ f: @escaping () -> Void) { if l.withLock({ () -> Bool in if !o { stop = f }; return o }) { f() } }
    }
    /// How long the usual listener may take, and how long dictation may from the start. It starts in the pause, so mostly nothing is waited for.
    private static let most = 2.5, limit: Double = {
        #if TESTING
        if let s = ProcessInfo.processInfo.environment["JARVIS_LIMIT"].flatMap(Double.init) { return s }
        #endif
        return 1.2
    }()
    /// 16 kHz mono sound in, the best words out, from two listeners at once, or three with the strong one. `live`: what was understood so far. `first`: gets the usual listener's words as soon as they are there. Nil if nobody was there or in time.
    func hear(_ pcm: Data, live: String, _ ask: Ask = Ask(), first: @escaping @Sendable (String) -> Void = { _ in }) async -> Final? {
        if ask.off { return nil }
        #if TESTING
        if let d = ProcessInfo.processInfo.environment["JARVIS_KEEP"] { try? pcm.write(to: URL(fileURLWithPath: d + "/\(ProcessInfo.processInfo.processIdentifier)-\(Int(Date().timeIntervalSince1970 * 1000)).pcm")) }
        #endif
        let helper = there, begun = Date(), likely = Hints.words(for: live)
        let one = Task { helper ? await strong.hear(pcm).map { Take(words: $0.words, sure: $0.least, mean: $0.mean, from: "strong") } : await Ears.speech(pcm) }, three = Task { helper ? await Ears.speech(pcm) : nil }
        let two = Task { await Ears.dictation(Boost.ready(pcm), likely) }        // only dictation hears better when it is made louder
        ask.onEnd { one.cancel(); two.cancel(); three.cancel() }
        let a = await Ears.within(Ears.most, one); if a == nil { one.cancel() }; if ask.off { return nil }; if helper { strong.answered(a != nil) }
        #if TESTING
        let t1 = Date().timeIntervalSince(begun)
        #endif
        if let a, !a.words.isEmpty { first(Ears.lone(a.words)) }
        let b = await Ears.within(max(0.02, Ears.limit - Date().timeIntervalSince(begun)), two); if b == nil { if !two.isCancelled, pcm.count <= 640_000 { Ears.extra.worked(false) }; two.cancel() }
        let c = helper ? await Ears.within(max(0.02, Ears.limit - Date().timeIntervalSince(begun)), three) : nil; three.cancel()
        if ask.off || a == nil && b == nil && c == nil { return nil }
        let f = Ears.join(a ?? c ?? Take(words: live, from: "live"), b, a == nil ? nil : c, live: live)        // the strong one too slow: the others do it
        #if TESTING
        if ProcessInfo.processInfo.environment["JARVIS_EARS"] != nil { print(String(format: "EARS %.2f + %.2f s", t1, Date().timeIntervalSince(begun) - t1), a?.from ?? "-", "[\(a?.words ?? "-")]", helper ? "speech [\(c?.words ?? "-")]" : "", "dictation [\(b?.words ?? "-")] live [\(live)] -> [\(f.best)] other [\(f.other)]") }
        #endif
        return f
    }
    static func within<T: Sendable>(_ secs: Double, _ t: Task<T?, Never>) async -> T? {
        await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
            let once = Once(c); Task { once.give(await t.value) }; Task { try? await Task.sleep(nanoseconds: UInt64(secs * 1e9)); once.give(nil) }
        }
    }
}

/// Lets the first of two answers through and ignores the other.
final class Once<T: Sendable>: @unchecked Sendable {
    private var c: CheckedContinuation<T?, Never>?; private let lock = NSLock()
    init(_ c: CheckedContinuation<T?, Never>) { self.c = c }
    func give(_ s: T?) { let k = lock.withLock { () -> CheckedContinuation<T?, Never>? in defer { c = nil }; return c }; k?.resume(returning: s) }
}
