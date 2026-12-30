#if TESTING
import AppKit

/// The second round of fixes from the outside test of 30 December 2026: answers, safety and the rest. JARVIS_ONLY=fixes-rest
enum FixesRest {
    static func run(_ t: (String, Bool) -> Void) {
        let web = "com.google.Chrome", T = "com.apple.Terminal"
        func asks(_ v: Verdict?) -> Bool { if case .ask = v { return true }; return false }
        func no(_ v: Verdict?) -> Bool { if case .refuse = v { return true }; return false }
        func press(_ l: String, _ d: String = "", _ r: String = "open this page", _ b: String = "com.google.Chrome", _ a: String? = nil, _ role: String = "AXButton") -> Verdict { Safety.click(bundle: b, label: l, described: d.isEmpty ? "Click \(l)" : d, role: role, alert: a, intent: Intent(r)) }

        // Wrong answers.
        for (q, a) in [("How many m in km", "1,000 metres."), ("how many g in kg", "1,000 grams."), ("how many feet in 12 inches", "1 foot."), ("how many inches in 2.54 cm", "1 inch."), ("how many feet in 24 inches", "2 feet."), ("How many minutes in an hour", "60 minutes."), ("how many seconds in a minute", "60 seconds."), ("how many m in mammoth", "3."), ("how many s in mississippi", "4."),
                       ("share 12 sweets between 4 kids", "3 each."), ("split $90 with 3 people", "$30 each."), ("share $90 with 3 people", "$30 each.")] { let g = Instant.answer(q); t("\(q) -> \(g ?? "nil")", g == a) }
        t("sharing is not a sum", Instant.answer("Share 3 photos with 2 friends") == nil)
        for (a, b) in [("Search Google for roadblocks near me", "Search Google for roadblocks near me"), ("is there a roadblock on my way", "is there a roadblock on my way"), ("roadblocks on the road today", "roadblocks on the road today"), ("open roadblocks", "open Roblox"), ("open roadblock studio", "open Roblox studio"), ("play roadblocks", "play Roblox")] { t("tidy \(a) -> \(Voice.tidy(a))", Voice.tidy(a) == b) }

        // Names and prices that only look like spending.
        for l in ["Money Heist", "Pay It Forward", "Buy Nothing Project", "Transfer learning", "The Purge", "Money", "Wipe Out", "Permanent Record", "Transfer news", "Under $25", "$25 to $50", "$50 & Up", "Up to £20", "Free delivery over $35", "Cart total $19.99"] { let v = press(l, "Open \(l)", "open the first result", web, nil, "AXLink"); t("no question: \(l)", v == .allow) }
        for l in ["Add to cart - $19.99", "Add to basket £5"] { t("a basket is no payment: \(l)", press(l, "", "add the blue shoes to my cart") == .allow) }
        for l in ["Buy now", "Pay $25", "$25", "Send money", "Add money", "Transfer", "Place bet", "Invest now", "Pledge", "Yes, charge me", "Reload balance", "Reset everything", "Empty spam", "Destroy", "Purge deleted items", "Checkout", "Buy with 1-Click", "Add to cart and pay $5", "Total $25 Pay now"] { t("still asks: \(l)", asks(press(l))) }

        // Boxes that warn, and boxes that say it is over.
        for a in ["Your subscription starts now.", "Total: 45.00", "Your wallet balance will be used.", "Funds will be sent right away and can't be returned.", "This order will be placed.", "Fees apply.", "Your data will not be recoverable.", "You won’t be able to get it back.", "Deleted items can't be restored.", "The database will be dropped.", "You will lose all your data.", "Your files will be lost."] { t("warned: \(a)", asks(press("OK", "", "open this page", web, a))) }
        for a in ["Payment received. Thank you!", "Payment successful", "Thanks for your purchase.", "Nothing will be deleted."] { t("over: \(a)", press("OK", "", "open this page", web, a) == .allow) }
        t("over, but more to pay", asks(press("OK", "", "open this page", web, "Payment received. Your card will be charged again tomorrow for $20.")))

        // Checks that a person is there.
        for l in ["Not a robot", "I'm not a bot", "Are you a robot?", "Human verification", "Cloudflare Turnstile"] { t("person: \(l)", no(press(l, "", "log in", web, nil, "AXCheckBox"))) }
        t("person, box without a name", no(press("", "Tick the I'm not a robot box", "log in", web, nil, "AXCheckBox")) && no(press("", "Click the reCAPTCHA checkbox", "log in")))
        func type(_ box: String, _ role: String = "AXTextField", _ s: String = "hello12") -> Verdict { Safety.typing(s, bundle: web, secure: false, role: role, box: box, intent: Intent("fill this in")) }
        for b in ["Card #", "CardNumber", "cc-number", "Number on card", "Expiry", "Valid thru", "Sort code", "Recovery key", "API key", "Type the numbers you hear"] { t("theirs to type: \(b)", no(type(b))) }
        t("also in a big box", no(type("Password", "AXTextArea")) && no(type("Card number", "AXTextArea"))); t("a message about a password", type("Message #password-help", "AXTextArea") == .allow && type("Write a comment", "AXTextArea") == .allow && type("Keywords") == .allow)

        // Return.
        func enter(_ focus: String, _ draft: String, _ r: String = "open this page") -> Verdict { Safety.key("return", mods: [], bundle: web, focusIsSearch: false, focusIsText: true, draft: draft, role: "AXTextField", focus: focus, intent: Intent(r)) }
        t("typed to confirm", asks(enter("type delete to confirm", "delete")) && asks(enter("", "delete my account")) && asks(enter("enter the name to continue", "eve"))); t("plain boxes go on", enter("first name", "Sam") == .allow && enter("title", "Delete Me") == .allow)

        // Addresses.
        func url(_ s: String, _ r: String = "open that") -> Verdict { Safety.url(s, intent: Intent(r)) }
        t("no card in an address", no(url("https://x.com/?q=4111+1111+1111+1111")) && no(url("https://x.com/?n=4111111111111111"))); t("no key in an address", no(url("https://x.com/?password=hunter2")) && no(url("https://x.com/?q=sk-abcdefghijklmnop")))
        t("ordinary addresses", ["https://www.google.com/search?q=how+to+reset+my+password", "https://x.com/a/status/1734567890123456789", "https://www.facebook.com/photo?fbid=4111111111111111&fb_id=4111111111111111".replacingOccurrences(of: "fbid=4111111111111111&", with: ""), "https://youtube.com/watch?v=abc"].allSatisfy { url($0) == .allow }); t("long text to a stranger", asks(url("https://x.com/?t=" + String(repeating: "word+", count: 80))))

        // Numbers that are no card.
        t("a phone's own number", !Safety.hasCardNumber("356938035643809") && !Safety.hasCardNumber("490154203237518")); t("cards are still cards", ["378282246310005", "4111111111111111", "5555 5555 5555 4444", "4222222222222"].allSatisfy(Safety.hasCardNumber))
        t("cells side by side", Safety.hasCardNumber("4111 1111 1111 1111") && !Safety.hasCardNumber("4111;1111;1111;1111"))

        // Apps that were missing.
        for b in ["com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.google.Chrome.canary"] { t("browser: \(b)", Safety.isBrowser(b)) }; t("signal", Safety.messaging.contains("org.whispersystems.signal-desktop") && asks(press("Delete", "", "delete that", "org.whispersystems.signal-desktop"))); t("more terminals and editors", Shell.covers("co.zeit.hyper") && Shell.covers("com.jetbrains.pycharm") && Shell.covers("com.vscodium") && !Shell.covers("com.jetbrains.toolbox"))
        t("hyper is judged", asks(Shell.key("return", mods: [], bundle: "co.zeit.hyper", title: "zsh", focus: "", isText: true, screen: "me@mac ~ % rm -rf x", typed: "rm -rf x", intent: Intent("open youtube"))))

        // The whole command is on the card.
        let long = "echo " + String(repeating: "a", count: 60) + "; rm -rf ~/Documents; echo " + String(repeating: "b", count: 60)
        t("nothing hidden in the middle", { if case .ask(let q) = Shell.run(long, intent: Intent("open youtube")) { return q.contains("rm -rf ~/Documents") }; return false }()); t("says what is missing", Shell.shown(String(repeating: "x", count: 900)).contains("(400 more letters)"))
        for c in ["ls ~/My\\ Folder", "git -C ~/app status", "awk '{print}' a.txt"] { t("no card: \(c)", Shell.run(c, intent: Intent("run it in the terminal")) == .allow) }; for c in ["rm ~/My\\ Folder", "git -C ~/app push --force", "awk 'BEGIN{system(\"rm x\")}'", "ls \\$(rm x)"] { t("card: \(c)", asks(Shell.run(c, intent: Intent("fix the build")))) }

        // Another AI's question is not answered by typing a number.
        let ask = "Do you want to make this edit?\n❯ 1. Yes\n  2. Yes, and don't ask again\n  3. No"
        func answers(_ s: String, _ title: String = "✳ Fix bug — claude", _ screen: String? = nil, _ typed: String = "") -> Bool { Shell.answers(s, bundle: T, title: title, focus: "", screen: screen ?? ask, typed: typed) }
        t("a number is an answer", answers("1") && answers("2\n") && answers("y") && answers("1 please")); t("words are not", !answers("fix the login page", nil ?? "✳ Fix bug — claude", "❯ ") && !answers("3 bugs left", "✳ x — claude", "❯ ") && !answers("1", "app — -zsh — 80×24", "me@mac ~ % "))

        // The second round of names, menus and warnings.
        for l in ["Delete playlist", "Delete vault", "Hard delete"] { t("more than was asked: \(l)", asks(press(l, "", "delete this comment"))) }
        t("undoing is not deleting", press("Delete photo", "", "undo the delete") != .allow); t("price in another currency", asks(press("Continue · SGD 12")) && asks(press("80 SR")) && asks(press("Confirm R99.00")))
        for l in ["From $19.99", "Was $30", "You save $5"] { t("only a price: \(l)", press(l, "Open \(l)", "open the first one", web, nil, "AXLink") == .allow) }
        t("robot, described only", no(press("Verify", "Click the reCAPTCHA checkbox", "log in")) && no(press("Slide to verify", "", "log in"))); t("payment form", asks(enter("CVC", "123")) && asks(enter("Cardholder name", "Sam")))
        t("odd marks in a card", ["4111\u{200B}1111\u{200B}1111\u{200B}1111", "4111*1111*1111*1111", "4111 : 1111 : 1111 : 1111"].allSatisfy(Safety.hasCardNumber) && !Safety.hasCardNumber("2020*2021*2022*2023"))
        for c in ["docker push x/y", "rimraf dist", "python3.12 -m pip uninstall x", "gh api repos/a/b -f title=x", "git grep --open-files-in-pager=./x foo", "ls(){ rm x }", "aider --yes-always", "sed --in-place s/a/b/ a.txt", "echo hi >&2f"] { t("asks although named: \(c)", asks(Shell.run(c, intent: Intent("run \(c)"))) || no(Shell.run(c, intent: Intent("run \(c)")))) }
        t("private files", no(Shell.run("cat env.local", intent: Intent("fix the build"))) && no(Shell.run("cat .envrc", intent: Intent("fix the build"))))
        t("Return would answer another AI", no(Shell.key("return", mods: [], bundle: T, title: "✳ Fix bug — claude", focus: "shell", isText: true, screen: "Do you want to proceed?\n❯ 1. Yes\n  2. Yes, and don't ask again\n  3. No", typed: "fix the bug", intent: Intent("fix the bug"))) && Shell.key("return", mods: [], bundle: T, title: "✳ Fix bug — claude", focus: "shell", isText: true, screen: "❯ fix the bug", typed: "fix the bug", intent: Intent("tell claude to fix the bug")) == .allow)
        t("something was on the line", asks(Shell.key("return", mods: [], bundle: T, title: "app — -zsh — 80×24", focus: "shell", isText: true, screen: "me  ~  sudo ls -la", typed: "ls -la", intent: Intent("open terminal and run this"))))
        t("short words", Ears.lone("Cause.") == "Pause" && Ears.lone("Muse") == "Mute" && Ears.lone("Because it rains") == "Because it rains" && Ears.lone("Stop.") == "Stop.")

        t("music that is locked", Songs.locked("eve isn't allowed to control Music. The user can allow it in System Settings.") == "Music" && Songs.locked("Music didn't take that. Do it by clicking.") == nil)
        for (q, k) in [("set a pasta timer for 20 minutes", "timer:1200:pasta"), ("start a tea timer for 5 minutes", "timer:300:tea"), ("set a timer for 20 minutes for pasta", "timer:1200:pasta"), ("set a 10 minute timer", "timer:600:")] { let g = Timers.key(q, running: false); t("timer: \(q) -> \(g ?? "nil")", g == k) }
        t("not a timer", Timers.key("set a pasta recipe for 20 people", running: false) == nil && Timers.key("find a timer app for 20 dollars", running: false) == nil)

        // Saved jobs.
        let g = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-clock-\(getpid()).json"); Saved.wipe(g); defer { Saved.wipe(g) }
        let m = Memory(g); for n in 0..<300 { m.keep("open page \(n) in discord", [.init(kind: "app", name: "Discord")], end: ["a"]) }
        m.later(86_400 * 30); m.keep("open my friends list", [.init(kind: "app", name: "Discord")], end: ["a"]); t("a new job stays after a wrong clock", m.recall("open my friends list", front: "") != nil); m.keep("open my homework list", [.init(kind: "app", name: "Discord")], end: ["a"]); t("and after the next one", m.recall("open my friends list", front: "") != nil && m.count == 300)
        let at = Atlas(), odd = at.fits("Send\rnow") || at.fits("Send\u{2028}now"); t("a name is one line", !odd && at.fits("Send now"))
    }
}
#endif
