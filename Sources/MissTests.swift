#if TESTING
import AppKit
/// Small misses put right on the Mac, and at least as many that must still stop. No windows and no Claude. JARVIS_ONLY=miss
enum MissTests {
    static func run(_ t: (String, Bool) -> Void) {
        defer { Screen.practice = false }
        typealias F = FakeScreen
        let any = "some.app", ch = "com.google.Chrome", wa = "net.whatsapp.WhatsApp", dc = "com.hnc.Discord"
        func k(_ l: String, _ o: Bool = false) -> [String: Any] { ["do": "click", "label": l, "optional": o] }
        func ty(_ s: String) -> [String: Any] { ["do": "type", "text": s] }
        let ret: [String: Any] = ["do": "key", "keys": "return"]
        func id(_ r: String, _ l: String) -> Int { abs((r + l).hashValue % 9000) * 10 + 5 }
        func I(_ r: String, _ l: String, _ v: String = "", on: Bool = true) -> Item { var i = F.item(id(r, l), r, l, on: on); i.value = v; return i }
        func B(_ l: String...) -> [Item] { l.map { I("Button", $0) } }
        func X(_ l: String, _ v: String = "") -> [Item] { [I("TextField", l, v)] }
        func T(_ l: String...) -> [Item] { l.map { I("StaticText", $0) } }
        func P(_ i: [Item], _ b: String = "some.app", _ title: String = "Page", dialog: Bool = false, loading: Bool = false) -> Look {
            var l = F.page([], title: title, loading: loading, bundle: b); l.dialog = dialog; l.items = i.enumerated().map { var x = $1; x.frame = CGRect(x: 100, y: 30 + Double($0) * 26, width: 160, height: 22); return x } + (dialog ? [] : l.items); return l
        }
        /// Runs a plan on a pretend app that also takes typing. What was typed and pressed is noted as "typed box: words" and "key".
        final class Run { var f: F!, box = "", typed: [String] = [], r: (text: String, bad: Bool, took: Double) = ("", false, 0) }
        func go(_ ask: String, _ s: [[String: Any]], yes: Bool = false, _ w: @escaping (Double, [String]) -> Look) -> Run {
            let o = Run(); let f = F(ask) { [unowned o] time, f in var l = w(time, f.clicks); for n in l.items.indices where l.items[n].label == o.box && Safety.textual.contains(l.items[n].role) { l.items[n].focused = true; if let x = o.typed.last { l.items[n].value = x } }; return l }; o.f = f
            f.k.ask = { [unowned f] q in f.asked.append(q); return yes }
            f.k.screen.fakeClick = { [unowned o, unowned f] _, i in f.clicks.append(i?.label ?? "xy"); if let i, Safety.textual.contains(i.role) { o.box = i.label } else { f.t0 = Date() } }
            f.k.screen.fakeDo = { [unowned o, unowned f] n, a in
                if n == "type_text" { guard f.k.screen.latest.items.contains(where: { $0.focused }) else { throw Fail("No text box has the keyboard. Click the right one first.", look: true) }; o.typed.append("\(o.box): \(a["text"] ?? "")"); return "Typed." }
                if n == "press_key" { o.typed.append("key"); return "Pressed." }
                return nil
            }
            o.r = f.go("steps", ["steps": s]); return o
        }
        func ok(_ n: String, _ o: Run, _ clicks: [String], _ typed: [String]? = nil) { t("\(n): \(o.f.clicks) \(o.typed) \(o.r.text.prefix(150))", !o.r.bad && o.f.clicks == clicks && (typed == nil || o.typed == typed!)) }
        func no(_ n: String, _ o: Run, _ clicks: [String] = []) { t("still stops, \(n): \(o.f.clicks) \(o.typed) \(o.r.text.prefix(150))", o.r.bad && o.f.clicks == clicks && o.typed.isEmpty) }

        // Typing with no box selected.
        let chat = B("Sam", "Bob") + X("Search")
        ok("the box that opened", go("tell Sam I'm late", [k("Sam"), ty("I'm late"), ret]) { s, c in c.isEmpty ? P(chat, wa) : P(chat + X("Message Sam"), wa) }, ["Sam", "Message Sam"], ["Message Sam: I'm late", "key"])
        ok("a box that comes late", go("tell Sam I'm late", [k("Sam"), ty("I'm late")]) { s, c in c.isEmpty || s < 0.9 ? P(chat, wa) : P(chat + X("Type a message"), wa) }, ["Sam", "Type a message"])
        ok("a naming dialog", go("make a playlist called Chill", [k("New playlist"), ty("Chill"), k("Create")]) { s, c in c.isEmpty ? P(B("New playlist") + X("Search songs")) : P(T("Give it a name") + X("Playlist name") + B("Cancel", "Create"), dialog: true) }, ["New playlist", "Playlist name", "Create"], ["Playlist name: Chill"])
        ok("a naming dialog that comes late", go("name it Homework", [k("Rename page"), ty("Homework")]) { s, c in c.isEmpty || s < 0.7 ? P(B("Rename page") + X("Page text")) : P(X("Document name") + B("Cancel", "Done"), dialog: true) }, ["Rename page", "Document name"])
        ok("the search button's box", go("search for cats", [k("Search"), ty("cats"), ret]) { _, _ in P(B("Search") + X("Find or start something")) }, ["Search", "Find or start something"], ["Find or start something: cats", "key"])
        ok("one plain box", go("name it Homework", [ty("Homework")]) { _, _ in P(X("Document name") + B("Bold")) }, ["Document name"])
        no("the only box is a search box, for a message", go("tell Sam I'm late", [k("Sam"), ty("I'm late"), ret]) { _, _ in P(chat, wa) }, ["Sam"])
        no("somebody else's box was open already", go("tell Sam I'm late", [k("Sam"), ty("I'm late"), ret]) { _, _ in P(B("Sam", "Bob") + X("Message Bob"), wa) }, ["Sam"])
        no("somebody else's box came up", go("tell Sam I'm late", [k("Sam"), ty("I'm late"), ret]) { _, c in P(c.isEmpty ? chat : chat + X("Message Bob"), wa) }, ["Sam"])
        no("the same on a web page", go("tell Sam I'm late", [k("Sam"), ty("I'm late"), ret]) { _, c in P(c.isEmpty ? chat : chat + X("Message @bob"), ch) }, ["Sam"])
        no("a message box with nobody chosen", go("say hello", [ty("hello"), ret]) { _, _ in P(X("Type a message"), wa) })
        no("a comment box nobody chose", go("say hello", [ty("hello"), ret]) { _, _ in P(X("Add a comment"), ch) })
        no("a password page", go("sign in", [k("Continue"), ty("sam")]) { _, c in P(c.isEmpty ? B("Continue") : X("Username") + X("password field"), ch) }, ["Continue"])
        no("only a password", go("sign in", [ty("hello")]) { _, _ in P(X("password field")) })
        for l in ["Card number", "CVV", "One-time code", "PIN", "Type DELETE to confirm", "Amount"] { no("a box for \(l)", go("fill it in", [k("Next page"), ty("123")]) { _, c in P(c.isEmpty ? B("Next page") : X(l)) }, ["Next page"]) }
        no("two new boxes", go("make an event", [k("Event"), ty("Lunch")]) { _, c in P(c.isEmpty ? B("Event") : X("Title") + X("Place")) }, ["Event"])
        no("a box with words in it", go("add milk", [k("Shopping"), ty("milk")]) { _, c in P(c.isEmpty ? B("Shopping") : X("Note text", "eggs")) }, ["Shopping"])
        no("the page's own box, before the dialog comes", go("name it Homework", [k("Rename"), ty("Homework")]) { _, _ in P(B("Rename") + X("Page text")) }, ["Rename"])
        no("a greyed-out box", go("name it Homework", [ty("Homework")]) { _, _ in P([I("TextField", "Document name", on: false)]) })
        no("a delete dialog with a box", go("tidy the album", [k("Album"), ty("Album")]) { _, c in c.isEmpty ? P(B("Album")) : P(T("This can't be undone") + X("Album name") + B("Cancel", "Delete"), dialog: true) }, ["Album"])
        no("a key into a dialog nobody expected", go("open the album", [k("Album"), ret]) { _, c in c.isEmpty ? P(B("Album")) : P(X("Album name") + B("Cancel", "OK"), dialog: true) }, ["Album"])
        do { let f = F("x") { _, _ in P(chat, wa) }; var l = P(chat + X("Message Sam"), wa); l.pid += 1; t("another app's box is never new", Mend.box(l, was: f.k.screen.scan(), clicked: B("Sam")[0], intent: Intent("tell Sam hi")) == nil) }

        // The same thing in other words.
        func one(_ ask: String, _ l: String, _ i: [Item], _ b: String = "some.app") -> Run { go(ask, [k(l)]) { _, _ in P(i, b) } }
        for (l, real) in [("Settings", "Preferences…"), ("Preferences", "Settings"), ("Notifications", "Alerts"), ("Explore", "Discover"), ("Go back", "Back"), ("New playlist", "Create playlist"), ("Create playlist", "Create a new playlist"), ("Home", "Homepage"), ("Settings page", "Settings"), ("My library", "Your library"), ("Find", "Search")] { ok("\(l) is \(real)", one("show me that", l, B(real, "Bananas")), [real]) }
        ok("and the plan goes on", go("show me the settings", [k("Settings"), k("Playback")]) { _, c in P(c.isEmpty ? B("Preferences") : B("Playback")) }, ["Preferences", "Playback"])
        for (l, real) in [("Follow", "Unfollow"), ("Enable alerts", "Disable alerts"), ("Turn on notifications", "Turn off alerts"), ("New playlist", "Delete playlist"), ("Create server", "Create server for $5"), ("Settings", "Reset preferences"), ("Notifications", "Mute alerts"), ("Search", "Research"), ("Create account", "Create page"), ("Save", "Don't save"), ("Next", "Continue"), ("Install", "Get"), ("Home", "Homework"), ("Level 1 settings", "Level 2 preferences"), ("New message", "New group"), ("Explore", "Browse and buy")] {
            let r = one("show me that", l, B(real, "Bananas")); t("still stops, \(l) is not \(real): \(r.f.clicks)", r.f.clicks.isEmpty && (r.r.bad || !r.f.asked.isEmpty))
        }
        no("two that could be meant", one("show me that", "Settings", [I("Button", "Preferences"), I("Link", "Preferences page")]))
        no("a switch", one("show me that", "Notifications", [I("CheckBox", "Alerts")])); no("greyed out", one("show me that", "Settings", [I("Button", "Preferences", on: false)]))
        no("in a chat app, where Alerts may be a channel", one("open it", "Notifications", B("Alerts"), dc))
        for ask in ["delete the alerts folder", "tell the alerts group hi", "leave the alerts server", "buy the alerts pack"] { no("not for \(ask)", one(ask, "Notifications", B("Alerts"), ch)) }
        no("not for a step that may be missing", go("show me", [k("Settings", true), ty("x")]) { _, _ in P(B("Preferences")) })
        do { let r = go("open it", [k("Settings")]) { s, _ in P(B("Preferences") + (s > 0.3 ? B("Settings") : [])) }; ok("the exact one wins if it comes", r, ["Settings"]) }

        for (l, real) in [("M", "Medium"), ("Large", "L"), ("Size S", "Small"), ("XXL", "2XL")] { ok("size \(l) is \(real)", go("put a \(l) in my basket", [k(l, true)]) { _, _ in P(B("Page", real), ch) }, [real]) }
        for (l, real) in [("M", "Large"), ("L", "XL"), ("S", "Small print"), ("L", "Like"), ("M", "Menu")] { let r = one("put it in my basket", l, B(real), ch); t("still stops, size \(l) is not \(real): \(r.f.clicks)", r.f.clicks.isEmpty && r.r.bad) }
        no("two of that size", one("put it in my basket", "M", [I("Button", "Medium"), I("Link", "Size M")], ch))

        // The button that ends a small form.
        func form(_ want: String, _ b: [Item], _ words: String = "Give it a name", box: String = "List name") -> Run { go("make a list called Fun", [k("New list"), ty("Fun"), k(want)]) { _, c in c.isEmpty ? P(B("New list")) : P(T(words) + X(box) + b, dialog: true) } }
        for (w, b) in [("Save", "Done"), ("Create", "Save"), ("Done", "OK")] { ok("\(w) is \(b) here", form(w, B("Cancel", b)), ["New list", "List name", b]) }
        for (n, r) in [("two ways on", form("Save", B("Cancel", "Done", "Create"))), ("greyed out", form("Save", B("Cancel") + [I("Button", "Done", on: false)])), ("only a way out", form("Save", B("Cancel", "Close"))), ("it would replace something", form("Save", B("Cancel", "OK"), "This will replace the old list")), ("it sends", form("Done", B("Cancel", "Send"))), ("it buys", form("Done", B("Cancel", "Buy now")))] { t("still stops, \(n): \(r.f.clicks) \(r.r.text.prefix(150))", r.r.bad && Set(r.f.clicks).isSubset(of: ["New list", "List name"])) }
        do { let r = go("rename it", [k("Rename"), k("Save")]) { _, c in c.isEmpty ? P(B("Rename")) : P(X("Name", "Old") + B("Cancel", "Done"), dialog: true) }; t("still stops, nothing was typed: \(r.f.clicks)", r.r.bad && r.f.clicks == ["Rename"]) }

        // Several of the same.
        let two = { (n: Int, l: String) -> Item in var i = I("Button", l); i.id = n; return i }
        ok("the one that just came up", go("show me the audio options", [k("Gear"), k("Audio")]) { _, c in P(c.isEmpty ? [two(1, "Gear"), two(2, "Audio")] : [two(1, "Gear"), two(2, "Audio"), two(3, "Audio")]) }, ["Gear", "Audio"])
        t("and it is the new one", { let was = P([two(1, "Gear"), two(2, "Audio")]), now = P([two(1, "Gear"), two(2, "Audio"), two(3, "Audio")]); return Mend.pick([two(2, "Audio"), two(3, "Audio")], "Audio", now, was: was, clicked: two(1, "Gear"), intent: Intent("show me"))?.id == 3 }())
        no("two came up", go("show me the audio options", [k("Gear"), k("Audio")]) { _, c in P(c.isEmpty ? [two(1, "Gear")] : [two(1, "Gear"), two(2, "Audio"), two(3, "Audio")]) }, ["Gear"])
        no("both were there all along", go("play it", [k("Gear"), k("Audio")]) { _, _ in P([two(1, "Gear"), two(2, "Audio"), two(3, "Audio")]) }, ["Gear"])
        for (l, ask, b) in [("Delete", "delete it", any), ("Sam", "message Sam", ch), ("Sam", "open Sam", wa), ("Join", "show me", ch), ("Archive", "show me", ch)] { let r = go(ask, [k("Gear"), k(l)]) { _, c in P(c.isEmpty ? [two(1, "Gear"), two(2, l)] : [two(1, "Gear"), two(2, l), two(3, l)], b) }; t("still stops, two called \(l) for \(ask): \(r.f.clicks)", r.f.clicks == ["Gear"] && r.r.bad) }
        do {
            func at(_ i: Item, _ y: Double, _ x: Double) -> Item { var j = i; j.frame = CGRect(x: x, y: y, width: 80, height: 20); return j }
            let row = at(two(1, "Celeste"), 100, 50), a = at(two(2, "Open"), 101, 300), b = at(two(3, "Open"), 200, 300); var l = P([]); l.items = [row, a, b]
            t("the one in the chosen row", Mend.pick([a, b], "Open", l, was: l, clicked: row, intent: Intent("open celeste"))?.id == 2)
            t("still stops, the row can't be told", Mend.pick([a, at(b, 101, 500)], "Open", l, was: l, clicked: row, intent: Intent("open celeste")) == nil && Mend.pick([a, b], "Open", l, was: l, clicked: at(two(9, "Celeste"), 100, 50), intent: Intent("open celeste")) == nil)
        }

        // Something in the way.
        for x in ["Not now", "No thanks", "Maybe later", "Reject all", "Got it", "Skip tour"] { ok("\(x) is in the way", go("show me the library", [k("Library")]) { _, c in c.isEmpty ? P(T("Try our new theme") + B(x, "Turn it on"), dialog: true) : P(B("Library")) }, [x, "Library"]) }
        for (n, ask, words, b) in [("cookies and Got it", "show me the library", "We use cookies", ["Got it"]), ("only a way to accept", "show me the library", "We use cookies", ["Accept all", "Manage"]), ("Allow", "show me the library", "Send you news?", ["Allow", "Block"]), ("a bare Skip", "show me the library", "Now playing", ["Skip"]), ("Decline a call", "show me the library", "Sam is calling", ["Decline", "Answer"]), ("two of them", "show me the library", "Hello", ["Not now", "No thanks"]),
                                   ("it is the job: joining", "join the chess club", "Join chess club?", ["Not now", "Join club"]), ("it is about the job", "open the chess club", "Enter the chess club?", ["Not now", "Enter"]), ("unsaved work", "show me the library", "You have unsaved changes", ["Not now", "Keep"]), ("the user speaks of it", "dismiss the tour", "A tour", ["Dismiss"]), ("sending", "send Sam the photo", "Add a caption", ["Not now", "Next"]), ("signing in", "show me the library", "You agree to the terms", ["No thanks", "Yes"])] {
            no("in the way, \(n)", go(ask, [k("Library page")]) { _, _ in P(T(words) + b.flatMap { B($0) }, ch, dialog: true) })
        }
        do { let r = go("show me the library", [k("Library")]) { _, _ in P(T("Try our new theme") + B("Not now"), dialog: true) }; t("one try, and it says so: \(r.r.text.prefix(120))", r.r.bad && r.f.clicks == ["Not now"] && r.r.text.contains("Closed a pop-up")) }

        // An id from before the page was rebuilt.
        func stale(_ then: [Item], _ now: [Item], _ title: String = "Page") -> F { var turned = false; let f = F("show me") { _, _ in turned ? P(now, any, title) : P(then) }; _ = f.go("read_screen", [:]); turned = true; _ = f.go("click", ["id": then[0].id]); return f }
        t("the same button under a new number", stale([two(1, "Library"), two(2, "Home")], [two(7, "Library"), two(8, "Home")]).clicks == ["Library"])
        for (n, f) in [("there were two", stale([two(1, "Open"), two(2, "Open")], [two(7, "Open")])), ("there are two", stale([two(1, "Open")], [two(7, "Open"), two(8, "Open")])), ("another page", stale([two(1, "Open")], [two(7, "Open")], "Other")), ("it deletes", stale([two(1, "Delete")], [two(7, "Delete")])), ("it says something else", stale([two(1, "Library")], [two(1, "Home")])), ("it joins", stale([two(1, "Join")], [two(7, "Join")]))] { t("still stops, old id, \(n): \(f.clicks)", f.clicks.isEmpty) }

        // What comes back when it stops, and Stop itself.
        do { let r = go("open it", [k("Gear"), k("Nowhere"), k("Third"), ty("words")]) { _, _ in P(B("Gear", "Other")) }; t("everything needed to carry on: \(r.r.text.prefix(300))", r.r.bad && r.r.text.contains("1. Clicked \"Gear\"") && r.r.text.contains("Not done yet: 3 click \"Third\"; 4 type \"words\"") && r.r.text.components(separatedBy: "Stopped at").count == 2 && r.r.text.contains("\"Other\"") && r.r.text.contains("Line a")) }
        for (n, s, w) in [("a box", [k("Sam"), ty("I'm late")], P(chat, wa)), ("a twin", [k("Settings")], P(B("Preferences"))), ("a pop-up", [k("Library")], P(T("Try it") + B("Not now"), dialog: true))] {
            let o = Run(), f = F("show it") { _, _ in w }; o.f = f; f.k.screen.fakeDo = { n, _ in n == "type_text" ? "Typed." : nil }; let tools = f.k; DispatchQueue.global().asyncAfter(deadline: .now() + (n == "a box" ? 1.0 : 0.3)) { tools.halt() }
            let r = f.go("steps", ["steps": s]); t("Stop while finding \(n): \(f.clicks) \(r.took)", Set(f.clicks).isSubset(of: ["Sam"]) && r.text.contains("Stop") && r.took < 1.3)
        }
        t("line breaks only in documents", Mend.paper("com.apple.Notes", role: "AXTextArea") && !Mend.paper("com.apple.Notes", role: "AXTextField") && ![wa, ch, dc, "com.apple.mail", "com.apple.MobileSMS", "com.apple.Terminal"].contains { Mend.paper($0, role: "AXTextArea") })
    }
}
#endif
