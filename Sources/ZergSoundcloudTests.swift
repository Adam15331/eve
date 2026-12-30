#if TESTING
import AppKit

/// Call: `ZergSoundcloudTests.run(t)`, at the end of SongsTests.run.
enum ZergSoundcloudTests {
    final class N { let f: AX.Facts, kids: [N], url: String?; init(_ role: String, _ name: String = "", _ r: CGRect = CGRect(x: 0, y: 0, width: 1200, height: 800), sub: String = "", url: String? = nil, _ kids: [N] = []) { var x = AX.Facts(); x.role = "AX" + role; x.sub = sub; x.name = name; x.frame = r; f = x; self.kids = kids; self.url = url }
        convenience init(_ role: String, _ name: String, _ kids: [N]) { self.init(role, name, CGRect(x: 0, y: 0, width: 1200, height: 800), kids) } }
    static func run(_ t: (String, Bool) -> Void) {
        var asked = 0
        let eyes = SongCloud.Eyes<N>(facts: { asked += 1; return $0.f }, kids: { $0.kids }, url: { $0.url }, inside: { $0.kids.first?.f.name ?? "" })
        let w = SongWant(app: "SoundCloud", title: "Blinding Lights", by: "The Weeknd", url: "https://soundcloud.com/search/sounds?q=x", exact: true, spoken: "blinding lights")
        func at(_ x: CGFloat, _ y: CGFloat, _ wd: CGFloat = 200, _ h: CGFloat = 20) -> CGRect { CGRect(x: x, y: y, width: wd, height: h) }
        /// One result, as deep as on the site: the play button, the uploader above the title, then small things below it.
        func row(_ y: CGFloat, _ title: String, _ by: String, _ play: String = "Play") -> N {
            N("Group", "", at(200, y, 700, 150), [N("Group", "", at(200, y, 700, 150), [N("Button", play, at(380, y + 10, 40, 40)), N("Link", by, at(430, y + 8)), N("Link", title, at(430, y + 30)),
                N("Group", "", at(380, y + 60, 500, 80), (0..<12).map { N("Group", "", at(380 + CGFloat($0) * 30, y + 60, 28, 20), [N("Button", "Extra \($0)", at(380 + CGFloat($0) * 30, y + 60, 28, 20))]) })])])
        }
        func window(_ rows: [N], url: String = "https://soundcloud.com/search/sounds?q=x", over: [N] = []) -> N {
            N("Window", "Browser", [N("Toolbar", "", at(0, 0, 1200, 60), (0..<60).map { N("Button", "Bookmark \($0)", at(CGFloat($0) * 20, 10, 18, 18)) }), N("Group", "", [N("WebArea", "Page", url: url, [N("Group", "", rows)] + over)])])
        }
        func see(_ n: N, _ want: SongWant? = nil) -> String {
            asked = 0; switch SongCloud.look(n, want ?? w, eyes) { case .press(let e): return "press \(Int(e.f.frame!.minY))"; case .playing: return "playing"; case .blocked: return "blocked"; case .others: return "others"; case .nothing: return "nothing" }
        }
        let good = window([row(100, "Blinding Lights", "Someone"), row(260, "Blinding Lights", "The Weeknd"), row(420, "Save Your Tears", "The Weeknd"), row(580, "Starboy", "The Weeknd")])
        t("cloud the singer's own: \(see(good))", see(good) == "press 270")
        func all(_ n: N) -> Int { 1 + n.kids.map(all).reduce(0, +) }
        let whole = all(good); _ = see(good); print("  soundcloud: \(asked) things asked, \(whole) in the whole window"); t("cloud asks less than half: \(asked) of \(whole)", asked * 2 < whole)
        t("cloud playing already isn't stopped", see(window([row(100, "Blinding Lights", "The Weeknd", "Pause")])) == "playing")
        t("cloud another song is on", see(window([row(100, "Starboy", "The Weeknd", "Pause"), row(260, "Blinding Lights", "The Weeknd")])) == "press 270")
        for s in ["https://music.youtube.com/", "https://soundcloud.com.evil.example/x", "http://soundcloud.com/x", "https://notsoundcloud.com/"] { t("cloud other site: \(s)", see(window([row(100, "Blinding Lights", "The Weeknd")], url: s)) == "nothing") }
        for s in ["Blinding Lights (Slowed + Reverb)", "Blinding Lights (Remix)", "Blinding Lights Radio", "Blinding"] { t("cloud not the same: \(s)", see(window([row(100, s, "The Weeknd"), row(260, "Starboy", "The Weeknd")])) == "others") }
        t("cloud the remix they asked for", see(window([row(100, "Blinding Lights", "The Weeknd"), row(260, "Blinding Lights (Remix)", "The Weeknd")]), SongWant(app: "SoundCloud", title: "Blinding Lights (Remix)", by: "The Weeknd", url: w.url, exact: true, spoken: "blinding lights remix")) != "others")
        t("cloud with the singer in the title", see(window([row(100, "The Weeknd - Blinding Lights (Official Audio)", "Uploads"), row(260, "Blinding Lights", "The Weeknd")])) == "press 270" && see(window([row(100, "The Weeknd - Blinding Lights (Official Audio)", "Uploads"), row(260, "Nobody - Blinding Lights", "Nobody")])) == "press 110")
        t("cloud only someone else's", see(window([row(100, "Blinding Lights", "Someone"), row(260, "Blinding Lights", "Another")])) == "others")
        t("cloud nothing there yet", see(window([])) == "nothing" && see(N("Window", "Browser", [])) == "nothing")
        // Cookie boxes are never answered.
        let banner = N("Group", "Cookie banner", at(0, 640, 1200, 160), sub: "AXApplicationDialog", [N("StaticText", "We use cookies", at(20, 660)), N("Button", "Accept All", at(900, 700, 120, 30))])
        t("cloud a cookie banner lower down is left alone", see(window([row(100, "Blinding Lights", "The Weeknd")], over: [banner])) == "press 110")
        t("cloud under the cookie banner", see(window([row(640, "Blinding Lights", "The Weeknd")], over: [banner])) == "blocked")
        t("cloud a big box", see(window([row(100, "Blinding Lights", "The Weeknd")], over: [N("Group", "Sign in", at(200, 100, 800, 600), sub: "AXApplicationDialog", [])])) == "blocked")
        t("cloud loose cookie buttons", see(window([row(640, "Blinding Lights", "The Weeknd")], over: [N("Button", "Accept all cookies", at(900, 700, 120, 30))])) == "blocked")
        t("cloud a song called Cookies", see(window([row(100, "Cookies", "The Weeknd")]), SongWant(app: "SoundCloud", title: "Cookies", by: "The Weeknd", url: w.url, exact: true, spoken: "cookies")) == "press 110")
    }
}
#endif
