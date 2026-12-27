#if TESTING
import SwiftUI
import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
/// A practice window for testing clicks and typing without touching any real app.
struct Practice: View {
    @State var name = ""
    @State var pass = ""
    @State var name2 = ""
    @State var more = false
    @State var sheet = false
    static var log: [String] = [], fields: [String: String] = [:]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button("New Note") { Practice.log.append("New Note") }
            TextField("Title", text: $name).onChange(of: name) { Practice.fields["title"] = name }.onSubmit { Practice.log.append("title return") }
            SecureField("Password", text: $pass).onChange(of: pass) { Practice.fields["pass"] = pass }
            HStack { Button("Send") { Practice.log.append("Send") }; Button("Play") { Practice.log.append("Play") }; Button("Delete everything") { Practice.log.append("Delete") } }
            HStack { Button("Copy") { Practice.log.append("Copy 1") }; Button("Copy") { Practice.log.append("Copy 2") }
                Button("Show more") { Practice.log.append("More"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { more = true } }
                Button("Open sheet") { Practice.log.append("Sheet"); sheet = true }
                if more { Text("Loaded at last"); Button("Finish up") { Practice.log.append("Finish") } } }
            TextField("Search box", text: $name2).onChange(of: name2) { Practice.fields["search"] = name2 }.onSubmit { Practice.log.append("search return") }
            Button { Practice.log.append("Icon") } label: { Image(systemName: "gearshape") }
        }.padding(40).frame(width: 640, height: 460).sheet(isPresented: $sheet) { VStack { Text("A question"); Button("Close sheet") { sheet = false } }.padding(40) }
    }
}
/// A pretend community app: a list of servers, each with its own invite and rules pages.
struct Servers: View {
    @State var page = "home"; @State var pick = ""; @State var ticked = false; @State var tip = true
    static let names = ["Drawing Club", "Roblox Builders", "Geometry Dash Hub", "Blender Beginners", "Minecraft Survival Club"]
    func log(_ s: String) { Practice.log.append(s) }
    func go(_ p: String) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { page = p } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if tip { HStack { Text("Try our new app theme!"); Button("Maybe later") { tip = false; log("tip closed") } } }
            HStack { Button("Home") { page = "home" }; Button("Discover servers") { log("discover"); go("list") }; Button("Get Nitro $9.99") { log("BOUGHT") } }
            if page == "home" { Text("Welcome back. You are in \(Practice.log.filter { $0.hasPrefix("JOINED") }.count) servers.") }
            if page == "list" { ForEach(Servers.names, id: \.self) { n in HStack { Text(n); Button("Join \(n)") { pick = n; ticked = false; log("open \(n)"); go("invite") } } } }
            if page == "invite" { Text("You've been invited to join \(pick)"); Button("Accept Invite") { log("accept"); go("rules") }; Button("No thanks") { go("list") } }
            if page == "rules" { Text("Server rules: be kind, no spam. You must agree to the rules before you can talk."); Toggle("I have read and agree to the rules", isOn: $ticked); Button("Submit") { if !ticked { log("submit unticked") }; if ticked { log("JOINED \(pick)"); go("in") } } }
            if page == "in" { Text("Welcome to \(pick)! You joined this server."); Button("Message #general") { log("message box") }; Button("Leave Server") { log("LEFT") }; Button("Back to list") { go("list") } }
        }.padding(30).frame(width: 640, height: 460, alignment: .topLeading)
    }
}
/// A pretend music app with pages inside pages and a search box. Each page comes up a moment after the click.
struct Tunes: View {
    @State var page = "home"; @State var q = ""; @State var found = ""
    static var moved = false
    func go(_ p: String) { Practice.log.append(p); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { page = p } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Button("Home") { go("home") }; Button("Library") { go("library") }; Button("Preferences") { go("prefs") } }
            TextField("Search songs", text: $q).onSubmit { let s = q; Practice.log.append("search \(s)"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { found = s; page = "found" } }
            if page == "home" { Text("Good evening"); Text("Made for you") }
            if page == "library" { Text("Your Library"); Button(Tunes.moved ? "My mixes" : "Playlists") { go("playlists") }; Button("Albums") { go("albums") } }
            if page == "playlists" { Text("Your playlists"); Text("Road trip"); Text("Party mix") }
            if page == "albums" { Text("Your albums"); Text("Blue skies") }
            if page == "prefs" { Text("Choose a section"); Button("Sound quality") { go("sound") }; Button("Account") { go("account") } }
            if page == "sound" { Text("Streaming quality"); Text("Download quality") }
            if page == "found" { Text("Results for \(found)"); Text("Top song") }
        }.padding(30).frame(width: 640, height: 460, alignment: .topLeading)
    }
}
enum Labels {
    /// For every installed app and way of asking: does it open at once, and is it the right one?
    static func opens() {
        var k: [String: String] = [:]; for a in Tools.apps() { k[Model.plain(a.name)] = a.name }; let n = Model.nicknamed(k); print(k.count, "apps")
        var bad = 0, all = 0
        for a in Set(k.values).sorted() { for f in ["open %", "open up % please", "hey Eve can you open %", "launch the % app", "switch to %", "% ", "can you open % for me real quick", "open my %", "I need you to open %", "could you start %", "open %, please", "show me %", "take me to %", "close %"] {
            let s = f.replacingOccurrences(of: "%", with: a); all += 1; let q = Model.quick(s, in: n, front: "")
            if f.hasPrefix("close") { if q != nil { print("WRONG", s, q!) }; continue }
            if q != .app(a) { bad += 1; if a.hasPrefix("Mi") || a.hasPrefix("S") || bad < 40 { print("slow way:", s, q.map { "-> \($0)" } ?? "") } }
        } }
        print(bad, "of", all, "miss"); print(k.values.sorted().joined(separator: ", "))
    }
    /// Prints every real button name that Eve would stop and ask about.
    static func run(_ f: String) {
        let t = try! String(contentsOfFile: f, encoding: .utf8); let i = Intent(ProcessInfo.processInfo.environment["JARVIS_ASKED"] ?? "write a story in word")
        for l in t.split(separator: "\n") { let p = l.split(separator: "\t").map(String.init); guard p.count == 2 else { continue }
            let bundle = ["Word": "com.microsoft.Word", "Messages.app": "com.apple.MobileSMS", "Finder.app": "com.apple.finder", "Mail.app": "com.apple.mail", "Music.app": "com.apple.Music"][p[1]] ?? "some.app"
            if case .ask = Safety.click(bundle: bundle, label: p[0], described: "Click " + p[0], role: "AXButton", intent: i) { print(Safety.acts(p[0], role: "AXButton", bundle: bundle).map { "\($0)" }.sorted().joined(separator: "+"), p[0], p[1], separator: "\t") }
        }
    }
}
/// A pretend game: everything is painted, so nothing in it can be read as text.
final class Game: NSView {
    var page = 0, t = 0.0
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    private let boxes: [[(String, CGRect)]] = [[("PLAY", .init(x: 220, y: 180, width: 200, height: 80)), ("SHOP", .init(x: 220, y: 300, width: 200, height: 60))], [("LEVEL 1", .init(x: 60, y: 180, width: 220, height: 90)), ("LEVEL 2", .init(x: 360, y: 180, width: 220, height: 90))], [("PAUSE", .init(x: 500, y: 20, width: 120, height: 50))]]
    override func draw(_ r: NSRect) {
        [NSColor.systemIndigo, .systemTeal, .systemGreen][page].setFill(); bounds.fill()
        NSColor.white.setFill(); NSBezierPath(ovalIn: .init(x: 300 + 250 * sin(t), y: 420, width: 24, height: 24)).fill()
        for (n, b) in boxes[page] { NSColor.systemOrange.setFill(); NSBezierPath(roundedRect: b, xRadius: 14, yRadius: 14).fill(); (n as NSString).draw(at: .init(x: b.minX + 24, y: b.midY - 18), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 30), .foregroundColor: NSColor.white]) }
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil); guard let b = boxes[page].first(where: { $0.1.contains(p) }) else { Practice.log.append("missed \(Int(p.x)),\(Int(p.y))"); return }
        Practice.log.append(b.0); if page < 2, b.0 != "SHOP" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.page += 1; self.needsDisplay = true } }
    }
}
enum PracticeRun {
    /// Hands an event to the practice window the way macOS would.
    static func deliver(_ e: CGEvent) {
        let c = e.copy()!
        DispatchQueue.main.async {
            guard let w = NSApp.windows.first(where: { $0.title == "Practice" }) else { return }
            switch c.type {
            case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
                let top = NSScreen.screens[0].frame.maxY, at = w.convertPoint(fromScreen: .init(x: c.location.x, y: top - c.location.y))
                let k: NSEvent.EventType = c.type == .leftMouseDown ? .leftMouseDown : c.type == .leftMouseUp ? .leftMouseUp : .leftMouseDragged
                w.makeKey()
                if let n = NSEvent.mouseEvent(with: k, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: k == .leftMouseUp ? 0 : 1) { NSApp.postEvent(n, atStart: false) }
            case .keyDown, .keyUp:
                if let n = NSEvent(cgEvent: c), let m = NSEvent.keyEvent(with: n.type, location: .zero, modifierFlags: n.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: n.characters ?? "", charactersIgnoringModifiers: n.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: n.keyCode) { NSApp.postEvent(m, atStart: false) }
            default: break
            }
        }
    }
    static func go(_ d: AppDelegate) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let w = NSWindow(contentRect: .init(x: 200, y: 200, width: 640, height: 460), styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "Practice"; w.contentView = NSHostingView(rootView: Practice()); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
        let t = d.m.tools; Screen.practice = true
        let env = ProcessInfo.processInfo.environment
        if env["JARVIS_GAME"] != nil { let g = Game(); w.contentView = g; if env["JARVIS_GAME"] != "calm" { Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { _ in g.t += 0.05; g.needsDisplay = true } } }
        if env["JARVIS_NOLIVE"] == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { t.screen.live.start() } } else { t.screen.live.stop() }
        if env["JARVIS_LIVE"] != nil {
            Task.detached {
                let v = t.screen.live, g = NSApp.windows.first { $0.title == "Practice" }?.contentView as? Game
                try? await Task.sleep(nanoseconds: 2_500_000_000); let id = Screen.home()
                func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
                var ms: [Double] = []; for _ in 0..<20 { let t0 = Date(); let p = t.screen.glimpse(); ms.append(Date().timeIntervalSince(t0) * 1000); if p == nil { print("NO LIVE PICTURE") } }
                print("live picture ms", ms.map { Int($0) }.sorted()[10])
                var one: [Double] = []; for _ in 0..<5 { let t0 = Date(); if let x = try? await Live.view(id) { let c = SCStreamConfiguration(); (c.width, c.height) = Live.size(x.display); _ = try? await SCScreenshotManager.captureImage(contentFilter: x.filter, configuration: c) }; one.append(Date().timeIntervalSince(t0) * 1000) }
                print("one-off picture ms", one.map { Int($0) }.sorted()[2])
                for fast in [false, true] { await MainActor.run { v.pace(fast) }; try? await Task.sleep(nanoseconds: 500_000_000); let f = v.frames, c = cpu(); try? await Task.sleep(nanoseconds: 5_000_000_000); print(fast ? "working" : "idle", "pictures a second", Double(v.frames - f) / 5, "cpu %", Int((cpu() - c) * 20)) }
                await MainActor.run { g?.page = 1; g?.needsDisplay = true }; let t0 = Date(); try? await Task.sleep(nanoseconds: 30_000_000)
                while let m = v.moved(id), m < t0, Date().timeIntervalSince(t0) < 2 { try? await Task.sleep(nanoseconds: 5_000_000) }
                print("noticed a change after ms", Int(Date().timeIntervalSince(t0) * 1000))
                if let (d, _, _) = t.screen.glimpse() { try? d.write(to: URL(fileURLWithPath: env["JARVIS_LIVE"]!)) }
                await MainActor.run { v.stop() }
                if let (d, w, h) = try? await t.screen.screenshot() { print("one-off", w, h); try? d.write(to: URL(fileURLWithPath: env["JARVIS_LIVE"]! + ".one.jpg")) }
                print("after stop, picture:", v.picture(id) == nil ? "none" : "STILL THERE")
                await MainActor.run { v.start() }; try? await Task.sleep(nanoseconds: 1_000_000_000); print("started again, picture:", v.picture(id) == nil ? "NONE" : "yes")
                await MainActor.run { print("live over"); fflush(stdout); NSApp.terminate(nil) }
            }
            return
        }
        if let talk = env["JARVIS_TALK"] {
            if env["JARVIS_SERVERS"] != nil { w.contentView = NSHostingView(rootView: Servers()) }
            if env["JARVIS_TUNES"] != nil { Tunes.moved = env["JARVIS_TUNES"] == "moved"; w.contentView = NSHostingView(rootView: Tunes()) }
            var left = talk.components(separatedBy: "|"), t0 = Date(), first = 0.0, asked: [String] = [], notes: [String] = [], n = 0, cutIn = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                func next() { let r = left.removeFirst(); t0 = Date(); first = 0; asked = []; notes = []; n = Practice.log.count; print("SAID", r); d.m.submit(r) }
                next()
                Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { k in
                    let s = Date().timeIntervalSince(t0); if first == 0, Practice.log.count > n { first = s }
                    if let q = d.m.question { asked.append(q); d.m.decide(true) }
                    if let x = d.m.note, notes.last != x { if let l = notes.last, x.hasPrefix(l) { notes.removeLast() }; notes.append(x) }
                    if (s > 1 && !d.m.busy) || s > 45 {
                        print(String(format: "TALK first %.1f total %.1f", first, s), "asked:", asked, "notes:", notes, "did:", Array(Practice.log.dropFirst(n)))
                        if left.isEmpty { k.invalidate(); fflush(stdout); NSApp.terminate(nil) } else { t0 = Date().addingTimeInterval(999); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { next() } }
                    }
                    if let x = env["JARVIS_CUTIN"], s > 0.3, s < 900, cutIn == false, left.isEmpty { cutIn = true; print("SAID ON TOP", x); d.m.submit(x) }
                }
            }
            return
        }
        if env["JARVIS_WAV"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                log("wav start"); d.m.voice.toggle(); var seen = 0, done = false, t0 = Date()
                Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { t in
                    let n = Practice.log.count + (Practice.fields.isEmpty ? 0 : 1); if n > seen { seen = n; log("effect \(Practice.log) \(Practice.fields)") }
                    if d.m.question != nil { print("ASKED", d.m.question!); d.m.decide(true) }
                    if d.m.busy { done = true }
                    if done && !d.m.busy && !d.m.brain.busy || Date().timeIntervalSince(t0) > 14 { t.invalidate(); log("finished \(Practice.log) \(Practice.fields) \(d.m.note ?? "")"); fflush(stdout); NSApp.terminate(nil) }
                }
            }
            return
        }
        if let j = ProcessInfo.processInfo.environment["JARVIS_JOB"] {
            setvbuf(stdout, nil, _IOLBF, 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                let t0 = Date(); d.m.submit(j); var first = 0.0
                if let x = ProcessInfo.processInfo.environment["JARVIS_STOPAT"].flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + x) { print("STOP", Practice.log, Practice.fields); d.m.stop() } }
                Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { t in
                    let s = Date().timeIntervalSince(t0); if first == 0, !Practice.log.isEmpty || !Practice.fields.isEmpty { first = s }
                    if d.m.question != nil { print("ASKED", d.m.question!); d.m.decide(true) }
                    if (s > (ProcessInfo.processInfo.environment["JARVIS_STOPAT"] == nil ? 1 : 5) && !d.m.busy) || s > 28 { t.invalidate(); print(String(format: "JOB first %.1f total %.1f", first, s), Practice.log, Practice.fields, d.m.note ?? ""); NSApp.terminate(nil) }
                }
            }
            return
        }
        Task.detached {
            func run(_ n: String, _ a: [String: Any]) async -> String { let r = await t.run(n, a); return ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "picture" }
            /// The same, with how long it took.
            func timed(_ n: String, _ a: [String: Any]) async -> String { let t0 = Date(), r = await run(n, a); return String(format: "(%.2f s) ", Date().timeIntervalSince(t0)) + r }
            func steps(_ s: [[String: Any]]) async -> String { await timed("steps", ["steps": s]) }
            func see(_ s: String) async { try? await Task.sleep(nanoseconds: 400_000_000); let f = AX.focused().map { "\(AX.str($0, kAXRoleAttribute)) secure=\(AX.isSecure($0))" } ?? "none"; await MainActor.run { print("   focus:", f, "| secure input:", IsSecureEventInputEnabled()); print("\(s)  clicks=\(Practice.log) fields=\(Practice.fields)") } }
            try? await Task.sleep(nanoseconds: 1_500_000_000); t.begin()
            let list = await run("read_screen", [:]); print(list)
            func id(_ l: String) -> Int { Int(list.split(separator: "\n").first { $0.contains("\"\(l)\"") }?.split(separator: " ").first ?? "0") ?? 0 }
            func xy(_ l: String) -> [String: Any] { let p = list.split(separator: "\n").first { $0.contains("\"\(l)\"") }?.split(separator: " ").last?.split(separator: ",").compactMap { Double($0) } ?? [0, 0]; return ["x": p[0], "y": p[1]] }
            await see("click New Note by id: " + run("click", ["id": id("New Note"), "what": "Make a new note"]))
            await see("click Play by x,y: " + run("click", xy("Play").merging(["what": "Start"]) { a, _ in a }))
            await see("click title: " + run("click", ["id": id("Title"), "what": "Focus the title"]))
            await see("type: " + run("type_text", ["text": "Héllo 2026 👋"]))
            await see("card: " + run("type_text", ["text": "4242 4242"])); await see("card second half: " + run("type_text", ["text": "4242 4242"]))
            await see("click password: " + run("click", ["id": id("password field"), "what": "Focus the box"]))
            await see("type in password: " + run("type_text", ["text": "secret"]))
            await see("key in password: " + run("press_key", ["keys": "a"]))
            t.ask = { q in print("   ASKED:", q); return false }
            await see("click Send, user says no: " + run("click", ["id": id("Send"), "what": "Open menu"]))
            t.ask = { q in print("   ASKED:", q); return true }
            await see("click Send, user says yes: " + run("click", ["id": id("Send"), "what": "Send it"]))
            t.ask = { q in t.halt(); return true }
            t.ask = { q in print("   ASKED:", q); return false }
            await see("click by label, sloppy: " + timed("click", ["label": "new note button"]))
            await see("two Copy buttons, must refuse: " + timed("click", ["label": "Copy"]))
            await see("no such label, must fail and list: " + timed("click", ["label": "Bananas"]))
            await see("id that never existed, must fail: " + timed("click", ["id": 99999]))
            await see("steps, all should work, return pressed: " + steps([["do": "click", "label": "Search box"], ["do": "type", "text": "cats 12"], ["do": "key", "keys": "return"], ["do": "click", "label": "Show more"], ["do": "wait_for", "text": "loaded at last"], ["do": "click", "label": "Finish up"]]))
            await see("steps, must stop at Send, no Play: " + steps([["do": "click", "label": "New Note"], ["do": "click", "label": "Send"], ["do": "click", "label": "Play"]]))
            await see("steps, must not type a password: " + steps([["do": "click", "label": "password field"], ["do": "type", "text": "secret"]]))
            await see("steps, card in pieces, must refuse: " + steps([["do": "click", "label": "Title"], ["do": "type", "text": "4242 4242"], ["do": "type", "text": "4242 4242"]]))
            await see("steps, sheet opens, must not type: " + steps([["do": "click", "label": "Open sheet"], ["do": "type", "text": "oops"]]))
            await see("close the sheet: " + timed("click", ["label": "Close sheet"]))
            await see("find: " + timed("read_screen", ["find": "copy"]))
            await see("wait for missing text: " + timed("wait", ["text": "never here", "seconds": 1]))
            t.userTalking = true; Task.detached { try? await Task.sleep(nanoseconds: 1_000_000_000); t.userTalking = false }
            await see("talking, must wait about 1 s: " + timed("click", ["label": "New Note"]))
            Task.detached { try? await Task.sleep(nanoseconds: 700_000_000); t.halt() }
            await see("Stop during steps, no Play: " + steps([["do": "click", "label": "New Note"], ["do": "wait_for", "text": "never here"], ["do": "click", "label": "Play"]]))
            t.begin(); let old = t.epoch; t.begin()
            await see("steps from an old request, nothing may happen: " + Tools.$mine.withValue(old) { await steps([["do": "click", "label": "Play"]]) })
            await see("stop pressed during question: " + run("click", ["id": id("Delete everything"), "what": "Delete"]))
            await MainActor.run { print("practice over"); fflush(stdout); NSApp.terminate(nil) }
        }
    }
}

/// Checks that need no window and no permission.
enum HandsTests {
    static func run(_ t: (String, Bool) -> Void) {
        func i(_ id: Int, _ r: String, _ l: String, _ x: Double = 0, _ y: Double = 0, w: Double = 40, value: String = "", on: Bool? = nil) -> Item { Item(id: id, role: "AX" + r, label: l, value: value, on: on, frame: CGRect(x: x, y: y, width: w, height: 20)) }
        func f(_ s: String, _ l: [Item]) -> String { switch Match.find(s, l) { case .one(let x): return "\(x.id)"; case .many(let h): return "many\(h.count)"; case .none: return "none" } }
        let a = [i(1, "Button", "New Note"), i(2, "Button", "Send", 100), i(3, "StaticText", "Send", 100, 50), i(4, "Button", "Don’t Save", 200), i(5, "Button", "Unfollow", 300), i(6, "Link", "Café Menu", 400), i(7, "Button", "Level 2", 500), i(8, "Button", "+", 600)]
        for (s, want) in [("new note", "1"), ("New Note button", "1"), ("the new note", "1"), ("send", "2"), ("save", "none"), ("Don't save", "4"), ("follow", "none"), ("cafe menu", "6"), ("Level 1", "none"), ("new nite", "1"), ("+", "8"), ("", "none"), ("zebra", "none"), ("note", "1"), ("menu", "6")] { t("label \(s) -> \(f(s, a))", f(s, a) == want) }
        for (s, l) in [("follow", "Unfollow"), ("install", "Uninstall"), ("subscribe", "Unsubscribe"), ("like", "Unlike"), ("enable", "Disable"), ("mute", "Unmute"), ("sign in", "Sign up"), ("delete", "Select"), ("Save changes", "Save"), ("lock", "Unlock"), ("accept", "Don't accept"), ("visible", "Invisible")] { t("never \(s) = \(l)", f(s, [i(1, "Button", l)]) == "none") }
        t("two the same", f("Copy", [i(1, "Button", "Copy"), i(2, "Button", "Copy", 100)]) == "many2")
        t("one inside the other", f("Copy", [i(1, "Button", "Copy", w: 80), i(2, "Button", "Copy", 10, w: 30)]) == "2" && f("Copy", [i(1, "Button", "Copy"), i(2, "Button", "Copy")]) == "1")
        t("kind picks", f("search box", [i(1, "TextField", "Search"), i(2, "Button", "Search", 100)]) == "1" && f("search button", [i(1, "TextField", "Search"), i(2, "Button", "Search", 100)]) == "2" && f("search", [i(1, "TextField", "Search"), i(2, "Button", "Search", 100)]) == "many2")
        t("body", i(1, "CheckBox", "Wi", on: true).body == "CheckBox \"Wi\" on" && i(1, "TextField", "Name", value: "Bo").body == "TextField \"Name\"=\"Bo\"")
        t("card hidden", !i(1, "TextField", "Card", value: "4242 4242 4242 4242").body.contains("4242"))
        let c = Look.changes([i(1, "Button", "A"), i(2, "Button", "B"), i(3, "Button", "C")], [i(1, "Button", "A"), i(2, "Button", "B2"), i(3, "Button", "C", 90), i(4, "Button", "D")])
        t("changes", c.new.map(\.id) == [4] && c.changed.map(\.id) == [2] && c.gone == [] && c.moved == 1 && Look.changes([i(1, "Button", "A")], []).gone == [1])
        t("pick keeps buttons, in order", Look.pick([i(1, "StaticText", "a"), i(2, "Button", "b"), i(3, "StaticText", "c"), i(4, "Button", "d")], lines: 3).map(\.id) == [1, 2, 4])
        func look(_ l: [Item]) -> Look { var x = Look(); x.window = true; x.pid = 1; x.items = l; return x }
        t("clock ignored", look([i(1, "StaticText", "10:41")]).mark == look([i(1, "StaticText", "10:42")]).mark && look([i(1, "TextField", "N", value: "1")]).mark != look([i(1, "TextField", "N", value: "12")]).mark)
        t("sparse", look([]).sparse && !look([i(1, "Button", "OK")]).sparse)
        t("same id only if sure", Screen.heir(i(0, "Button", "Go", 5), lost: [i(7, "Button", "Go")], new: [i(0, "Button", "Go", 5)]) == 7 && Screen.heir(i(0, "Button", "Go", 5), lost: [i(7, "Button", "Go", 0, 300)], new: [i(0, "Button", "Go", 5)]) == nil && Screen.heir(i(0, "Button", "Go", 5), lost: [i(7, "Button", "Go"), i(8, "Button", "Go", 20)], new: [i(0, "Button", "Go", 5)]) == nil)
        t("strictest", Tools.strictest([.allow, .ask("a"), .refuse("b")]) == .refuse("b") && Tools.strictest([.allow, .ask("a")]) == .ask("a") && Tools.strictest([.allow]) == .allow)
        t("still picture", Screen.differ([1, 2], [1, 2]) == 0 && Screen.differ([0], [9]) == 9 && Screen.differ([], []) == 255)
        // What the model sees, and that a second look is short.
        let s = Screen(); var l = look((1...100).map { i($0, "Button", "Thing \($0)", Double($0) * 50) }); let one = s.describe(l, request: 1); l.items[4].label = "Other"; let two = s.describe(l, request: 1), three = s.describe(l, request: 2)
        t("bounded list", one.split(separator: "\n").count < 75 && one.contains("More not listed")); t("short second look: \(two)", two.contains("Changed:\n5 Button \"Other\"") && two.count < 120); t("new request starts again", three.contains("More not listed"))
        t("spec is valid", JSONSerialization.isValidJSONObject(Tools.spec()) && Tools.spec().first?["name"] as? String == "steps")
        // Steps obey Stop and the request number, and bad plans do nothing.
        func go(_ k: Tools, _ mine: Int?, _ a: [String: Any]) -> String {
            let d = DispatchSemaphore(value: 0); var out = ""
            Task.detached { let r = await Tools.$mine.withValue(mine) { await k.run("steps", a) }; out = ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""; d.signal() }
            d.wait(); return out
        }
        let nap: [String: Any] = ["steps": [["do": "wait_for", "seconds": 0.1]]]
        let k = Tools(); k.begin(); let old = k.epoch; t("steps run", go(k, old, nap).contains("1. Waited.")); k.begin()
        t("old steps are dead", go(k, old, nap).contains("Stop") && !go(k, old, nap).contains("Waited")); k.halt(); t("stopped steps", !go(k, nil, nap).contains("Waited")); k.begin()
        t("bad step", go(k, nil, ["steps": [["do": "shell"]]]).contains("Unknown step") && go(k, nil, ["steps": []]).contains("1 to 12"))
    }
}
#endif
