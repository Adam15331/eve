import Foundation

/// Works out eve's own moves in a game of chess against the computer. The AI reads the board from the picture; the engine inside the Mac's own Chess app chooses the move. Nothing is sent anywhere.
struct ChessBoard: Equatable {
    /// 64 squares from a8 to h1. Capitals are White, "." is empty.
    var s: [Character]
    subscript(_ q: String) -> Character { get { ChessBoard.at(q).map { s[$0] } ?? "." } set { if let i = ChessBoard.at(q) { s[i] = newValue } } }
    static func at(_ q: String) -> Int? { let u = Array(q.utf8); guard u.count == 2, (97...104).contains(u[0]), (49...56).contains(u[1]) else { return nil }; return (56 - Int(u[1])) * 8 + Int(u[0]) - 97 }
    static func name(_ i: Int) -> String { String(UnicodeScalar(UInt8(97 + i % 8))) + String(8 - i / 8) }
    static func white(_ c: Character) -> Bool { c.isUppercase }

    /// Eight rows from the top of the picture. With Black at the bottom the picture is upside down.
    init?(_ rows: String, blackBelow: Bool) {
        let r = rows.split(whereSeparator: { "/\n ,".contains($0) }).map { $0.flatMap { c -> [Character] in if let n = c.wholeNumberValue, n > 0 { return Array(repeating: ".", count: n) }; return [c] } }
        guard r.count == 8, r.allSatisfy({ $0.count == 8 }) else { return nil }
        var a = r.flatMap { $0 }; if blackBelow { a.reverse() }; s = a
        guard a.allSatisfy({ ".PNBRQKpnbrqk".contains($0) }) else { return nil }
    }
    /// Why it can't be a real position, or nil.
    var wrong: String? {
        func n(_ c: Character) -> Int { s.filter { $0 == c }.count }
        if n("K") != 1 || n("k") != 1 { return "there must be one king of each colour" }
        if n("P") > 8 || n("p") > 8 || s.filter(\.isUppercase).count > 16 || s.filter(\.isLowercase).count > 16 { return "there are too many pieces" }
        if (s[0..<8] + s[56..<64]).contains(where: { $0 == "P" || $0 == "p" }) { return "a pawn can't be on the first or last row" }
        return nil
    }
    func fen(_ me: Bool, castle: Bool, passing: String?) -> String {
        let rows = (0..<8).map { r -> String in var o = "", e = 0; for c in s[r * 8..<r * 8 + 8] { if c == "." { e += 1 } else { if e > 0 { o += "\(e)"; e = 0 }; o.append(c) } }; return e > 0 ? o + "\(e)" : o }
        var c = ""
        if castle { if self["e1"] == "K" { if self["h1"] == "R" { c += "K" }; if self["a1"] == "R" { c += "Q" } }; if self["e8"] == "k" { if self["h8"] == "r" { c += "k" }; if self["a8"] == "r" { c += "q" } } }
        return rows.joined(separator: "/") + (me ? " w " : " b ") + (c.isEmpty ? "-" : c) + " " + (passing ?? "-") + " 0 1"
    }
    mutating func play(_ m: String) {
        let f = String(m.prefix(2)), t = String(m.dropFirst(2).prefix(2)), p = self[f], took = self[t]
        self[f] = "."; self[t] = m.count > 4 ? (ChessBoard.white(p) ? Character(m.suffix(1).uppercased()) : Character(m.suffix(1).lowercased())) : p
        if "Pp".contains(p), f.prefix(1) != t.prefix(1), took == "." { self[String(t.prefix(1)) + String(f.suffix(1))] = "." }
        if "Kk".contains(p) { for (k, a, b) in [("e1g1", "h1", "f1"), ("e1c1", "a1", "d1"), ("e8g8", "h8", "f8"), ("e8c8", "a8", "d8")] where m.hasPrefix(k) { self[b] = self[a]; self[a] = "." } }
    }
    /// Squares that aren't the same on both.
    func changed(_ o: ChessBoard) -> [Int] { (0..<64).filter { s[$0] != o.s[$0] } }
    /// Whether one move by that side could have led from here to there. Not every rule, but enough to notice a piece that was misread.
    func reaches(_ o: ChessBoard, white: Bool) -> Bool {
        let c = changed(o); guard (2...4).contains(c.count) else { return false }
        let left = c.filter { s[$0] != "." && ChessBoard.white(s[$0]) == white && o.s[$0] == "." }, came = c.filter { o.s[$0] != "." && ChessBoard.white(o.s[$0]) == white }, gone = c.filter { !left.contains($0) && !came.contains($0) }
        if left.count == 2 { return came.count == 2 && gone.isEmpty && Set(left.map { s[$0].lowercased() }) == ["k", "r"] && Set(came.map { o.s[$0].lowercased() }) == ["k", "r"] }
        guard left.count == 1, came.count == 1 else { return false }
        let p = s[left[0]], q = o.s[came[0]]; if gone.count == 1 { return "Pp".contains(p) && p == q && "Pp".contains(s[gone[0]]) }
        return gone.isEmpty && (p == q || "Pp".contains(p) && (came[0] / 8 == 0 || came[0] / 8 == 7) && !"KkPp".contains(q))
    }
    /// The square a pawn has just jumped over, where it can be taken.
    func jumped(_ o: ChessBoard) -> String? {
        let c = changed(o); guard c.count == 2, c[1] - c[0] == 16 else { return nil }; let p = s[c[0]] == "." ? s[c[1]] : s[c[0]]
        return "Pp".contains(p) && (s[c[0]] == "." || s[c[1]] == ".") ? ChessBoard.name(c[0] + 8) : nil
    }
}

final class ChessPlayer: @unchecked Sendable {
    static let shared = ChessPlayer()
    static let engine = "/System/Applications/Chess.app/Contents/Resources/sjeng.ChessEngine"
    static let people = "I only play chess against the computer. Help in a game against a real person is cheating, and gets accounts closed. Don't move anything. Say that in one short line."
    enum Next: Equatable { case play(String, again: Bool), wait, look(String) }
    private var before: ChessBoard?, after: ChessBoard?, move = "", doubted: ChessBoard?, moved = Set<String>(), white = true
    /// What to do with the board as it was read now.
    func next(_ b: ChessBoard, white w: Bool, fresh: Bool, best: (String) -> String?) -> Next {
        if fresh || w != white { before = nil; after = nil; doubted = nil; moved = [] }; white = w
        if let x = b.wrong { return .look("That can't be right: \(x). Take a close-up and read the board again.") }
        var passing: String?
        if let a = after, let was = before {
            if b == a { return .wait }
            if b == was { return .play(move, again: true) }        // it didn't go through
            if a.reaches(b, white: !w) { passing = a.jumped(b) }
            else if doubted != b { doubted = b; let n = a.changed(b).map(ChessBoard.name).joined(separator: ", "); return .look("One move can't have changed all of this: \(n). A piece was probably misread, or this is a new game. Look at those squares closely, then send the board again.") }
        }
        doubted = nil
        guard let m = best(b.fen(w, castle: !moved.contains(w ? "K" : "k"), passing: passing)) else { return .look("The engine found no move. Either the game is over, or the board was misread.") }
        let p = b[String(m.prefix(2))], t = b[String(m.dropFirst(2).prefix(2))]
        guard p != ".", ChessBoard.white(p) == w, t == "." || ChessBoard.white(t) != w, !"Kk".contains(t) else { return .look("That position isn't possible. Take a close-up and read the board again.") }
        var a = b; a.play(m); before = b; after = a; move = m; if "Kk".contains(p) { moved.insert(String(p)) }
        return .play(m, again: false)
    }
    /// The middle of a square in the picture.
    static func spot(_ q: String, left: Double, top: Double, right: Double, bottom: Double, blackBelow: Bool) -> (Double, Double) {
        var i = ChessBoard.at(q) ?? 0; if blackBelow { i = 63 - i }
        return (left + (right - left) * (Double(i % 8) + 0.5) / 8, top + (bottom - top) * (Double(i / 8) + 0.5) / 8)
    }
    /// The engine's move for a position, such as "e2e4".
    static func best(_ fen: String, seconds: Int = 2) -> String? {
        let p = Process(), i = Pipe(), o = Pipe(), done = DispatchSemaphore(value: 0); var all = Data(), said: String?; let lock = NSLock()
        p.executableURL = URL(fileURLWithPath: engine); p.currentDirectoryURL = FileManager.default.temporaryDirectory; p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        o.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; done.signal(); return }
            lock.withLock { all.append(d); for l in String(decoding: all, as: UTF8.self).components(separatedBy: "\n").dropLast() where l.hasPrefix("move ") && said == nil { said = String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces); done.signal() } }
        }
        guard (try? p.run()) != nil else { return nil }
        try? i.fileHandleForWriting.write(contentsOf: Data("xboard\nprotover 2\nnew\nforce\neasy\nsetboard \(fen)\ngo\n".utf8))
        // It takes no notice of a time limit, but moves at once when told to.
        if done.wait(timeout: .now() + Double(seconds)) == .timedOut { try? i.fileHandleForWriting.write(contentsOf: Data("?\n".utf8)); _ = done.wait(timeout: .now() + 3) }
        o.fileHandleForReading.readabilityHandler = nil; p.terminate()
        let m = lock.withLock { said }; return m?.range(of: "^[a-h][1-8][a-h][1-8][qrbn]?$", options: .regularExpression) != nil ? m : nil
    }
}

extension Tools {
    static let chessTool = "Your move in a chess game against the computer: a strong engine works it out and this plays it on the board, then shows the new picture. Take a screenshot first. rows: the eight rows as in the picture, top to bottom, with / between them, capitals for White, lower case for Black, a dot for each empty square. me: the colour the user plays. below: the colour at the bottom of the picture. left, top, right, bottom: the edges of the 8 by 8 squares in the latest picture. against: computer or person; look at the opponent's name, and say person if you aren't sure. fresh: true for the first move of a game. Go on until the game is over."
    func chess(_ a: [String: Any]) async throws -> Done {
        guard (a["against"] as? String)?.lowercased() == "computer" else { throw Fail(ChessPlayer.people) }
        let me = try str(a, "me").lowercased().hasPrefix("w"), low = try str(a, "below").lowercased().hasPrefix("b"), l = try num(a, "left"), t = try num(a, "top"), r = try num(a, "right"), b = try num(a, "bottom")
        guard let board = ChessBoard(try str(a, "rows"), blackBelow: low) else { throw Fail("rows must be eight rows of eight squares, such as rnbqkbnr/pppppppp/......../......../......../......../PPPPPPPP/RNBQKBNR") }
        guard r - l > 80, abs((r - l) - (b - t)) < (r - l) * 0.12 else { throw Fail("The board is square. Give the edges of its 8 by 8 squares again.") }
        guard FileManager.default.isExecutableFile(atPath: ChessPlayer.engine) else { throw Fail("The Mac's Chess app isn't here, so work out the move yourself. Never press Hint.") }
        note("Thinking about my move"); try live(); let fresh = a["fresh"] as? Bool ?? false
        let n = await withCheckedContinuation { k in DispatchQueue.global(qos: .userInitiated).async { k.resume(returning: ChessPlayer.shared.next(board, white: me, fresh: fresh) { ChessPlayer.best($0) }) } }
        try live(); var said = ""
        switch n {
        case .look(let why): said = why
        case .wait: try await Task.sleep(nanoseconds: 1_500_000_000); said = "The other side hadn't moved yet. Here is the board now."
        case .play(let m, let again):
            let p = ChessPlayer.spot(String(m.prefix(2)), left: l, top: t, right: r, bottom: b, blackBelow: low), q = ChessPlayer.spot(String(m.dropFirst(2).prefix(2)), left: l, top: t, right: r, bottom: b, blackBelow: low)
            if again { _ = try await one("click", ["x": p.0, "y": p.1, "what": "chess piece"]); _ = try await one("click", ["x": q.0, "y": q.1, "what": "chess square"]) }
            else { _ = try await one("drag", ["x1": p.0, "y1": p.1, "x2": q.0, "y2": q.1, "what": "chess piece"]) }
            try await Task.sleep(nanoseconds: 1_300_000_000)
            said = "Played \(m)." + (m.count > 4 ? " If it asks what the pawn becomes, choose the \(["q": "queen", "r": "rook", "b": "bishop", "n": "knight"][String(m.suffix(1))] ?? "queen")." : "") + " When the other side has moved, read the board from this picture and go on."
        }
        var d = try await one("screenshot", [:]); if var c = d.raw, let x = c["content"] as? [[String: Any]] { c["content"] = [["type": "text", "text": said]] + x; d.raw = c } else { d.say = said + " " + d.say }
        return d
    }
}
