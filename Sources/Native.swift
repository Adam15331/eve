import AppKit
import EventKit

/// Things done without looking for a button: an app's own menu commands, and the Mac's own reminders, calendar, notes, look and files.
enum Native {
    static let kinds: Set<String> = ["remind", "event", "note", "appearance", "file", "video", "music"]

    // MARK: Menus
    struct Entry { var title: String, path: [String], enabled = true, el: AXUIElement? = nil }
    static func plain(_ s: String) -> String { Match.plain(s.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")) }
    /// "File > Export > PDF" as its parts.
    static func parts(_ s: String) -> [String] { s.components(separatedBy: CharacterSet(charactersIn: ">›→")).map(plain).filter { !$0.isEmpty } }
    enum Found { case one(Entry), many([Entry]), none }
    /// The command that is meant: its own name must be the same, and the menus before it must be on the way to it.
    static func find(_ want: [String], _ all: [Entry]) -> Found {
        guard let name = want.last else { return .none }
        func fits(_ e: Entry) -> Bool { var p = e.path.map(plain)[...]; for w in want.dropLast() { guard let i = p.firstIndex(of: w) else { return false }; p = p[(i + 1)...] }; return true }
        var h = all.filter { plain($0.title) == name && fits($0) }
        // Many commands carry a name after them: "Undo Typing", "Quit Word", "Close Tab".
        if h.isEmpty { h = all.filter { plain($0.title).hasPrefix(name + " ") && fits($0) } }
        if h.count > 1, h.contains(where: \.enabled) { h = h.filter(\.enabled) }
        return h.isEmpty ? .none : h.count == 1 ? .one(h[0]) : .many(h)
    }
    /// Kinds of file people ask for by name, each with what menus call it.
    private static let forms: [(said: String, names: [String])] = [("pdfs?", ["pdf"]), ("word(?: doc(?:ument)?| file)?|docx?", ["word", "docx"]), ("excel(?: file)?|xlsx?", ["excel", "xlsx"]), ("powerpoint(?: file)?|pptx?", ["powerpoint", "pptx"]), ("epub", ["epub"]), ("csv", ["csv"]), ("png", ["png"]), ("jpe?g", ["jpeg", "jpg"]),
        ("html", ["html"]), ("plain text|text file|txt", ["plain text", "txt"]), ("rtf|rich text", ["rtf", "rich text"]), ("svg", ["svg"]), ("gif", ["gif"]), ("tiff", ["tiff"]), ("heic", ["heic"]), ("markdown", ["markdown"])]
    private static let formed: [(NSRegularExpression, [String])] = forms.map { (rx(#"\b(?:export|save|convert|download|turn|make|change|get)\b[^.?!\n]*?\b(?:as|to|into|in) (?:an? |the )?(?:"# + $0.said + #")\b|\b(?:export|save|make|create|download)(?: me)? an? (?:"# + $0.said + #")\b"#), $0.names) }
    private static let refused = rx(#"\b(?:don'?t|do not|not|never|without)\b"#)
    private static func hits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// The kind of file they want this made into: "export this as a PDF". Nil if none is named, or more than one.
    static func form(_ ask: String) -> [String]? {
        for l in ask.replacingOccurrences(of: "’", with: "'").split(separator: "\n").reversed() { let h = formed.filter { hits($0.0, String(l)) }; if !h.isEmpty { return h.count == 1 && !hits(refused, String(l)) ? h[0].1 : nil } }; return nil
    }
    static func names(_ s: String, _ form: [String]) -> Bool { form.contains { Match.has(plain(s), $0) } }
    private static let making = rx(#"^(?:export|save (?:a copy )?as|download|convert)\b"#)
    /// "Export", "Save as…", "Download": it makes a file, and doesn't say which kind.
    static func makes(_ s: String) -> Bool { let p = plain(s); return hits(making, p) && p.split(separator: " ").count <= 4 }
    /// The one command that makes exactly that kind of file: "Export as PDF…", or "PDF…" under "Export To".
    static func export(_ form: [String], _ all: [Entry]) -> Entry? {
        let h = all.filter { e in e.enabled && names(e.title, form) && ([e.title] + e.path).contains { hits(making, plain($0)) } }, x = h.filter { ($0.path + [$0.title]).contains { plain($0).hasPrefix("export") } }
        return h.count == 1 ? h[0] : x.count == 1 ? x[0] : nil
    }
    /// Every command of an app. The Apple menu and Services are left out: they belong to the Mac and to other apps.
    static func menus(_ app: AXUIElement, only first: String?, skip: Set<String> = []) -> [Entry] {
        guard let bar = AX.el(app, kAXMenuBarAttribute) else { return [] }
        let tops = AX.kids(bar).dropFirst().map { ($0, AX.str($0, kAXTitleAttribute)) }.filter { !skip.contains(plain($0.1)) }, end = Date().addingTimeInterval(1.5)
        let mine = first.map { f in tops.filter { plain($0.1) == f } } ?? [], use = mine.isEmpty ? Array(tops) : mine
        var out: [Entry] = [], q: [(AXUIElement, [String])] = use.map { ($0.0, [$0.1]) }, i = 0
        while i < q.count, i < 900, Date() < end {
            let (e, path) = q[i]; i += 1
            for m in AX.kids(e, max: 4) where AX.str(m, kAXRoleAttribute) == "AXMenu" {
                for k in AX.kids(m) {
                    let t = AX.str(k, kAXTitleAttribute); guard !t.isEmpty, t != "Services", skip.isEmpty || !skip.contains(plain(t)) else { continue }
                    let sub = !AX.kids(k, max: 1).isEmpty
                    if sub { q.append((k, path + [t])) } else { out.append(Entry(title: t, path: path, enabled: AX.get(k, kAXEnabledAttribute) as? Bool ?? true, el: k)) }
                }
            }
        }
        return out
    }
    static func list(_ e: [Entry]) -> String { e.prefix(30).map { ($0.path + [$0.title]).joined(separator: " > ") + ($0.enabled ? "" : " (greyed out)") }.joined(separator: "; ") }

    // MARK: Times
    /// "2026-12-28T17:00" or "2026-12-28". Local time.
    static func time(_ s: String) -> (date: Date, day: Bool)? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.isLenient = false
        for (p, day) in [("yyyy-MM-dd'T'HH:mm:ss", false), ("yyyy-MM-dd'T'HH:mm", false), ("yyyy-MM-dd HH:mm", false), ("yyyy-MM-dd", true)] { f.dateFormat = p; if let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) { return (d, day) } }
        return nil
    }
    static func said(_ d: Date, day: Bool) -> String { let f = DateFormatter(); f.dateFormat = day ? "EEE d MMM" : "EEE d MMM, HH:mm"; return f.string(from: d) }

    // MARK: Files
    static var home = NSHomeDirectory()
    private static let mains: Set<String> = ["desktop", "documents", "downloads", "movies", "music", "pictures", "public", "library", "applications", "sites", "icloud drive"]
    /// A place in the user's own folders that Eve may tidy in. Nothing hidden, nothing private, and never a whole main folder.
    static func place(_ s: String, main: Bool = false) throws -> URL {
        var p = s.trimmingCharacters(in: .whitespaces); if p.hasPrefix("~") { p = home + p.dropFirst() } else if !p.hasPrefix("/") { p = home + "/" + p }
        let u = URL(fileURLWithPath: p).standardizedFileURL, real = u.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(u.lastPathComponent), h = URL(fileURLWithPath: home).resolvingSymlinksInPath().path
        guard real.path.hasPrefix(h + "/") else { throw Fail("Only files in the user's own folders.") }
        let rest = String(real.path.dropFirst(h.count)); if Safety.privatePath(rest) { throw Fail("That looks private.") }
        if !main, rest.split(separator: "/").count < 2, mains.contains(rest.dropFirst().lowercased()) { throw Fail("That is one of the Mac's main folders. Leave it where it is.") }
        return real
    }
    private static let tidies = try! NSRegularExpression(pattern: #"\b(?:renam\w*|mov(?:e|ing)|cop(?:y|ies)|duplicat\w*|folders?|organi[sz]\w*|tid(?:y|ied)|sort\w*|clean\w*|files?|back ?up|group|drag)\b"#, options: .caseInsensitive)
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    /// These could be about anything, so they need a file, a folder or "it" as well.
    private static let shifts = rx(#"\b(?:put|call|save|change|switch|set|take|get|give|make|send|bring|stick|drop|throw|toss|shove|stuff|chuck|dump|slide|pop|transfer|archive|file|store)\b"#)
    private static let things = rx(#"\b(?:it|this|that|these|those|them|everything|director(?:y|ies)|documents?|essays?|homework|photos?|pictures?|images?|videos?|clips?|songs?|pdfs?|screenshots?|recordings?|spreadsheets?|slides|desktop|downloads?|movies|usb|drive|backup)\b"#)
    static func asked(_ request: String, _ paths: [String] = []) -> Bool {
        func hit(_ r: NSRegularExpression) -> Bool { r.firstMatch(in: request, range: NSRange(request.startIndex..., in: request)) != nil }
        let i = Intent(request); return hit(tidies) || hit(shifts) && (hit(things) || paths.contains { !$0.isEmpty && i.names(($0 as NSString).lastPathComponent) })
    }
    /// Renames, moves, copies or makes a folder. Nothing is ever replaced.
    static func file(_ op: String, _ path: String, _ to: String) throws -> String {
        let fm = FileManager.default
        if op == "new_folder" {
            // "In ~/Desktop, called school" comes in both ways.
            var d: ObjCBool = false; let inside = !to.isEmpty && !to.contains("/") && fm.fileExists(atPath: (path as NSString).expandingTildeInPath, isDirectory: &d) && d.boolValue
            let u = try place(inside ? (path as NSString).appendingPathComponent(to) : path, main: true); if fm.fileExists(atPath: u.path) { throw Fail("\"\(u.lastPathComponent)\" is there already.") }
            try fm.createDirectory(at: u, withIntermediateDirectories: true); return "Made the folder \"\(u.lastPathComponent)\"."
        }
        let a = try place(path); guard fm.fileExists(atPath: a.path) else { throw Fail("\"\(a.lastPathComponent)\" isn't there. Use find_files to get its path.") }
        var b: URL
        switch op {
        case "rename":
            guard !to.contains("/"), !to.contains(":"), !to.isEmpty, !to.hasPrefix(".") else { throw Fail(to.contains("/") || to.contains(":") ? "Give only the new name in 'to'. A name can't have / or : in it, so use - instead." : "Give only the new name in 'to'.") }
            b = a.deletingLastPathComponent().appendingPathComponent(to)
            // The kind of file stays as it is, whatever the new name says.
            var d: ObjCBool = false; fm.fileExists(atPath: a.path, isDirectory: &d); if !a.pathExtension.isEmpty, !d.boolValue, b.pathExtension.lowercased() != a.pathExtension.lowercased() { b = b.appendingPathExtension(a.pathExtension) }
        case "move", "copy":
            b = try place(to, main: true); var d: ObjCBool = false, from: ObjCBool = false; fm.fileExists(atPath: a.path, isDirectory: &from)
            if fm.fileExists(atPath: b.path, isDirectory: &d), d.boolValue, b.path != a.path { b.appendPathComponent(a.lastPathComponent) }
            else if !d.boolValue, to.hasSuffix("/") || !from.boolValue && !a.pathExtension.isEmpty && b.pathExtension.isEmpty { throw Fail("There is no folder \"\(b.lastPathComponent)\". Find the right one, or make it first with new_folder.") }        // or the file would take the folder's name
            else if !from.boolValue, !a.pathExtension.isEmpty, b.pathExtension.lowercased() != a.pathExtension.lowercased() { b = b.appendingPathExtension(a.pathExtension) }
            // A copy beside the original gets a name of its own, as in Finder.
            if op == "copy", b.path == a.path {
                let x = from.boolValue ? "" : a.pathExtension, s = x.isEmpty ? a.lastPathComponent : a.deletingPathExtension().lastPathComponent; var n = 1
                repeat { b = a.deletingLastPathComponent().appendingPathComponent(s + " copy" + (n > 1 ? " \(n)" : "") + (x.isEmpty ? "" : "." + x)); n += 1 } while fm.fileExists(atPath: b.path)
            }
            guard fm.fileExists(atPath: b.deletingLastPathComponent().path) else { throw Fail("There is no folder \"\(b.deletingLastPathComponent().lastPathComponent)\". Make it first.") }
        default: throw Fail("Use rename, move, copy or new_folder.")
        }
        _ = try place(b.path)
        let same = a.path.lowercased() == b.path.lowercased() && op == "rename"        // only capitals change
        if fm.fileExists(atPath: b.path), !same { throw Fail("\"\(b.lastPathComponent)\" is there already, and nothing is replaced.") }
        let named = b.lastPathComponent == a.lastPathComponent ? "." : ", as \"\(b.lastPathComponent)\"."
        if op == "copy" { try fm.copyItem(at: a, to: b); return "Copied it to \"\(b.deletingLastPathComponent().lastPathComponent)\"" + named }
        try fm.moveItem(at: a, to: b); return op == "rename" ? "Renamed it to \"\(b.lastPathComponent)\"." : "Moved it to \"\(b.deletingLastPathComponent().lastPathComponent)\"" + named
    }

    // MARK: Reminders and calendar
    private static let store = EKEventStore()
    /// Shows macOS's own questions, such as whether eve may use Notes.
    static let asker = "com.apple.UserNotificationCenter"
    #if TESTING
    static var pretendAsk = false
    #endif
    static var asks: (String?) -> Void = { _ in }
    static var asking: Bool { (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[kCGWindowOwnerName as String] as? String == "UserNotificationCenter" } }
    #if TESTING
    static var fake: ((String) -> Void)?
    #endif
    static func remind(_ text: String, _ when: (date: Date, day: Bool)?) async throws {
        #if TESTING
        if let fake { return fake("remind \(text) \(when.map { said($0.date, day: $0.day) } ?? "-")") }
        #endif
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined { asks("Press Allow so I can add reminders.") }; defer { asks(nil) }
        guard (try? await store.requestFullAccessToReminders()) == true else { throw Fail("eve isn't allowed to use Reminders. The user can allow it in System Settings, under Privacy, Reminders. Otherwise do it in the Reminders app.") }
        let r = EKReminder(eventStore: store); r.title = text; guard let c = store.defaultCalendarForNewReminders() else { throw Fail("There is no list for reminders yet. Use the Reminders app.") }; r.calendar = c
        if let w = when { r.dueDateComponents = Calendar.current.dateComponents(w.day ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute], from: w.date); if !w.day { r.addAlarm(EKAlarm(absoluteDate: w.date)) } }
        try store.save(r, commit: true)
    }
    static func event(_ text: String, _ from: (date: Date, day: Bool), _ until: Date?) async throws {
        #if TESTING
        if let fake { return fake("event \(text) \(said(from.date, day: from.day)) \(until.map { said($0, day: false) } ?? "-")") }
        #endif
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined { asks("Press Allow so I can add to your calendar.") }; defer { asks(nil) }
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { throw Fail("eve isn't allowed to use Calendar. The user can allow it in System Settings, under Privacy, Calendars. Otherwise do it in the Calendar app.") }
        let e = EKEvent(eventStore: store); e.title = text; e.startDate = from.date; e.isAllDay = from.day; e.endDate = until ?? (from.day ? from.date : from.date.addingTimeInterval(3600)); e.calendar = store.defaultCalendarForNewEvents
        guard e.calendar != nil else { throw Fail("There is no calendar yet. Use the Calendar app.") }; try store.save(e, span: .thisEvent)
    }
    /// Dark mode, set the way System Settings does it, so the Mac has no reason to ask whether eve may control another app. False if that isn't possible, and then it is asked for the usual way.
    static func shade(_ dark: Bool) -> Bool {
        #if TESTING
        if fake != nil { return false }
        #endif
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), let s = dlsym(h, "SLSSetAppearanceThemeLegacy"), let g = dlsym(h, "SLSGetAppearanceThemeLegacy") else { return false }
        unsafeBitCast(s, to: (@convention(c) (Bool) -> Void).self)(dark); return unsafeBitCast(g, to: (@convention(c) () -> Bool).self)() == dark
    }
    // MARK: Apps that take orders
    /// The words are handed over apart from the order, so nothing in them can be taken for one.
    @discardableResult static func tell(_ lines: [String], _ words: [String], app: String, stop: () -> Bool = { false }) throws -> String {
        #if TESTING
        if let fake { fake("tell \(app) \(words.joined(separator: "|"))"); return "" }
        #endif
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = lines.flatMap { ["-e", $0] } + ["--"] + words; p.standardOutput = o; p.standardError = o
        try p.run(); let end = Date().addingTimeInterval(90), slow = Date().addingTimeInterval(0.8); var told = false; defer { if told { asks(nil) } }
        while p.isRunning {        // the app may be busy, or macOS may be asking the user something. Stop still works.
            if stop() { p.terminate(); throw Fail(Tools.halted) }; if Date() > end { p.terminate(); throw Fail("\(app) didn't answer. Do it by clicking.") }
            if !told, Date() > slow, asking { told = true; asks("Press Allow so I can use \(app).") }
            usleep(15_000)
        }
        let d = o.fileHandleForReading.readDataToEndOfFile()
        #if ASKS
        if p.terminationStatus != 0 { let x = String(decoding: d, as: UTF8.self); DispatchQueue.main.async { AskTests.put("   refused: " + x) } }
        #endif
        if p.terminationStatus != 0 { throw Fail(String(decoding: d, as: UTF8.self).contains("-1743") ? "eve isn't allowed to control \(app). The user can allow it in System Settings, under Privacy, Automation. Otherwise do it by clicking." : "\(app) didn't take that. Do it by clicking.") }
        return String(decoding: d, as: UTF8.self)
    }
    static func escape(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
    static func html(_ s: String) -> String { s.components(separatedBy: "\n").enumerated().map { "<div>" + ($0 == 0 ? "<b>" + escape($1) + "</b>" : $1.isEmpty ? "<br>" : escape($1)) + "</div>" }.joined() }
}

extension Tools {
    func native(_ name: String, _ a: [String: Any]) async throws -> Done {
        try live(); spoil(name)
        func when(_ k: String) throws -> (date: Date, day: Bool)? { guard let s = a[k] as? String, !s.isEmpty else { return nil }; guard let t = Native.time(s) else { throw Fail("'\(k)' must look like 2026-12-28T17:00.") }; return t }
        var said: String
        switch name {
        case "remind":
            let t = try str(a, "text"), w = try when("when"); if let w, w.date < (w.day ? Calendar.current.startOfDay(for: Date()) : Date()) { throw Fail("That time has passed. It is now \(Native.said(Date(), day: false)).") }
            note("Adding a reminder"); try await Native.remind(t, w); said = "Added the reminder" + (w.map { " for " + Native.said($0.date, day: $0.day) } ?? "") + "."; receipt = "Reminder: \(Safety.short(t, 40))" + (w.map { ", " + Native.said($0.date, day: $0.day) } ?? "")
        case "event":
            guard let w = try when("when") else { throw Fail("Give 'when', like 2026-12-28T17:00.") }; let u = try when("until"); if let u, u.date < w.date { throw Fail("It ends before it starts.") }
            note("Adding it to the calendar"); try await Native.event(try str(a, "text"), w, u?.date); said = "Added to the calendar for \(Native.said(w.date, day: w.day))."; receipt = "Calendar: \(Safety.short(try str(a, "text"), 40)), \(Native.said(w.date, day: w.day))"
        case "note":
            note("Making a note"); let t = try str(a, "text"); if Safety.hasCardNumber(t) { throw Fail("That looks like a card number. The user must write that down.") }
            try Native.tell(["on run argv", "tell application \"Notes\"", "set n to make new note with properties {body:item 1 of argv}", "show n", "activate", "end tell", "end run"], [Native.html(t)], app: "Notes", stop: { self.stopped }); said = "Made the note."
        case "appearance":
            let d = try str(a, "to").lowercased(); guard ["dark", "light"].contains(d) else { throw Fail("Use dark or light.") }
            note("Switching to \(d) mode"); if !Native.shade(d == "dark") { try Native.tell(["on run argv", "tell application \"System Events\" to tell appearance preferences to set dark mode to (item 1 of argv is \"dark\")", "end run"], [d], app: "System Events", stop: { self.stopped }) }; said = "The Mac is in \(d) mode."
            if Tools.instant { return Done(said) }        // nobody needs the screen
        case "file":
            let op = try str(a, "op"), p = try str(a, "path"), to = a["to"] as? String ?? ""
            if !Native.asked(request, [p, to]) { try await passes(.ask("\(op == "new_folder" ? "Make the folder" : op.capitalized) “\(Safety.short((p as NSString).lastPathComponent, 40))”?")) }
            note(op == "copy" ? "Copying a file" : op == "new_folder" ? "Making a folder" : "Moving a file"); do { said = try Native.file(op, p, to) } catch let f as Fail { throw f } catch { throw Fail("The Mac didn't allow that: \(Safety.short(error.localizedDescription, 80))") }
        case "music":
            note("Music")
            // A song that isn't theirs is found and played here as well, whoever asked for it. Only if that fails does the AI look for itself.
            do { said = try Songs.run(a, stop: { self.stopped }) } catch { let w = Songs.want; Songs.want = nil; guard let w, let s = w.app == "SoundCloud" ? await cloud(w) : await song(w) else { throw error }; said = s }
            if Tools.instant { return Done(said) }; receipt = said
        case "video": said = try await video(a)
        default: throw Fail("No such tool.")
        }
        try live(); return Done(said, screen.scan())
    }
    /// Chooses a command from the front app's menus without opening them.
    func menu(_ a: [String: Any]) async throws -> Done {
        try await ready(); let path = try str(a, "label"), want = Native.parts(path); guard !want.isEmpty else { throw Fail("Give the command, like File > Duplicate.") }
        let before = screen.before(); if let p = before.problem { throw Fail(p) }
        guard let app = Screen.frontApp else { throw Fail("No app is in front.") }
        let all = commands(app, want.count > 1 ? want[0] : nil), named = want.joined(separator: " ")
        let e: Native.Entry; var found = Native.find(want, all)
        // Asked for a PDF, "Export…" is not enough if there is a command for just that. And one that goes by a slightly different name is found by what it makes.
        if let f = Native.form(request), Native.makes(want.last!), !Native.names(named, f), let x = Native.export(f, all) { found = .one(x) }
        else if case .none = found, let f = Native.form(named), let x = Native.export(f, all) { found = .one(x) }
        switch found {
        case .one(let x): e = x
        case .many(let h): throw Fail("Several commands are called that: \(Native.list(h)). Give the whole path.")
        case .none:
            let near = all.filter { x in want.last!.split(separator: " ").contains { w in w.count > 3 && Native.plain(x.title).contains(w) } }
            throw Fail("There is no such command in \(before.app). " + (near.isEmpty ? all.isEmpty ? "It has no menus. Use its buttons." : "Its commands: \(Native.list(all.filter(\.enabled)))." : "Close to it: \(Native.list(near))."), look: true)
        }
        guard e.enabled else { throw Fail("\"\(e.title)\" is greyed out right now.", look: true) }
        let what = a["what"] as? String ?? ""
        try await passes(Safety.click(bundle: before.bundle, label: e.title, described: what, role: "AXMenuItem", alert: alert(before.bundle), intent: intent))
        guard Screen.frontApp?.processIdentifier == app.processIdentifier else { throw Fail("The screen changed.", look: true) }
        try live(); spoil("a menu command"); note(e.title); snap(); choose(e); if Native.form("export as " + e.title) != nil || Native.makes(e.title) { exported = epoch }
        let l = await settle(before, grace: e.title.hasSuffix("…") || e.title.hasSuffix("...") ? 0.8 : 0.35, cap: 1.5); return Done(effect("Chose \"\(e.title)\" from the menu.", before, l), l)
    }
    /// They named the kind of file, the button only says "Export", and the app has a command for exactly that. Nil if the button is the right one after all: in a window the command itself opened, or when the plan picks the kind next.
    func surer(_ a: [String: Any], _ hint: Hint) -> (label: String, entry: Native.Entry)? {
        guard !Tools.instant, Back.here == nil, exported != epoch, a["right"] as? Bool != true, let f = Native.form(request) else { return nil }
        guard let l = int(a, "id").flatMap({ try? screen.item($0).label }) ?? a["label"] as? String, Native.makes(l), !Native.names(l, f) else { return nil }
        if let n = hint.next(), let s = n["label"] as? String, Native.names(s, f) { return nil }
        guard !screen.before().dialog, let app = Screen.frontApp, let e = Native.export(f, commands(app, "file")) else { return nil }; return (l, e)
    }
    /// For Claude, when a file was to be made and nothing shows that it was.
    func unmade(_ kind: String, _ label: String) -> String {
        guard ["click", "menu"].contains(kind) else { return "" }; let last = label.components(separatedBy: CharacterSet(charactersIn: ">›→")).last ?? label, f = Native.form(request); guard Native.makes(last) || Native.form(label) != nil || f.map({ Native.names(last, $0) }) == true else { return "" }
        let way = kind == "click" && exported != epoch ? f.flatMap { f in Screen.frontApp.flatMap { Native.export(f, commands($0, "file")) } } : nil
        return "\nNo file is known to have been made by that. Never say it was exported or saved. " + (way.map { "Use menu \(($0.path + [$0.title]).joined(separator: " > "))." } ?? "Try another way, or else tell the user that nothing happened.")
    }
    private func commands(_ app: NSRunningApplication, _ first: String?) -> [Native.Entry] {
        #if TESTING
        if let m = screen.fakeMenus { return m }
        #endif
        return Native.menus(AXUIElementCreateApplication(app.processIdentifier), only: first)
    }
    private func choose(_ e: Native.Entry) {
        #if TESTING
        if screen.fakeMenus != nil { screen.fakeChose?(e); return }
        #endif
        if let el = e.el { _ = screen.press(el) }
    }
}
