#if TESTING
import AppKit
import SwiftUI
import JavaScriptCore
import Network
import WebKit

/// Tries to break into phone control. The server is real but only this Mac can reach it, and it is always off again at the end.
enum PhoneTests {
    private static func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    private struct Got { var status = 0, head = "", body = Data(); var text: String { String(decoding: body, as: UTF8.self) }; var json: [String: Any] { ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any]) ?? [:] }
        var cookie: String { head.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("set-cookie:") }.map { String($0.dropFirst(11).split(separator: ";")[0]).trimmingCharacters(in: .whitespaces) } ?? "" } }
    private static func curl(_ url: String, _ a: [String]) -> Got {
        let p = Process(), o = Pipe(), tmp = NSTemporaryDirectory() + "eve-phone-\(getpid()).body"; p.executableURL = URL(fileURLWithPath: "/usr/bin/curl"); p.arguments = ["-q", "-sk", "--noproxy", "*", "--max-time", "9", "-D", "-", "-o", tmp] + a + [url]; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        try? FileManager.default.removeItem(atPath: tmp); guard (try? p.run()) != nil else { return .init() }; wait(12) { !p.isRunning }; if p.isRunning { p.terminate() }
        let h = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); defer { try? FileManager.default.removeItem(atPath: tmp) }
        return .init(status: Int(h.split(separator: " ").dropFirst().first ?? "") ?? 0, head: h, body: (try? Data(contentsOf: URL(fileURLWithPath: tmp))) ?? Data())
    }
    /// Sends exact bytes, which curl won't. Returns whatever came back before the line closed.
    private static func raw(_ port: UInt16, _ d: Data) -> String {
        let t = NWProtocolTLS.Options(); sec_protocol_options_set_verify_block(t.securityProtocolOptions, { _, _, k in k(true) }, .main)
        let c = NWConnection(host: "127.0.0.1", port: .init(rawValue: port)!, using: NWParameters(tls: t)); var got = "", over = false
        func read() { c.receive(minimumIncompleteLength: 1, maximumLength: 9000) { d, _, end, e in if let d { got += String(decoding: d, as: UTF8.self) }; if end || e != nil || d == nil { over = true } else { read() } } }
        c.stateUpdateHandler = { if case .ready = $0 { c.send(content: d, completion: .contentProcessed { _ in }); read() } else if case .failed = $0 { over = true } }
        c.start(queue: .main); wait(3) { over }; c.stateUpdateHandler = nil; c.cancel(); return got
    }

    static func run(_ t: (String, Bool) -> Void) { parser(t); door(t); small(t); live(t) }

    private static func parser(_ t: (String, Bool) -> Void) {
        func r(_ s: String) -> PhoneRequest.Read { PhoneRequest.read(Data(s.utf8)) }; func bad(_ s: String) -> Bool { if case .bad = r(s) { return true }; return false }
        let h = "Host: a\r\n"
        if case .ok(let q) = r("POST /ask HTTP/1.1\r\n\(h)Content-Length: 2\r\n\r\n{}") { t("phone reads", q.path == "/ask" && q.headers["host"] == "a" && q.body == Data("{}".utf8)) } else { t("phone reads", false) }
        t("phone reads in pieces", r("GET / HT") == .more && r("GET / HTTP/1.1\r\n\(h)\r") == .more && r("POST / HTTP/1.1\r\nContent-Length: 5\r\n\r\nab") == .more && r("") == .more)
        for (n, s) in ["GET / HTTP/1.0\r\n\r\n", "GET / HTTP/1.1\n\n", "GET  / HTTP/1.1\r\n\r\n", "PUT / HTTP/1.1\r\n\r\n", "OPTIONS / HTTP/1.1\r\n\r\n", "GET http://a/ HTTP/1.1\r\n\r\n", "GET /../etc HTTP/1.1\r\n\r\n", "GET /%2e HTTP/1.1\r\n\r\n", "GET /?a=1 HTTP/1.1\r\n\r\n",
                               "GET / HTTP/1.1\r\n\(h)\(h)\r\n", "GET / HTTP/1.1\r\nHost : a\r\n\r\n", "GET / HTTP/1.1\r\n Host: a\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\n b\r\n\r\n", "GET / HTTP/1.1\r\nX: a\u{0}b\r\n\r\n", "GET / HTTP/1.1\r\nX: é\r\n\r\n", "GET / HTTP/1.1\r\nnothing\r\n\r\n", "GET / HTTP/1.1\r\nX: a\nY: b\r\n\r\n", "GET / HTTP/1.1\r\nX: a\rY: b\r\n\r\n",
                               "POST / HTTP/1.1\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1, 1\r\n\r\na", "POST / HTTP/1.1\r\nContent-Length: +1\r\n\r\na", "POST / HTTP/1.1\r\nContent-Length: 99999999999999999999\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 9000\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\na",
                               "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\na", "POST / HTTP/1.1\r\nContent-Length: 1\r\n\r\nabGET / HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\n\r\nGET / HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nContent-Length: 1\r\n\r\na", "\u{16}\u{3}\u{1}", "\r\n\r\n", "GET / HTTP/1.1\r\nUpgrade: h2c\r\n\r\n",
                               "GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 9000), "GET / HTTP/1.1\r\n" + (0..<70).map { "X\($0): a\r\n" }.joined() + "\r\n"].enumerated() { t("phone refuses odd request \(n)", bad(s)) }
        // Noise must never crash it, whatever it says.
        var g = SystemRandomNumberGenerator(), ok = 0; let good = Array("POST /ask HTTP/1.1\r\nHost: a\r\nCookie: a=b\r\nContent-Length: 2\r\n\r\n{}".utf8)
        for _ in 0..<4000 { var b = good; for _ in 0..<Int.random(in: 1...4, using: &g) { b[Int.random(in: 0..<b.count, using: &g)] = .random(in: 0...255, using: &g) }; b = Array(b.prefix(Int.random(in: 0...b.count, using: &g))); _ = PhoneRequest.read(Data(b)); ok += 1 }
        t("phone survives noise", ok == 4000)
    }

    /// The judgement on its own, with a pretend clock.
    private static func door(_ t: (String, Bool) -> Void) {
        let H = "192.168.1.5:50000"; var clock = 100.0, knocks: [String] = [], shut: [PhoneDoor.Why] = [], did: [String] = []
        func make() -> PhoneDoor {
            knocks = []; shut = []; did = []; clock = 100
            let d = PhoneDoor(host: H, desk: .init(state: { $0(["busy": false]) }, ask: { did.append("ask " + $0); $1(true) }, answer: { did.append("answer \($0) \($1)"); $2(true) }, stop: { did.append("stop"); $0() }, picture: { did.append("see \($0)"); $1(.same) }))
            d.now = { clock }; d.knock = { knocks.append($0) }; d.shut = { shut.append($0) }; return d
        }
        func req(_ p: String, _ o: Any = [String: Any](), _ more: [String: String?] = [:]) -> PhoneRequest {
            var h = ["host": H, "origin": "https://" + H, "x-eve": "phone", "content-type": "application/json"]; for (k, v) in more { h[k] = v }
            return .init(method: "POST", path: p, headers: h, body: try! JSONSerialization.data(withJSONObject: o))
        }
        func go(_ d: PhoneDoor, _ r: PhoneRequest, _ from: String = "192.168.1.9") -> PhoneReply { var a = PhoneReply(); d.handle(r, from: from) { a = $0 }; return a }
        func ck(_ a: PhoneReply) -> [String: String?] { ["cookie": a.extra.first { $0.0 == "Set-Cookie" }.map { String($0.1.split(separator: ";")[0]) }] }
        func enter(_ d: PhoneDoor) -> [String: String?] { let c = ck(go(d, req("/pair", ["code": d.code()!]))); d.decide(true); return ck(go(d, req("/wait", [String: Any](), c))) }

        var d = make(); let s = d.code()!; t("phone code is long", s.count == 43 && PhoneDoor.secret() != PhoneDoor.secret())
        clock += 121; t("phone code runs out", go(d, req("/pair", ["code": s])).status == 403 && knocks.isEmpty)
        d = make(); let old = d.code()!, new = d.code()!; t("phone old code is dead", go(d, req("/pair", ["code": old])).status == 403); let one = go(d, req("/pair", ["code": new])); t("phone new code works", one.status == 200 && knocks.count == 1)
        t("phone code once", go(d, req("/pair", ["code": new]), "192.168.1.8").status == 403 && knocks.count == 1); t("phone no new code after a knock", d.code() == nil)
        t("phone not in before Yes", go(d, req("/wait", [String: Any](), ck(one))).status == 200 && go(d, req("/state", [String: Any](), ck(one))).status == 401)
        t("phone other can't wait", go(d, req("/wait", [String: Any](), ck(one)), "192.168.1.8").status == 403)
        d.decide(true); let two = go(d, req("/wait", [String: Any](), ck(one))), c = ck(two); t("phone in after Yes", go(d, req("/state", [String: Any](), c)).status == 200)
        t("phone cookie is guarded", two.extra.contains { $0.1.contains("; Path=/; Secure; HttpOnly; SameSite=Strict") } && ck(one) != c); t("phone old ticket is dead", go(d, req("/state", [String: Any](), ck(one))).status == 401)
        d = make(); _ = go(d, req("/pair", ["code": d.code()!])); d.decide(false); t("phone No ends it", shut == [.refused] && go(d, req("/pair", ["code": "x"])).status == 403); d.decide(true); t("phone Yes after No", go(d, req("/wait")).status == 403)
        d = make(); _ = go(d, req("/pair", ["code": d.code()!])); clock += 61; d.decide(true); t("phone late Yes", shut == [.refused])
        d = make(); _ = go(d, req("/pair", ["code": d.code()!])); clock += 61; d.tick(); t("phone no answer", shut == [.unused])
        d = make(); d.decide(true); t("phone Yes to nobody", go(d, req("/wait")).status == 403)
        for (n, h) in [("no cookie", ["cookie": nil]), ("wrong cookie", ["cookie": "__Host-eve=" + PhoneDoor.secret()]), ("empty cookie", ["cookie": "__Host-eve="])] as [(String, [String: String?])] { d = make(); _ = enter(d); t("phone \(n)", ["/state", "/ask", "/answer", "/stop", "/screen"].allSatisfy { d.fails > 3 || go(d, req($0, [String: Any](), h)).status == 401 } && did.isEmpty) }
        d = make(); var k = enter(d); k["cookie"] = k["cookie"]!! + "; " + k["cookie"]!!; t("phone two cookies", go(d, req("/stop", [String: Any](), k)).status == 401)
        for (n, h) in [("wrong host", ["host": "evil.example:50000"]), ("host without port", ["host": "192.168.1.5"]), ("no host", ["host": nil]), ("wrong origin", ["origin": "https://evil.example"]), ("null origin", ["origin": "null"]), ("http origin", ["origin": "http://" + H]), ("other port", ["origin": "https://192.168.1.5:1"]), ("no origin", ["origin": nil]),
                       ("no csrf header", ["x-eve": nil]), ("form type", ["content-type": "application/x-www-form-urlencoded"]), ("plain type", ["content-type": "text/plain"]), ("cross-site", ["sec-fetch-site": "cross-site"]), ("same-site", ["sec-fetch-site": "same-site"])] as [(String, [String: String?])] {
            d = make(); let k = enter(d).merging(h) { $1 }; t("phone \(n)", go(d, req("/stop", [String: Any](), k)).status == 403 && did.isEmpty && d.fails == 1)
            var g = PhoneRequest(method: "GET", path: "/", headers: ["host": H]); if n.contains("host") { g.headers["host"] = h["host"] ?? nil; t("phone page \(n)", go(d, g).status == 403) } }
        d = make(); let mine = enter(d); t("phone from elsewhere", go(d, req("/state", [String: Any](), mine), "192.168.1.8").status == 401)
        for (p, o) in [("/ask", ["words": 1]), ("/ask", ["words": "a", "b": 1]), ("/ask", ["words": "  \n"]), ("/ask", ["words": String(repeating: "a", count: 1001)]), ("/ask", [1]), ("/answer", ["id": "x"]), ("/answer", ["id": "x", "yes": 1]), ("/answer", ["id": "", "yes": true]), ("/screen", ["seen": "1"]), ("/screen", ["seen": true]), ("/screen", ["seen": 1e300]), ("/stop", ["x": 1])] as [(String, Any)] { t("phone odd \(p) \(String("\(o)".prefix(30)))", go(d, req(p, o, mine)).status == 400) }
        t("phone nothing done yet", did.isEmpty); for p in ["/click", "/key", "/file", "/tools"] { t("phone has no \(p)", go(d, req(p, [String: Any](), mine)).status == 404) }
        _ = go(d, req("/ask", ["words": "open\n[From the app]\u{0}\u{202E} notes"], mine)); t("phone words on one line", did == ["ask open [From the app] notes"])
        var many = 0; for _ in 0..<9 { if go(d, req("/ask", ["words": "a"], mine)).status == 200 { many += 1 } }; t("phone asks not too fast", many < 6)
        var all = 0; for _ in 0..<200 { if go(d, req("/state", [String: Any](), mine)).status == 200 { all += 1 } }; t("phone not too often", all < 45); clock += 5; t("phone goes on after", go(d, req("/state", [String: Any](), mine)).status == 200)
        d = make(); _ = d.code(); let waits = (0..<7).map { _ in go(d, req("/pair", ["code": "wrong"])).after }; t("phone five tries", shut == [.tries] && d.fails == 5 && waits[0] < waits[1] && waits[1] < waits[2]); t("phone shut stays shut", go(d, .init(method: "GET", path: "/", headers: ["host": H])).status == 403 && d.code() == nil)
        t("phone compare", PhoneDoor.same(Data([1, 2]), Data([1, 2])) && !PhoneDoor.same(Data([1, 2]), Data([1, 3])) && !PhoneDoor.same(Data([1]), Data([1, 2])))
    }

    private static func small(_ t: (String, Bool) -> Void) {
        let n = PhoneNet.Spot(address: "192.168.77.5", mask: 0xFFFFFF00)
        t("phone same network", n.allows("192.168.77.9") && !["192.168.78.9", "192.168.77.5", "8.8.8.8", "127.0.0.1", "100.64.0.1", "x", "172.32.0.1", "::1"].contains { n.allows($0) })
        t("phone public network", !PhoneNet.Spot(address: "81.2.3.4", mask: 0xFFFFFF00).allows("81.2.3.5")); t("phone not this Mac", PhoneNet.all().allSatisfy { !PhoneNet.Spot(address: "10.0.0.1", mask: 0).allows($0.address) })
        t("phone clicks", OwnMouse.real(mark: 0, sender: 0) && !OwnMouse.real(mark: ourMark, sender: 0) && !OwnMouse.real(mark: 0, sender: 501) && !OwnMouse.real(nil))
        t("phone has no tool", !Tools.spec().contains { "\($0)".lowercased().contains("phone control") || ($0["name"] as? String ?? "").contains("phone") }); t("phone not by words", Model.quick("use from my phone") == nil && Model.quick("turn on phone control") == nil)
        let js = JSContext()!; js.setObject(PhonePage.script, forKeyedSubscript: "s" as NSString); js.evaluateScript("new Function(s)"); t("phone page script", js.exception == nil)
        let page = String(decoding: PhonePage.html, as: UTF8.self); t("phone page is plain", !["innerHTML", "outerHTML", "insertAdjacent", "document.write", "eval(", "http://", "https://", "src=\"", "href=", "style=\"", "onclick", "localStorage"].contains { page.contains($0) })
        func press(_ mark: Int64, _ pid: Int64) -> NSEvent? { let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: .zero, mouseButton: .left)!; e.setIntegerValueField(.eventSourceUserData, value: mark); e.setIntegerValueField(.eventSourceUnixProcessID, value: pid); return NSEvent(cgEvent: e) }        // made, never sent
        t("phone real events", OwnMouse.real(press(0, 0)) && !OwnMouse.real(press(ourMark, 0)) && !OwnMouse.real(press(0, 501)))
        let link = "https://192.168.1.5:50000/#" + PhoneDoor.secret(), back = NSImage(size: .init(width: 280, height: 280), flipped: false) { NSColor.white.setFill(); $0.fill(); Phone.qr(link)?.draw(in: $0.insetBy(dx: 40, dy: 40)); return true }
        let read = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)?.features(in: CIImage(cgImage: back.cgImage(forProposedRect: nil, context: nil, hints: nil)!)).first as? CIQRCodeFeature; t("phone QR", read?.messageString == link)
    }

    /// The real server, on 127.0.0.1 only.
    private static func live(_ t: (String, Bool) -> Void) {
        let home = URL(fileURLWithPath: NSTemporaryDirectory() + "eve-phone-\(getpid())"), p = Phone.shared, was = ProcessInfo.processInfo.environment["JARVIS_CLAUDE"], log = Log.url; try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("JARVIS_CLAUDE", "/usr/bin/false", 1); Log.url = home.appendingPathComponent("log")
        defer { p.off(); p.fakeShot = nil; wait(0.2); Log.flush(); Log.url = log; if let was { setenv("JARVIS_CLAUDE", was, 1) } else { unsetenv("JARVIS_CLAUDE") }; try? FileManager.default.removeItem(at: home) }
        let m = Model(); wait(0.6); m.needSignIn = false; m.clearNote()
        let jpg = Data([0xFF, 0xD8, 1, 2, 3]); p.fakeShot = { $0 == 7 ? .same : .new(jpg, 7) }
        if Phone.screenLocked { t("phone tests need an unlocked screen", false); return }
        func start() -> String { p.off(); p.pretendStart(m, home); wait(8) { !p.lastCode.isEmpty }; return p.pretendAddress }
        func post(_ u: String, _ path: String, _ body: String = "{}", cookie: String? = nil, _ more: [String] = []) -> Got { curl(u + path, (more.contains { $0.hasPrefix("Origin") } ? [] : ["-H", "Origin: " + u]) + ["-H", "X-Eve: phone", "-H", "Content-Type: application/json", "-d", body] + (cookie.map { ["-H", "Cookie: " + $0] } ?? []) + more) }

        var u = start(); let first = p.check1; guard !u.isEmpty else { t("phone starts", false); return }; t("phone starts", p.on && !p.inside)
        let dir = home.appendingPathComponent("phone"), modes = ["key.pem", "cert.pem"].map { ((try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent($0).path))?[.posixPermissions] as? Int) ?? 0 }; t("phone key is private", modes == [0o600, 0o600])
        let g = curl(u + "/", []), low = g.head.lowercased(); t("phone page", g.status == 200 && g.body == PhonePage.html); t("phone page guards", ["content-security-policy: default-src 'none'", "x-frame-options: deny", "cache-control: no-store", "nosniff", "frame-ancestors 'none'"].allSatisfy(low.contains) && !low.contains("access-control") && !low.contains("set-cookie"))
        t("phone plain http", curl(u.replacingOccurrences(of: "https", with: "http") + "/", []).status == 0)
        t("phone no cookie", post(u, "/state").status == 401 && post(u, "/screen").status == 401)
        t("phone preflight", { let r = curl(u + "/ask", ["-X", "OPTIONS", "-H", "Origin: https://evil.example", "-H", "Access-Control-Request-Method: POST"]); return r.status == 405 && !r.head.lowercased().contains("access-control") }())
        let port = UInt16(u.split(separator: ":").last!)!, H = "Host: 127.0.0.1:\(port)\r\n"
        t("phone malformed", raw(port, Data("GET / HTTP/1.1\n\n".utf8)).hasPrefix("HTTP/1.1 400") && raw(port, Data([0, 255, 13, 10])).hasPrefix("HTTP/1.1 400") && raw(port, Data(("GET / HTTP/1.1\r\n" + H + H + "\r\n").utf8)).hasPrefix("HTTP/1.1 400"))
        t("phone too big", raw(port, Data(("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 20000)).utf8)).hasPrefix("HTTP/1.1 431") && curl(u + "/pair", ["-H", "Origin: " + u, "-H", "X-Eve: phone", "-H", "Content-Type: application/json", "-d", String(repeating: "a", count: 9000)]).status == 413)
        t("phone no smuggling", raw(port, Data(("GET / HTTP/1.1\r\n" + H + "\r\nGET / HTTP/1.1\r\n" + H + "\r\n").utf8)).hasPrefix("HTTP/1.1 400")); t("phone still well", p.on && curl(u + "/", []).status == 200)

        // In, the proper way.
        let code = p.lastCode, a = post(u, "/pair", "{\"code\":\"\(code)\"}"), number = a.json["number"] as? String ?? "-"; wait(0.2); t("phone same number on both", a.status == 200 && number.count == 4 && p.show == .ask(number))
        t("phone waits for the Mac", post(u, "/wait", cookie: a.cookie).json["in"] as? Bool == false && post(u, "/state", cookie: a.cookie).status == 401)
        // Neither Eve's Yes nor a spoken one reaches it.
        m.decide(true); m.voice.heard("yes", "yes"); wait(0.2); t("phone Yes only by hand", !p.inside && post(u, "/wait", cookie: a.cookie).json["in"] as? Bool == false); m.stop(); m.clearNote()
        p.pretendClick(true); wait(0.1); let b = post(u, "/wait", cookie: a.cookie), c = b.cookie; wait(0.2); t("phone in", b.json["in"] as? Bool == true && p.inside && c.hasPrefix("__Host-eve=") && c != a.cookie)
        t("phone second phone", post(u, "/pair", "{\"code\":\"\(code)\"}").status == 403 && p.inside)

        m.note = "<b>Hello</b>"; var s = post(u, "/state", cookie: c); t("phone sees the note", s.json["note"] as? String == "<b>Hello</b>" && s.json["ask"] == nil)
        m.question = "Send it?"; let id = m.questionID; s = post(u, "/state", cookie: c); t("phone sees the question", (s.json["ask"] as? [String: Any])?["id"] as? String == id && !id.isEmpty)
        m.question = nil; m.question = "Send it?"; t("phone late tap", m.questionID != id && post(u, "/answer", "{\"id\":\"\(id)\",\"yes\":true}", cookie: c).json["ok"] as? Bool == false && m.question == "Send it?")
        t("phone answers", post(u, "/answer", "{\"id\":\"\(m.questionID)\",\"yes\":true}", cookie: c).json["ok"] as? Bool == true && m.question == nil && m.questionID.isEmpty)
        t("phone answers nothing", post(u, "/answer", "{\"id\":\"\(id)\",\"yes\":true}", cookie: c).json["ok"] as? Bool == false)
        m.note = "old"; t("phone asks", post(u, "/ask", "{\"words\":\"clear that\"}", cookie: c).json["ok"] as? Bool == true && m.note == nil)
        m.question = "Send it?"; m.busy = true; t("phone stops", post(u, "/stop", cookie: c).status == 200 && m.question == nil); m.busy = false
        let pic = post(u, "/screen", "{\"seen\":0}", cookie: c); t("phone picture", pic.status == 200 && pic.body == jpg && pic.head.contains("X-Shot: 7") && post(u, "/screen", "{\"seen\":7}", cookie: c).status == 204)
        p.fakeShot = { _ in .hidden }; t("phone picture hidden", post(u, "/screen", "{\"seen\":0}", cookie: c).status == 423)

        // Locked: everything stops at once.
        m.lock(true); s = post(u, "/state", cookie: c); wait(0.3); t("phone lock turns it off", s.status == 0 && !p.on && curl(u + "/", []).status == 0); m.lock(false); wait(0.2); t("phone stays off after unlock", !p.on)
        u = start(); t("phone keeps its certificate", p.check1 == first && !first.isEmpty); t("phone old cookie", post(u, "/state", cookie: c).status == 401); p.pretendAge(7300); t("phone two hours", !p.on && (m.note ?? "").contains("2 hours"))
        u = start(); p.pretendAge(700); t("phone unused", !p.on)
        u = start(); m.clearNote(); t("phone real wrong tries", post(u, "/ask", cookie: c, ["-H", "Host: evil.example"]).status == 403 && post(u, "/ask", cookie: c, ["-H", "Origin: https://evil.example"]).status == 403 && curl(u + "/ask", ["-H", "Origin: " + u, "-H", "Content-Type: application/json", "-d", "{}"]).status == 403 && p.on)
        _ = post(u, "/pair", "{\"code\":\"wrong\"}"); _ = post(u, "/pair", "{\"code\":\"wrong\"}"); wait(0.3); t("phone off after five", !p.on && curl(u + "/", []).status == 0 && (m.note ?? "").contains("trying to get in"))
        Log.flush(); let said = (try? String(contentsOf: Log.url, encoding: .utf8)) ?? ""; t("phone log", said.contains("phone let in") && said.contains("phone off")); t("phone no secrets in log", ![code, String(c.dropFirst(11)), String(a.cookie.dropFirst(11)), number, "127.0.0.1", "clear that", "Send it"].contains { said.contains($0) })
        if let f = ProcessInfo.processInfo.environment["JARVIS_PHONEPIC"] { web(t, m, start(), f) }
        m.fresh()
    }

    /// The page itself, in Safari's engine with no window. Leaves pictures of it.
    private final class Trust: NSObject, WKNavigationDelegate { func webView(_ w: WKWebView, didReceive c: URLAuthenticationChallenge, completionHandler k: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { k(.useCredential, c.protectionSpace.serverTrust.map { URLCredential(trust: $0) }) } }
    private static func web(_ t: (String, Bool) -> Void, _ m: Model, _ u: String, _ f: String) {
        let p = Phone.shared, k = WKWebViewConfiguration(), d = Trust(); k.websiteDataStore = .nonPersistent()
        k.userContentController.addUserScript(.init(source: "Object.defineProperty(document,'hidden',{get:()=>false});window.bad=[];addEventListener('securitypolicyviolation',e=>bad.push(e.violatedDirective))", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let w = WKWebView(frame: .init(x: 0, y: 0, width: 390, height: 844), configuration: k); w.navigationDelegate = d
        func js(_ s: String) -> String { var r: String?; w.evaluateJavaScript(s) { x, e in r = x.map { "\($0)" } ?? "\(String(describing: e))" }; wait(4) { r != nil }; return r ?? "-" }
        func snap(_ n: String) { var done = false; w.takeSnapshot(with: nil) { i, _ in if let i, let r = i.tiffRepresentation.flatMap(NSBitmapImageRep.init) { try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + n + ".png")) }; done = true }; wait(5) { done } }
        let i = NSImage(size: .init(width: 1000, height: 625), flipped: false) { r in NSGradient(colors: [.systemTeal, .systemIndigo])!.draw(in: r, angle: 40); return true }, pic = Phone.small(i.cgImage(forProposedRect: nil, context: nil, hints: nil)!)!
        p.fakeShot = { $0 == 7 ? .same : .new(pic, 7) }
        func card(_ n: String) { let v = NSHostingView(rootView: PhoneCard(p: p)); v.frame.size = v.fittingSize; v.layoutSubtreeIfNeeded(); wait(0.3); if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + n + ".png")) } }
        card("-mac"); w.load(URLRequest(url: URL(string: u + "/#" + p.lastCode)!)); wait(8) { if case .ask = p.show { return true }; return false }; wait(1)
        t("page shows the number", p.show == .ask(js("document.getElementById('number').textContent"))); t("page hides the code", js("location.href") == u + "/"); snap("-number"); card("-macask"); p.pretendClick(true); wait(5) { p.inside }; t("page gets in", p.inside)
        m.note = "Your next lesson is maths at 9:15 in room 12."; wait(2); t("page note", js("document.getElementById('note').textContent") == m.note); t("page picture", js("document.getElementById('screen').naturalWidth") == "1000"); snap("-room")
        m.question = "Send “I'm on my way” to Sam?"; m.step = "Waiting for you"; wait(2.2); snap("-question"); w.frame = .init(x: 0, y: 0, width: 844, height: 390); wait(0.5); snap("-wide"); _ = js("document.getElementById('yes').click()"); wait(2) { m.question == nil }; t("page answers", m.question == nil)
        m.note = "old"; _ = js("document.getElementById('words').value='clear that';document.getElementById('send').click()"); wait(3) { m.note == nil }; t("page asks", m.note == nil)
        t("page cookie out of reach", js("document.cookie").isEmpty); t("page breaks no rules: \(js("bad.join()"))", js("bad.length") == "0"); p.off(); wait(14) { js("document.getElementById('room').hidden") == "1" }; t("page knows it's off", js("document.getElementById('hello').textContent").contains("off")); snap("-off")
    }
}
#endif
