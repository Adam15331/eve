import AppKit
import SwiftUI

/// Eve's menu: for a click on the pet. The bar has none, unless the pet is off: then a right-click on the bar opens it, or nobody could bring the pet back.
/// It is a real Mac menu, made once when it opens. The one before was part of the bar, which is drawn anew many times a second while eve listens, and that shut "Pet" and "Think with" before anything in them could be chosen.
@MainActor enum EveMenu {
    /// A line of the menu that does something.
    final class Line: NSMenuItem {
        private var go: () -> Void = {}
        convenience init(_ s: String, on: Bool? = nil, picture: NSImage? = nil, _ go: @escaping () -> Void) {
            self.init(title: s, action: #selector(run), keyEquivalent: ""); self.go = go; target = self; if let on { state = on ? .on : .off }; image = picture
        }
        @objc private func run() { go() }
    }
    static var onBar: Bool { !PetHost.on }
    static func make(_ m: Model) -> NSMenu {
        let x = NSMenu(); x.autoenablesItems = false
        func add(_ i: NSMenuItem) { x.addItem(i) }
        func line() { x.addItem(.separator()) }
        func more(_ s: String, _ all: [NSMenuItem]) { let i = NSMenuItem(title: s, action: nil, keyEquivalent: ""), n = NSMenu(title: s); n.autoenablesItems = false; all.forEach(n.addItem); i.submenu = n; add(i) }
        add(Line("New conversation") { m.fresh() })
        add(Line("Show eve a job…") { m.teach.begin(nil) })
        line()
        let pets = PetHost.names.indices.map { n in Line(PetHost.names[n], on: PetHost.kind == n, picture: picture(n)) { pick(n, m) } }
        more("Pet", pets + [.separator(), Line("None", on: !PetHost.on) { pick(-1, m); if !PetHost.on { m.tell("My pet is hidden. Right-click my bar for the menu.") } }])
        more("Think with", [AI.claude, .codex].map { a in Line(a == .codex ? "ChatGPT (Codex)" : a.name, on: AI.now == a) { think(a, m) } })
        line()
        add(Line("Stage mode: ignore talk around me", on: Stage.on) { stage(m) })
        let start = AtStart.on; add(Line("Open when my Mac starts", on: start) { if !AtStart.turn(!start) { m.tell("I couldn't change that. Look in System Settings, under Login Items.") } })
        let been = Been.on; add(Line("Find pages in my browser history", on: been) { Been.shared.turn(!been) })
        line()
        let k = Keys.shared; var ways: [(String, Keys.Way)] = [("Holding Shift", .shift), ("Holding Control", .control), ("Holding Option", .option)]
        if let o = k.own { ways.append((o.name, .custom)) }; ways.append(("No keys", .none))
        more("Turn on and off with", ways.map { w in Line(w.0, on: k.way == w.1) { k.way = w.1 } } + [.separator(), Line("Choose your own keys…") { m.pickKeys() }])
        line()
        add(Line("Better listening (\(Strong.size / 1_000_000) MB)", on: Strong.on) { listen(m) })
        line()
        add(Line("How eve works…") { Tour.shared.again() })
        add(Line("Set up eve…") { m.setup.again() })
        add(Line("Allow control of the Mac…") { m.need(.control, again: false) })
        add(Line("Allow seeing the screen…") { m.need(.sight, again: false) })
        line()
        let p = Phone.shared
        add(Line(p.on ? "Turn off phone" : "Use from my phone") { p.choose(m) })
        line()
        if Update.able {
            let u = Update.on; add(Line("Update by itself", on: u) { Update.on = !u })
            add(Line("Check for updates") { Updater.shared.look(byHand: true) })
            line()
        }
        add(Line("Turn off") { m.off() })
        add(Line("Quit eve") { NSApp.terminate(nil) })
        return x
    }
    private static func stage(_ m: Model) { Stage.on.toggle(); if Stage.on { Strong.shared.pause(); Speaker.shared.pause() }; m.tell(Stage.on ? "Stage mode is on. I'll only do commands I know, or what starts with \u{201C}Eve\u{201D}." : "Stage mode is off.") }
    private static func listen(_ m: Model) {
        Strong.on.toggle(); if !Strong.on { Strong.shared.remove(); Speaker.shared.remove(); m.tell("Better listening is off, and its files are gone."); return }
        if Stage.on { m.tell("Better listening is on. I'll get it once Stage mode is off."); return }
        Strong.shared.get(done: { ok in DispatchQueue.main.async {
            guard Strong.on, !Stage.on else { return }
            if ok { m.say("Better listening is on"); if m.voice.on { Strong.shared.warm() } } else { m.tell("I couldn't get it now. I'll try again later.") }
        } }); m.tell("I'm getting it now. It takes a few minutes.")
    }
    static func pick(_ n: Int, _ m: Model) { PetHost.kind = n; m.petTurned() }
    static func think(_ a: AI, _ m: Model) { if a == AI.now { m.say("Already using \(a.name)") }; m.use(a) }
    /// The pets are easier to choose by their looks. Drawn once.
    private static var drawn: [Int: NSImage] = [:]
    static func picture(_ n: Int) -> NSImage? {
        if let i = drawn[n] { return i }
        let r = ImageRenderer(content: PetArt(kind: n, mood: .awake, t: 1.25).frame(width: 128, height: 128).scaleEffect(0.25).frame(width: 32, height: 32)); r.scale = 2
        let i = r.nsImage; drawn[n] = i; return i
    }
    /// Opens it where the mouse is, once the click that asked for it is over.
    static func open(_ m: Model) { let at = NSEvent.mouseLocation; DispatchQueue.main.async { make(m).popUp(positioning: nil, at: at, in: nil) } }
}

/// Lies over the pet and takes clicks: a click opens the menu, a drag moves the pet to another of its places.
final class PetTouch: NSView {
    var click: () -> Void = {}, moved: (NSPoint) -> Void = { _ in }, dropped: () -> Void = {}
    private var from: NSPoint?, pulled = false
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with e: NSEvent) { guard OwnMouse.real(e) else { return }; if e.modifierFlags.contains(.control) { return click() }; from = NSEvent.mouseLocation; pulled = false }
    override func mouseDragged(with e: NSEvent) {
        guard let f = from else { return }; let p = NSEvent.mouseLocation; if !pulled, hypot(p.x - f.x, p.y - f.y) < 5 { return }
        pulled = true; moved(.init(x: p.x - f.x, y: p.y - f.y)); from = p
    }
    override func mouseUp(with e: NSEvent) { guard from != nil else { return }; from = nil; pulled ? dropped() : click() }
    override func rightMouseDown(with e: NSEvent) { click() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityLabel() -> String? { "eve's menu" }
    override func accessibilityPerformPress() -> Bool { click(); return true }
}
