#if TESTING
import Foundation
/// Finding an AI that works, with pretend programs in a temporary folder. No real Claude or Codex is run.
enum ConnectTests {
    /// Each pretend program keeps what it is like in files beside it: .v its version, .in whether it is signed in, .bad how it dies, .log what it was asked.
    private static let claude = #"""
    #!/bin/sh
    echo "$*" | cut -c1-60 >> "$0.log"
    case "$1" in
    --version) [ -f "$0.dead" ] && exit 127; [ -f "$0.hang" ] && exec sleep 30; echo "$(cat "$0.v") (Claude Code)"; exit 0;;
    auth) if [ "$2" = login ]; then echo true > "$0.in"; exit 0; fi; echo "{\"loggedIn\": $(cat "$0.in")}"; exit 0;;
    update) [ -f "$0.stuck" ] || echo 2.1.400 > "$0.v"; exit 0;;
    esac
    echo "$*" | tr '\n' ' ' > "$0.args"; echo "sk-secret-word" >&2
    if [ -f "$0.bad" ]; then cat "$0.bad" >&2; exit 1; fi
    echo '{"type":"system","subtype":"init"}'
    while read -r l; do case "$l" in *'"type":"user"'*)
      [ -f "$0.dies" ] && exit 1
      if [ -f "$0.reject" ]; then echo '{"type":"result","is_error":true,"result":"Not logged in. Please run /login"}'; else echo '{"type":"result","is_error":false,"result":"Mango pie is lovely, says claude"}'; fi;; esac; done
    """#
    private static let codex = #"""
    #!/bin/sh
    echo "$*" | cut -c1-60 >> "$0.log"
    case "$1 $2" in
    "--version "*) echo "codex-cli $(cat "$0.v")"; exit 0;;
    "login status") [ "$(cat "$0.in")" = true ]; exit $?;;
    "app-server generate-json-schema") mkdir -p "$5/v2"; [ -f "$0.old" ] && echo '{"properties":{"sandbox":{},"approvalPolicy":{}}}' > "$5/v2/ThreadStartParams.json" || echo '{"properties":{"sandbox":{},"approvalPolicy":{},"environments":{},"dynamicTools":{}}}' > "$5/v2/ThreadStartParams.json"; exit 0;;
    esac
    n() { echo "$l" | sed 's/.*"id":\([0-9]*\).*/\1/'; }
    while read -r l; do case "$l" in
      *'"initialize"'*|*'"config\/read"'*) echo "{\"id\":$(n),\"result\":{}}";;
      *'"model\/list"'*) echo "{\"id\":$(n),\"result\":{\"data\":[{\"id\":\"mini\"}]}}";;
      *'"thread\/start"'*) echo '{"id":4,"result":{"thread":{"id":"T"}}}';;
      *'"turn\/start"'*) echo '{"method":"turn/started","params":{"threadId":"T","turn":{"id":"U"}}}'; echo '{"method":"item/completed","params":{"threadId":"T","item":{"type":"agentMessage","text":"Mango pie is lovely, says codex"}}}'; echo '{"method":"turn/completed","params":{"threadId":"T","turn":{"id":"U","status":"completed"}}}';;
    esac; done
    """#
    static func real() {
        for ai in [AI.claude, .codex] {
            let l = Connect.places(ai), t0 = Date(), b = Connect.best(ai, in: l); print(ai.name, l)
            print("  uses:", b.copy?.path ?? "-", b.copy?.version ?? [], b.state, "signed in:", b.copy.flatMap { Connect.signedIn(ai, $0.path) } as Any, String(format: "%.2fs", Date().timeIntervalSince(t0)))
        }
    }
    static func run(_ check: (String, Bool) -> Void) {
        func t(_ w: String, _ ok: Bool) { check("connect: " + w, ok) }
        let fm = FileManager.default, root = NSTemporaryDirectory() + "eve-connect-\(getpid())", url = Log.url, practice = Screen.practice; Log.url = URL(fileURLWithPath: root + "/log"); Screen.practice = true
        var n = 0
        defer { Connect.pretend = nil; Connect.reset(); Connect.patience = 15; Log.flush(); Log.url = url; Screen.practice = practice; try? fm.removeItem(atPath: root) }
        func put(_ p: String, _ s: String) { try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try? s.write(toFile: p, atomically: true, encoding: .utf8) }
        func make(_ ai: AI, _ v: String, signed: Bool = true, at: String? = nil, _ more: [String: String] = [:]) -> String {
            n += 1; let p = at ?? root + "/\(n)/\(ai.rawValue)"; put(p, ai == .claude ? claude : codex); try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: p); put(p + ".v", v); put(p + ".in", "\(signed)"); for (k, x) in more { put(p + "." + k, x) }; return p
        }
        func read(_ p: String) -> String { (try? String(contentsOfFile: p, encoding: .utf8)) ?? "" }
        func wait(_ s: Double, _ done: () -> Bool = { false }) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }

        // Where they are.
        let h = root + "/home", d = h + Connect.desktop
        let there = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].map { root + $0 } + ["/.local/bin/claude", "/.npm-global/bin/claude", "/.claude/local/claude", "/.volta/bin/claude", "/.bun/bin/claude", "/.nvm/versions/node/v9.1.0/bin/claude", "/.nvm/versions/node/v22.1.0/bin/claude"].map { h + $0 } + [d + "/2.1.358/2e91/claude.app/Contents/MacOS/claude", d + "/2.1.90/claude.app/Contents/MacOS/claude"]
        for p in there { _ = make(.claude, "2.1.300", at: p) }; put(d + "/predownload-version", "x"); put(h + "/.bun/bin/codex", "not a program")
        let l = Connect.places(.claude, home: h, root: root); t("every place", Set(l) == Set(there)); t("newest node first", l.firstIndex { $0.contains("v22") }! < l.firstIndex { $0.contains("v9") }!)
        t("only programs", Connect.places(.codex, home: h, root: root).isEmpty)
        let app = make(.codex, "0.180.0", at: root + "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"); t("codex in its app", Connect.places(.codex, home: h, root: root) == [app])
        t("node beside it", Connect.env("/x/bin/claude")["PATH"]?.hasPrefix("/x/bin:") == true && Connect.env("/usr/bin/claude")["PATH"] == Brain.env["PATH"])

        // The newest that works.
        let old = make(.claude, "2.1.104"), good = make(.claude, "2.1.301"), new = make(.claude, "2.1.1000"), dead = make(.claude, "9.9.9", ["dead": ""])
        let b = Connect.best(.claude, in: [old, dead, good, new]); t("newest", b.copy?.path == new && b.copy?.ready == true && b.state == .ready)
        let asked = read(new + ".log"); _ = Connect.best(.claude, in: [new]); t("remembered", read(new + ".log") == asked)
        put(new, claude + "\n# changed"); try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: new); _ = Connect.best(.claude, in: [new]); t("asked again when it changes", read(new + ".log") != asked)
        t("same version, first place", Connect.best(.claude, in: [good, make(.claude, "2.1.301")]).copy?.path == good)
        t("too old", Connect.best(.claude, in: [old]).state == .old && Connect.best(.claude, in: [make(.claude, "2.1.294")]).state == .old && Connect.best(.claude, in: [make(.claude, "2.1.295")]).state == .ready)
        t("none, broken", Connect.best(.claude, in: []).state == .missing && Connect.best(.claude, in: [dead]).state == .broken)
        Connect.patience = 0.5; let hung = make(.claude, "2.1.400", ["hang": ""]), t0 = Date(); t("slow isn't broken", Connect.best(.claude, in: [hung]).state == .slow && Connect.best(.claude, in: [hung, good]).copy?.path == good && Date().timeIntervalSince(t0) < 4); Connect.patience = 15
        t("codex that can't be shut in", Connect.best(.codex, in: [make(.codex, "0.10.0", ["old": ""])]).state == .old && Connect.best(.codex, in: [make(.codex, "0.180.0-alpha.5.1")]).state == .ready)
        Connect.refuse(good); t("refused once it wouldn't start", Connect.best(.claude, in: [good, old]).state == .old)

        // Why it stopped.
        for s in ["error: unknown option '--permission-prompts'", "It looks like your version needs an update."] { t("fault old: \(s.prefix(20))", Connect.fault(s) == .old) }
        t("fault others", Connect.fault("Not logged in · Please run /login") == .signedOut && Connect.fault("Segmentation fault") == .other && Connect.fault("") == .other)
        t("never try again in vain", [Connect.State.old, .broken, .signIn, .missing].allSatisfy { !Connect.words($0, .claude).contains("try again") } && !Why.of(Connect.words(.old)).again && !Why.of(Connect.words(.broken)).again)

        // Which one.
        func pick(_ c: [String], _ x: [String], _ p: AI? = nil) -> (AI, Connect.State) { Connect.reset(); Connect.pretend = ([.claude: c, .codex: x], p); var r: Connect.State?; Connect.settle { r = $0 }; wait(8) { r != nil }; return (AI.now, r ?? .slow) }
        let cIn = make(.claude, "2.1.301"), cOut = make(.claude, "2.1.301", signed: false), xIn = make(.codex, "0.180.0"), xOut = make(.codex, "0.180.0", signed: false)
        t("claude first", pick([cIn], [xIn]) == (.claude, .ready)); t("the one signed in", pick([cOut], [xIn]) == (.codex, .ready)); t("not the old one", pick([old], [xIn]) == (.codex, .ready))
        t("neither signed in", pick([cOut], [xOut]) == (.claude, .signIn)); t("old, other signed out", pick([old], [xOut]) == (.claude, .old)); t("only codex", pick([], [xOut]) == (.codex, .signIn)); t("nothing", pick([], []) == (.claude, .missing))
        t("the user's pick stands", pick([cOut], [xIn], .claude) == (.claude, .signIn) && pick([cIn], [xOut], .codex) == (.codex, .signIn))
        t("old isn't asked about sign-in", !read(old + ".log").contains("auth"))

        // The whole way, from request to note.
        func open(_ c: [String], _ x: [String], _ p: AI? = nil) -> Model { Connect.reset(); Connect.pretend = ([.claude: c, .codex: x], p); return Model() }
        let ask = "what do you think of mango pie"
        func go(_ m: Model, _ until: @escaping (String) -> Bool = { _ in false }) { m.submit(ask); wait(8) { !m.busy && until(m.note ?? "") } }
        func said(_ s: String) -> (String) -> Bool { { $0.contains(s) } }
        var m = open([old, cIn], []); go(m, said("says claude")); t("old one passed over", m.note?.contains("says claude") == true)
        let a = read(cIn + ".args"); t("still shut in", a.contains("--tools  --allowedTools mcp__jarvis --permission-prompts none --strict-mcp-config")); m.fresh()
        m = open([cOut], [xIn]); go(m, said("says codex")); t("the other one, unasked", m.note?.contains("says codex") == true && !m.needSignIn); m.fresh()

        let mend = make(.claude, "2.1.104"); m = open([mend], []); wait(3) { m.note != nil }; t("old, said at the start", m.note == "Your Claude needs a quick update." && m.noteButton?.name == "Update")
        go(m, said("quick update")); t("old, said when asked", m.note == "Your Claude needs a quick update." && !m.busy); t("no update by itself", !read(mend + ".log").contains("update"))
        m.noteButton?.go(); wait(8) { m.note?.contains("says claude") == true }; t("updated and carried on", m.note?.contains("says claude") == true && read(mend + ".log").components(separatedBy: "update").count == 2); m.fresh()
        let stuck = make(.claude, "2.1.104", ["stuck": ""]); m = open([stuck], []); go(m, said("quick update")); m.noteButton?.go(); wait(5) { m.note?.contains("didn't") == true }; t("update failed", m.note == "The update didn't work. Installing Claude again should fix it." && m.noteButton != nil); m.fresh()

        let sign = make(.claude, "2.1.301", signed: false); m = open([sign], [xOut]); go(m, said("carry on")); t("one sign-in note", m.note == "Sign in to Claude and I'll carry on with that." && m.needSignIn && !read(sign + ".log").contains("login"))
        m.signIn(); wait(8) { m.note?.contains("says claude") == true }; t("signed in and carried on", m.note?.contains("says claude") == true && !m.needSignIn); m.fresh()
        m = open([cOut], [xIn], .claude); go(m, said("Sign in")); t("picked, so not swapped", m.needSignIn && AI.now == .claude); m.fresh()
        let turned = make(.claude, "2.1.301", ["reject": ""]); m = open([turned], [xIn]); go(m, said("says codex")); wait(4) { m.note?.contains("says codex") == true }; t("turned away, so the other", m.note?.contains("says codex") == true && !m.needSignIn); m.fresh()

        // It passes every check, then dies at once.
        let odd = make(.claude, "2.1.500", ["bad": "error: unknown option '--tools'"]); m = open([odd, cIn], []); go(m, said("says claude")); t("another copy after one won't start", m.note?.contains("says claude") == true); m.fresh()
        m = open([odd], []); go(m, said("quick update")); t("told why", m.note == "Your Claude needs a quick update."); m.fresh()
        let crash = make(.claude, "2.1.500", ["bad": "private-thing exploded"]); m = open([crash], []); go(m, said("won't")); t("told it won't start", m.note == "Claude won't open. Installing it again should fix it."); m.fresh()
        let out = make(.claude, "2.1.500", ["bad": "Not logged in"]); m = open([out], []); go(m, said("Sign in")); t("told to sign in", m.needSignIn); m.fresh()
        let dies = make(.claude, "2.1.500", ["dies": ""]); m = open([dies], []); go(m, said("went wrong")); t("stopped partway, one button", m.note == "Something went wrong with Claude, so I stopped. Want me to try again?" && m.noteButton?.name == "Try again")
        try? fm.removeItem(atPath: dies + ".dies"); m.noteButton?.go(); wait(8) { m.note?.contains("says claude") == true }; t("tried again when asked", m.note?.contains("says claude") == true); m.fresh()
        m = open([], []); go(m, said("need")); t("told what to install", m.note == "I need Claude or ChatGPT to think with. Either one works."); m.fresh()
        wait(0.3); Log.flush(); let log = read(root + "/log"); t("nothing private in the log", !log.isEmpty && !log.contains("secret") && !log.contains("private") && !log.contains("unknown option"))
    }
}
#endif
