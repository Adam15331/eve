import AppKit

/// Everyday pages with a direct way in, so they open at once the very first time. Going somewhere is all these do.
enum Places {
    typealias Place = (url: String, name: String)
    /// Words that don't change where the user wants to go.
    static let idle: Set<String> = ["up", "to", "on", "in", "at", "of", "the", "my", "me", "page", "tab", "section", "screen", "app", "website", "site", "for", "from", "over", "into"]
    static let verbs: Set<String> = ["open", "show", "go", "take", "bring", "pull", "visit"]
    /// The words that say where, in any order: "my history on YouTube" and "YouTube history" are the same.
    static func gist(_ w: [String]) -> String { Set(w.map { ["preferences": "settings", "setting": "settings", "yt": "youtube", "insta": "instagram", "ig": "instagram"][$0] ?? $0 }).subtracting(idle).sorted().joined(separator: " ") }

    private static func table(_ l: [(String, String, [String])]) -> [String: Place] {
        var o: [String: Place] = [:]; for (u, n, says) in l { for s in says { o[gist(s.split(separator: " ").map(String.init))] = (u, n) } }; return o
    }
    private static let web = table([
        ("https://www.youtube.com/feed/history", "YouTube history", ["youtube history", "youtube watch history"]), ("https://www.youtube.com/feed/subscriptions", "YouTube subscriptions", ["youtube subscriptions", "youtube subs"]), ("https://www.youtube.com/shorts", "YouTube Shorts", ["youtube shorts"]),
        ("https://www.youtube.com/feed/playlists", "YouTube playlists", ["youtube playlists"]), ("https://www.youtube.com/feed/you", "YouTube library", ["youtube library"]), ("https://www.youtube.com/playlist?list=WL", "Watch Later", ["youtube watch later", "youtube watch later playlist"]), ("https://www.youtube.com/playlist?list=LL", "liked videos", ["youtube liked videos", "youtube likes", "liked videos"]),
        ("https://studio.youtube.com", "YouTube Studio", ["youtube studio"]), ("https://www.youtube.com/account", "YouTube settings", ["youtube settings"]), ("https://www.youtube.com/gaming", "YouTube Gaming", ["youtube gaming"]), ("https://music.youtube.com", "YouTube Music", ["youtube music"]),
        ("https://www.roblox.com/home", "Roblox home", ["roblox home", "roblox home website"]), ("https://www.roblox.com/charts", "Roblox charts", ["roblox charts", "roblox games", "roblox discover"]), ("https://www.roblox.com/users/friends", "Roblox friends", ["roblox friends", "roblox friends list"]), ("https://www.roblox.com/my/avatar", "Roblox avatar", ["roblox avatar", "roblox avatar editor"]),
        ("https://www.roblox.com/users/inventory", "Roblox inventory", ["roblox inventory"]), ("https://www.roblox.com/my/messages", "Roblox messages", ["roblox messages"]), ("https://www.roblox.com/my/account", "Roblox settings", ["roblox settings", "roblox account settings"]), ("https://www.roblox.com/catalog", "Roblox marketplace", ["roblox marketplace", "roblox catalog", "roblox avatar shop"]),
        ("https://www.roblox.com/communities", "Roblox groups", ["roblox groups", "roblox communities"]), ("https://create.roblox.com/dashboard/creations", "Roblox creations", ["roblox creations", "roblox creator dashboard", "roblox creator hub", "roblox dashboard"]),
        ("https://www.tiktok.com/foryou", "TikTok", ["tiktok feed", "tiktok fyp"]), ("https://www.tiktok.com/following", "TikTok following", ["tiktok following"]), ("https://www.tiktok.com/messages", "TikTok messages", ["tiktok messages", "tiktok dms", "tiktok inbox"]), ("https://www.tiktok.com/explore", "TikTok explore", ["tiktok explore"]), ("https://www.tiktok.com/tiktokstudio", "TikTok Studio", ["tiktok studio", "tiktok analytics"]), ("https://www.tiktok.com/setting", "TikTok settings", ["tiktok settings"]),
        ("https://www.instagram.com/direct/inbox/", "Instagram messages", ["instagram messages", "instagram dms", "instagram inbox"]), ("https://www.instagram.com/explore/", "Instagram explore", ["instagram explore"]), ("https://www.instagram.com/reels/", "Instagram Reels", ["instagram reels"]),
        ("https://x.com/notifications", "X notifications", ["twitter notifications"]), ("https://x.com/messages", "X messages", ["twitter messages", "twitter dms"]), ("https://x.com/i/bookmarks", "X bookmarks", ["twitter bookmarks"]), ("https://x.com/explore", "X explore", ["twitter explore"]),
        ("https://www.amazon.com/gp/css/order-history", "Amazon orders", ["amazon orders", "amazon order history"]), ("https://www.amazon.com/gp/cart/view.html", "Amazon cart", ["amazon cart", "amazon basket"]), ("https://www.reddit.com/notifications", "Reddit notifications", ["reddit notifications"]), ("https://www.netflix.com/browse/my-list", "Netflix list", ["netflix list"]), ("https://www.twitch.tv/directory/following", "Twitch following", ["twitch following"]),
        ("https://photos.google.com", "Google Photos", ["google photos"]), ("https://calendar.google.com", "Google Calendar", ["google calendar"]), ("https://news.google.com", "Google News", ["google news"]), ("https://meet.google.com", "Google Meet", ["google meet"]), ("https://docs.google.com/spreadsheets/", "Google Sheets", ["google sheets"]), ("https://docs.google.com/presentation/", "Google Slides", ["google slides"]), ("https://contacts.google.com", "Google Contacts", ["google contacts"]), ("https://myaccount.google.com", "Google account", ["google account", "google account settings"]),
        ("https://mail.google.com/mail/#inbox", "Gmail inbox", ["gmail inbox"]), ("https://mail.google.com/mail/#sent", "Gmail sent mail", ["gmail sent", "gmail sent mail", "gmail sent emails"]), ("https://mail.google.com/mail/#drafts", "Gmail drafts", ["gmail drafts"]), ("https://mail.google.com/mail/#spam", "Gmail spam", ["gmail spam", "gmail spam folder"]), ("https://mail.google.com/mail/#starred", "starred Gmail", ["gmail starred", "gmail starred emails"])])
    private static let steam = table([
        ("steam://open/games", "Steam library", ["steam library", "steam games"]), ("steam://store", "Steam store", ["steam store"]), ("steam://open/friends", "Steam friends", ["steam friends", "steam friends list", "steam chat"]), ("steam://open/downloads", "Steam downloads", ["steam downloads"]), ("steam://open/settings", "Steam settings", ["steam settings"])])
    private static func pane(_ s: String) -> String { "x-apple.systempreferences:" + s }
    /// Only the Mac itself has these.
    private static let mac = table([
        (pane("com.apple.wifi-settings-extension"), "Wi-Fi settings", ["wifi settings", "wi fi settings", "wifi"]), (pane("com.apple.BluetoothSettings"), "Bluetooth settings", ["bluetooth settings", "bluetooth"]), (pane("com.apple.Trackpad-Settings.extension"), "trackpad settings", ["trackpad settings"]), (pane("com.apple.Wallpaper-Settings.extension"), "wallpaper settings", ["wallpaper settings", "wallpaper"]),
        (pane("com.apple.Battery-Settings.extension"), "battery settings", ["battery settings", "battery"]), (pane("com.apple.Displays-Settings.extension"), "display settings", ["display settings", "displays settings"]), (pane("com.apple.Software-Update-Settings.extension"), "software update", ["software update", "software update settings", "mac update settings"]), (pane("com.apple.settings.Storage"), "storage settings", ["storage settings", "mac storage"]),
        (pane("com.apple.LoginItems-Settings.extension"), "login items", ["login items", "login items settings"]), (pane("com.apple.Screen-Time-Settings.extension"), "Screen Time", ["screen time", "screen time settings"]), (pane("com.apple.Print-Scan-Settings.extension"), "printer settings", ["printer settings", "printers settings"]), (pane("com.apple.Desktop-Settings.extension"), "Dock settings", ["dock settings", "desktop and dock settings"]), (pane("com.apple.ControlCenter-Settings.extension"), "Control Center settings", ["control center settings", "menu bar settings"]),
        (pane("com.apple.Siri-Settings.extension"), "Siri settings", ["siri settings"]), (pane("com.apple.Lock-Screen-Settings.extension"), "lock screen settings", ["lock settings"]), (pane("com.apple.Game-Controller-Settings.extension"), "controller settings", ["game controller settings"]), (pane("com.apple.SystemProfiler.AboutExtension"), "About This Mac", ["about this mac"]), (pane("com.apple.Focus-Settings.extension"), "Focus settings", ["focus settings", "do not disturb settings"])])
    /// Apps and websites have these too, so they count only on the desktop, or when the user says it's the Mac's.
    private static let shared = table([
        (pane("com.apple.Sound-Settings.extension"), "sound settings", ["sound settings", "audio settings"]), (pane("com.apple.Notifications-Settings.extension"), "notification settings", ["notification settings", "notifications settings"]), (pane("com.apple.Keyboard-Settings.extension"), "keyboard settings", ["keyboard settings"]), (pane("com.apple.Mouse-Settings.extension"), "mouse settings", ["mouse settings"]), (pane("com.apple.Network-Settings.extension"), "network settings", ["network settings", "internet settings"]),
        (pane("com.apple.Appearance-Settings.extension"), "appearance settings", ["appearance settings"]), (pane("com.apple.Accessibility-Settings.extension"), "accessibility settings", ["accessibility settings"]), (pane("com.apple.settings.PrivacySecurity.extension"), "privacy settings", ["privacy settings", "privacy and security settings", "security settings"])])
    /// Places inside the home folder, unless they start with a slash.
    private static let folders = table([("Downloads", "Downloads", ["downloads", "downloads folder", "download folder"]), ("Documents", "Documents", ["documents", "documents folder"]), ("Desktop", "Desktop folder", ["desktop", "desktop folder"]), ("Pictures", "Pictures", ["pictures", "pictures folder"]), ("Movies", "Movies", ["movies", "movies folder", "videos folder"]), ("Music", "Music folder", ["music folder"]),
        ("/Applications", "Applications", ["applications folder"]), (".", "home folder", ["home folder"]), ("Library/Mobile Documents/com~apple~CloudDocs", "iCloud Drive", ["icloud drive", "icloud drive folder"]), ("shots", "screenshots", ["screenshots", "screenshots folder", "screenshot folder"]), (".Trash", "Trash", ["trash", "trash can", "trash folder", "bin", "recycle bin"])])
    /// Nothing is in front that the words could belong to.
    static let desk: Set<String> = ["", "com.apple.finder", "com.apple.systempreferences", "local.eve.app"]
    private static let machine: Set<String> = ["mac", "system", "computer", "laptop", "macbook", "finder"]
    /// Each of these has a Trash of its own.
    private static let bins: Set<String> = ["com.apple.mail", "com.apple.Notes", "com.apple.Photos", "com.microsoft.Outlook", "com.readdle.SparkDesktop", "com.apple.VoiceMemos", "notion.id"]
    /// Where the Mac puts screenshots: the desktop, unless the user chose another folder.
    private static var shots: String {
        let p = ((UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") ?? "") as NSString).expandingTildeInPath; var d: ObjCBool = false
        return p.hasPrefix("/") && FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue ? p : "Desktop"
    }
    /// One of the Mac's own folders. Going to it is harmless, so only words that really mean something else in the app in front are left alone.
    private static func folder(_ w: [String], verb: String, front: String) -> Place? {
        guard let f = folders[gist(w.filter { !machine.contains($0) })] else { return nil }; let said = Set(w)
        let sure = said.contains("folder") || !said.isDisjoint(with: machine), home = desk.contains(front), mine = said.contains("my")
        if !sure {
            // "The downloads page" is the browser's list, or the app's.
            if !said.isDisjoint(with: ["page", "tab", "section", "screen", "app", "website", "site"]) { return nil }
            switch f.url {
            case "Downloads": if front == "com.valvesoftware.steam" { return steam["downloads steam"] }
            case "Desktop": guard verb == "open" else { return nil }        // "show me the desktop" may mean moving the windows away
            case ".Trash": guard home || !(Safety.isBrowser(front) || bins.contains(front)) else { return nil }
            case "Pictures", "shots": guard home || front != "com.apple.Photos" && (mine || verb == "open") else { return nil }
            case "Movies": guard home || mine else { return nil }
            case "Documents": guard home || mine || verb == "open" else { return nil }
            default: break
            }
        }
        let p = f.url == "shots" ? shots : f.url, u = p.hasPrefix("/") ? URL(fileURLWithPath: p, isDirectory: true) : p == "." ? FileManager.default.homeDirectoryForCurrentUser : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(p, isDirectory: true)
        return (u.absoluteString, f.name)
    }
    /// Websites and Apple's own apps hardly ever have settings for these, so the Mac's are meant.
    private static let gear: Set<String> = Set(["sound settings", "audio settings", "keyboard settings", "mouse settings", "network settings", "internet settings"].map { gist($0.split(separator: " ").map(String.init)) })

    static func find(_ s: String, front: String, steam hasSteam: Bool = true) -> Place? {
        var w = Model.core(s); guard w.count > 1, w.count < 10 else { return nil }; let verb = w.removeFirst(); guard verbs.contains(verb), verb != "take" || w.first == "me" else { return nil }        // "take screenshots" is something to do
        let g = gist(w); guard !g.isEmpty else { return nil }
        if let p = web[g] {
            // In the Roblox app itself, the page there is meant.
            if g.contains("roblox"), front.lowercased().contains("roblox") { return nil }; return p
        }
        if hasSteam, let p = steam[g] { return p }
        if let p = mac[g] { return p }
        let said = Set(w), own = !said.isDisjoint(with: ["mac", "system", "computer", "laptop", "macbook"]), g2 = own ? gist(w.filter { !["mac", "system", "computer", "laptop", "macbook"].contains($0) }) : g
        if own, let p = mac[g2] ?? shared[g2] { return p }
        let plain = Safety.isBrowser(front) || front.hasPrefix("com.apple.") && !["com.apple.FaceTime", "com.apple.logic10", "com.apple.garageband10"].contains(front)
        if desk.contains(front) || plain && gear.contains(g), let p = shared[g] { return p }
        return folder(w, verb: verb, front: front)
    }
    static var all: [String] { [web, steam, mac, shared].flatMap { $0.values.map(\.url) } }
}
