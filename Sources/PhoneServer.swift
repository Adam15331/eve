import AppKit
import CryptoKit
import Network
import SystemConfiguration

/// One request from the phone's browser, read by a small, strict parser. Anything unusual is refused, never guessed at.
struct PhoneRequest: Equatable {
    var method = "", path = "", headers: [String: String] = [:], body = Data()
    enum Read: Equatable { case more, bad(Int), ok(PhoneRequest) }
    static let mostHead = 8192, mostBody = 8192, mostLines = 60
    /// Seeing one name twice is how servers get fooled, so every header may come only once.
    static func read(_ d: Data) -> Read {
        let b = [UInt8](d)
        var end = -1, i = 0, last = min(b.count, mostHead) - 4
        while i <= last { if b[i] == 13, b[i + 1] == 10, b[i + 2] == 13, b[i + 3] == 10 { end = i; last = -1 } else { i += 1 } }
        let head = end < 0 ? b.prefix(mostHead) : b[0..<end]
        // Only plain printable letters, and lines that end properly.
        for (n, x) in head.enumerated() {
            if x == 13 { if n + 1 < head.count, head[n + 1] != 10 { return .bad(400) } } else if x == 10 { if n == 0 || head[n - 1] != 13 { return .bad(400) } } else if x < 32 || x > 126 { return .bad(400) }
        }
        guard end >= 0 else { return b.count >= mostHead ? .bad(431) : .more }
        let lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n"); guard lines.count <= mostLines + 1 else { return .bad(431) }
        let first = lines[0].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard first.count == 3, first[2] == "HTTP/1.1" else { return .bad(400) }
        guard ["GET", "POST"].contains(first[0]) else { return .bad(405) }
        guard first[1].hasPrefix("/"), first[1].count <= 64, first[1].dropFirst().allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return .bad(404) }
        var r = PhoneRequest(method: first[0], path: first[1])
        for l in lines.dropFirst() {
            guard let c = l.firstIndex(of: ":") else { return .bad(400) }
            let name = l[..<c]; guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return .bad(400) }
            let k = name.lowercased(); guard r.headers[k] == nil else { return .bad(400) }
            r.headers[k] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
        }
        guard r.headers["transfer-encoding"] == nil, r.headers["expect"] == nil, r.headers["upgrade"] == nil else { return .bad(400) }
        var size = 0
        if let s = r.headers["content-length"] {
            guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return .bad(400) }
            guard s.count <= 5, let n = Int(s), n <= mostBody else { return .bad(413) }; size = n
        } else if r.method == "POST" { return .bad(411) }
        if r.method == "GET", size > 0 { return .bad(400) }
        let have = b.count - end - 4
        if have > size { return .bad(400) }        // one request at a time
        if have < size { return .more }
        r.body = Data(b[(end + 4)...]); return .ok(r)
    }
    /// The value of one cookie. Two with the same name count as none.
    func cookie(_ name: String) -> String? {
        let all = (headers["cookie"] ?? "").components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix(name + "=") }
        return all.count == 1 ? String(all[0].dropFirst(name.count + 1)) : nil
    }
}

struct PhoneReply {
    var status = 200, type = "application/json", body = Data(), extra: [(String, String)] = [], close = false, after = 0.0
    static func json(_ o: [String: Any], _ status: Int = 200) -> PhoneReply { .init(status: status, body: (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)) }
    static func no(_ status: Int, after: Double = 0) -> PhoneReply { var r = json(["ok": false], status); r.close = true; r.after = after; return r }
    var data: Data {
        let words = [200: "OK", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 411: "Length Required", 413: "Content Too Large", 423: "Locked", 429: "Too Many Requests", 431: "Request Header Fields Too Large"]
        var h = "HTTP/1.1 \(status) \(words[status] ?? "Error")\r\n"
        for (k, v) in PhonePage.guards + extra { h += "\(k): \(v)\r\n" }
        if status != 204 { h += "Content-Type: \(type)\r\nContent-Length: \(body.count)\r\n" }
        h += "Connection: \(close ? "close" : "keep-alive")\r\n\r\n"
        return Data(h.utf8) + (status == 204 ? Data() : body)
    }
}

/// Who may come in, and what they may do. Everything here runs on one queue. It knows nothing about the network, so it can be checked on its own.
/// Secrets are never kept as they are, only their SHA-256, and never logged.
final class PhoneDoor {
    /// What the phone can reach. There is nothing else.
    struct Desk {
        var state: (@escaping ([String: Any]?) -> Void) -> Void
        var ask: (String, @escaping (Bool) -> Void) -> Void
        var answer: (String, Bool, @escaping (Bool) -> Void) -> Void
        var stop: (@escaping () -> Void) -> Void
        var picture: (Int, @escaping (Shot) -> Void) -> Void
    }
    enum Shot { case new(Data, Int), same, hidden }
    enum Why { case refused, tries, unused }
    private enum Stage { case empty, code(Data, Double), asking(Data, String, Double, yes: Bool), inside(Data, String), shut }
    static let codeLife = 120.0, askLife = 60.0, most = 5, name = "__Host-eve"
    let host: String, desk: Desk
    private var stage = Stage.empty
    var calm = Bucket(rate: 5, most: 20), busy = Bucket(rate: 15, most: 40), orders = Bucket(rate: 1, most: 5)
    private(set) var fails = 0
    /// A phone used the code: show this number and ask. / The phone is in. / Phone control has to go off.
    var knock: (String) -> Void = { _ in }, welcome: () -> Void = {}, shut: (Why) -> Void = { _ in }
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    init(host: String, desk: Desk) { self.host = host; self.desk = desk }

    struct Bucket {
        let rate: Double, most: Double; var left: Double, at = -1.0
        init(rate: Double, most: Double) { self.rate = rate; self.most = most; left = most }
        mutating func take(_ t: Double) -> Bool { if at >= 0 { left = min(most, left + max(0, t - at) * rate) }; at = t; if left < 1 { return false }; left -= 1; return true }
    }
    /// 256 random bits. If the Mac can't make them, nothing opens.
    static func secret() -> String {
        var b = [UInt8](repeating: 0, count: 32); guard SecRandomCopyBytes(kSecRandomDefault, 32, &b) == errSecSuccess else { fatalError("no random numbers") }
        return Data(b).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func hash(_ s: String) -> Data { Data(SHA256.hash(data: Data(s.utf8))) }
    /// Takes the same time however much of it is right.
    static func same(_ a: Data, _ b: Data) -> Bool { guard a.count == b.count else { return false }; var x: UInt8 = 0; for (p, q) in zip(a, b) { x |= p ^ q }; return x == 0 }

    /// A new code for the QR. Any code before it stops working. None is made once a phone has knocked.
    func code() -> String? {
        switch stage { case .empty, .code: let s = Self.secret(); stage = .code(Self.hash(s), now() + Self.codeLife); return s; default: return nil }
    }
    /// Yes or No, clicked on the Mac.
    func decide(_ yes: Bool) {
        guard case .asking(let h, let from, let end, _) = stage else { return }
        if yes, now() < end { stage = .asking(h, from, now() + 20, yes: true) } else { close(.refused) }
    }
    func lock() { stage = .shut }
    private func close(_ w: Why) { if case .shut = stage { return }; stage = .shut; shut(w) }
    /// Called every second.
    func tick() { if case .asking(_, _, let end, _) = stage, now() >= end { close(.unused) } }

    /// A wrong try: slower each time, and after five the whole thing goes off.
    private func wrong(_ status: Int = 403) -> PhoneReply {
        fails += 1; Log.add("phone refused"); if fails >= Self.most { close(.tries) }
        return .no(status, after: min(4, 0.25 * pow(2, Double(fails))))
    }
    private func text(_ r: PhoneRequest, _ keys: Set<String>) -> [String: Any]? {
        guard let o = (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any], Set(o.keys) == keys else { return nil }; return o
    }

    func handle(_ r: PhoneRequest, from: String, _ done: @escaping (PhoneReply) -> Void) {
        if case .shut = stage { return done(.no(403)) }
        // Another name for this Mac means a website is trying to reach it (DNS rebinding).
        guard r.headers["host"] == host else { return done(wrong()) }
        if let o = r.headers["origin"], o != "https://" + host { return done(wrong()) }
        if r.method == "GET" {
            guard calm.take(now()) else { return done(.no(429)) }
            // The page itself holds nothing private, so it is all a stranger can get.
            return done(r.path == "/" ? PhoneReply(type: "text/html; charset=utf-8", body: PhonePage.html) : .no(404))
        }
        guard r.headers["origin"] != nil, r.headers["x-eve"] == "phone", r.headers["content-type"] == "application/json", ["same-origin", nil].contains(r.headers["sec-fetch-site"]) else { return done(wrong()) }
        switch r.path {
        case "/pair": guard calm.take(now()) else { return done(.no(429)) }; done(pair(r, from))
        case "/wait": guard calm.take(now()) else { return done(.no(429)) }; done(wait(r, from))
        case "/state", "/ask", "/answer", "/stop", "/screen":
            guard let c = r.cookie(Self.name) else { return done(calm.take(now()) ? .no(401) : .no(429)) }
            guard case .inside(let h, let who) = stage, Self.same(h, Self.hash(c)), who == from else { return done(wrong(401)) }
            guard busy.take(now()) else { return done(.no(429)) }
            inside(r, done)
        default: done(.no(404))
        }
    }

    private func pair(_ r: PhoneRequest, _ from: String) -> PhoneReply {
        guard let o = text(r, ["code"]), let s = o["code"] as? String, case .code(let h, let end) = stage, Self.same(h, Self.hash(s)), now() < end else { return wrong() }
        // Used up from here on, whatever happens next.
        let ticket = Self.secret(), number = String(format: "%04d", Int.random(in: 0...9999))
        stage = .asking(Self.hash(ticket), from, now() + Self.askLife, yes: false); knock(number)
        var a = PhoneReply.json(["number": number]); a.extra = [cookie(ticket)]; return a
    }
    private func wait(_ r: PhoneRequest, _ from: String) -> PhoneReply {
        guard text(r, []) != nil, case .asking(let h, let who, let end, let yes) = stage, let c = r.cookie(Self.name), Self.same(h, Self.hash(c)), who == from, now() < end else { return wrong() }
        guard yes else { return .json(["in": false]) }
        let token = Self.secret(); stage = .inside(Self.hash(token), from); Log.add("phone let in"); welcome()
        var a = PhoneReply.json(["in": true]); a.extra = [cookie(token)]; return a
    }
    private func cookie(_ v: String) -> (String, String) { ("Set-Cookie", "\(Self.name)=\(v); Path=/; Secure; HttpOnly; SameSite=Strict") }

    func inside(_ r: PhoneRequest, _ done: @escaping (PhoneReply) -> Void) {
        let bad = PhoneReply.no(400)
        switch r.path {
        case "/state":
            guard text(r, []) != nil else { return done(bad) }
            desk.state { done($0.map { .json($0) } ?? .no(423)) }
        case "/ask":
            guard let o = text(r, ["words"]), let raw = o["words"] as? String else { return done(bad) }
            let s = Self.line(raw); guard !s.isEmpty, s.count <= 1000 else { return done(bad) }
            guard orders.take(now()) else { return done(.no(429)) }
            desk.ask(s) { done(.json(["ok": $0])) }
        case "/answer":
            guard let o = text(r, ["id", "yes"]), let id = o["id"] as? String, let y = o["yes"] as? NSNumber, CFGetTypeID(y) == CFBooleanGetTypeID(), (1...64).contains(id.count) else { return done(bad) }
            desk.answer(id, y.boolValue) { done(.json(["ok": $0])) }
        case "/stop":
            guard text(r, []) != nil else { return done(bad) }
            desk.stop { done(.json(["ok": true])) }
        default:
            guard let o = text(r, ["seen"]), let n = o["seen"] as? NSNumber, CFGetTypeID(n) == CFNumberGetTypeID(), n.doubleValue.isFinite, abs(n.doubleValue) < 1e15 else { return done(bad) }
            desk.picture(n.intValue) {
                switch $0 {
                case .new(let d, let no): done(PhoneReply(type: "image/jpeg", body: d, extra: [("X-Shot", "\(no)")]))
                case .same: done(PhoneReply(status: 204))
                case .hidden: var a = PhoneReply.json(["ok": false], 423); a.close = false; done(a)
                }
            }
        }
    }
    /// The bar takes one line, so this does too. Invisible characters are dropped.
    static func line(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.compactMap { u in
            if CharacterSet.whitespacesAndNewlines.contains(u) || CharacterSet.newlines.contains(u) { return " " }
            if u.value == 0x200D || u.value == 0x200C { return u }        // these join letters and emoji
            return CharacterSet.controlCharacters.contains(u) ? nil : u
        })).split(separator: " ").joined(separator: " ")
    }
}

/// Listens on one address of this Mac, with TLS, for as long as phone control is on.
final class PhoneServer {
    let q = DispatchQueue(label: "phone", qos: .userInitiated)
    private var listener: NWListener?, lines: [ObjectIdentifier: Line] = [:], over = false
    private let net: PhoneNet.Spot
    var door: PhoneDoor?
    /// The network went away.
    var lost: () -> Void = {}
    static let most = 16, mostEach = 8
    init(_ n: PhoneNet.Spot) { net = n }

    /// `ready` gets the port, or nil if it didn't start.
    func start(_ id: sec_identity_t, _ ready: @escaping (UInt16?) -> Void) {
        let tls = NWProtocolTLS.Options(), o = tls.securityProtocolOptions
        sec_protocol_options_set_local_identity(o, id); sec_protocol_options_set_min_tls_protocol_version(o, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(o, "http/1.1"); sec_protocol_options_set_tls_resumption_enabled(o, false)
        let tcp = NWProtocolTCP.Options(); tcp.noDelay = true; tcp.connectionTimeout = 8; tcp.enableKeepalive = true; tcp.keepaliveIdle = 20
        let p = NWParameters(tls: tls, tcp: tcp); p.acceptLocalOnly = true; p.includePeerToPeer = false; p.allowLocalEndpointReuse = false
        p.requiredLocalEndpoint = .hostPort(host: .init(net.address), port: .any)        // this address only, never every network the Mac is on
        guard let l = try? NWListener(using: p) else { return ready(nil) }
        listener = l; l.newConnectionLimit = NWListener.InfiniteConnectionLimit; var told = false
        l.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready: if !told { told = true; ready(l.port?.rawValue) }
            case .failed, .cancelled: if !told { told = true; ready(nil) } else if self?.over == false { self?.lost() }
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in
            guard let s = self, !s.over, s.door != nil, let from = PhoneNet.remote(c.endpoint), s.net.allows(from), s.lines.count < Self.most, s.lines.values.filter({ $0.from == from }).count < Self.mostEach else { return c.cancel() }
            let n = Line(c, from, s); s.lines[ObjectIdentifier(n)] = n; n.start()
        }
        l.start(queue: q)
    }
    func stop() { q.async { self.over = true; self.door?.lock(); self.listener?.cancel(); self.listener = nil; for l in self.lines.values { l.end() }; self.lines = [:]; self.door = nil } }

    /// One connection. Every wait on it has an end.
    private final class Line {
        let c: NWConnection, from: String; private let s: PhoneServer; private var got = Data(), clock: DispatchWorkItem?, gone = false
        init(_ c: NWConnection, _ from: String, _ s: PhoneServer) { self.c = c; self.from = from; self.s = s }
        private func limit(_ t: Double) { clock?.cancel(); let w = DispatchWorkItem { [weak self] in self?.end() }; clock = w; s.q.asyncAfter(deadline: .now() + t, execute: w) }
        func end() { guard !gone else { return }; gone = true; clock?.cancel(); c.stateUpdateHandler = nil; c.forceCancel(); s.lines[ObjectIdentifier(self)] = nil }
        func start() {
            limit(8)
            c.stateUpdateHandler = { [weak self] x in switch x { case .ready: self?.read(first: true); case .failed, .cancelled, .waiting: self?.end(); default: break } }
            c.start(queue: s.q)
        }
        /// Up to 20 seconds of quiet between requests, but once one has begun it must arrive within 8.
        private func read(first: Bool = false) {
            guard !gone else { return }; if first { limit(20) }
            c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, ended, e in
                guard let self, !self.gone else { return }
                if let d, !d.isEmpty {
                    if self.got.isEmpty { self.limit(8) }; self.got.append(d)
                    switch PhoneRequest.read(self.got) {
                    case .more: if ended { self.end() } else { self.read() }
                    case .bad(let n): self.send(.no(n))
                    case .ok(let r):
                        self.got = Data(); self.limit(15)
                        guard let door = self.s.door else { return self.end() }
                        door.handle(r, from: self.from) { a in self.s.q.asyncAfter(deadline: .now() + a.after) { self.send(a) } }
                    }
                } else { self.end() }
            }
        }
        private func send(_ a: PhoneReply) {
            guard !gone else { return }; limit(10)
            c.send(content: a.data, contentContext: a.close ? .finalMessage : .defaultMessage, isComplete: a.close, completion: .contentProcessed { [weak self] e in
                guard let self, !self.gone else { return }
                if e != nil { self.end() } else if a.close { self.s.q.asyncAfter(deadline: .now() + 0.2) { self.end() } } else { self.read(first: true) }
            })
        }
    }
}

/// The Mac's own place on the local network, and who else is on it.
enum PhoneNet {
    struct Spot: Equatable {
        let address: String, mask: UInt32
        /// Only a private address in the same network, and never this Mac itself, so no program here can use it either.
        func allows(_ from: String) -> Bool {
            #if TESTING
            if address == "127.0.0.1" { return from == "127.0.0.1" }
            #endif
            guard let a = PhoneNet.number(from), let me = PhoneNet.number(address), PhoneNet.isPrivate(a), a & mask == me & mask else { return false }
            return a != me && !PhoneNet.all().contains { $0.address == from }
        }
    }
    static func number(_ s: String) -> UInt32? { IPv4Address(s).map { $0.rawValue.reduce(0) { $0 << 8 | UInt32($1) } } }
    static func isPrivate(_ a: UInt32) -> Bool { a >> 24 == 10 || a >> 20 == 0xAC1 || a >> 16 == 0xC0A8 || a >> 16 == 0xA9FE }
    static func remote(_ e: NWEndpoint) -> String? { if case .hostPort(.ipv4(let a), _) = e { return a.rawValue.map(String.init).joined(separator: ".") }; return nil }
    static func all() -> [(name: String, address: String, mask: UInt32)] {
        var p: UnsafeMutablePointer<ifaddrs>?, out: [(String, String, UInt32)] = []; guard getifaddrs(&p) == 0 else { return [] }; defer { freeifaddrs(p) }
        var i = p
        while let x = i?.pointee { i = x.ifa_next
            guard let a = x.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), x.ifa_flags & UInt32(IFF_UP) != 0, let m = x.ifa_netmask else { continue }
            func n(_ s: UnsafeMutablePointer<sockaddr>) -> UInt32 { s.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) } }
            let v = n(a); out.append((String(cString: x.ifa_name), [24, 16, 8, 0].map { String(v >> $0 & 255) }.joined(separator: "."), n(m)))
        }
        return out
    }
    /// Wi-Fi or a cable, never a VPN or a virtual network. Several: the one the Mac itself uses comes first.
    static func spot() -> Spot? {
        let main = (SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any])?["PrimaryInterface"] as? String
        let good = all().filter { $0.name.hasPrefix("en") && number($0.address).map(isPrivate) == true }.sorted { ($0.name == main ? 0 : 1, $0.address.hasPrefix("169.254") ? 1 : 0, $0.name) < ($1.name == main ? 0 : 1, $1.address.hasPrefix("169.254") ? 1 : 0, $1.name) }
        return good.first.map { Spot(address: $0.address, mask: $0.mask) }
    }
}

/// The Mac's own certificate for the phone. Made here once, kept in Eve's folder for this user only, and never put in the keychain.
enum PhoneKey {
    static func openssl(_ a: [String], in dir: URL, say: String = "") -> Data? {
        let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); p.arguments = a; p.currentDirectoryURL = dir; p.environment = ["PATH": "/usr/bin:/bin"]
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return nil }
        try? i.fileHandleForWriting.write(contentsOf: Data(say.utf8)); try? i.fileHandleForWriting.close()
        let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return p.terminationStatus == 0 ? d : nil
    }
    static func safe(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && s.st_uid == getuid() && s.st_mode & 0o077 == 0 }
    static func get(_ home: URL, _ address: String) -> (id: sec_identity_t, print: String)? {
        let dir = home.appendingPathComponent("phone"), f = FileManager.default, key = dir.appendingPathComponent("key.pem"), cert = dir.appendingPathComponent("cert.pem"), mark = dir.appendingPathComponent("for")
        let old = (try? String(contentsOf: mark, encoding: .utf8))?.split(separator: " ").map(String.init) ?? []
        // Kept while the Mac has the same address, so the phone warns only once. Browsers want one younger than about a year.
        if !(old.count == 2 && old[0] == address && Double(old[1]).map { (0..<300 * 86400).contains(Date().timeIntervalSince1970 - $0) } == true && [key, cert, mark].allSatisfy(safe)) {
            try? f.removeItem(at: dir)
            guard (try? f.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
            var name = ProcessInfo.processInfo.hostName; if name.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*$"#, options: .regularExpression) == nil || name.count > 200 { name = "localhost" }
            guard openssl(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "365", "-subj", "/CN=eve on your Mac", "-keyout", "key.pem", "-out", "cert.pem", "-addext", "subjectAltName=IP:\(address),DNS:\(name)", "-addext", "extendedKeyUsage=serverAuth", "-addext", "basicConstraints=critical,CA:FALSE", "-addext", "keyUsage=critical,digitalSignature,keyEncipherment"], in: dir) != nil,
                  f.createFile(atPath: mark.path, contents: Data("\(address) \(Int(Date().timeIntervalSince1970))".utf8)) else { return nil }
            for u in [key, cert, mark] { try? f.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path) }
            guard [key, cert, mark].allSatisfy(safe) else { return nil }
        }
        return load(dir)
    }
    static func load(_ dir: URL) -> (id: sec_identity_t, print: String)? {
        let pass = PhoneDoor.secret(); var out: CFArray?
        guard let p12 = openssl(["pkcs12", "-export", "-inkey", "key.pem", "-in", "cert.pem", "-passout", "stdin"], in: dir, say: pass + "\n"),
              SecPKCS12Import(p12 as CFData, [kSecImportExportPassphrase: pass, kSecImportToMemoryOnly: true] as CFDictionary, &out) == errSecSuccess,
              let i = (out as? [[String: Any]])?.first?[kSecImportItemIdentity as String] else { return nil }
        let who = i as! SecIdentity; var c: SecCertificate?
        guard SecIdentityCopyCertificate(who, &c) == errSecSuccess, let c, let id = sec_identity_create(who) else { return nil }
        // Written the way phones show it, so the start can be compared.
        return (id, SHA256.hash(data: SecCertificateCopyData(c) as Data).prefix(8).map { String(format: "%02X", $0) }.joined(separator: " "))
    }
}
