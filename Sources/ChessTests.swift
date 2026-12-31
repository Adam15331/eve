#if TESTING
import Foundation

enum ChessTests {
    static func run(_ check: (String, Bool) -> Void) {
        func t(_ w: String, _ ok: Bool) { check("chess: " + w, ok) }
        let start = "rnbqkbnr/pppppppp/......../......../......../......../PPPPPPPP/RNBQKBNR", b = ChessBoard(start, blackBelow: false)!
        t("read", b["e1"] == "K" && b["d8"] == "q" && b.wrong == nil && ChessBoard("rnbqkbnr/8", blackBelow: false) == nil && ChessBoard(start.replacingOccurrences(of: "K", with: "x"), blackBelow: false) == nil)
        t("upside down", ChessBoard(String(start.reversed()), blackBelow: true) == b)
        t("as the engine takes it", b.fen(true, castle: true, passing: nil) == "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
        func after(_ m: String...) -> ChessBoard { var x = b; m.forEach { x.play($0) }; return x }
        t("castling, taking in passing, a new queen", { var x = after("e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1"); let c = x["g1"] == "K" && x["f1"] == "R" && x["h1"] == "."; x = after("e2e4", "a7a6", "e4e5", "d7d5", "e5d6"); let e = x["d5"] == "." && x["d6"] == "P"; x = ChessBoard("8/P...k.../8/8/8/8/8/K7".replacingOccurrences(of: "8/", with: "......../"), blackBelow: false)!; x.play("a7a8q"); return c && e && x["a8"] == "Q" }())
        let one = after("e2e4"), two = after("e2e4", "e7e5")
        t("one move apart", one.reaches(two, white: false) && !one.reaches(after("e2e4", "e7e5", "d2d4"), white: false) && !one.reaches(one, white: false)); t("jumped over", one.jumped(two) == "e6" && one.jumped(after("e2e4", "e7e6")) == nil)
        var bad = two; bad["a8"] = "b"; t("a misread piece is noticed", !one.reaches(bad, white: false)); bad = b; bad["e1"] = "."; t("no king", bad.wrong != nil)
        let p = ChessPlayer(); var asked: [String] = []; func n(_ x: ChessBoard, _ f: Bool = false, _ m: String = "e2e4") -> ChessPlayer.Next { p.next(x, white: true, fresh: f) { asked.append($0); return m } }
        t("plays", n(b, true) == .play("e2e4", again: false)); t("waits its turn", n(one) == .wait); t("tries again if it didn't go through", n(b) == .play("e2e4", again: true) && asked.count == 1)
        bad = two; bad["a8"] = "b"; if case .look = n(bad) { t("looks again", asked.count == 1) } else { t("looks again", false) }
        t("goes on", n(two, false, "g1f3") == .play("g1f3", again: false) && asked.last?.hasSuffix("w KQkq e6 0 1") == true); if case .look = n(after("e2e4", "e7e5", "g1f3", "b8c6"), false, "e8e7") { t("never moves the other side", true) } else { t("never moves the other side", false) }
        let s = ChessPlayer.spot("a1", left: 100, top: 50, right: 900, bottom: 850, blackBelow: false), u = ChessPlayer.spot("a1", left: 100, top: 50, right: 900, bottom: 850, blackBelow: true); t("the right square", s == (150, 800) && u == (850, 100))
        for (w, f, m) in [("mate in one", "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 0 1", "h5f7"), ("mate as Black", "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 1", "d8h4"), ("back row", "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", "a1a8"), ("a free queen", "4k3/8/8/3q4/8/2N5/8/4K3 w - - 0 1", "c3d5")] { t("finds \(w)", ChessPlayer.best(f, seconds: 1) == m) }
        t("nothing when it's mate already", ChessPlayer.best("R5k1/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1", seconds: 1) == nil)
        let d = DispatchSemaphore(value: 0); var said = ""; let x = Tools(); Task.detached { let r = await x.run("chess_move", ["against": "person", "rows": start, "me": "white", "below": "white", "left": 0, "top": 0, "right": 800, "bottom": 800]); said = ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""; d.signal() }
        _ = d.wait(timeout: .now() + 5); t("not against people", said == ChessPlayer.people)
    }
}
#endif
