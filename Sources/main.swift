// Session Pet — a little pixel friend that tells you when a Claude Code session
// finishes, asks you something, or is waiting on you.
//
// One file, AppKit only. No network, no Accessibility permission.
// The hook script appends JSON lines to ~/.claude/pet/inbox.jsonl; we tail it.

import AppKit
import Carbon.HIToolbox

// MARK: - Paths

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let petDir = home.appendingPathComponent(".claude/pet", isDirectory: true)
let inboxURL = petDir.appendingPathComponent("inbox.jsonl")
let soundsDir = petDir.appendingPathComponent("sounds", isDirectory: true)
let agentLabel = "local.sessionpet"
let agentURL = home.appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")

// MARK: - Preferences

enum Prefs {
    static let d = UserDefaults.standard
    static var voice: String {
        get { d.string(forKey: "voice") ?? "duz" }
        set { d.set(newValue, forKey: "voice") }
    }
    /// 0 = just the name, 1 = summary (3 bullets), 2 = full recap (6 bullets)
    static var detail: Int {
        get { d.integer(forKey: "detail") }
        set { d.set(newValue, forKey: "detail") }
    }
    static var night: Bool {
        get { d.object(forKey: "night") as? Bool ?? true }
        set { d.set(newValue, forKey: "night") }
    }
    static var muted: Bool {
        get { d.bool(forKey: "muted") }
        set { d.set(newValue, forKey: "muted") }
    }
    static var hidden: Bool {
        get { d.bool(forKey: "hidden") }
        set { d.set(newValue, forKey: "hidden") }
    }
    static var doneSound: String {
        get { d.string(forKey: "doneSound") ?? "Glass" }
        set { d.set(newValue, forKey: "doneSound") }
    }
    static var askSound: String {
        get { d.string(forKey: "askSound") ?? "Ping" }
        set { d.set(newValue, forKey: "askSound") }
    }
    static var origin: NSPoint? {
        get {
            guard let a = d.array(forKey: "origin") as? [Double], a.count == 2 else { return nil }
            return NSPoint(x: a[0], y: a[1])
        }
        set {
            if let p = newValue { d.set([Double(p.x), Double(p.y)], forKey: "origin") }
            else { d.removeObject(forKey: "origin") }
        }
    }
}

// MARK: - Theme

struct Theme {
    let bg: NSColor, fg: NSColor, dim: NSColor, accent: NSColor

    static var current: Theme { Prefs.night ? night : day }
    static let night = Theme(
        bg: NSColor(srgbRed: 0.075, green: 0.075, blue: 0.085, alpha: 0.97),
        fg: NSColor(white: 0.93, alpha: 1),
        dim: NSColor(white: 0.60, alpha: 1),
        accent: NSColor(srgbRed: 1.00, green: 0.55, blue: 0.25, alpha: 1))
    static let day = Theme(
        bg: NSColor(srgbRed: 1.0, green: 0.985, blue: 0.97, alpha: 0.98),
        fg: NSColor(white: 0.12, alpha: 1),
        dim: NSColor(white: 0.42, alpha: 1),
        accent: NSColor(srgbRed: 0.93, green: 0.42, blue: 0.10, alpha: 1))
}

// MARK: - Personalities

struct Voice {
    let key: String, label: String, example: String
    let done: [String], ask: [String], idle: [String], end: [String]
}

enum Voices {
    static let all: [Voice] = [
        Voice(key: "duz", label: "Düz", example: "oturumu bitti — gidip bak.",
              done: ["oturumu bitti — gidip bak.", "işini bitirdi — bakabilirsin."],
              ask: ["bir soru soruyor — bir seçenek seç."],
              idle: ["seni bekliyor."],
              end: ["oturumu kapandı."]),
        Voice(key: "nazik", label: "Nazik", example: "oturumun bitti, bir göz atarsan çok sevinirim :)",
              done: ["oturumun bitti, bir göz atarsan çok sevinirim :)", "işi bitti, müsait olunca bakarsın :)"],
              ask: ["sana bir şey sormak istiyor, müsait olunca :)"],
              idle: ["seni bekliyor, acele yok :)"],
              end: ["oturum kapandı, emeğine sağlık :)"]),
        Voice(key: "coskulu", label: "Coşkulu", example: "BİTTİ! HADİ GEL BAK :D",
              done: ["BİTTİ! HADİ GEL BAK :D", "TAMAMLANDI!! EFSANE :D"],
              ask: ["SORU VAR! SEÇ SEÇ SEÇ :O"],
              idle: ["SENİ BEKLİYOR!!! >:O"],
              end: ["KAPANDI! MÜTHİŞTİ :D"]),
        Voice(key: "rahat", label: "Rahat", example: "işini bitirdi, ne zaman istersen :]",
              done: ["işini bitirdi, ne zaman istersen :]", "tamamdır, keyfine bak :]"],
              ask: ["bir şey soruyor, keyfine bak :]"],
              idle: ["takılıyor, seni bekliyor :]"],
              end: ["kapandı. görüşürüz :]"]),
        Voice(key: "kahya", label: "Kâhya", example: "görevini tamamladı efendim. Müsait olduğunuzda.",
              done: ["görevini tamamladı efendim. Müsait olduğunuzda."],
              ask: ["efendim, bir tercihiniz rica ediliyor."],
              idle: ["talimatlarınızı bekliyor efendim."],
              end: ["oturum sonlandırıldı efendim."]),
        Voice(key: "yaramaz", label: "Yaramaz", example: "bitti. hallettim o7",
              done: ["bitti. hallettim o7", "tamam tamam bitti. bak hadi >:3"],
              ask: ["seç birini. dikkatli seç >:3"],
              idle: ["bekliyorum... bekliyorum... >:("],
              end: ["kapandım. bay bay o/"]),
    ]

    static var current: Voice { all.first { $0.key == Prefs.voice } ?? all[0] }

    static func line(_ kind: String) -> String {
        let v = current
        let pool: [String]
        switch kind {
        case "ask": pool = v.ask
        case "idle": pool = v.idle
        case "end": pool = v.end
        default: pool = v.done
        }
        return pool.randomElement() ?? ""
    }
}

// MARK: - Events

struct PetEvent {
    var ts: Double
    var kind: String
    var session: String
    var sessionId: String
    var hint: String
    var points: [String]
    var tty: String
    var app: String
    var pid: Int32

    init?(json: [String: Any]) {
        guard let kind = json["kind"] as? String else { return nil }
        ts = (json["ts"] as? Double) ?? Double(json["ts"] as? Int ?? 0)
        self.kind = kind
        session = (json["session"] as? String) ?? "claude"
        sessionId = (json["session_id"] as? String) ?? ""
        hint = (json["hint"] as? String) ?? ""
        points = (json["points"] as? [String]) ?? []
        tty = (json["tty"] as? String) ?? ""
        app = (json["app"] as? String) ?? "terminal"
        pid = Int32((json["pid"] as? Int) ?? 0)
    }

    static func sample(_ kind: String = "done") -> PetEvent {
        var e = PetEvent(json: ["kind": kind, "ts": Date().timeIntervalSince1970])!
        switch kind {
        case "ask":
            e.session = "odeme-api-duzenleme"
            e.hint = "Veritabanı göçünü şimdi mi çalıştırayım?"
            e.points = ["Evet, şimdi çalıştır", "Önce yedek al", "Şimdilik bekle"]
        case "idle":
            e.session = "blog-sitesi"
            e.hint = "Claude needs your permission to use Bash"
        case "end":
            e.session = "deneme-oturumu"
        default:
            e.session = "status-line-kurulumu"
            e.points = [
                "Renkli status line script'i ~/.claude/statusline.sh olarak yazıldı",
                "settings.json'a eklendi, eski hali yedeklendi",
                "Boşluklu ve Türkçe karakterli klasör adlarıyla test edildi",
                "Terminalde açılan yeni oturumlarda görünecek",
            ]
        }
        return e
    }
}

// MARK: - Inbox tailing

final class Inbox {
    private var offset: UInt64 = 0
    private var lastTs: Double
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private let onEvent: (PetEvent) -> Void

    init(onEvent: @escaping (PetEvent) -> Void) {
        self.onEvent = onEvent
        lastTs = Date().timeIntervalSince1970
        try? fm.createDirectory(at: petDir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        try? fm.createDirectory(at: soundsDir, withIntermediateDirectories: true)
        offset = size()            // start at the end: never replay old events
        watch()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.check() }
    }

    private func size() -> UInt64 {
        ((try? fm.attributesOfItem(atPath: inboxURL.path))?[.size] as? NSNumber)?.uint64Value ?? 0
    }

    private func watch() {
        let fd = open(petDir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write], queue: .main)
        src.setEventHandler { [weak self] in self?.check() }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    func check() {
        let now = size()
        if now == offset { return }
        if now < offset { offset = 0 }      // the hook trimmed the file; ts filter stops replays
        guard let h = try? FileHandle(forReadingFrom: inboxURL) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        guard let data = try? h.readToEnd(), !data.isEmpty else { return }
        guard let lastNL = data.lastIndex(of: 0x0A) else { return }   // wait for a full line
        let complete = data[data.startIndex...lastNL]
        offset += UInt64(complete.count)
        for line in complete.split(separator: 0x0A) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let e = PetEvent(json: obj), e.ts > lastTs else { continue }
            lastTs = e.ts
            onEvent(e)
        }
    }
}

// MARK: - Sprite

enum Sprite {
    static let base: [String] = [
        "....T......T....",
        ".....a....a.....",
        "....oooooooo....",
        "...oooooooooo...",
        "..oooooooooooo..",
        "..ooWWooooWWoo..",
        "..ooWEooooWEoo..",
        "..oooooooooooo..",
        "..ocoooMMoooco..",
        "...oooooooooo...",
        "....oooooooo....",
        "....oo....oo....",
    ]
    static let cols = 16, rows = 12

    static func grid(blink: Bool, excited: Bool) -> [[Character]] {
        var g = base.map { Array($0) }
        if blink {
            g[5] = g[5].map { $0 == "W" ? "o" : $0 }
            g[6] = g[6].map { $0 == "W" ? "E" : $0 }
        }
        if excited {
            g[8] = Array("..ocooMMMMooco..")
            g[9] = Array("...ooooMMoooo...")
        }
        return g
    }

    static func color(_ c: Character, glow: Bool) -> NSColor? {
        switch c {
        case "o": return NSColor(srgbRed: 1.00, green: 0.55, blue: 0.25, alpha: 1)
        case "a": return NSColor(srgbRed: 0.80, green: 0.40, blue: 0.17, alpha: 1)
        case "T": return glow ? NSColor(srgbRed: 1.0, green: 0.95, blue: 0.55, alpha: 1)
                              : NSColor(srgbRed: 1.0, green: 0.80, blue: 0.45, alpha: 1)
        case "W": return .white
        case "E", "M": return NSColor(srgbRed: 0.11, green: 0.09, blue: 0.10, alpha: 1)
        case "c": return NSColor(srgbRed: 1.0, green: 0.45, blue: 0.45, alpha: 1)
        default: return nil
        }
    }

    static func draw(at origin: NSPoint, scale s: CGFloat, blink: Bool = false,
                     excited: Bool = false, glow: Bool = false) {
        let g = grid(blink: blink, excited: excited)
        for (r, row) in g.enumerated() {
            for (c, ch) in row.enumerated() {
                guard let col = color(ch, glow: glow) else { continue }
                col.setFill()
                NSRect(x: origin.x + CGFloat(c) * s, y: origin.y + CGFloat(rows - 1 - r) * s,
                       width: s, height: s).fill()
            }
        }
    }

    static func image(size: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            let s = floor(size / CGFloat(cols))
            let w = s * CGFloat(cols), h = s * CGFloat(rows)
            draw(at: NSPoint(x: (size - w) / 2, y: (size - h) / 2), scale: s)
            return true
        }
        return img
    }
}

// MARK: - Pet view

final class PetView: NSView {
    static let scale: CGFloat = 4
    var phase = 0.0
    var blinkUntil = Date.distantPast
    var nextBlink = Date().addingTimeInterval(3)
    var excitedUntil = Date.distantPast
    var waiting = false
    var onClick: (() -> Void)?
    var onMoved: ((Bool) -> Void)?

    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downMouse.x, dy = p.y - downMouse.y
        if abs(dx) + abs(dy) > 3 { dragged = true }
        if dragged {
            window?.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
            onMoved?(false)
        }
    }

    override func mouseUp(with e: NSEvent) {
        if dragged { onMoved?(true) } else { onClick?() }
    }

    override func rightMouseDown(with e: NSEvent) { onClick?() }

    func tick() {
        phase += 1.0 / 20.0
        let now = Date()
        if now > nextBlink {
            blinkUntil = now.addingTimeInterval(0.14)
            nextBlink = now.addingTimeInterval(Double.random(in: 2.5...6))
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let now = Date()
        let excited = now < excitedUntil
        let s = PetView.scale
        let w = s * CGFloat(Sprite.cols), h = s * CGFloat(Sprite.rows)
        let bob = excited ? CGFloat(abs(sin(phase * 9))) * 9 : CGFloat(sin(phase * 2.2)) * 2 + 2
        let x = (bounds.width - w) / 2
        let y: CGFloat = 12 + bob

        // shadow shrinks as he jumps
        let sw = w * (0.8 - bob / 60)
        NSColor(white: 0, alpha: 0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: (bounds.width - sw) / 2, y: 6, width: sw, height: 6)).fill()

        Sprite.draw(at: NSPoint(x: x, y: y), scale: s,
                    blink: now < blinkUntil && !excited, excited: excited,
                    glow: excited || (waiting && Int(phase * 2) % 2 == 0))

        if waiting {        // little "!" bubble: something is waiting for you
            let r = NSRect(x: x + w - 6, y: y + h - 4, width: 18, height: 18)
            Theme.current.accent.setFill()
            NSBezierPath(ovalIn: r).fill()
            let attr: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.white]
            let str = NSAttributedString(string: "!", attributes: attr)
            let sz = str.size()
            str.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
        }
    }
}

// MARK: - Cards

final class CardView: NSView {
    static let pad: CGFloat = 14
    let event: PetEvent
    let title: NSAttributedString
    let body: NSAttributedString
    let urgent: Bool
    var hovered = false { didSet { needsDisplay = true } }
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(event: PetEvent, detail: Int, theme: Theme) {
        self.event = event
        urgent = event.kind == "ask" || event.kind == "idle"

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byTruncatingTail
        title = NSAttributedString(string: event.session, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .bold),
            .foregroundColor: theme.accent, .paragraphStyle: titleStyle])

        let b = NSMutableAttributedString()
        func add(_ s: String, _ attrs: [NSAttributedString.Key: Any]) {
            b.append(NSAttributedString(string: s, attributes: attrs))
        }
        let spaced = NSMutableParagraphStyle()
        spaced.paragraphSpacingBefore = 5
        add(Voices.line(event.kind), [.font: NSFont.systemFont(ofSize: 12.5),
                                      .foregroundColor: theme.fg])
        if !event.hint.isEmpty {
            let isQuestion = event.kind == "ask"
            let text = event.kind == "done" ? "“\(event.hint)”" : event.hint
            add("\n" + text, [
                .font: isQuestion ? NSFont.systemFont(ofSize: 12.5, weight: .semibold)
                                  : NSFontManager.shared.convert(NSFont.systemFont(ofSize: 12), toHaveTrait: .italicFontMask),
                .foregroundColor: isQuestion ? theme.fg : theme.dim, .paragraphStyle: spaced])
        }
        let shown: [String]
        switch event.kind {
        case "ask": shown = event.points
        case "done": shown = detail == 0 ? [] : Array(event.points.prefix(detail == 1 ? 3 : 6))
        default: shown = []
        }
        let bullet = NSMutableParagraphStyle()
        bullet.headIndent = 14
        bullet.tabStops = [NSTextTab(textAlignment: .left, location: 14)]
        bullet.paragraphSpacingBefore = 4
        for p in shown {
            add("\n•\t" + p, [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: theme.fg,
                              .paragraphStyle: bullet])
        }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let footer = NSMutableParagraphStyle(); footer.paragraphSpacingBefore = 7
        add("\ntıkla → oturuma git · \(f.string(from: Date(timeIntervalSince1970: event.ts)))",
            [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: theme.dim, .paragraphStyle: footer])
        body = b

        let width: CGFloat = shown.isEmpty && event.hint.count < 60 ? 300 : 380
        let inner = width - 2 * CardView.pad
        let th = ceil(title.size().height)          // always a single, truncated line
        let bh = ceil(body.boundingRect(with: NSSize(width: inner, height: 10_000),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: th + 6 + bh + 2 * CardView.pad))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        self.theme = theme
        titleHeight = th
    }
    required init?(coder: NSCoder) { fatalError() }

    private var theme = Theme.night
    private var titleHeight: CGFloat = 16

    var closeRect: NSRect { NSRect(x: bounds.width - 26, y: 8, width: 18, height: 18) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
        theme.bg.setFill(); path.fill()
        theme.accent.withAlphaComponent(hovered ? 1 : (urgent ? 0.95 : 0.7)).setStroke()
        path.lineWidth = hovered || urgent ? 2.2 : 1.4
        path.stroke()

        let pad = CardView.pad
        title.draw(with: NSRect(x: pad, y: pad, width: bounds.width - 2 * pad - 20, height: titleHeight),
                   options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        body.draw(with: NSRect(x: pad, y: pad + titleHeight + 6, width: bounds.width - 2 * pad,
                               height: bounds.height - titleHeight - 6 - 2 * pad),
                  options: [.usesLineFragmentOrigin, .usesFontLeading])

        let c = closeRect.insetBy(dx: 5, dy: 5)
        let x = NSBezierPath()
        x.move(to: NSPoint(x: c.minX, y: c.minY)); x.line(to: NSPoint(x: c.maxX, y: c.maxY))
        x.move(to: NSPoint(x: c.maxX, y: c.minY)); x.line(to: NSPoint(x: c.minX, y: c.maxY))
        x.lineWidth = 1.6; x.lineCapStyle = .round
        (hovered ? theme.fg : theme.dim).setStroke(); x.stroke()
    }

    override func mouseEntered(with e: NSEvent) { hovered = true }
    override func mouseExited(with e: NSEvent) { hovered = false }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if closeRect.insetBy(dx: -4, dy: -4).contains(p) { onClose?() } else { onOpen?() }
    }
}

func makePanel(_ rect: NSRect, shadow: Bool) -> NSPanel {
    let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = shadow
    p.level = .floating
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    p.hidesOnDeactivate = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    return p
}

final class Card {
    let event: PetEvent
    let view: CardView
    let window: NSPanel
    var timer: Timer?
    var size: NSSize { view.frame.size }

    init(event: PetEvent) {
        self.event = event
        view = CardView(event: event, detail: Prefs.detail, theme: Theme.current)
        window = makePanel(view.frame, shadow: true)
        window.contentView = view
        window.alphaValue = 0
    }

    var lifetime: TimeInterval {
        switch event.kind {
        case "ask", "idle": return 30
        case "end": return 6
        default: return view.frame.height > 120 ? 14 : 9
        }
    }
}

final class CardStack {
    var cards: [Card] = []
    var anchor: () -> NSRect = { .zero }
    var onOpen: ((PetEvent) -> Void)?
    var onChange: (() -> Void)?
    let maxCards = 5

    var hasUrgent: Bool { cards.contains { $0.event.kind == "ask" || $0.event.kind == "idle" } }

    func push(_ e: PetEvent) {
        let card = Card(event: e)
        card.view.onOpen = { [weak self, weak card] in
            guard let self, let card else { return }
            self.onOpen?(card.event); self.remove(card)
        }
        card.view.onClose = { [weak self, weak card] in
            guard let self, let card else { return }
            self.remove(card)
        }
        cards.append(card)
        while cards.count > maxCards { remove(cards[0], relayout: false) }
        layout(newest: card)
        card.window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            card.window.animator().alphaValue = 1
        }
        schedule(card, after: card.lifetime)
        onChange?()
    }

    private func schedule(_ card: Card, after t: TimeInterval) {
        card.timer?.invalidate()
        card.timer = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { [weak self, weak card] _ in
            guard let self, let card else { return }
            if card.view.hovered { self.schedule(card, after: 2) } else { self.remove(card) }
        }
    }

    func remove(_ card: Card, relayout: Bool = true) {
        guard let i = cards.firstIndex(where: { $0 === card }) else { return }
        cards.remove(at: i)
        card.timer?.invalidate()
        let w = card.window
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            w.animator().alphaValue = 0
        }, completionHandler: { w.orderOut(nil) })
        if relayout { layout(newest: nil) }
        onChange?()
    }

    func clear() { for c in cards { remove(c, relayout: false) } }

    func layout(newest: Card?) {
        let a = anchor()
        let screen = NSScreen.screens.first { $0.frame.intersects(a) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let toLeft = a.midX > vf.midX
        var y = max(a.minY, vf.minY + 8)
        var overflow: [Card] = []
        for card in cards.reversed() {               // newest sits next to the pet
            let s = card.size
            var x = toLeft ? a.minX - s.width - 4 : a.maxX + 4
            x = min(max(x, vf.minX + 6), vf.maxX - s.width - 6)
            if y + s.height > vf.maxY - 6 { overflow.append(card); continue }
            let f = NSRect(x: x, y: y, width: s.width, height: s.height)
            if card === newest {
                card.window.setFrame(f, display: true)
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    card.window.animator().setFrame(f, display: true)
                }
            }
            y += s.height + 8
        }
        for c in overflow { remove(c, relayout: false) }
    }
}

// MARK: - Jumping to the session

func parentPid(_ pid: pid_t) -> pid_t {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
    return info.kp_eproc.e_ppid
}

/// Walks up from the Claude process to the first real app (Terminal, iTerm, Claude…).
func owningApp(of pid: Int32) -> NSRunningApplication? {
    var p = pid
    for _ in 0..<16 where p > 1 {
        if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return app }
        p = parentPid(p)
    }
    return nil
}

@discardableResult
func runAppleScript(_ source: String) -> Bool {
    var err: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
    return err == nil && (result?.booleanValue ?? false)
}

func focus(_ e: PetEvent) {
    var app = e.pid > 0 ? owningApp(of: e.pid) : nil
    if app == nil && e.app == "desktop" {
        app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first
    }
    let ttyOK = e.tty.range(of: #"^/dev/ttys?[0-9]+$"#, options: .regularExpression) != nil
    switch app?.bundleIdentifier {
    case "com.apple.Terminal" where ttyOK:
        if runAppleScript("""
            tell application id "com.apple.Terminal"
              repeat with w in windows
                repeat with t in tabs of w
                  if tty of t is "\(e.tty)" then
                    set selected of t to true
                    set index of w to 1
                    activate
                    return true
                  end if
                end repeat
              end repeat
            end tell
            return false
            """) { return }
    case "com.googlecode.iterm2" where ttyOK:
        if runAppleScript("""
            tell application id "com.googlecode.iterm2"
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if tty of s is "\(e.tty)" then
                      select w
                      tell t to select
                      tell s to select
                      activate
                      return true
                    end if
                  end repeat
                end repeat
              end repeat
            end tell
            return false
            """) { return }
    default: break
    }
    if let app { app.activate() } else { NSSound.beep() }
}

// MARK: - Sounds

enum Sounds {
    static let system = ["Glass", "Ping", "Pop", "Purr", "Hero", "Submarine", "Tink", "Funk",
                         "Bottle", "Frog", "Morse", "Basso", "Blow", "Sosumi"]
    static var playing: NSSound?

    static func custom() -> [String] {
        let ok: Set<String> = ["mp3", "m4a", "wav", "aiff", "aif", "caf", "mp4"]
        let files = (try? fm.contentsOfDirectory(atPath: soundsDir.path)) ?? []
        return files.filter { ok.contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
    }

    static func play(_ name: String) {
        let s: NSSound?
        if name.hasPrefix("file:") {
            s = NSSound(contentsOf: soundsDir.appendingPathComponent(String(name.dropFirst(5))), byReference: true)
        } else {
            s = NSSound(named: NSSound.Name(name))
        }
        playing?.stop()
        playing = s
        s?.play()
    }

    static func label(_ name: String) -> String {
        name.hasPrefix("file:") ? String(name.dropFirst(5)) : name
    }
}

// MARK: - Menu helpers

final class ActionItem: NSMenuItem {
    private var handler: (() -> Void)?
    convenience init(_ title: String, checked: Bool = false, key: String = "",
                     mods: NSEvent.ModifierFlags = [], _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: key)
        self.handler = handler
        target = self
        state = checked ? .on : .off
        keyEquivalentModifierMask = mods
    }
    @objc func fire() { handler?() }
}

func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    let m = NSMenu(title: title)
    items.forEach { m.addItem($0) }
    item.submenu = m
    return item
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: App!
    var petWindow: NSPanel!
    var pet: PetView!
    let stack = CardStack()
    var inbox: Inbox!
    var statusItem: NSStatusItem!
    var tickTimer: Timer?
    var recent: [PetEvent] = []
    var lastDone: [String: Double] = [:]
    var lastSeen: [String: Double] = [:]
    var hotKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ n: Notification) {
        let me = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != me }) {
            NSApp.terminate(nil); return      // already running
        }

        let size = NSSize(width: 84, height: 84)
        petWindow = makePanel(NSRect(origin: startOrigin(size), size: size), shadow: false)
        pet = PetView(frame: NSRect(origin: .zero, size: size))
        petWindow.contentView = pet
        pet.onClick = { [weak self] in self?.showPetMenu() }
        pet.onMoved = { [weak self] done in
            guard let self else { return }
            self.stack.layout(newest: nil)
            if done { Prefs.origin = self.petWindow.frame.origin }
        }
        if !Prefs.hidden { petWindow.orderFrontRegardless() }

        stack.anchor = { [weak self] in
            guard let self else { return .zero }
            if !Prefs.hidden { return self.petWindow.frame }
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            return NSRect(x: vf.maxX - 10, y: vf.minY + 10, width: 1, height: 1)
        }
        stack.onOpen = { focus($0) }
        stack.onChange = { [weak self] in self?.pet.waiting = self?.stack.hasUrgent ?? false }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Sprite.image(size: 18)
        statusItem.button?.toolTip = "Session Pet"
        let m = NSMenu(); m.delegate = self
        statusItem.menu = m

        inbox = Inbox { [weak self] in self?.handle($0) }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            guard let self, !Prefs.hidden else { return }
            self.pet.tick()
        }
        registerHotKey()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if !self.onScreen(self.petWindow.frame) {
                self.petWindow.setFrameOrigin(self.defaultOrigin(self.petWindow.frame.size))
            }
            self.stack.layout(newest: nil)
        }
    }

    // MARK: position

    func defaultOrigin(_ size: NSSize) -> NSPoint {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: vf.maxX - size.width - 8, y: vf.midY - size.height / 2)
    }

    func onScreen(_ r: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(r.insetBy(dx: 20, dy: 20)) }
    }

    func startOrigin(_ size: NSSize) -> NSPoint {
        if let p = Prefs.origin, onScreen(NSRect(origin: p, size: size)) { return p }
        return defaultOrigin(size)
    }

    // MARK: events

    func handle(_ e: PetEvent) {
        let now = Date().timeIntervalSince1970
        let key = "\(e.sessionId)|\(e.kind)|\(e.hint)"
        if let t = lastSeen[key], now - t < 3 { return }
        lastSeen[key] = now
        if e.kind == "idle", e.hint.lowercased().contains("waiting for your input"),
           let t = lastDone[e.sessionId], now - t < 600 {
            return                      // we already told you this one is done
        }
        if e.kind == "done" { lastDone[e.sessionId] = now }
        if e.kind != "end" {
            recent.removeAll { $0.sessionId == e.sessionId && !e.sessionId.isEmpty }
            recent.insert(e, at: 0)
            if recent.count > 8 { recent.removeLast(recent.count - 8) }
        }
        show(e)
    }

    func show(_ e: PetEvent, sound: Bool = true) {
        stack.push(e)
        pet.excitedUntil = Date().addingTimeInterval(1.4)
        if sound && !Prefs.muted && e.kind != "end" {
            Sounds.play(e.kind == "done" ? Prefs.doneSound : Prefs.askSound)
        }
    }

    // MARK: hide / show

    func toggleHidden() {
        Prefs.hidden.toggle()
        if Prefs.hidden { petWindow.orderOut(nil) } else { petWindow.orderFrontRegardless() }
        stack.layout(newest: nil)
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { App.shared.toggleHidden() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5045_5421), id: 1)   // 'PET!'
        RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(cmdKey | optionKey | controlKey), id,
                            GetApplicationEventTarget(), 0, &hotKey)
    }

    // MARK: launch at login

    var loginEnabled: Bool { fm.fileExists(atPath: agentURL.path) }

    func setLogin(_ on: Bool) {
        if on {
            let plist: [String: Any] = [
                "Label": agentLabel,
                "ProgramArguments": ["/usr/bin/open", "-g", Bundle.main.bundlePath],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
            ]
            try? fm.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: agentURL)
            }
        } else {
            try? fm.removeItem(at: agentURL)
        }
    }

    // MARK: menu

    func showPetMenu() {
        let m = NSMenu()
        fill(m)
        m.popUp(positioning: nil, at: NSPoint(x: pet.bounds.midX, y: pet.bounds.maxY - 8), in: pet)
    }

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    func ago(_ ts: Double) -> String {
        let m = Int((Date().timeIntervalSince1970 - ts) / 60)
        return m < 1 ? "az önce" : m < 60 ? "\(m) dk önce" : "\(m / 60) sa önce"
    }

    func fill(_ m: NSMenu) {
        m.removeAllItems()
        m.autoenablesItems = false

        let header = NSMenuItem(title: "Session Pet", action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)

        let recentItems: [NSMenuItem] = recent.isEmpty
            ? [{ let i = NSMenuItem(title: "Henüz oturum yok", action: nil, keyEquivalent: ""); i.isEnabled = false; return i }()]
            : recent.map { e in ActionItem("\(e.session)  ·  \(self.ago(e.ts))") { focus(e) } }
        m.addItem(submenu("Son oturumlar", recentItems))
        m.addItem(.separator())

        m.addItem(ActionItem(Prefs.hidden ? "Evcil hayvanı göster" : "Evcil hayvanı gizle",
                             key: "p", mods: [.control, .option, .command]) { [weak self] in self?.toggleHidden() })
        m.addItem(ActionItem("Sesi kapat", checked: Prefs.muted) { Prefs.muted.toggle() })
        m.addItem(.separator())

        m.addItem(submenu("Kişilik", Voices.all.map { v in
            let item = ActionItem(v.label, checked: v.key == Prefs.voice) { [weak self] in
                Prefs.voice = v.key
                self?.show(.sample("done"), sound: false)
            }
            if #available(macOS 14.4, *) { item.subtitle = v.example } else { item.toolTip = v.example }
            return item
        }))

        let details = [("Sadece isim", 0), ("Özet (3 madde)", 1), ("Tam özet (6 madde)", 2)]
        m.addItem(submenu("Kart detayı", details.map { (t, v) in
            ActionItem(t, checked: Prefs.detail == v) { [weak self] in
                Prefs.detail = v
                self?.show(.sample("done"), sound: false)
            }
        }))

        func soundMenu(_ title: String, current: String, set: @escaping (String) -> Void) -> NSMenuItem {
            var items: [NSMenuItem] = Sounds.system.map { s in
                ActionItem(s, checked: s == current) { set(s); Sounds.play(s) }
            }
            let custom = Sounds.custom()
            if !custom.isEmpty {
                items.append(.separator())
                items += custom.map { f in
                    let key = "file:" + f
                    return ActionItem(f, checked: key == current) { set(key); Sounds.play(key) }
                }
            }
            items.append(.separator())
            items.append(ActionItem("Kendi seslerimin klasörünü aç…") { NSWorkspace.shared.open(soundsDir) })
            return submenu(title + "  ·  " + Sounds.label(current), items)
        }
        m.addItem(soundMenu("Bitti sesi", current: Prefs.doneSound) { Prefs.doneSound = $0 })
        m.addItem(soundMenu("Soru sesi", current: Prefs.askSound) { Prefs.askSound = $0 })

        m.addItem(ActionItem(Prefs.night ? "Gündüz moduna geç" : "Gece moduna geç") { [weak self] in
            Prefs.night.toggle()
            self?.show(.sample("done"), sound: false)
        })
        m.addItem(.separator())

        m.addItem(submenu("Test balonu", [
            ActionItem("Oturum bitti") { [weak self] in self?.show(.sample("done")) },
            ActionItem("Soru soruyor") { [weak self] in self?.show(.sample("ask")) },
            ActionItem("Seni bekliyor") { [weak self] in self?.show(.sample("idle")) },
            ActionItem("Oturum kapandı") { [weak self] in self?.show(.sample("end")) },
        ]))
        m.addItem(ActionItem("Tüm kartları kapat") { [weak self] in self?.stack.clear() })
        m.addItem(ActionItem("Konumu sıfırla") { [weak self] in
            guard let self else { return }
            Prefs.origin = nil
            self.petWindow.setFrameOrigin(self.defaultOrigin(self.petWindow.frame.size))
            self.stack.layout(newest: nil)
        })
        m.addItem(ActionItem("Girişte otomatik başlat", checked: loginEnabled) { [weak self] in
            guard let self else { return }
            self.setLogin(!self.loginEnabled)
        })
        m.addItem(.separator())
        m.addItem(ActionItem("Session Pet'ten çık", key: "q") { NSApp.terminate(nil) })
    }
}

// MARK: - Snapshot mode (renders sample visuals to a PNG, for testing)

func snapshot(to path: String) {
    let samples: [(PetEvent, Int)] = [(.sample("done"), 0), (.sample("done"), 1), (.sample("ask"), 0), (.sample("idle"), 0)]
    var views: [NSView] = []
    for night in [true, false] {
        Prefs.d.set(night, forKey: "night")
        for (e, detail) in samples { views.append(CardView(event: e, detail: detail, theme: Theme.current)) }
    }
    Prefs.d.removeObject(forKey: "night")
    let pet = PetView(frame: NSRect(x: 0, y: 0, width: 84, height: 84))
    pet.waiting = true
    let gap: CGFloat = 16
    let colW: CGFloat = 400
    let rowsH = samples.map { CardView(event: $0.0, detail: $0.1, theme: .night).frame.height + gap }.reduce(0, +)
    let canvas = NSView(frame: NSRect(x: 0, y: 0, width: colW * 2 + gap * 3, height: rowsH + 84 + gap * 2))
    canvas.wantsLayer = true
    canvas.layer?.backgroundColor = NSColor(white: 0.45, alpha: 1).cgColor
    var y = canvas.frame.height - gap
    for (i, v) in views.enumerated() {
        if i == samples.count { y = canvas.frame.height - gap }
        let col = CGFloat(i / samples.count)
        y -= v.frame.height
        v.frame.origin = NSPoint(x: gap + col * (colW + gap), y: y)
        y -= gap
        canvas.addSubview(v)
    }
    pet.frame.origin = NSPoint(x: gap, y: gap)
    canvas.addSubview(pet)
    let excited = PetView(frame: NSRect(x: gap + 100, y: gap, width: 84, height: 84))
    excited.excitedUntil = .distantFuture; excited.phase = 0.17
    canvas.addSubview(excited)
    let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

// MARK: - Main

let app = NSApplication.shared
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    snapshot(to: args[i + 1])
    exit(0)
}
app.setActivationPolicy(.accessory)
let delegate = App()
App.shared = delegate
app.delegate = delegate
app.run()
