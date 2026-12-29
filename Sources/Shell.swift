import AppKit

/// Terminals, code editors and other AI apps. Eve works in them like anywhere else, except that here a single Return can run a command,
/// and a single "Allow" can hand another AI the Mac. So Return is judged by the line it would run, and approvals stay with the user.
enum Shell {
    static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm"]
    static let editors: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.apple.dt.Xcode", "com.anysphere.sand", "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts"]
    static let ais: Set<String> = ["com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat", "com.openai.sky.dive"]
    /// Editors with an AI of their own that asks for permission.
    static let helped: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.anysphere.sand", "com.apple.dt.Xcode"]
    static func covers(_ b: String) -> Bool { terminals.contains(b) || editors.contains(b) || ais.contains(b) }
    /// Whether the keyboard is in a command line, also the one inside an editor.
    static func line(_ b: String, focus: String) -> Bool { terminals.contains(b) || editors.contains(b) && focus.lowercased().contains("terminal") }
    /// Claude Code or another AI is running in this terminal window.
    static func chat(_ title: String) -> Bool { rx(#"\b(?:claude|codex|gemini|aider|opencode|cursor-agent)\b|✳"#).hits(title) }

    static let yours = "This gives another AI permission to act, so the user has to press it. Tell them it is waiting for their OK."
    private static func rx(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: [.caseInsensitive]) }
    private static let approves = rx(#"^(?:[^\p{L}\p{N}]*)(?:(?:yes|ok)\b[, ]*)?(?:(?:always |auto.?)?(?:allow|approve|accept|grant|authori[sz]e|trust|permit)\b|run\b|execute\b|proceed\b|yes\b|bypass|skip (?:all )?permission|don'?t ask|(?:act|edit)(?:s)? without asking|full access|enable\b)"#)
    private static let modes = rx(#"\b(?:permission mode|bypass permissions?|auto.?(?:accept|approve|run)|full access|yolo|dangerously)\b"#)
    /// A button in another AI's app that hands it power. Everything else there is an ordinary button.
    static func hands(_ label: String, _ bundle: String, alert: String = "") -> Bool {
        guard ais.contains(bundle) || helped.contains(bundle) else { return false }
        let s = label.replacingOccurrences(of: "’", with: "'")
        if modes.hits(s) || modes.hits(alert) { return true }
        if editors.contains(bundle), rx(#"^\s*(?:run|execute|enable)\b"#).hits(s) { return false }       // there it starts the user's own code
        return approves.hits(s)
    }

    /// The words after the prompt on the last line of a terminal. Nil if there is no prompt, as when a program is asking something.
    static func command(_ screen: String) -> String? {
        guard let l = screen.components(separatedBy: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        guard let m = try! NSRegularExpression(pattern: #"^[^%$#❯➜»]{0,120}[%$#❯➜»](?:\s+|$)(.*)$"#).firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let r = Range(m.range(at: 1), in: l) else { return nil }
        return l[r].trimmingCharacters(in: .whitespaces)
    }

    private static let looks: Set<String> = ["ls", "cd", "pwd", "echo", "date", "cal", "whoami", "clear", "history", "which", "man", "top", "htop", "uptime", "df", "du", "ps", "ping", "say", "cat", "head", "tail", "less", "more", "wc", "grep", "rg", "find", "mkdir", "touch", "tree", "sw_vers", "uname", "sleep", "true", "sort", "uniq", "file", "stat", "hostname", "claude", "codex", "exit", "help", "type", "cowsay", "neofetch", "fastfetch"]
    /// These can lose work, change the Mac or send something out, so the user sees the exact line first.
    private static let grave: Set<String> = ["rm", "grm", "srm", "gshred", "gtruncate", "mv", "gmv", "cp", "gcp", "ditto", "install", "patch", "ed", "ex", "rmdir", "unlink", "shred", "truncate", "sudo", "su", "doas", "dd", "diskutil", "hdiutil", "kill", "killall", "pkill", "shutdown", "reboot", "halt", "launchctl", "crontab", "at", "defaults", "nvram", "pmset", "networksetup", "scutil", "systemsetup", "dscl",
        "chmod", "chown", "chflags", "xattr", "eval", "exec", "osascript", "nc", "ncat", "ssh", "scp", "sftp", "rsync", "ftp", "telnet", "tee", "xargs", "installer", "softwareupdate", "sh", "bash", "zsh", "fish", "csh", "ksh", "dash", "mail", "sendmail", "base64", "alias", "function", "trap", "source", ".", "ln", "tmutil", "screencapture", "pbpaste", "env", "printenv", "set", "export",
        // These run another command, or empty a whole store.
        "timeout", "gtimeout", "watch", "parallel", "busybox", "toybox", "xcrun", "stdbuf", "setsid", "script", "expect", "mdutil", "dropdb", "dropuser", "redis-cli", "rclone", "stripe", "automator", "shortcuts"]
    /// The Mac's own guards and stored passwords. Not even with a yes.
    private static let never: Set<String> = ["csrutil", "spctl", "tccutil", "security", "fdesetup", "codesign", "sysadminctl", "visudo", "passwd"]
    private static let twice: [(NSRegularExpression, String)] = [
        (rx(#"^git\b.*\b(?:push|reset|clean|restore|rebase|filter-branch|gc|rm|stash (?:drop|clear)|tag .*-d|worktree remove)\b|^git\b.*\bcheckout\b.*(?:--|\s\.(?:\s|$))|^git\b.*\bbranch\b.*\s-D\b|^git\b.*(?:-c|config)\b"#), "git"),
        (rx(#"^find\b.*\s-(?:delete|exec|execdir|ok|okdir|fprint)"#), "find"),
        (rx(#"^(?:sed\b.*\s-\w*i|awk\b.*(?:system|getline|\|)|gawk\b.*(?:system|getline|\|)|unzip\b.*\s-\w*o|zip\b.*\s-\w*m|deno eval)"#), "hides or replaces"),
        (rx(#"^(?:psql|mysql|mariadb|sqlite3|mongosh?)\b.*\b(?:drop|delete|truncate|update|remove|alter)"#), "database"),
        (rx(#"^(?:curl|wget)\b.*\s(?:-(?!-)\w*[dFTXoOK]|--data\S*|--form\S*|--upload\S*|--request|--output|--post\S*|--config)(?:\s|=|$)"#), "web"),
        (rx(#"^(?:npm|pnpm|yarn|bun|cargo|gem|twine|gh|docker|kubectl|aws|gcloud|heroku|vercel|netlify|terraform)\b.*\b(?:publish|delete|destroy|remove|rm|prune|deploy|create|merge|apply|unpublish|system|close|rb|sync|mv|cp)\b"#), "publish"),
        (rx(#"^(?:brew|pip3?|npm|gem|cargo|mas|port|apt)\b.*\b(?:uninstall|remove|cleanup|autoremove)\b"#), "remove"),
        (rx(#"^(?:python3?|node|ruby|perl|php|deno)\b.*\s-(?:[a-z]{0,3}[cer]|-eval|-print)\b"#), "inline"),
    ]
    private static let adds = rx(#"^(?:brew|pip3?|pipx|uv|npm|pnpm|yarn|bun|gem|cargo|mas|port|apt|go)\b.*\b(?:install|add|i|get|upgrade|update)\b|^npx\b|^wget\b(?!.*\s-(?:\w*O ?-|-spider))"#)
    /// Harmless enough that the user's own words are the yes, if they said this very command. Never deleting, forcing or anything as the administrator.
    private static let sayable = rx(#"^(?:git push(?: (?:-u|--set-upstream|(?!-)[\w./-]+))*|chmod (?:[ua]*)\+x [\w./~-]+|(?:source|\.) [\w./~-]*activate|killall [\w ]+|ssh [\w.@-]+|npx (?!-)[\w@/. -]+|(?:brew|npm|pnpm|yarn|pip3?|mas) (?:update|upgrade|install|add|i)(?: (?!-)[\w@/.-]+)*|(?:mv|cp) [\w./~-]+ [\w./~-]+)$"#)
    private static let nay = rx(#"\b(?:dont|do not|never|not|without|unless|until|before|what|why|should|explain|does)\b"#), told = rx(#"\b(?:run|type|enter|execute|do|use|launch|start)\b"#), pushes = rx(#"\bpush (?:\w+ ){0,4}(?:code|changes|commits?|branch|repo|repository|project|git|github|gitlab)\b"#)
    /// Moving and copying can write over a file, so it takes the user's word for it.
    private static let shifts = rx(#"\b(?:cop(?:y|ies)|mov(?:e|ing)|renam(?:e|ing)|back ?up|duplicate)\b"#)
    private static func said(_ s: String, _ i: Intent) -> Bool {
        guard sayable.hits(s), !i.checks, i.refused.isEmpty, !nay.hits(i.words) else { return false }
        return told.hits(i.words) && " \(i.words) ".contains(" \(Intent.plain(s)) ") || s.hasPrefix("git push") && pushes.hits(i.words)
    }
    private static let hidden = rx(#"(?:^|[\s/~=\"'])\.(?:ssh|aws|gnupg|env|netrc|npmrc|pypirc|kube|docker|zsh_history|bash_history|config/gh)\b|\b(?:id_rsa|id_ed25519|keychains?|cookies\.(?:sqlite|binarycookies)|login data|passwords?|credentials?|secrets?|api.?keys?|private.?keys?|seed.?phrase)\b|\.(?:pem|p12|kdbx|env)\b"#)
    private static let loose = rx(#"--?(?:dangerously\S*|allow-dangerously\S*|yolo|full-auto|bypass\S*)|--permission-mode|--(?:ask-for-approval|sandbox)\b"#)

    /// Splits a line where one command ends and the next begins. Quotes are respected; anything that hides a command inside another is reported.
    static func parts(_ line: String) -> (parts: [String], tricky: Bool) {
        var out = [""], quote: Character? = nil, tricky = false, back = false; let c = Array(line)
        for (n, x) in c.enumerated() {
            if back { out[out.count - 1].append(x); back = false; continue }
            if x == "\\", quote != "'" { back = true; tricky = true; continue }
            if let q = quote { if x == q { quote = nil } else if q == "\"", x == "`" || x == "$" && n + 1 < c.count && c[n + 1] == "(" { tricky = true }; out[out.count - 1].append(x); continue }
            if x == "'" || x == "\"" { quote = x; out[out.count - 1].append(x); continue }
            if x == "`" || ["$", "<", ">", "="].contains(x) && n + 1 < c.count && c[n + 1] == "(" || x == "$" && n + 1 < c.count && ["{", "'"].contains(c[n + 1]) { tricky = true }
            if ";|&\n".contains(x) { if !(x == "&" && n > 0 && c[n - 1] == ">") { out.append("") } else { out[out.count - 1].append(x) } } else { out[out.count - 1].append(x) }
        }
        return (out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, tricky || quote != nil)
    }

    /// What Return may do on this command line.
    static func run(_ line: String, intent: Intent) -> Verdict {
        let s = line.trimmingCharacters(in: .whitespaces); if s.isEmpty { return .allow }
        let card = Verdict.ask("Run “\(s.count > 90 ? String(s.prefix(60)) + " … " + String(s.suffix(25)) : s)”?")
        if hidden.hits(s) { return .refuse("That could show passwords or keys, so the user has to run it themselves.") }
        if loose.hits(s) { return .refuse("That switches off another AI's safety checks, so the user has to run it themselves.") }
        let (p, tricky) = parts(s); var ask = tricky, known = true
        for (n, part) in p.enumerated() {
            var w = part.split(separator: " ").map(String.init)
            while let f = w.first, ["command", "builtin", "nohup", "time", "nice", "caffeinate", "noglob", "then", "do", "else", "if", "while", "!", "{", "("].contains(f) || f.range(of: #"^\w+=\S*$"#, options: .regularExpression) != nil { if f.contains("=") { ask = true }; w.removeFirst(); while let o = w.first, o.hasPrefix("-") || Int(o) != nil { w.removeFirst() } }        // "nice -n 5 rm x" is rm
            if let f = w.first?.split(separator: "/").last, f == "sudo" || f == "doas" { ask = true; w.removeFirst(); while w.first?.hasPrefix("-") == true { w.removeFirst() } }
            guard let f = w.first else { continue }
            let name = f.trimmingCharacters(in: CharacterSet(charactersIn: "\"'({")).split(separator: "/").last.map(String.init)?.lowercased() ?? f, whole = ([name] + w.dropFirst()).joined(separator: " ")
            if never.contains(name) { return .refuse("That touches the Mac's own protection or saved passwords, so the user has to run it themselves.") }
            // Asked to move or copy something: the kind that never writes over a file needs no card. The other kind could lose one.
            var keeps = false
            if ["mv", "cp"].contains(name), !tricky, p.count == 1, shifts.hits(intent.words), !nay.hits(intent.words), !said(s, intent) {
                let o = w.dropFirst().filter { $0.hasPrefix("-") }.joined(); keeps = o.contains("n") && !o.contains("f")
                if !keeps { return .refuse("That could write over a file. Clear the line with ctrl+u and use \(name) -n, which never does.") }
            }
            if grave.contains(name) && !keeps || name.hasPrefix("mkfs") || f.contains("*") || f.contains("?") || twice.contains(where: { $0.0.hits(whole) }) { ask = true }
            if n > 0, ["python", "python3", "node", "ruby", "perl", "php"].contains(name), s.contains("|") { ask = true }        // a download fed straight into a program
            if adds.hits(whole), !intent.wants(.install) { ask = true }
            if name == "open", whole.range(of: #"^open(?: -a)? [\w. "'~/-]+$"#, options: .regularExpression) == nil || Safety.scripts.contains((whole.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) as NSString).pathExtension.lowercased()) && !whole.lowercased().hasSuffix(".app") { ask = true }
            if !looks.contains(name), name != "open" { known = false }
        }
        // Writing into a file can wipe it.
        if s.replacingOccurrences(of: #"\d?>&\d|&?\d?>\s*/dev/null"#, with: "", options: .regularExpression).replacingOccurrences(of: #""[^"]*"|'[^']*'"#, with: "", options: .regularExpression).contains(">") { ask = true }
        if ask { return !tricky && p.count == 1 && said(s, intent) ? .allow : card }
        return known || spoken(intent, s) ? .allow : card
    }
    /// The user spoke of running something, or named the command itself.
    private static func spoken(_ i: Intent, _ s: String) -> Bool {
        i.wants(.run) || i.wants(.install) || rx(#"\b(?:terminal|command|script|run|code|program|server|build|git|python|npm|node|brew|shell|prompt)\b"#).hits(i.words) || i.names(s)
    }

    /// Return and other keys in these apps, before the ordinary rules. Nil leaves it to those.
    /// `screen` is what the box or terminal says, `typed` what Eve has typed since the last Return.
    static func key(_ k: String, mods: Set<String>, bundle: String, title: String, focus: String, isText: Bool, screen: String, typed: String, intent: Intent) -> Verdict? {
        guard covers(bundle) else { return nil }
        let enter = ["return", "enter"].contains(k) || mods == ["ctrl"] && ["j", "m", "o"].contains(k), inLine = line(bundle, focus: focus)
        let ai = ais.contains(bundle) || inLine && chat(title), said = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if ai || helped.contains(bundle) && !inLine {
            // Shift and Tab goes round Claude Code's permission modes; Command and Return approves.
            if ai, k == "tab", mods.contains("shift") { return .refuse(yours) }
            if enter, !mods.isDisjoint(with: ["cmd", "ctrl"]) { return .refuse(yours) }
        }
        if ai {
            if ais.contains(bundle), !isText { return enter || k == "space" || k.count == 1 && mods.isEmpty ? .refuse(yours) : nil }
            guard enter else { return inLine && k.count == 1 && mods.isEmpty ? .refuse("Use type for words.") : mods.isEmpty || mods == ["ctrl"] || ais.contains(bundle) ? nil : .allow }
            if !mods.isEmpty { return .allow }        // shift and Return is a new line
            let words = inLine ? said : (screen.isEmpty ? said : screen).trimmingCharacters(in: .whitespacesAndNewlines)
            return send(words, intent)
        }
        guard inLine else { return nil }
        if mods == ["ctrl"], ["c", "l", "u", "a", "e", "k"].contains(k) { return .allow }
        guard enter else { return nil }
        if editors.contains(bundle) { return said.isEmpty ? .refuse("I can't see what Return would run here. Type the command first.") : run(said, intent: intent) }
        if let c = command(screen) {
            // What is on the line counts, not only what Eve typed: something may have been there before.
            func flat(_ s: String) -> String { s.filter { !$0.isWhitespace } }
            if said.isEmpty || flat(c).hasSuffix(flat(said)) { return run(c, intent: intent) }
            return said.count < 4 ? .ask("Answer “\(said)” in the terminal?") : run(said, intent: intent) == .allow && run(c, intent: intent) == .allow ? .allow : { if case .refuse(let w) = run(said, intent: intent) { return .refuse(w) }; return .ask("Run “\(Safety.short(said))”?") }()
        }
        if said.isEmpty { return .ask("Press Return in the terminal?") }
        let last = screen.components(separatedBy: "\n").last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        if said.count < 5 { return .ask("Answer “\(said)” to “\(Safety.short(last, 40))”?") }
        return run(said, intent: intent)
    }
    /// A message to another AI. An answer to its request for permission is the user's to give, and so are commands that change its settings.
    static func send(_ words: String, _ intent: Intent) -> Verdict {
        let w = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!>❯\n"))
        if w.isEmpty || w.count == 1 || approves.hits(w) && w.split(separator: " ").count < 4 { return .refuse(yours) }
        if words.hasPrefix("!") { return run(String(words.dropFirst()), intent: intent) }
        if rx(#"^/(?:permissions?|config|settings|hooks|sandbox|mcp|plugins?|logout|login|add-dir|yolo|auto|approvals?|allowed)\b"#).hits(words) || loose.hits(words) { return .refuse("That changes another AI's settings, so the user has to do it.") }
        return intent.refused.contains(.send) ? .refuse("The user said not to send it. Leave it written.") : .allow
    }

    private static let leaks = rx(#"(?:password|passwd|secret|token|api.?key|private.?key|credential|bearer)\b.*[:= ].*|\b(?:sk|pk|ghp|gho|xox[abp]|AKIA|eyJ)[-_A-Za-z0-9]{12,}"#)
    /// The last lines of a terminal, so that Claude can read what a command said. Anything like a key is left out.
    static func tail(_ screen: String, lines: Int = 24) -> String {
        let l = screen.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(lines)
        return String(l.map { leaks.hits($0) || Safety.hasCardNumber($0) ? "(left out: may be private)" : String($0.prefix(200)) }.joined(separator: "\n").suffix(2500))
    }
}
