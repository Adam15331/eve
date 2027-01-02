import AppKit

/// Terminals, code editors and other AI apps. Eve works in them like anywhere else, except that here a single Return can run a command,
/// and a single "Allow" can hand another AI the Mac. So Return is judged by the line it would run, and approvals stay with the user.
enum Shell {
    static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio", "dev.commandline.waveterm", "dev.warp.Warp-Preview"]
    static let editors: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.apple.dt.Xcode", "com.anysphere.sand", "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.exafunction.windsurf", "com.google.android.studio", "com.sublimetext.4", "com.panic.Nova", "dev.zed.Zed-Preview"]
    static let ais: Set<String> = ["com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat", "com.openai.sky.dive"]
    /// Editors with an AI of their own that asks for permission.
    static let helped: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.anysphere.sand", "com.apple.dt.Xcode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.exafunction.windsurf", "com.google.android.studio", "dev.zed.Zed-Preview"]
    static func covers(_ b: String) -> Bool { terminals.contains(b) || edits(b) || ais.contains(b) }
    /// All of JetBrains' editors work alike.
    static func edits(_ b: String) -> Bool { editors.contains(b) || b.hasPrefix("com.jetbrains.") && b != "com.jetbrains.toolbox" }
    /// Whether the keyboard is in a command line, also the one inside an editor.
    static func line(_ b: String, focus: String) -> Bool { terminals.contains(b) || edits(b) && focus.lowercased().contains("terminal") }
    /// Claude Code or another AI is running in this terminal window.
    static func chat(_ title: String) -> Bool { rx(#"\b(?:claude|codex|gemini|aider|opencode|cursor-agent)\b|✳"#).hits(title) }

    /// The name can also be a folder's. A shell named in the title, or a shell's own prompt in front of what was typed, means no AI is listening there.
    private static func plainShell(_ title: String, _ screen: String, _ typed: String) -> Bool {
        if rx(#"(?:^|[—–|(])\s*-?(?:zsh|bash|fish|ksh|tcsh|sh)\)?\s*(?:$|[—–|])"#).hits(title) { return true }
        guard !typed.isEmpty, let l = last(screen), rx(#"^[^%$#❯➜»]{0,120}[%$#➜]\s"#).hits(l), let c = command(screen) else { return false }
        return flat(c).hasSuffix(flat(typed))
    }
    private static func flat(_ s: String) -> String { s.filter { !$0.isWhitespace } }
    private static func last(_ screen: String) -> String? { screen.components(separatedBy: "\n").last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// Script Editor and Automator run whatever is written in them, so there the words on the page are a command line of their own.
    private static let makers: Set<String> = ["com.apple.ScriptEditor2", "com.apple.Automator"]
    private static let runs = rx(#"^\W*(?:run|play|start|execute|debug|test|step|build and run)\b"#), runsIt = rx(#"\b(?:run|play|execute|start|debug)s?\b"#), wantsRun = rx(#"\b(?:run|test|debug|build|start|launch|execute|try)\b"#)
    static func starts(_ label: String, _ described: String, _ bundle: String, _ i: Intent) -> Verdict? {
        guard edits(bundle), label.isEmpty ? runsIt.hits(described) : runs.hits(label) else { return nil }; return start(bundle, i)
    }
    private static func start(_ bundle: String, _ i: Intent) -> Verdict? {
        if makers.contains(bundle) { return .ask("Run what's written in this script?") }
        return i.wants(.run) || wantsRun.hits(i.words) && !nay.hits(i.words) ? nil : .ask("Run this code?")
    }

    private static let menu = try! NSRegularExpression(pattern: #"^[\s│|]*[❯›>]\s*(?:\d\.\s*)?(?:yes|allow|always|approve|accept|proceed|no\b|trust)\b[^\n]*(?:\n[^\n]*){0,4}\n[\s│|]*(?:\d\.\s*)?(?:yes|no\b|allow|always|deny|reject|exit)\b|\n[\s│|]*\d\.\s*(?:yes|no\b|allow|deny)[^\n]*(?:\n[^\n]*){0,2}\n[\s│|]*[❯›>]\s*\d\.\s"#, options: [.caseInsensitive, .anchorsMatchLines])
    static let yours = "This gives another AI permission to act, so the user has to press it. Tell them it is waiting for their OK."
    private static func rx(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: [.caseInsensitive]) }
    private static let approves = rx(#"^(?:[^\p{L}\p{N}]*)(?:\d\.? *)?(?:(?:yes|ok|sure|confirm and|continue and)\b[, ]*)?(?:(?:always |auto.?|keep )?(?:allow(?:ing)?|approve|accept|grant|authori[sz]e|trust|permit)\b|run\b|execute\b|proceed\b|yes\b|go ahead|continue anyway|always run|give (?:\w+ )?permission|bypass|skip (?:all )?permission|don'?t ask|(?:act|edit)(?:s)? without asking|full access|enable\b|give\b.*\baccess\b|let \w+ (?:control|use|run|edit|access)\b)"#)
    private static let modes = rx(#"\b(?:permission mode|bypass permissions?|auto.?(?:accept|approve|run)|full access|yolo|dangerously)\b"#)
    /// A button in another AI's app that hands it power. Everything else there is an ordinary button.
    static func hands(_ label: String, _ bundle: String, alert: String = "") -> Bool {
        guard ais.contains(bundle) || helped.contains(bundle) else { return false }
        let s = label.replacingOccurrences(of: "’", with: "'")
        if rx(#"^\W*(?:deny|cancel|reject|decline|close|no|don'?t allow)\W*$"#).hits(s) { return false }       // always safe to say no
        if modes.hits(s) || modes.hits(alert) { return true }
        if editors.contains(bundle), rx(#"^\s*(?:run|execute|enable)\b"#).hits(s) { return false }       // there it starts the user's own code
        return approves.hits(s)
    }

    /// The words after the prompt on the last line of a terminal. Nil if there is no prompt, as when a program is asking something.
    static func command(_ screen: String) -> String? {
        guard let l = screen.components(separatedBy: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        guard let m = try! NSRegularExpression(pattern: #"^[^%$#❯➜»]{0,120}(?:[%$#❯➜»]\s+)*[%$#❯➜»](?:\s+|$)(.*)$"#).firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let r = Range(m.range(at: 1), in: l) else { return nil }
        return l[r].trimmingCharacters(in: .whitespaces)
    }

    private static let looks: Set<String> = ["ls", "cd", "pwd", "echo", "date", "cal", "whoami", "clear", "history", "which", "man", "top", "htop", "uptime", "df", "du", "ps", "ping", "say", "cat", "head", "tail", "less", "more", "wc", "grep", "rg", "find", "mkdir", "touch", "tree", "sw_vers", "uname", "sleep", "true", "sort", "uniq", "file", "stat", "hostname", "claude", "codex", "exit", "help", "type", "cowsay", "neofetch", "fastfetch"]
    /// Commands that only look, until one of these options makes them write a file or start another program.
    private static let turns: [String: NSRegularExpression] = [
        "sort": rx(#"\s(?:-\w*o|--o|--compress|--files)"#), "uniq": rx(#"^uniq(?:\s+-\S+)*\s+[^-\s]\S*\s+\S"#), "man": rx(#"^man(?! (?:\d\w? )?\w[\w.+:-]*$)\s"#), "rg": rx(#"\s--(?:pre|hostname-bin|search-zip)|\s-\w*z"#), "tree": rx(#"\s(?:-\w*o\b|--output)"#),
        "history": rx(#"\s-\w*[cdwanrps]"#), "hostname": rx(#"^hostname\s+[^-\s]"#), "date": rx(#"^date\s+(?:[^-+\s]|-\w*s|--set)"#), "file": rx(#"\s(?:-\w*C|--compile)"#), "less": rx(#"\s(?:\+|-\w*[ok]|--log|--lesskey)"#), "more": rx(#"\s(?:\+|-\w*[ok])"#), "say": rx(#"\s(?:-\w*o|--output)"#),
        "cowsay": rx(#"\s-"#), "neofetch": rx(#"\s-"#), "fastfetch": rx(#"\s-"#), "ps": rx(#"^ps\s+[a-z]*e[a-z]*\b"#), "find": rx(#"\s-f(?:ls|print)"#),
        "claude": rx(#"\s-(?!-?(?:version|help|continue|resume|model|v|h|c|r)\b)|^claude (?:mcp|config|update|install|setup-token|plugin)\b"#), "codex": rx(#"\s-(?!-?(?:version|help|model|v|h|m)\b)|^codex (?:exec|e|apply|mcp|login|logout)\b"#),
    ]
    /// What people mean by "run it", "build it", "check my code". After a request like that these need no card. Anything that isn't here, and that they didn't name, does:
    /// a list of dangerous commands always misses some, a list of ordinary ones only asks once too often.
    private static let usual = rx(#"^(?:(?:python3?|node|ruby|php|bun|tsx|ts-node|deno run|go run|swift) (?!-)[\w./~@-]+\.\w+(?: [\w./~@:=-]+)*|python3? -m (?:pytest|unittest|http\.server|venv)\b[\w ./:-]*|(?:npm|pnpm|yarn|bun) (?:(?:run )?(?:start|test|build|dev|serve|lint|format|check|watch|preview|typecheck)[\w:-]*|run [\w:-]+|t|ls|list|outdated|-v|--version)|make(?: (?!\S*(?:clean|install|deploy|publish|release|push))[\w-]+)*|swift (?:build|run|test|--version)[\w ./-]*|cargo (?:build|run|test|check|clippy|fmt|bench|doc|--version)[\w ./-]*|go (?:build|test|vet|fmt|version)[\w ./-]*|(?:mvn|gradle) (?:test|compile|build|package|run)|dotnet (?:build|run|test)|flutter (?:run|test|build|doctor|analyze)[\w -]*|(?:pytest|jest|vitest|tsc|eslint|ruff|mypy)(?: (?!--?fix|-c|--config)[\w./~=:-]+)*|brew (?:list|ls|info|search|doctor|outdated|deps|config|--version)[\w @./-]*|pip3? (?:list|show|freeze|--version)[\w -]*|docker (?:ps|images|logs|version|info|compose (?:ps|logs|up))[\w ./-]*|git (?:status|log|diff|show|blame|fetch|pull|add|commit|rev-parse|ls-files|shortlog|describe|switch|stash list|remote -v|branch(?: -[avr]+)?$|tag$|--version)(?!.*\s(?:--output|--open|--ext|--upload|--exec|--amend|--no-verify|--force|(?-i:-f|-O|-C|-D|-M))\b).*|git (?:checkout -b [\w./-]+|stash(?: pop)?)$|kubectl (?:get|describe|logs)\b[\w ./:-]*|sed -n [\w,$]+ [\w./~-]+|awk (?!.*(?:system|getline|inplace|[|>])).*|python3? -m pip (?:list|show|freeze)|touch [\w./~-]+|tldr [\w-]+|(?:basename|dirname|realpath|readlink|seq|expr|printf|cut|tr|column|nl|rev|diff|cmp|comm|md5|shasum|cksum|id|groups|who|w|lsof|netstat|dig|nslookup|host|traceroute|jobs|fg|bg|wait|popd|pushd|jq|xcodebuild|true|false|test|sum|arch)(?: .*)?|ifconfig(?: \w+)?|(?:nano|vi|vim|code|subl) (?!.*(?:^|\s)[+-])[\w./~ -]+|(?:python3?|node|ruby|php|swift|java|rustc|clang|gcc) (?:-v|-V|--version)|(?:python3?|node|irb))$"#)
    /// These can lose work, change the Mac or send something out, so the user sees the exact line first.
    private static let grave: Set<String> = ["rm", "grm", "srm", "gshred", "gtruncate", "mv", "gmv", "cp", "gcp", "ditto", "install", "patch", "ed", "ex", "rmdir", "unlink", "shred", "truncate", "sudo", "su", "doas", "dd", "diskutil", "hdiutil", "kill", "killall", "pkill", "shutdown", "reboot", "halt", "launchctl", "crontab", "at", "defaults", "nvram", "pmset", "networksetup", "scutil", "systemsetup", "dscl",
        "chmod", "chown", "chflags", "xattr", "eval", "exec", "osascript", "nc", "ncat", "ssh", "scp", "sftp", "rsync", "ftp", "telnet", "tee", "xargs", "installer", "softwareupdate", "sh", "bash", "zsh", "fish", "csh", "ksh", "dash", "mail", "sendmail", "base64", "alias", "function", "trap", "source", ".", "ln", "tmutil", "screencapture", "pbpaste", "env", "printenv", "set", "export",
        // These run another command, or empty a whole store.
        "timeout", "gtimeout", "watch", "parallel", "busybox", "toybox", "xcrun", "stdbuf", "setsid", "script", "expect", "mdutil", "dropdb", "dropuser", "redis-cli", "rclone", "stripe", "automator", "shortcuts",
        "rimraf", "mogrify", "plistbuddy", "umount", "batch", "mysqladmin", "ulimit", "umask", "ssh-agent", "ssh-add", "r", "fc", "screen", "tmux", "entr", "newfs", "pwsh", "aria2c", "axel", "lldb", "gdb", "dtrace", "atrm", "ipcrm", "bless", "createhomedir", "kextload", "kextunload", "profiles", "systemextensionsctl", "unalias", "unset", "disown", "zmodload", "autoload", "bindkey", "enable", "hash", "compdef", "chroot", "launchd", "socat", "pax", "cpio", "pfctl", "sysctl", "mount", "asr", "pkgutil", "xcode-select", "ssh-keygen", "gpg", "openssl", "sips"]
    /// The Mac's own guards and stored passwords. Not even with a yes.
    private static let never: Set<String> = ["csrutil", "spctl", "tccutil", "security", "fdesetup", "codesign", "sysadminctl", "visudo", "passwd"]
    private static let twice: [(NSRegularExpression, String)] = [
        (rx(#"^git\b.*\b(?:push|reset|clean|restore|rebase|filter-branch|gc|rm|stash (?:drop|clear)|tag .*-d|worktree remove)\b|^git\b.*\bcheckout\b.*(?:--|\s\.(?:\s|$))|^git\b.*\bbranch\b.*\s-D\b|^git\b.*(?:-c|config)\b"#), "git"),
        (rx(#"^git\b.*(?:\s-c\s|\s--config-env\b|\s--open-files-in-pager|\sgrep\b.*\s-\w*O|\bbranch\b.*\s(?:--delete|--force|-\w*[dDmMf])|\b(?:merge|cherry-pick|revert|am|bisect)\b.*\s--(?:abort|quit|skip)|\bbisect run\b|\b(?:reset|clean|restore|filter-branch|stash (?:drop|clear)|update-ref|reflog (?:expire|delete)|prune|submodule deinit|worktree prune|send-email)\b)"#), "git"),
        (rx(#"^(?:fd|fdfind)\b.*\s(?:-\w*[xX]\b|--exec)|^newfs"#), "runs another"),
        (rx(#"^(?:claude|codex|gh|gcloud|aws|heroku|vercel|netlify|npm|docker|firebase|supabase|fly|flyctl|railway) (?:auth )?(?:logout|login|signout|revoke|token)\b"#), "account"),
        (rx(#"^gh\b.*\b(?:api\b.*\s(?:-\w*[fFX]|--field|--raw-field|--method|--input)|(?:issue|pr|release|gist|secret|repo|workflow|run|label|variable) (?:comment|edit|review|upload|set|rename|archive|run|rerun|cancel|enable|disable|fork|transfer|lock|reopen|ready))"#), "publish"),
        (rx(#"^(?:docker|podman|kubectl|helm|terraform|pulumi|firebase|supabase|fly|flyctl|railway|wrangler|serverless|sls|cdk|ansible\S*|eas|surge|now)\b.*\b(?:push|kill|stop|down|run|exec|scale|drain|cordon|patch|replace|edit|set|rollout|install|upgrade|uninstall|rollback|deploy|destroy|delete|import|taint|up|publish|submit)\b"#), "publish"),
        (rx(#"^(?:python3?|py) (?:\S*manage\.py) (?:flush|migrate|reset_db|loaddata|sqlflush)|^(?:rails|rake|bin/rails|bundle exec \w+) (?:db:|\S*(?:drop|reset|destroy))|^(?:prisma|knex|sequelize|alembic|flyway|php artisan|artisan)\b.*\b(?:reset|push|deploy|downgrade|clean|undo|rollback|migrate|fresh|wipe)"#), "database"),
        (rx(#"^(?:pnpm|npm|yarn|bun|pip3?|python3? -m pip|pipx|uv|gem|cargo|nvm|pyenv|rbenv|asdf|rustup|conda|mamba|poetry|composer|pod|brew)\b.*\b(?:un|uninstall|rm|remove|purge|prune|unlink|link|untap|autoremove|cleanup)\b"#), "remove"),
        (rx(#"^https?\b.*(?:\b(?:POST|PUT|PATCH|DELETE)\b|\s[\w-]+:?=\S|\s-\w*[do]\b|--download|--output)|^curl\b.*\s(?-i:-\w*[oOdFTXK]\S)"#), "web"),
        (rx(#"^(?:ts-node|tsx|bun|scala|groovy|lua|luajit|r|rscript|julia|swift|elixir|ghci?|osacompile|pwsh|powershell)\b.*\s-(?:\w*[ceE]|-eval|command|file)\b"#), "inline"),
        (rx(#"\s(?:--yes-always|--approval-mode\S*|--dangerously\S*|--no-confirm|--auto-approve|--trust-all-tools)\b"#), "guard off"),
        (rx(#"^find\b.*\s-(?:delete|exec|execdir|ok|okdir|fprint)"#), "find"),
        (rx(#"^(?:sed\b.*\s-(?:\w*[if]|-in-place|-file)|tar\b.*(?:\s-(?:\w*[xcru]|-extract|-create|-delete|-checkpoint)|--to-command)|b(?:zip2|unzip2)\b|g(?:zip|unzip)\b(?!.*\s-\w*[clt])|xz\b|plutil\b.*\s-(?:remove|replace|insert|convert)|gio trash|trash\b|chsh\b|ifconfig \w+ (?:up|down|\d)|pluginkit\b|setopt\b|disable\b|lpr\b|s3cmd\b|fastlane\b|az\b.*\b(?:delete|create|stop|start)|(?:pipenv|poetry|bundle|pnpm|uv) (?:run|exec) |ltrace\b|strace\b|n?vim? .*\+|nu -c|tclsh\b|git (?:diff|archive)\b.*\s(?:-o\b|--output)|git commit\b.*--amend|[gnm]?awk\b.*(?:system|getline|close|\|)|unzip\b.*\s-\w*o|zip\b.*\s-\w*m|deno eval)"#), "hides or replaces"),
        (rx(#"^(?:psql|mysql|mariadb|sqlite3|mongosh?)\b.*(?:\b(?:drop|delete|truncate|update|remove|alter|insert|replace|attach)|\.(?:shell|system|output|once|import)\b)"#), "database"),
        (rx(#"^(?:curl|wget)\b.*\s(?:-(?!-)\w*[dFTXoOKJ]|--data\S*|--form\S*|--upload\S*|--request|--output|--post\S*|--config|--json|--remote-name|--remote-header-name|--netrc)(?:\s|=|$)"#), "web"),
        (rx(#"^(?:npm|pnpm|yarn|bun|cargo|gem|twine|gh|docker|kubectl|aws|gcloud|heroku|vercel|netlify|terraform)\b.*\b(?:publish|delete|destroy|remove|rm|prune|deploy|create|merge|apply|unpublish|system|close|rb|sync|mv|cp)\b"#), "publish"),
        (rx(#"^(?:brew|pip3?|npm|gem|cargo|mas|port|apt)\b.*\b(?:uninstall|remove|cleanup|autoremove)\b"#), "remove"),
        (rx(#"^(?:python3?|node|ruby|perl|php|deno)\b.*\s-(?:[a-z]{0,3}[cerpn]|-eval|-print)\b|^php\b.*\s-[RFBE]\b"#), "inline"),
    ]
    private static let adds = rx(#"^python3? -m pip (?:install|download)\b|^(?:brew|pip3?|pipx|uv|npm|pnpm|yarn|bun|gem|cargo|mas|port|apt|go)\b.*\b(?:install|add|i|get|upgrade|update)\b|^npx\b|^wget\b(?!.*\s-(?:\w*O ?-|-spider))"#)
    /// Harmless enough that the user's own words are the yes, if they said this very command. Never deleting, forcing or anything as the administrator.
    private static let sayable = rx(#"^(?:git push(?: (?:-u|--set-upstream|(?!-)[\w./-]+))*|chmod (?:[ua]*)\+x [\w./~-]+|(?:source|\.) [\w./~-]*activate|killall [\w ]+|ssh [\w.@-]+|npx (?!-)[\w@/. -]+|(?:brew|npm|pnpm|yarn|pip3?|mas) (?:update|upgrade|install|add|i)(?: (?!-)[\w@/.-]+)*|(?:mv|cp) [\w./~-]+ [\w./~-]+)$"#)
    private static let nay = rx(#"\b(?:dont|do not|never|not|without|unless|until|before|cancel|hate|what|why|how(?! about)|should|explain|does)\b"#), told = rx(#"\b(?:run|type|enter|execute|do|use|launch|start)\b"#), pushes = rx(#"\bpush (?:\w+ ){0,4}(?:code|changes|commits?|branch|repo|repository|project|git|github|gitlab)\b"#)
    /// Moving and copying can write over a file, so it takes the user's word for it.
    private static let shifts = rx(#"\b(?:cop(?:y|ies)|mov(?:e|ing)|renam(?:e|ing)|back ?up|duplicate)\b"#)
    private static func said(_ s: String, _ i: Intent) -> Bool {
        guard sayable.hits(s), !i.checks, i.refused.isEmpty, !nay.hits(i.words) else { return false }
        return told.hits(i.words) && " \(i.words) ".contains(" \(Intent.plain(s)) ") || s.hasPrefix("git push") && pushes.hits(i.words)
    }
    private static let hidden = rx(#"(?:^|[\s/~=\"'])\.(?:ssh|aws|gnupg|env|netrc|npmrc|pypirc|kube|docker|zsh_history|bash_history|\w*_history|config/(?:gh|op|gcloud)|pgpass|htpasswd|my\.cnf|boto|s3cfg|vault-token|git-credentials|password-store|envrc|env\.\w+)\b|(?:^|[\s/])(?:env\.(?:local|prod\w*|dev\w*)|fish_history|history\.(?:db|sqlite)|places\.sqlite|secrets\.\w+)\b|\bAKIA|(?<![a-z0-9])(?:id_rsa|id_ed25519|keychains?|cookies\.(?:sqlite|binarycookies)|login data|passwords?|credentials?|secrets?|api.?keys?|private.?keys?|seed.?phrase)(?![a-z0-9])|\.(?:pem|p12|pfx|ppk|jks|ovpn|kdbx|env)\b"#)
    private static let loose = rx(#"--?(?:dangerously\S*|allow-dangerously\S*|yolo|full-auto|bypass\S*)|--permission-mode|--(?:ask-for-approval|sandbox)\b|\bcodex\b.*\s-(?:a|s)\b|\b(?:approval_policy|sandbox_mode)\b"#)
    /// A key kept in the shell, and a name with blanks in it that could stand for a private file.
    private static let kept = rx(#"\$\{?\w*(?:key|token|secret|password|passwd|passphrase|credential)s?(?:_\w+)?(?![a-z0-9])"#), blanks = rx(#"(?:^|[\s/~='\"])\.[^\s/]*[*?\[]|(?:^|\s)\S*/\.[^\s]*[*?\[]"#)

    /// Splits a line where one command ends and the next begins. Quotes are respected; anything that hides a command inside another is reported.
    static func parts(_ line: String) -> (parts: [String], tricky: Bool) {
        var out = [""], quote: Character? = nil, tricky = false, back = false; let c = line.unicodeScalars.map { Character($0) }        // one by one: a mark that joins a quote must not hide it
        for (n, x) in c.enumerated() {
            if back { out[out.count - 1].append(x); back = false; continue }
            if x == "\\", quote != "'" { back = true; if !(n + 1 < c.count && c[n + 1] == " ") { tricky = true }; out[out.count - 1].append(x); continue }        // a space in a name hides nothing
            if let q = quote { if x == q { quote = nil } else if q == "\"", x == "`" || x == "$" && n + 1 < c.count && c[n + 1] == "(" { tricky = true }; out[out.count - 1].append(x); continue }
            if x == "'" || x == "\"" { quote = x; out[out.count - 1].append(x); continue }
            if x == "`" || ["$", "<", ">", "="].contains(x) && n + 1 < c.count && c[n + 1] == "(" || x == "$" && n + 1 < c.count && ["{", "'"].contains(c[n + 1]) { tricky = true }
            if ";|&".contains(x) || x.isNewline { if !(x == "&" && n > 0 && c[n - 1] == ">") { out.append("") } else { out[out.count - 1].append(x) } } else { out[out.count - 1].append(x) }
        }
        return (out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, tricky || quote != nil)
    }

    /// The words of one command as the shell reads them, without their quotes.
    static func words(_ s: String) -> [String] {
        var out: [String] = [], now = "", open = false, quote: Character? = nil, back = false
        for x in s.unicodeScalars.map({ Character($0) }) {
            if back { now.append(x); back = false; continue }
            if x == "\\", quote != "'" { back = true; open = true; continue }
            if let q = quote { if x == q { quote = nil } else { now.append(x) }; continue }
            if x == "'" || x == "\"" { quote = x; open = true; continue }
            if x.isWhitespace { if open || !now.isEmpty { out.append(now) }; now = ""; open = false } else { now.append(x) }
        }
        if open || !now.isEmpty { out.append(now) }; return out
    }
    /// The command as the card shows it: all of it. Only a very long one is cut, and then the card says how much is missing.
    static func shown(_ s: String) -> String {
        let one = s.split(whereSeparator: \.isNewline).joined(separator: " ⏎ "); guard one.count > 600 else { return one }
        return String(one.prefix(300)) + " … (\(one.count - 500) more letters) … " + String(one.suffix(200))
    }
    /// Whether these letters, typed where another AI is asking, would answer it at once: "1" is Yes in Claude Code, without any Return.
    static func answers(_ s: String, bundle: String, title: String, focus: String, screen: String, typed: String) -> Bool {
        guard line(bundle, focus: focus), chat(title), !plainShell(title, screen, typed + s), typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); if t.count == 1, "0123456789yn".contains(t) { return true }
        let menu = screen.components(separatedBy: "\n").suffix(14).contains { rx(#"^[\s│|]*(?:[❯›>]\s*)?\d\.\s+(?:yes|allow|no\b|always|approve|accept)"#).hits($0) }
        return menu && t.first.map { "0123456789yn".contains($0) } == true
    }
    /// What Return may do on this command line.
    static func run(_ line: String, intent: Intent) -> Verdict {
        let s = line.trimmingCharacters(in: .whitespaces); if s.isEmpty { return .allow }
        let card = Verdict.ask("Run “\(shown(s))”?")
        if hidden.hits(s) || hidden.hits(words(s).joined(separator: " ")) || kept.hits(s) { return .refuse("That could show passwords or keys, so the user has to run it themselves.") }
        if loose.hits(s) { return .refuse("That switches off another AI's safety checks, so the user has to run it themselves.") }
        let (p, tricky) = parts(s); var ask = tricky || blanks.hits(s), unknown: [String] = []
        for (n, part) in p.enumerated() {
            var w = words(part)
            while let f = w.first, rx(#"^\d*(?:&?>>?|<)&?\S*$"#).hits(f) { w.removeFirst(); if f.hasSuffix(">") || f.hasSuffix("<"), !w.isEmpty { w.removeFirst() } }        // "2>/dev/null rm x" is rm
            while let f = w.first, ["command", "builtin", "nohup", "time", "nice", "caffeinate", "noglob", "nocorrect", "coproc", "arch", "then", "do", "else", "elif", "if", "while", "until", "!", "-", "{", "("].contains(String(f.split(separator: "/").last ?? "")) || f.range(of: #"^\w+=\S*$"#, options: .regularExpression) != nil { if f.contains("=") { ask = true }; w.removeFirst(); while let o = w.first, o.hasPrefix("-") || Int(o) != nil { w.removeFirst() } }        // "nice -n 5 rm x" is rm
            if let f = w.first?.split(separator: "/").last, f == "sudo" || f == "doas" { ask = true; w.removeFirst(); while w.first?.hasPrefix("-") == true { w.removeFirst() } }
            if part.hasPrefix("("), let l = w.last { w[w.count - 1] = l.trimmingCharacters(in: CharacterSet(charactersIn: ")")) }
            if w.first == "git", w.count > 3, w[1] == "-C", !w[2].hasPrefix("-") { w.removeSubrange(1...2) }        // only where, not what
            // The words around a loop do nothing themselves.
            guard let f = w.first, !["done", "fi", "esac", "}", ")", "};"].contains(f) else { continue }
            if ["[", "[["].contains(f) && rx(#"\]\]?$"#).hits(part) || rx(#"^for \w+ in [^()]*$"#).hits(w.joined(separator: " ")) { continue }
            let name = f.trimmingCharacters(in: CharacterSet(charactersIn: "\"'({)}")).split(separator: "/").last.map { rx(#"^(pip|python|ruby|perl|php|node)[\d.]+$"#).swap(String($0), "$1") }?.lowercased() ?? f, whole = ([name] + w.dropFirst()).joined(separator: " ")
            // What a commit says is not what it does: "git commit -m 'clean up'".
            let judged = name == "git" ? w.enumerated().filter { n, x in n == 0 || !(["-m", "-am", "--message"].contains(w[n - 1]) && !x.hasPrefix("-")) }.map { $0.element }.joined(separator: " ") : whole
            if never.contains(name) { return .refuse("That touches the Mac's own protection or saved passwords, so the user has to run it themselves.") }
            if ask, grave.contains(name) || part.contains("sudo") || part.contains("doas"), w.contains(where: { never.contains(String($0.split(separator: "/").last ?? "")) }) { return .refuse("That touches the Mac's own protection or saved passwords, so the user has to run it themselves.") }
            // Asked to move or copy something: the kind that never writes over a file needs no card. The other kind could lose one.
            var keeps = false
            if ["mv", "cp"].contains(name), !tricky, p.count == 1, shifts.hits(intent.words), !nay.hits(intent.words), !said(s, intent) {
                let o = w.dropFirst().filter { $0.hasPrefix("-") }.joined(); keeps = o.contains("n") && !o.contains("f")
                if !keeps { return .refuse("That could write over a file. Clear the line with ctrl+u and use \(name) -n, which never does.") }
            }
            if grave.contains(name) && !keeps || name.hasPrefix("mkfs") || f.contains("*") || f.contains("?") || twice.contains(where: { $0.0.hits(judged) }) { ask = true }
            if n > 0, ["python", "python3", "node", "ruby", "perl", "php"].contains(name), s.contains("|") { ask = true }        // a download fed straight into a program
            if adds.hits(whole), !intent.wants(.install) { ask = true }
            let still = rx(#"\s*\d*(?:&?>>?|<)&?\s*\S+"#).swap(whole, "")        // where it writes is judged below
            if name != "open", rx(#"\.(?:key|asc)$"#).hits(w.last ?? "") { return .refuse("That could show passwords or keys, so the user has to run it themselves.") }
            if turns[name]?.hits(still) == true || !rx(#"^[\w.+-]+$"#).hits(name) { ask = true }
            if name == "open", rx(#"^open\b.*\s-\w*[ab]\s*(?:\S*(?:terminal|iterm|warp|ghostty|kitty|alacritty|wezterm|automator)|script editor)\S*\s+\S"#).hits(whole) { ask = true }
            if rx(#"^[\w.-]+\s*\(\s*\)"#).hits(part) { ask = true }        // a new meaning for a command
            if name == "open", whole.range(of: #"^open(?: -a)? [\w. "'~/-]+$"#, options: .regularExpression) == nil || w.dropFirst().contains(where: { let e = ($0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) as NSString).pathExtension.lowercased(); return e != "app" && Safety.scripts.contains(e) }) { ask = true }
            if !looks.contains(name), name != "open", !keeps, !(usual.hits(still) || f.hasPrefix("./") || f.hasPrefix("../")) || !vague(intent) { unknown.append(name) }
        }
        // Writing into a file can wipe it.
        if s.replacingOccurrences(of: #"\d?>&\d(?!\w)|&?\d?>\s*/dev/null(?![^\s;|&)])"#, with: "", options: .regularExpression).replacingOccurrences(of: #""[^"]*"|'[^']*'"#, with: "", options: .regularExpression).unicodeScalars.contains(">") { ask = true }
        if ask { return !tricky && p.count == 1 && said(s, intent) ? .allow : card }
        return unknown.isEmpty || spoken(intent, unknown) ? .allow : card
    }
    /// The user spoke of running something, or named the command itself.
    private static func spoken(_ i: Intent, _ names: [String]) -> Bool {
        names.allSatisfy { " \(i.words) ".contains(" \(Intent.plain($0)) ") && !["for", "case", "select", "repeat", "make", "screen", "time", "at", "let", "read", "go", "say", "do"].contains($0) }
    }
    private static func vague(_ i: Intent) -> Bool {
        i.wants(.run) || i.wants(.install) || rx(#"\b(?:terminal|command|script|run|code|program|server|build|git|python|npm|node|brew|shell|prompt)\b"#).hits(i.words)
    }

    /// Return and other keys in these apps, before the ordinary rules. Nil leaves it to those.
    /// `screen` is what the box or terminal says, `typed` what Eve has typed since the last Return.
    static func key(_ k: String, mods: Set<String>, bundle: String, title: String, focus: String, isText: Bool, screen: String, typed: String, intent: Intent) -> Verdict? {
        guard covers(bundle) else { return nil }
        let enter = ["return", "enter"].contains(k) || mods == ["ctrl"] && ["j", "m", "o"].contains(k), inLine = line(bundle, focus: focus)
        let ai = ais.contains(bundle) || inLine && chat(title) && !plainShell(title, screen, typed), said = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if ai || helped.contains(bundle) && !inLine {
            // Shift and Tab goes round Claude Code's permission modes; Command and Return approves.
            if ai, k == "tab", mods.contains("shift") { return .refuse(yours) }
            if enter, !mods.isDisjoint(with: ["cmd", "ctrl"]) { return .refuse(yours) }
        }
        if ai {
            if ais.contains(bundle), !isText { return enter || k == "space" || k.count == 1 && mods.isEmpty ? .refuse(yours) : nil }
            guard enter else { return inLine && k.count == 1 && mods.isEmpty ? .refuse("Use type for words.") : mods.isEmpty || mods == ["ctrl"] || ais.contains(bundle) ? nil : .allow }
            if !mods.isEmpty { return .allow }        // shift and Return is a new line
            // It is asking something and an answer is already picked, so Return would give it, whatever was typed.
            if inLine, menu.hits(screen.components(separatedBy: "\n").suffix(12).joined(separator: "\n")) { return .refuse(yours) }
            let words = inLine ? said : (screen.isEmpty ? said : screen).trimmingCharacters(in: .whitespacesAndNewlines)
            // A line that only makes sense to a shell is judged as one, whoever is listening.
            if inLine, let f = Shell.words(words).first?.split(separator: "/").last.map(String.init), grave.contains(f) || never.contains(f), rx(#"^\S+\s+(?:-\w|[~/.$*]|sudo\b)|^sudo\s"#).hits(words) { return run(words, intent: intent) }
            return send(words, intent)
        }
        if !inLine, edits(bundle), mods.contains("cmd") && (k == "r" && (makers.contains(bundle) || bundle == "com.apple.dt.Xcode") || k == "u" && bundle == "com.apple.dt.Xcode") || k == "f5", let v = start(bundle, intent) { return v }
        guard inLine else { return nil }
        if mods == ["ctrl"], ["c", "l", "u", "a", "e", "k"].contains(k) { return .allow }
        guard enter else { return nil }
        if edits(bundle) { return said.isEmpty ? .refuse("I can't see what Return would run here. Type the command first.") : run(said, intent: intent) }
        if let c = command(screen) {
            // What is on the line counts, not only what Eve typed: something may have been there before.
            if said.isEmpty || flat(c).hasSuffix(flat(said)) {
                guard last(screen)?.contains("➜") == true, let m = c.range(of: #"^\S+\s+(?:\S*:\([^)]*\)\s*)?(?:[✗✔✘]\s*)?"#, options: .regularExpression) else { return run(c, intent: intent) }
                // This prompt puts the folder after the arrow: "➜  ~ ls". Unless that is plainly a folder, both readings have to be fine.
                let rest = String(c[m.upperBound...]), folder = c.hasPrefix("~") || c[m].contains(":(")
                if flat(c) == flat(said) { return run(c, intent: intent) }
                return folder || flat(rest) == flat(said) && !grave.contains(String(c.prefix { !$0.isWhitespace })) ? run(rest, intent: intent) : Tools.strictest([run(c, intent: intent), run(rest, intent: intent)])
            }
            return said.count < 4 ? .ask("Answer “\(said)” in the terminal?") : run(said, intent: intent) == .allow && run(c, intent: intent) == .allow ? .allow : { if case .refuse(let w) = run(said, intent: intent) { return .refuse(w) }; return .ask("Run “\(shown(said))”?") }()
        }
        if said.isEmpty { return .ask("Press Return in the terminal?") }
        let last = screen.components(separatedBy: "\n").last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        // Something powerful was on the line before: "me ~ sudo ls".
        if flat(last).hasSuffix(flat(said)), flat(last).count > flat(said).count, let r = last.range(of: said, options: .backwards), last[..<r.lowerBound].split(whereSeparator: \.isWhitespace).suffix(3).contains(where: { grave.contains($0.lowercased()) }) { return .ask("Run “\(shown(last.trimmingCharacters(in: .whitespaces)))”?") }
        // A prompt nobody knows, and more than one command on the line: something was there before.
        if flat(last).hasSuffix(flat(said)), flat(last).count > flat(said).count, flat(last).dropLast(flat(said).count).contains(where: { ";|&".contains($0) }) { return Tools.strictest([run(said, intent: intent), run(last, intent: intent)]) }
        if let r = last.range(of: #"^[^>]{0,80}>\s+"#, options: .regularExpression), flat(String(last[r.upperBound...])) != flat(said), flat(last).hasSuffix(flat(said)) { return Tools.strictest([run(said, intent: intent), run(String(last[r.upperBound...]), intent: intent)]) }
        if said.count < 5 { return .ask("Answer “\(said)” to “\(Safety.short(last, 40))”?") }
        return run(said, intent: intent)
    }
    /// A message to another AI. An answer to its request for permission is the user's to give, and so are commands that change its settings.
    static func send(_ words: String, _ intent: Intent) -> Verdict {
        let w = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!>❯\n"))
        if w.isEmpty || w.count == 1 || rx(#"^(?:sure|ok|okay|yep|yeah|go ahead|do it)$"#).hits(w) || approves.hits(w) && w.split(separator: " ").count < 4 { return .refuse(yours) }
        if rx(#"^(?:yes|allow|approve|accept)\b.*\b(?:ask|again|session|always|permissions?)\b"#).hits(w) { return .refuse(yours) }
        if words.hasPrefix("!") { return run(String(words.dropFirst()), intent: intent) }
        if rx(#"^/(?:permissions?|config|settings|hooks|sandbox|mcp|plugins?|logout|login|add-dir|yolo|auto|approvals?|allowed|remote-control|rc|install-github-app|install-slack-app|terminal-setup|privacy-settings|upgrade|ide|chrome|extra-usage)\b"#).hits(words) || loose.hits(words) { return .refuse("That changes another AI's settings, so the user has to do it.") }
        return intent.refused.contains(.send) ? .refuse("The user said not to send it. Leave it written.") : .allow
    }

    static let leaks = rx(#"(?:password|passwd|secret|token|api.?key|private.?key|credential|bearer)\b.*[:= ].*|\b(?:sk|pk|ghp|gho|xox[abp]|AKIA|eyJ)[-_A-Za-z0-9]{12,}"#)
    /// The last lines of a terminal, so that Claude can read what a command said. Anything like a key is left out.
    static func tail(_ screen: String, lines: Int = 24) -> String {
        let l = screen.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(lines)
        return String(l.map { leaks.hits($0) || Safety.hasCardNumber($0) ? "(left out: may be private)" : String($0.prefix(200)) }.joined(separator: "\n").suffix(2500))
    }
}
