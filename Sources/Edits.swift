import AppKit
import AVFoundation

/// The videos Eve has edited, so that "now add captions" and "undo that" carry on from the last cut.
struct Reel: Codable {
    struct Project: Codable {
        var past: [Cut], files: [String], at: Date
        /// How each video it made was cut, and how it was before that.
        struct Step: Codable { var cut: Cut, was: Cut? }
        var made: [String: Step]?
        /// The steps up to one of the videos it made, so that naming an earlier one changes that one. Nil if that wasn't written down.
        func past(of f: String) -> [Cut]? {
            guard let s = made?[f] else { return made == nil && files.last == f ? past : nil }; if let i = past.lastIndex(of: s.cut) { return Array(past[...i]) }
            var o = [s.cut], was = s.was; while let w = was, !o.contains(w) { o.insert(w, at: 0); was = made?.values.first { $0.cut == w && $0.was != nil }?.was }; return o
        }
    }
    var all: [Project] = []
    static var url: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Jarvis/videos.json") }
    #if TESTING
    static var other: URL?
    #endif
    private static var place: URL {
        #if TESTING
        if let other { return other }
        #endif
        return url
    }
    static func load() -> Reel { (try? JSONDecoder().decode(Reel.self, from: Data(contentsOf: place))) ?? Reel() }
    func save() { try? FileManager.default.createDirectory(at: Reel.place.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(Reel(all: Array(all.suffix(20)))).write(to: Reel.place, options: .atomic) }
}

enum Edits {
    static let films: Set<String> = ["mp4", "mov", "m4v"], songs: Set<String> = ["mp3", "m4a", "wav", "aiff", "aif", "aac", "caf", "flac", "mp4", "mov"]
    static func film(_ p: String) -> Bool { films.contains((p as NSString).pathExtension.lowercased()) }
    /// 12.5, "12.5", "0:12" and "1:02:03".
    static func secs(_ v: Any?) -> Double? {
        func ok(_ d: Double) -> Double? { d >= 0 && d < 1e6 ? d : nil }
        if let d = v as? Double { return ok(d) }; if let n = v as? NSNumber { return ok(n.doubleValue) }
        guard let s = v as? String, !s.isEmpty else { return nil }; let p = s.split(separator: ":", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard p.count < 4, !p.contains(nil), !p.contains(where: { $0! < 0 }) else { return nil }; return ok(p.reduce(0) { $0 * 60 + $1! })
    }
    /// -2 is two seconds before the end.
    static func back(_ v: Any?, _ long: Double) -> Double? {
        if let n = v as? NSNumber, n.doubleValue < 0 { return max(0, long + n.doubleValue) }
        guard let s = v as? String, s.hasPrefix("-"), let d = secs(String(s.dropFirst())) else { return nil }; return max(0, long - d)
    }
    /// A file given by name alone, the way people say it: "talk", "my clips folder". The same folder comes first, then the rest of the user's files. Never guesses between two.
    static func seek(_ said: String, _ kinds: Set<String>, near: String?, folders: Bool = false) throws -> String {
        let s = said.trimmingCharacters(in: .whitespaces); if s.contains("/") || s.hasPrefix("~") { return s }
        func flat(_ n: String) -> String { let p = Match.plain(n); return p.isEmpty ? n.trimmingCharacters(in: .whitespaces).lowercased() : p }        // a name can be only an emoji
        let ext = (s as NSString).pathExtension.lowercased(), stem = flat(kinds.contains(ext) ? (s as NSString).deletingPathExtension : s); guard !stem.isEmpty else { throw Fail("Which file?") }
        func ok(_ p: String) -> Bool { let e = (p as NSString).pathExtension.lowercased(); return kinds.contains(e) ? flat(((p as NSString).lastPathComponent as NSString).deletingPathExtension) == stem && (!kinds.contains(ext) || e == ext) : folders && e.isEmpty && flat((p as NSString).lastPathComponent) == stem }
        if let near, let h = try? FileManager.default.contentsOfDirectory(atPath: near).map({ near + "/" + $0 }).filter({ ok($0) && kinds.contains(($0 as NSString).pathExtension.lowercased()) }), h.count == 1 { return h[0] }
        var all: [String]
        func look(_ w: String) -> [String] {
            #if TESTING
            if Native.fake != nil || Reel.other != nil { return (FileManager.default.enumerator(atPath: Native.home)?.compactMap { $0 as? String } ?? []).map { Native.home + "/" + $0 }.filter { ($0 as NSString).lastPathComponent.lowercased().contains(w) } }
            #endif
            return Tools.output("/usr/bin/mdfind", ["-onlyin", Native.home, "-name", w]).split(separator: "\n").map(String.init)
        }
        func fair(_ p: String) -> Bool { !p.contains("/Library/") && !Safety.privatePath(String(p.dropFirst(Native.home.count))) }
        all = look(stem)
        all = all.filter { ok($0) && fair($0) }
        if folders { all = all.filter { p in kinds.contains((p as NSString).pathExtension.lowercased()) || ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).contains(where: film) } }
        guard let f = all.first else {
            // The nearest names, so that the next try is right.
            var near: [String] = []; for w in stem.split(separator: " ").map(String.init).filter({ $0.count > 2 }).prefix(5) { near += look(w).filter { kinds.contains(($0 as NSString).pathExtension.lowercased()) && fair($0) && !near.contains($0) }.prefix(6) }
            throw Fail("Nothing is called \"\(Safety.short(s, 40))\". " + (near.isEmpty ? "Look with find_files, using fewer words." : "Close to it: \(near.prefix(15).joined(separator: "; ")). Use the one they meant."))
        }
        guard all.count == 1 else { throw Fail("Several are called \"\(Safety.short(s, 40))\": \(all.prefix(8).joined(separator: "; ")). Give the path of the one they mean, or ask if you can't tell.") }; return f
    }
    /// Beside the first clip, under a name nothing has yet.
    static func out(_ c: Cut, name: String?) -> URL {
        let f = URL(fileURLWithPath: c.pieces[0].file); var n = (name ?? "").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces); if n.lowercased().hasSuffix(".mp4") { n = String(n.dropLast(4)) }
        // A name can be 255 bytes at most, and it is too late to find that out once the video has been made.
        func fit(_ s: String, _ most: Int) -> String { var s = s; while s.utf8.count > most { s.removeLast() }; return s.trimmingCharacters(in: .whitespaces) }
        while n.hasPrefix(".") { n.removeFirst() }; n = fit(n, 230); if n.isEmpty { n = fit(f.deletingPathExtension().lastPathComponent, 220) + " edited" }
        var u = f.deletingLastPathComponent().appendingPathComponent(n + ".mp4"), k = 2; while FileManager.default.fileExists(atPath: u.path) { u = f.deletingLastPathComponent().appendingPathComponent("\(n) \(k).mp4"); k += 1 }; return u
    }
    /// The video open in the front window, if its app says so.
    static func open() -> String? {
        guard let a = Screen.frontApp, Screen.trusted else { return nil }; let w = AX.el(AXUIElementCreateApplication(a.processIdentifier), kAXFocusedWindowAttribute)
        guard let s = w.map({ AX.str($0, kAXDocumentAttribute) }), let u = URL(string: s), u.isFileURL, film(u.path) else { return nil }; return u.path
    }
    /// The videos picked out in the Finder.
    static func picked() -> [String] {
        guard Screen.frontApp?.bundleIdentifier == "com.apple.finder" else { return [] }
        return Tools.output("/usr/bin/osascript", ["-e", "tell application \"Finder\" to set s to selection as alias list", "-e", "set o to \"\"", "-e", "repeat with f in s", "-e", "set o to o & POSIX path of f & linefeed", "-e", "end repeat", "-e", "return o"]).split(separator: "\n").map(String.init).filter(film)
    }

    /// Makes one change. Returns what it did, in a few words.
    static func apply(_ e: [String: Any], to c: inout Cut, sound: (Cut) async throws -> [String: [Float]]) async throws -> String {
        var n = c; let did = try await change(e, &n, sound); guard n.length > 0.0999 || n.length >= c.length else { throw Fail("That would leave less than 0.1 seconds of video.") }; c = n; return did
    }
    private static func change(_ e: [String: Any], _ c: inout Cut, _ sound: (Cut) async throws -> [String: [Float]]) async throws -> String {
        let op = (e["op"] as? String ?? "").lowercased(), long = c.length, a = secs(e["from"]) ?? back(e["from"], long), b = secs(e["to"]) ?? back(e["to"], long)
        // A time that can't be read must never quietly mean "from the start" or "to the end".
        func span() throws -> (Double, Double) { for (k, t) in [("from", a), ("to", b)] where t == nil { if let v = e[k], !(v is NSNull) { throw Fail("'\(k)' is \"\(Safety.short("\(v)", 20))\", which isn't a time. Use seconds or m:ss, or leave it out for the very start or end.") } }; let x = a ?? 0, y = min(b ?? long, long); guard y > x else { throw Fail("From \(Cut.clock(x)) to \(Cut.clock(b ?? long)) isn't in the video, which is \(Cut.clock(long)) long.") }; return (x, y) }
        func file(_ kinds: Set<String>, _ what: String) throws -> String { let u = try Native.place(try seek(try need("path", what), kinds, near: c.pieces.first.map { ($0.file as NSString).deletingLastPathComponent })); guard kinds.contains(u.pathExtension.lowercased()), FileManager.default.fileExists(atPath: u.path) else { throw Fail("\"\(u.lastPathComponent)\" isn't \(what). Use find_files to get its path.") }; return u.path }
        func need(_ k: String, _ what: String) throws -> String { guard let s = e[k] as? String, !s.isEmpty else { throw Fail("\(op) needs '\(k)': \(what).") }; return s }
        // A clip keeps its number even after pieces have been cut out of it.
        var names: [String] = []; for p in c.pieces where !names.contains(p.file) { names.append(p.file) }; let whole = names.count > 1, many = whole ? names.count : c.pieces.count
        // The pieces of each clip. The same file put in twice is two clips: a second showing overlaps the first, and what is left of one clip after cuts never does.
        func clips() -> [[Int]] {
            guard whole else { return c.pieces.indices.map { [$0] } }; var o: [[Int]] = []
            for (i, p) in c.pieces.enumerated() { if let g = o.lastIndex(where: { c.pieces[$0[0]].file == p.file }), !o[g].contains(where: { min(c.pieces[$0].to, p.to) - max(c.pieces[$0].from, p.from) > 0.01 }) { o[g].append(i) } else { o.append([i]) } }; return o
        }
        func clip(_ k: String) throws -> Int { let m = clips().count; guard let n = secs(e[k]).map({ Int($0) }), (1...m).contains(n) else { throw Fail("'\(k)' must be a clip number from 1 to \(m).") }; return n - 1 }
        switch op {
        case "cut":
            guard a != nil || b != nil else { throw Fail("cut needs 'from' and 'to'.") }; let s = try span(); if s.1 - s.0 > long - 0.1 { throw Fail("That would cut the whole video.") }
            c.cut(s.0, s.1); return "took out \(Cut.clock(s.0)) to \(Cut.clock(s.1))"
        case "keep": let s = try span(); c.keep(s.0, s.1); return "kept \(Cut.clock(s.0)) to \(Cut.clock(s.1))"
        case "quiet":
            let s = try span(), l = c.heard(try await sound(c)); guard l.contains(where: { $0 > -60 }) else { throw Fail("There is no sound in it, so quiet parts can't be found. Use cut with times.") }
            let q = Cut.quiet(l, from: s.0, to: s.1, least: max(0.25, secs(e["seconds"]) ?? 0.6)); guard !q.isEmpty else { throw Fail("There are no quiet parts\(a != nil || b != nil ? " there. To take that stretch out anyway, use cut" : " longer than \(Cut.clock(secs(e["seconds"]) ?? 0.6))").") }
            for x in q.reversed() { c.cut(x.0, x.1) }; return "took out \(q.count) quiet part\(q.count == 1 ? "" : "s"), \(Cut.clock(long - c.length)) in all"
        case "shorten":
            guard let w = secs(e["seconds"]), w >= 1 else { throw Fail("shorten needs 'seconds'.") }; guard w < long - 0.05 else { return "it is only \(Cut.clock(long)), so nothing was cut to length" }
            let had = c.titles.count; c.shorten(w, try await sound(c)); let gone = had - c.titles.count; return "cut it down to \(Cut.clock(c.length))" + (gone > 0 ? ", with no room for \(gone) of the titles" : "")
        case "captions": c.captions = e["on"] as? Bool ?? true; return c.captions ? "added captions" : "took the captions off"
        case "music": if e["on"] as? Bool == false { c.music = nil; return "took the music off" }; c.music = try file(songs, "a music file"); c.musicVolume = secs(e["by"]).map { min(1.5, $0) }; return "added the music"
        case "shape": let s = (e["to"] as? String ?? "").replacingOccurrences(of: "x", with: ":"); guard Cut.shapes[s] != nil else { throw Fail("shape needs 'to': 9:16, 16:9, 1:1 or 4:5.") }; c.shape = s; return "made it \(s)"
        case "match":
            let i = try clip("clip"), all = clips(); if !(e["path"] is String), try clip("like") == i { throw Fail("clip and like are the same. clip is the one to change, like is the one to copy the colours from.") }; let like = e["path"] is String ? Cut.Piece(file: try file(films, "a video"), from: 0, to: 3) : c.pieces[all[try clip("like")][0]]
            // Only the clip that was named: another part of the same file keeps its own colours.
            var bare = c.pieces[all[i][0]]; bare.tint = nil; let t = Cut.tint(try await Cut.look(bare), like: try await Cut.look(like)); for k in all[i] { c.pieces[k].tint = t }; return "matched the colour of clip \(i + 1)"
        case "speed":
            guard let k = secs(e["by"]), (0.25...8).contains(k) else { throw Fail("speed needs 'by', from 0.25 to 8. 2 is twice as fast.") }; let s = try span(); c.change(s.0, s.1) { $0.speed = min(16, max(0.1, $0.speed * k)) }; return "changed the speed"
        case "volume": guard let k = secs(e["by"]), k <= 4 else { throw Fail("volume needs 'by': 0 is silent, 1 is normal, 2 is twice as loud.") }; let s = try span(); c.change(s.0, s.1) { $0.volume = k }; return k == 0 ? "muted it" : "changed the volume"
        case "title": let s = try span(); c.titles.append(.init(text: String(try need("text", "the words").prefix(120)), from: s.0, to: b == nil ? min(long, s.0 + 3) : s.1)); return "added the title"
        case "fade": c.fade = e["on"] as? Bool ?? true; return "added fades at both ends"
        case "join": let p = try file(films, "a video"), d = try await length(p); c.pieces.append(.init(file: p, from: 0, to: d)); return "joined \((p as NSString).lastPathComponent)"
        case "order":
            guard let o = (e["order"] as? [Any])?.compactMap({ ($0 as? NSNumber)?.intValue }), o.sorted() == Array(1...many) else { throw Fail("order needs every clip number from 1 to \(many) once.") }
            let of = c.pieces.indices.map { i in whole ? names.firstIndex(of: c.pieces[i].file)! : i }; c.order(o.flatMap { n in of.indices.filter { of[$0] == n - 1 } }, of: of); return "changed the order"
        default: throw Fail("No such edit as \"\(op)\". Use cut, keep, quiet, shorten, captions, music, shape, match, speed, volume, title, fade, join, order or undo.")
        }
    }
    static func length(_ p: String) async throws -> Double {
        let a = AVURLAsset(url: URL(fileURLWithPath: p)); guard let d = try? await a.load(.duration).seconds, d.isFinite, d > 0.05, let v = try? await a.loadTracks(withMediaType: .video).first else { throw Fail("\"\((p as NSString).lastPathComponent)\" isn't a video this Mac can edit.") }
        // Sound can go on after the picture has ended. Only the picture's length can be edited.
        if let r = try? await v.load(.timeRange), r.end.seconds > 0.05, r.end.seconds < d { return r.end.seconds }; return d
    }

    /// What Claude is told about the editor in front. Its own keys are surer than its buttons.
    static func tips(_ bundle: String) -> String? {
        let k: (String, String)
        switch bundle {
        case "com.apple.iMovieApp": k = ("iMovie", "menu Modify > Split Clip or cmd+b splits at the playhead, delete takes out the selected piece and closes the gap, cmd+t add a cross dissolve, alt+/ trims a clip to the part selected in it, cmd+i import, space play or stop, left and right one frame, cmd+z undo. To put an imported clip in the movie: click it, then Edit > Select Entire Clip, then Edit > Add to Movie; without the middle step only part of it goes in. Export: menu File > Share > File…")
        case "com.apple.FinalCut": k = ("Final Cut Pro", "cmd+b split at the playhead, delete takes out and closes the gap, shift+delete leaves a gap, i and o mark a range, alt+[ and alt+] trim the start or end to the playhead, cmd+t default transition, m marker, e append, w insert, cmd+i import, cmd+e share, shift+z fit the timeline, j k l play, up and down previous or next cut")
        case let b where b.hasPrefix("com.adobe.PremierePro"): k = ("Premiere Pro", "cmd+k split at the playhead, shift+forwarddelete ripple delete, q and w trim the clip start or end to the playhead and close the gap, i and o mark a range, cmd+d default video transition, cmd+shift+d default audio transition, m marker, cmd+i import, cmd+m export, j k l play, up and down previous or next cut, cmd+z undo")
        case let b where b.hasPrefix("com.blackmagic-design.DaVinciResolve"): k = ("DaVinci Resolve", "shift+4 the edit page, shift+6 colour, shift+8 deliver, cmd+b split at the playhead, forwarddelete ripple delete, shift+[ and shift+] trim the start or end to the playhead, i and o mark a range, cmd+t transition, m marker, cmd+i import, shift+z fit the timeline, up and down previous or next cut, cmd+z undo")
        case let b where b.lowercased().hasPrefix("com.lemon.lv") || b.lowercased().contains("capcut"): k = ("CapCut", "split at the playhead with menu Edit > Split, import with File > Import, export with File > Export: the keys for those depend on its settings, the menus don't. These keys are always the same: q and w delete to the left or right of the playhead, delete takes out the selected clip, up and down previous or next cut, i and o mark a range, cmd+r speed, m marker, shift+z fit the timeline, space play or stop, left and right one frame, cmd+z undo. Its own buttons have no names, so find them on the picture. An imported clip goes on the timeline with the small plus at its bottom right corner, once it is picked")
        default: return nil
        }
        return "[\(k.0) is a video editor. Quickest is its own menus, then these keys, pressed with the timeline in use: \(k.1). Move the playhead first, and check on the picture that a cut landed where it should. If they want an edit made to a file and don't need it in this project, 'video' does it at once without \(k.0).]\n"
    }
    static let editors = ["com.apple.iMovieApp", "com.apple.FinalCut", "com.adobe.PremierePro", "com.blackmagic-design.DaVinciResolve", "com.blackmagic-design.DaVinciResolveLite", "com.lemon.lvpro", "com.lemon.lvoverseas"]
    static let guide = "video (files: the clips in order, or one folder of clips, by path or simply by name as they said it, such as [\"talk\"]: eve finds them, so never look with find_files first; the same goes for path. If they name a video, always give files, even for one edit. Leave files out only for \"it\", \"the video\", \"now add\": that means the video that is open, or the one you last edited. edits: a list, done in order, each with op. Times are seconds or m:ss in the video as it is by then; from:-2 is 2 seconds before the end, so you never need to know how long it is. cut from,to; keep from,to; quiet: takes out the silences and dead air, with from,to only inside that stretch; shorten seconds: a rough cut of the liveliest parts of every clip; captions; music path; shape to: 9:16, 16:9, 1:1 or 4:5; match clip,like: clip:2, like:1 changes clip 2 to look like clip 1, counting the files in order; speed by; volume by, 0 mutes; title text,from,to; fade; join path; order [2,1,3]; undo. on:false takes captions, music or fades off. name: only if they gave one). It makes a new file beside the original, opens it, and never changes the original, so give every edit they asked for in one video step, and don't ask first"
}

extension Tools {
    /// Which clips this is about: the ones named, the ones picked, the one open, or the last one edited. `on` is true for that last one: it goes on from where it is now.
    private func clips(_ a: [String: Any], _ r: Reel) throws -> (files: [String], on: Bool) {
        var given = (a["files"] as? [String]) ?? (a["files"] as? String).map { [$0] } ?? []; if given.isEmpty, let p = a["path"] as? String, !p.isEmpty { given = [p] }
        var o: [String] = []
        for g in given {
            let u = try Native.place(try Edits.seek(g, Edits.films, near: o.first.map { ($0 as NSString).deletingLastPathComponent }, folders: true), main: true); var d: ObjCBool = false; guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d) else { throw Fail("\"\(u.lastPathComponent)\" isn't there. Use find_files to get its path.") }
            if d.boolValue {
                let k: [URL] = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
                let made: [(String, Date)] = k.filter { Edits.film($0.path) }.map { ($0.path, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
                // What eve made itself from these is not one of the clips.
                let own = Set(r.all.flatMap(\.files)), raw = made.filter { !own.contains($0.0) && !own.contains(URL(fileURLWithPath: $0.0).resolvingSymlinksInPath().path) }
                o += (raw.isEmpty ? made : raw).sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }.map { $0.0 }
            }
            else { guard Edits.film(u.path) else { throw Fail("\"\(u.lastPathComponent)\" isn't a video this can edit. mp4, mov and m4v work.") }; o.append(u.path) }
        }
        if !given.isEmpty { guard !o.isEmpty else { throw Fail("There are no videos in that folder.") }; guard o.count <= 60 else { throw Fail("That is \(o.count) videos. Pick up to 60.") }; return (o, false) }
        let p = Edits.picked(); if !p.isEmpty { return (try p.map { try Native.place($0).path }, false) }
        if let f = Edits.open() { return ([try Native.place(f).path], false) }
        if let l = r.all.last, let f = l.files.last, Date().timeIntervalSince(l.at) < 86_400 { return ([f], true) }
        throw Fail("Which video? Find it with find_files and give its path in 'files'.")
    }
    func video(_ a: [String: Any]) async throws -> String {
        var r = Reel.load(); let (files, on) = try clips(a, r), edits = a["edits"] as? [[String: Any]] ?? []
        guard !edits.isEmpty || files.count > 1 else { throw Fail("Give the edits, such as [{\"op\": \"quiet\"}].") }; guard edits.count <= 30 else { throw Fail("Give at most 30 edits.") }
        note("Looking at the video")
        let known = on ? r.all.count - 1 : files.count == 1 ? r.all.lastIndex { $0.past(of: files[0]) != nil } : nil
        var p: Reel.Project
        if let known { p = r.all.remove(at: known); if !on { p.past = p.past(of: files[0])! }; if let g = p.past.last?.pieces.first(where: { !FileManager.default.fileExists(atPath: $0.file) }) { throw Fail("The original \"\((g.file as NSString).lastPathComponent)\" has been moved, so this can't be changed further.") } }
        else { var c = Cut(); for f in files { try live(); c.pieces.append(.init(file: f, from: 0, to: try await Edits.length(f))) }; p = .init(past: [c], files: [], at: Date()) }
        var c = p.past.last!, did: [String] = [], steps: [(was: Cut, did: [String])] = [], levels: [String: [Float]] = [:]
        func sound(_ c: Cut) async throws -> [String: [Float]] { for f in Set(c.pieces.map(\.file)) where levels[f] == nil { try live(); note("Listening to it"); levels[f] = try await Cut.levels(f) }; return levels }
        for e in edits {
            try live()
            if (e["op"] as? String)?.lowercased() == "undo" {
                // First what was done just now, one at a time, then the videos before this one.
                if let s = steps.popLast() { let last = did.last ?? ""; c = s.was; did = s.did + ["undid this: \(last)"]; continue }
                guard p.past.count > 1 else { throw Fail("There is nothing to undo.") }; p.past.removeLast(); c = p.past.last!; did.append("undid the \(did.isEmpty ? "last edit" : "edit before that")"); continue
            }
            let was = c, said = try await Edits.apply(e, to: &c, sound: sound); steps.append((was, did)); did.append(said)
        }
        if c.music != nil { _ = try await sound(c) }
        let undone = edits.contains { ($0["op"] as? String)?.lowercased() == "undo" }, whole = c.pieces.count == 1 ? try await Edits.length(c.pieces[0].file) : 0
        let plain = undone && p.past.count == 1 && c.pieces.count == 1 && c == Cut(pieces: [.init(file: c.pieces[0].file, from: 0, to: whole)]), out = plain ? URL(fileURLWithPath: c.pieces[0].file) : Edits.out(c, name: a["name"] as? String)
        var text: String
        if plain { text = "Undone. That is the original again." } else {
            note("Making the video"); let l = levels
            let m = try await c.make(out, sound: l, progress: { [weak self] f in if f > 0.05 { self?.note("Making the video, \(Int(f * 100))%") } }, stopped: { [weak self] in self?.stopped ?? true })
            text = "Made \"\(out.lastPathComponent)\" beside the original: \(Cut.clock(m.length)), \(Int(m.size.width))x\(Int(m.size.height)). It was checked. Done: \(did.isEmpty ? "joined the clips" : did.joined(separator: "; "))."
            if !m.captions.isEmpty { text += " The captions start: \"\(Safety.short(m.captions.prefix(6).map(\.text).joined(separator: " "), 120))\"." }
        }
        if c != p.past.last { p.past.append(c); if p.past.count > 30 { p.past.removeFirst() } }; if !plain {
            // A name can be free again after its video was thrown away. Then it is this one's.
            for i in r.all.indices { r.all[i].files.removeAll { $0 == out.path }; r.all[i].made?[out.path] = nil }
            p.files.append(out.path); p.made = (p.made ?? [:]).filter { p.files.suffix(30).contains($0.key) }; p.made![out.path] = .init(cut: c, was: p.past.dropLast().last)
        }; p.at = Date(); r.all.append(p); r.save()
        try live(); receipt = plain ? "Back to the original" : "Saved as \(out.lastPathComponent)"
        #if TESTING
        if Reel.other != nil { return text }
        #endif
        if Back.here == nil { _ = await MainActor.run { NSWorkspace.shared.open(out) } }; return text
    }
}
