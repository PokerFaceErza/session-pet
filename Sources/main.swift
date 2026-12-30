// Session Pet — a little pixel friend that tells you when a Claude Code session
// finishes, asks you something, or is waiting on you.
//
// AppKit only. No network, no Accessibility permission.
// The hook script appends JSON lines to ~/.claude/pet/inbox.jsonl; we tail it.

import AppKit
import Carbon.HIToolbox

// MARK: - Paths

let fm = FileManager.default
/// Tests point this at a scratch folder so they never touch the real ~/.claude.
let home = ProcessInfo.processInfo.environment["SESSIONPET_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? fm.homeDirectoryForCurrentUser
let petDir = home.appendingPathComponent(".claude/pet", isDirectory: true)
let inboxURL = petDir.appendingPathComponent("inbox.jsonl")
let soundsDir = petDir.appendingPathComponent("sounds", isDirectory: true)
let repliesDir = petDir.appendingPathComponent("replies", isDirectory: true)
let aliveURL = petDir.appendingPathComponent("alive")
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
    /// pixel size of one sprite square: 2 small, 3 medium, 4 large
    static var petScale: CGFloat {
        get { CGFloat(d.object(forKey: "petScale") as? Double ?? 3) }
        set { d.set(Double(newValue), forKey: "petScale") }
    }
    private static func flag(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
    /// act out what the running session is doing
    static var mimic: Bool { get { flag("mimic") } set { d.set(newValue, forKey: "mimic") } }
    /// walk along the screen and climb windows
    static var roam: Bool { get { flag("roam") } set { d.set(newValue, forKey: "roam") } }
    /// a little one per session when several run at once
    static var minis: Bool { get { flag("minis") } set { d.set(newValue, forKey: "minis") } }
    /// greet and answer clicks
    static var talk: Bool { get { flag("talk") } set { d.set(newValue, forKey: "talk") } }
    /// evening summary card
    static var daily: Bool { get { flag("daily") } set { d.set(newValue, forKey: "daily") } }
    /// minutes of unbroken work before a break reminder, 0 = off
    static var breakAfter: Int {
        get { d.object(forKey: "breakAfter") as? Int ?? 50 }
        set { d.set(newValue, forKey: "breakAfter") }
    }
    /// "auto" (by season) or an Outfit's name
    static var outfit: String {
        get { d.string(forKey: "outfit") ?? "auto" }
        set { d.set(newValue, forKey: "outfit") }
    }
    /// remembers one-a-day things: "greeted", "summarised", "newYear"
    static func once(_ what: String, _ stamp: String) -> Bool {
        if d.string(forKey: "last-" + what) == stamp { return false }
        d.set(stamp, forKey: "last-" + what)
        return true
    }
    /// card language: "auto" (follow the session), "tr" or "en"
    static var language: String {
        get { d.string(forKey: "language") ?? "auto" }
        set { d.set(newValue, forKey: "language") }
    }
    /// answer Claude's permission prompts from the pet's cards
    static var approveHere: Bool {
        get { d.object(forKey: "approveHere") as? Bool ?? true }
        set { d.set(newValue, forKey: "approveHere") }
    }
    /// let him pick tricks on his own (laptop, weights, juice…) when idle
    static var autoTricks: Bool {
        get { d.object(forKey: "autoTricks") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoTricks") }
    }
    /// Where he lives: the spot he was last put down (window origin).
    static var origin: NSPoint? {
        get {
            guard let a = d.array(forKey: "home") as? [Double], a.count == 2 else { return nil }
            return NSPoint(x: a[0], y: a[1])
        }
        set {
            if let p = newValue { d.set([Double(p.x), Double(p.y)], forKey: "home") }
            else { d.removeObject(forKey: "home") }
        }
    }
}

// MARK: - Theme

struct Theme {
    let bg: NSColor, fg: NSColor, dim: NSColor, accent: NSColor

    static var current: Theme { Prefs.night ? night : day }
    static let night = Theme(
        bg: NSColor(srgbRed: 0.078, green: 0.078, blue: 0.078, alpha: 0.96),
        fg: NSColor(white: 0.93, alpha: 1),
        dim: NSColor(white: 0.54, alpha: 1),
        accent: NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1))
    static let day = Theme(
        bg: NSColor(srgbRed: 0.98, green: 0.976, blue: 0.97, alpha: 0.97),
        fg: NSColor(white: 0.12, alpha: 1),
        dim: NSColor(white: 0.45, alpha: 1),
        accent: NSColor(srgbRed: 0.76, green: 0.37, blue: 0.24, alpha: 1))
}

// MARK: - Personalities

struct Lines { let done: [String], ask: [String], idle: [String], end: [String] }

struct Voice {
    let key: String, label: String, example: String
    let tr: Lines, en: Lines
}

enum Voices {
    static let all: [Voice] = [
        Voice(key: "duz", label: "Düz", example: "oturumu bitti — gidip bak.",
              tr: Lines(done: ["oturumu bitti — gidip bak.", "işini bitirdi — bakabilirsin."],
                        ask: ["bir soru soruyor — bir seçenek seç."],
                        idle: ["seni bekliyor."],
                        end: ["oturumu kapandı."]),
              en: Lines(done: ["session is done — go take a look.", "finished — you can check it now."],
                        ask: ["has a question — pick an option."],
                        idle: ["is waiting on you."],
                        end: ["session closed."])),
        Voice(key: "nazik", label: "Nazik", example: "oturumun bitti, bir göz atarsan çok sevinirim :)",
              tr: Lines(done: ["oturumun bitti, bir göz atarsan çok sevinirim :)", "işi bitti, müsait olunca bakarsın :)"],
                        ask: ["sana bir şey sormak istiyor, müsait olunca :)"],
                        idle: ["seni bekliyor, acele yok :)"],
                        end: ["oturum kapandı, emeğine sağlık :)"]),
              en: Lines(done: ["your session is done, would love for you to take a look :)", "all done, have a look whenever you're free :)"],
                        ask: ["wants to ask you something, when you have a moment :)"],
                        idle: ["is waiting for you, no rush :)"],
                        end: ["session closed, great work :)"])),
        Voice(key: "coskulu", label: "Coşkulu", example: "BİTTİ! HADİ GEL BAK :D",
              tr: Lines(done: ["BİTTİ! HADİ GEL BAK :D", "TAMAMLANDI!! EFSANE :D"],
                        ask: ["SORU VAR! SEÇ SEÇ SEÇ :O"],
                        idle: ["SENİ BEKLİYOR!!! >:O"],
                        end: ["KAPANDI! MÜTHİŞTİ :D"]),
              en: Lines(done: ["IS DONE! COME LOOK :D", "FINISHED!! LEGENDARY :D"],
                        ask: ["HAS A QUESTION! PICK PICK PICK :O"],
                        idle: ["NEEDS YOU!!! >:O"],
                        end: ["CLOSED! THAT WAS AWESOME :D"])),
        Voice(key: "rahat", label: "Rahat", example: "işini bitirdi, ne zaman istersen :]",
              tr: Lines(done: ["işini bitirdi, ne zaman istersen :]", "tamamdır, keyfine bak :]"],
                        ask: ["bir şey soruyor, keyfine bak :]"],
                        idle: ["takılıyor, seni bekliyor :]"],
                        end: ["kapandı. görüşürüz :]"]),
              en: Lines(done: ["wrapped up, whenever you're ready :]", "all good, take your time :]"],
                        ask: ["has a little question, no stress :]"],
                        idle: ["is hanging out, waiting for you :]"],
                        end: ["closed. later :]"])),
        Voice(key: "kahya", label: "Kâhya", example: "görevini tamamladı efendim. Müsait olduğunuzda.",
              tr: Lines(done: ["görevini tamamladı efendim. Müsait olduğunuzda."],
                        ask: ["efendim, bir tercihiniz rica ediliyor."],
                        idle: ["talimatlarınızı bekliyor efendim."],
                        end: ["oturum sonlandırıldı efendim."]),
              en: Lines(done: ["has completed its task. At your convenience."],
                        ask: ["requests your preference, if you please."],
                        idle: ["awaits your instructions."],
                        end: ["session concluded."])),
        Voice(key: "yaramaz", label: "Yaramaz", example: "bitti. hallettim o7",
              tr: Lines(done: ["bitti. hallettim o7", "tamam tamam bitti. bak hadi >:3"],
                        ask: ["seç birini. dikkatli seç >:3"],
                        idle: ["bekliyorum... bekliyorum... >:("],
                        end: ["kapandım. bay bay o/"]),
              en: Lines(done: ["done. i did the thing o7", "ok ok it's done. go look >:3"],
                        ask: ["pick one. choose wisely >:3"],
                        idle: ["waiting... waiting... >:("],
                        end: ["closed. bye bye o/"])),
    ]

    static var current: Voice { all.first { $0.key == Prefs.voice } ?? all[0] }

    static func line(_ kind: String, lang: String) -> String {
        let l = lang == "en" ? current.en : current.tr
        let pool: [String]
        switch kind {
        case "ask": pool = l.ask
        case "idle": pool = l.idle
        case "end": pool = l.end
        default: pool = l.done
        }
        return pool.randomElement() ?? ""
    }

    /// Claude Code's own notices arrive in English; say them in Turkish when the card is Turkish.
    static func notice(_ text: String, lang: String) -> String {
        guard lang == "tr" else { return text }
        let t = text.trimmingCharacters(in: .whitespaces)
        if let r = t.range(of: #"^Claude needs your permission to use (.+)$"#, options: .regularExpression) {
            let tool = String(t[r]).replacingOccurrences(of: "Claude needs your permission to use ", with: "")
            return "\(tool) kullanmak için iznini istiyor"
        }
        if t.lowercased().contains("waiting for your input") { return "senden yanıt bekliyor" }
        if t.lowercased().contains("needs your attention") { return "ilgini bekliyor" }
        return text
    }

    static func footer(lang: String) -> String { lang == "en" ? "click → open session" : "tıkla → oturuma git" }

    static func permLine(_ tool: String, lang: String) -> String {
        lang == "en" ? "wants permission to use \(tool):" : "\(tool) kullanmak için iznini istiyor:"
    }

    /// (label, decision) for the permission card's buttons.
    static func permButtons(lang: String, canSession: Bool) -> [(String, String)] {
        let en = lang == "en"
        var b: [(String, String)] = [(en ? "Allow" : "İzin ver", "allow")]
        if canSession { b.append((en ? "Allow for session" : "Oturum boyunca", "allow_session")) }
        b.append((en ? "Deny" : "Reddet", "deny"))
        b.append((en ? "Ask in Claude" : "Claude'da sor", "ask"))
        return b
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
    var lang: String          // "tr", "en" or "" (unknown), as the hook detected it
    var permId = ""           // permission requests: the hook's request id
    var tool = ""
    var expires = 0.0
    var canSession = false

    /// The language this card is written in.
    var cardLang: String {
        if Prefs.language == "tr" || Prefs.language == "en" { return Prefs.language }
        return lang.isEmpty ? "tr" : lang
    }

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
        lang = (json["lang"] as? String) ?? ""
        permId = (json["id"] as? String) ?? ""
        tool = (json["tool"] as? String) ?? ""
        expires = (json["expires"] as? Double) ?? 0
        canSession = (json["can_session"] as? Bool) ?? false
    }

    static func sample(_ kind: String = "done", lang: String? = nil) -> PetEvent {
        var e = PetEvent(json: ["kind": kind, "ts": Date().timeIntervalSince1970])!
        let l = lang ?? (Prefs.language == "en" ? "en" : "tr")
        e.lang = l
        if kind == "perm" {
            e.session = l == "en" ? "blog-site" : "blog-sitesi"
            e.tool = "Bash"
            e.points = ["npm run build && npm test"]
            e.hint = l == "en" ? "Build the site and run the tests" : "Siteyi derle ve testleri çalıştır"
            e.canSession = true
            e.permId = String(repeating: "0", count: 32)
            e.expires = Date().timeIntervalSince1970 + 110
            return e
        }
        if l == "en" {
            switch kind {
            case "ask":
                e.session = "payments-api-refactor"
                e.hint = "Should I run the database migration now?"
                e.points = ["Yes, run it now", "Back up first", "Wait for now"]
            case "idle":
                e.session = "blog-site"
                e.hint = "Claude needs your permission to use Bash"
            case "end":
                e.session = "test-session"
            default:
                e.session = "statusline-setup"
                e.points = [
                    "Wrote the colour-coded status line to ~/.claude/statusline.sh",
                    "Registered it in settings.json and backed up the old file",
                    "Tested folder names with spaces and Turkish characters",
                    "It shows up in new terminal sessions",
                ]
            }
            return e
        }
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

// MARK: - Cards

final class CardView: NSView {
    static let pad: CGFloat = 16
    let event: PetEvent
    let title: NSAttributedString
    let body: NSAttributedString
    let urgent: Bool
    var hovered = false { didSet { needsDisplay = true } }
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var onButton: ((String) -> Void)?
    private(set) var buttons: [(label: String, value: String, rect: NSRect)] = []

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(event: PetEvent, detail: Int, theme: Theme) {
        self.event = event
        urgent = event.kind == "ask" || event.kind == "idle" || event.kind == "perm"

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byTruncatingTail
        title = NSAttributedString(string: event.session, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: theme.accent, .paragraphStyle: titleStyle])

        let b = NSMutableAttributedString()
        func add(_ s: String, _ attrs: [NSAttributedString.Key: Any]) {
            b.append(NSAttributedString(string: s, attributes: attrs))
        }
        let spaced = NSMutableParagraphStyle()
        spaced.paragraphSpacingBefore = 5
        let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let lang = event.cardLang
        let isPerm = event.kind == "perm"
        let isSummary = event.kind == "summary"
        add(isPerm ? Voices.permLine(event.tool, lang: lang)
            : isSummary ? event.hint : Voices.line(event.kind, lang: lang),
            [.font: mono, .foregroundColor: theme.fg])
        if isPerm, let what = event.points.first, !what.isEmpty {
            let code = NSMutableParagraphStyle()
            code.paragraphSpacingBefore = 5
            code.lineBreakMode = .byCharWrapping
            add("\n" + what, [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold),
                               .foregroundColor: theme.accent, .paragraphStyle: code])
        }
        if !event.hint.isEmpty && !isSummary {
            let isQuestion = event.kind == "ask"
            let text = event.kind == "done" ? "“\(event.hint)”"
                     : event.kind == "idle" ? Voices.notice(event.hint, lang: lang) : event.hint
            add("\n" + text, [
                .font: isQuestion ? NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
                                  : NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: isQuestion ? theme.fg : theme.dim, .paragraphStyle: spaced])
        }
        let shown: [String]
        switch event.kind {
        case "ask", "summary": shown = event.points
        case "done": shown = detail == 0 ? [] : Array(event.points.prefix(detail == 1 ? 3 : 6))
        default: shown = []
        }
        let bullet = NSMutableParagraphStyle()
        bullet.headIndent = 22
        bullet.tabStops = [NSTextTab(textAlignment: .left, location: 22)]
        bullet.paragraphSpacingBefore = 3
        for p in shown {
            add("\n •\t" + p, [.font: mono, .foregroundColor: theme.fg, .paragraphStyle: bullet])
        }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let footer = NSMutableParagraphStyle(); footer.paragraphSpacingBefore = 7
        let foot = isSummary ? (lang == "en" ? "click → close" : "tıkla → kapat") : Voices.footer(lang: lang)
        add("\n\(foot) · \(f.string(from: Date(timeIntervalSince1970: event.ts)))",
            [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular),
             .foregroundColor: theme.dim, .paragraphStyle: footer])
        body = b

        let width: CGFloat = isPerm ? 440 : (shown.isEmpty && event.hint.count < 40 ? 360 : 440)
        let inner = width - 2 * CardView.pad
        let th = ceil(title.size().height)          // always a single, truncated line
        let bh = ceil(body.boundingRect(with: NSSize(width: inner, height: 10_000),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        var height = th + 6 + bh + 2 * CardView.pad
        var laid: [(label: String, value: String, rect: NSRect)] = []
        if isPerm {                                  // 2 × 2 grid of buttons under the text
            let labels = Voices.permButtons(lang: lang, canSession: event.canSession)
            let bw = (inner - 8) / 2, bhgt: CGFloat = 28
            let top = CardView.pad + th + 6 + bh + 10
            for (i, (label, value)) in labels.enumerated() {
                let r = NSRect(x: CardView.pad + CGFloat(i % 2) * (bw + 8),
                               y: top + CGFloat(i / 2) * (bhgt + 8), width: bw, height: bhgt)
                laid.append((label, value, r))
            }
            height += 10 + CGFloat((labels.count + 1) / 2) * (bhgt + 8) - 8
        }
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        buttons = laid
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        self.theme = theme
        titleHeight = th
    }
    required init?(coder: NSCoder) { fatalError() }

    private var theme = Theme.night
    private let isNight = Prefs.night
    private var titleHeight: CGFloat = 16

    var closeRect: NSRect { NSRect(x: bounds.width - 26, y: 8, width: 18, height: 18) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        theme.bg.setFill(); path.fill()
        let quiet = isNight ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.12)
        (hovered || urgent ? theme.accent : quiet).setStroke()
        path.lineWidth = hovered || urgent ? 1.5 : 1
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
        x.lineWidth = 1.3; x.lineCapStyle = .round
        (hovered ? theme.fg : theme.dim).setStroke(); x.stroke()

        for b in buttons {
            let path = NSBezierPath(roundedRect: b.rect, xRadius: 6, yRadius: 6)
            let primary = b.value == "allow"
            let danger = b.value == "deny"
            if primary { theme.accent.setFill(); path.fill() }
            (primary ? theme.accent : danger ? NSColor(srgbRed: 0.9, green: 0.35, blue: 0.35, alpha: 0.9)
                     : theme.dim.withAlphaComponent(0.6)).setStroke()
            path.lineWidth = 1.2
            path.stroke()
            let color: NSColor = primary ? .white
                : danger ? NSColor(srgbRed: 0.95, green: 0.42, blue: 0.42, alpha: 1)
                : b.value == "ask" ? theme.dim : theme.fg
            let str = NSAttributedString(string: b.label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: primary ? .semibold : .medium),
                .foregroundColor: color])
            let sz = str.size()
            str.draw(at: NSPoint(x: b.rect.midX - sz.width / 2, y: b.rect.midY - sz.height / 2))
        }
    }

    override func mouseEntered(with e: NSEvent) { hovered = true }
    override func mouseExited(with e: NSEvent) { hovered = false }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let b = buttons.first(where: { $0.rect.contains(p) }) { onButton?(b.value); return }
        if closeRect.insetBy(dx: -4, dy: -4).contains(p) { onClose?() } else { onOpen?() }
    }
}

/// macOS normally keeps windows below the menu bar. His window has empty space above
/// him, so with that rule he could never reach the top of the screen.
final class FreePanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

func makePanel(_ rect: NSRect, shadow: Bool) -> NSPanel {
    let p = FreePanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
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
        case "perm": return max(3, event.expires - Date().timeIntervalSince1970)
        case "ask", "idle": return 30
        case "summary": return 45
        case "end": return 6
        default: return view.frame.height > 120 ? 14 : 9
        }
    }
}

final class CardStack {
    var cards: [Card] = []
    var anchor: () -> NSRect = { .zero }
    var onOpen: ((PetEvent) -> Void)?
    var onButton: ((PetEvent, String) -> Void)?
    var onChange: (() -> Void)?
    let maxCards = 5

    var hasUrgent: Bool { cards.contains { ["ask", "idle", "perm"].contains($0.event.kind) } }

    func remove(permId: String) {
        for c in cards where c.event.kind == "perm" && c.event.permId == permId { remove(c) }
    }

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
        card.view.onButton = { [weak self, weak card] value in
            guard let self, let card else { return }
            self.onButton?(card.event, value); self.remove(card)
        }
        cards.append(card)
        // keep permission cards; drop the oldest ordinary card when there are too many
        while cards.count > maxCards, let old = cards.first(where: { $0.event.kind != "perm" }) {
            remove(old, relayout: false)
        }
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
            if card.view.hovered && card.event.kind != "perm" { self.schedule(card, after: 2) } else { self.remove(card) }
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
        // near the top of the screen the whole pile starts lower, so nothing is cut off
        let pile = cards.reduce(0) { $0 + $1.size.height + 8 }
        var y = max(min(a.minY, vf.maxY - 6 - pile), vf.minY + 8)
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
    var heartbeatTimer: Timer?
    var watcher: SessionWatcher!
    var roamer: Roamer!
    let minis = MiniRow()
    let speech = Speech()
    let stats = Stats()
    var breaks = BreakTimer()
    var live: [LiveSession] = []
    var lastLive = Date()
    var errorCount: [String: Int] = [:]
    var lastStumble = Date.distantPast
    var lastLang = "tr"
    var lifeTimer: Timer?

    func applicationWillTerminate(_ n: Notification) {
        try? fm.removeItem(at: aliveURL)
        stats.save()
    }

    // MARK: company

    var lang: String { Prefs.language == "auto" ? lastLang : Prefs.language }

    func say(_ text: String, seconds: Double? = nil) {
        guard !Prefs.hidden else { return }
        speech.say(text, over: petScreenRect, seconds: seconds)
    }

    /// A plain click on him.
    func chat() {
        pet.react("tap")
        guard Prefs.talk, stack.cards.isEmpty else { return }
        say(Chat.line(lang: lang, stats: stats.today, live: live, outfit: pet.outfit))
    }

    /// Fresh news about the running sessions, about once a second.
    func liveUpdate(_ now: [LiveSession]) {
        let elapsed = min(5, Date().timeIntervalSince(lastLive))
        lastLive = Date()
        stats.addWork(now, seconds: elapsed)
        live = now

        let newest = now.max { $0.lastStep < $1.lastStep }
        pet.work = Prefs.mimic ? newest?.work : nil
        for s in now {
            if let before = errorCount[s.id], s.errors > before, Prefs.mimic,
               Date().timeIntervalSince(lastStumble) > 20 {
                lastStumble = Date()
                pet.stumble()
            }
            errorCount[s.id] = s.errors
        }
        errorCount = errorCount.filter { e in now.contains { $0.id == e.key } }
        minis.lang = lang
        if !Prefs.hidden { minis.update(now, petScale: Prefs.petScale) }
    }

    /// Slow clock (every 15 s): outfits, greetings, breaks, the evening summary.
    func life() {
        pet.outfit = .current
        stats.save()
        let now = Date(), idle = BreakTimer.idle
        let due = breaks.check(now: now, idle: idle, limit: Prefs.breakAfter)
        guard !Prefs.hidden, idle < 60, stack.cards.isEmpty, !speech.visible, !pet.dragging else { return }

        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let today = Stats.key(now)
        if c.month == 1, c.day == 1, Prefs.once("newYear", "\(c.year!)") {
            _ = Prefs.once("greeted", today)
            pet.perform(.party)
            say(lang == "en" ? "Happy New Year! 🎉" : "Mutlu yıllar! 🎉", seconds: 8)
        } else if Prefs.talk, c.hour! >= 5, Prefs.once("greeted", today) {
            var text = Chat.greeting(c.hour!, lang)
            if let y = stats.day(now.addingTimeInterval(-86400)), y.tasks > 0 {
                text += lang == "en" ? " We finished \(y.tasks) tasks yesterday." : " Dün \(y.tasks) iş bitirmiştik."
            }
            pet.perform(.wave)
            say(text, seconds: 7)
        } else if Prefs.daily, c.hour! >= 21, stats.today.tasks > 0, Prefs.once("summarised", today) {
            showSummary()
        } else if let minutes = due {
            breaks.restart(now: now)
            remindBreak(minutes)
        }
    }

    func remindBreak(_ minutes: Int) {
        if pet.work == nil { pet.perform([.stretch, .juice].randomElement()!) }
        say(Chat.breakLine(minutes, lang), seconds: 14)
    }

    func showSummary() {
        speech.hide()
        stack.push(stats.summary(lang: lang))
        pet.perform(.love)
    }

    /// Everything that hangs around him moves along.
    func petMoved() {
        if !stack.cards.isEmpty { stack.layout(newest: nil) }
        if speech.visible { speech.follow(petScreenRect) }
    }

    func setRoam(_ on: Bool) {
        Prefs.roam = on
        if !on { roamer.settle() }
    }

    // MARK: permission requests

    /// While this file is fresh, the hook sends permission requests here instead of only to Claude.
    func heartbeat() {
        if Prefs.approveHere {
            try? fm.createDirectory(at: petDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let stamp = Data("\(Date().timeIntervalSince1970)".utf8)
            fm.createFile(atPath: aliveURL.path, contents: stamp, attributes: [.posixPermissions: 0o600])
        } else {
            try? fm.removeItem(at: aliveURL)
        }
    }

    func cleanReplies() {
        for f in (try? fm.contentsOfDirectory(at: repliesDir, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: f)          // answers nobody is waiting for any more
        }
    }

    /// Writes the person's click where the waiting hook (and only it) looks for it.
    func answer(_ e: PetEvent, _ decision: String) {
        guard e.permId.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil,
              ["allow", "allow_session", "deny", "ask"].contains(decision),
              e.expires > Date().timeIntervalSince1970 else { return }
        try? fm.createDirectory(at: repliesDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONSerialization.data(withJSONObject: ["id": e.permId, "decision": decision]) else { return }
        let tmp = repliesDir.appendingPathComponent(".\(e.permId).tmp")
        let dst = repliesDir.appendingPathComponent("\(e.permId).json")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        _ = rename(tmp.path, dst.path)
        if decision == "allow" || decision == "allow_session" { pet.react("done-small") }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let me = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != me }) {
            NSApp.terminate(nil); return      // already running
        }

        let size = PetView.windowSize(scale: Prefs.petScale)
        petWindow = makePanel(NSRect(origin: startOrigin(size), size: size), shadow: false)
        petWindow.ignoresMouseEvents = true      // only the critter itself catches clicks
        pet = PetView(frame: NSRect(origin: .zero, size: size))
        pet.scale = Prefs.petScale
        pet.autoresizingMask = [.width, .height]
        petWindow.contentView = pet
        pet.outfit = .current
        pet.onClick = { [weak self] in self?.chat() }
        pet.onMenu = { [weak self] in self?.speech.hide(); self?.showPetMenu() }
        pet.onMoved = { [weak self] done in
            guard let self else { return }
            self.petMoved()
            if done {
                Prefs.origin = self.petWindow.frame.origin
                self.roamer.settle()              // this is home now
            }
        }
        roamer = Roamer(window: petWindow, pet: pet)
        roamer.calm = { [weak self] in
            guard let self else { return false }
            return !self.pet.hovering && !self.pet.waiting && self.stack.cards.isEmpty && !self.speech.visible
        }
        roamer.home = { [weak self] in
            guard let self else { return .zero }
            return self.startOrigin(self.petWindow.frame.size)
        }
        roamer.onMove = { [weak self] in self?.petMoved() }
        pet.onStroll = { [weak self] in
            guard let self, Prefs.roam else { return false }
            self.roamer.stroll()
            return true
        }
        pet.onJump = { [weak self] in
            guard let self, Prefs.roam else { return false }
            return self.roamer.jumpNow()
        }
        pet.onHook = { [weak self] in
            guard let self, Prefs.roam else { return false }
            self.roamer.hookNow()
            return true
        }
        minis.onOpen = { focus($0.event) }
        if !Prefs.hidden { petWindow.orderFrontRegardless() }

        stack.anchor = { [weak self] in
            guard let self else { return .zero }
            if !Prefs.hidden {
                var r = self.petScreenRect
                r.origin.y += self.minis.height      // the little ones stand there
                return r
            }
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            return NSRect(x: vf.maxX - 10, y: vf.minY + 10, width: 1, height: 1)
        }
        stack.onOpen = { if $0.kind != "summary" { focus($0) } }
        stack.onButton = { [weak self] e, decision in self?.answer(e, decision) }
        cleanReplies()
        heartbeat()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.heartbeat() }
        stack.onChange = { [weak self] in self?.pet.waiting = self?.stack.hasUrgent ?? false }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Sprite.image(size: 18)
        statusItem.button?.toolTip = "Session Pet"
        let m = NSMenu(); m.delegate = self
        statusItem.menu = m

        inbox = Inbox { [weak self] in self?.handle($0) }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            guard let self, !Prefs.hidden else { return }
            self.pet.tick(dt: 1.0 / 24.0)
            if Prefs.roam { self.roamer.tick(dt: 1.0 / 24.0) }
            self.minis.tick(pet: self.petScreenRect)
            // let clicks through the transparent space around him
            let catchMouse = self.pet.hovering || self.pet.dragging
            if self.petWindow.ignoresMouseEvents == catchMouse { self.petWindow.ignoresMouseEvents = !catchMouse }
        }
        tickTimer?.tolerance = 0.01
        watcher = SessionWatcher { [weak self] in self?.liveUpdate($0) }
        lifeTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.life() }
        registerHotKey()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if !self.onScreen(self.petWindow.frame) {
                self.petWindow.setFrameOrigin(self.defaultOrigin(self.petWindow.frame.size))
            }
            self.roamer.settle()
            self.stack.layout(newest: nil)
        }
    }

    // MARK: position

    /// The critter's own rectangle on screen (the window around him is bigger, for particles).
    var petScreenRect: NSRect {
        let r = pet.spriteRect
        let f = petWindow.frame
        return NSRect(x: f.minX + r.minX, y: f.minY + r.minY, width: r.width, height: r.height)
    }

    func applyScale(_ s: CGFloat) {
        Prefs.petScale = s
        let old = petWindow.frame.size, home = startOrigin(old)
        let size = PetView.windowSize(scale: s)
        Prefs.origin = NSPoint(x: home.x + (old.width - size.width) / 2, y: home.y)
        petWindow.setFrame(NSRect(origin: Prefs.origin!, size: size), display: true)
        pet.scale = s
        roamer.settle()
        stack.layout(newest: nil)
    }

    func defaultOrigin(_ size: NSSize) -> NSPoint {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: vf.maxX - size.width + 30, y: vf.midY - size.height / 2)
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
        if !e.lang.isEmpty { lastLang = e.lang }
        if e.kind == "perm-done" { stack.remove(permId: e.permId); return }
        if e.kind == "perm" {
            guard Prefs.approveHere, e.expires > now else { return }
            show(e)
            return
        }
        let key = "\(e.sessionId)|\(e.kind)|\(e.hint)"
        if let t = lastSeen[key], now - t < 3 { return }
        lastSeen[key] = now
        if e.kind == "idle", e.hint.lowercased().contains("waiting for your input"),
           let t = lastDone[e.sessionId], now - t < 600 {
            return                      // we already told you this one is done
        }
        // a finished turn, or one that ended with a question: the later generic
        // "Claude is waiting for your input" notice would only repeat it
        if e.kind == "done" || (e.kind == "idle" && !e.hint.lowercased().contains("waiting for your input")) {
            lastDone[e.sessionId] = now
        }
        if e.kind != "end" {
            recent.removeAll { $0.sessionId == e.sessionId && !e.sessionId.isEmpty }
            recent.insert(e, at: 0)
            if recent.count > 8 { recent.removeLast(recent.count - 8) }
        }
        stats.note(e)
        show(e)
    }

    func show(_ e: PetEvent, sound: Bool = true) {
        speech.hide()
        stack.push(e)
        pet.react(e.kind)
        if sound && !Prefs.muted && e.kind != "end" && e.kind != "perm-done" {
            Sounds.play(e.kind == "done" ? Prefs.doneSound : Prefs.askSound)
        }
    }

    // MARK: hide / show

    func toggleHidden() {
        Prefs.hidden.toggle()
        if Prefs.hidden { roamer.settle(); petWindow.orderOut(nil); minis.hide(); speech.hide() }
        else { petWindow.orderFrontRegardless() }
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
        let r = pet.spriteRect
        m.popUp(positioning: nil, at: NSPoint(x: r.midX, y: r.maxY), in: pet)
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
        if !live.isEmpty {
            m.addItem(submenu("Şu an çalışanlar (\(live.count))", live.map { s in
                ActionItem("\(s.name)  ·  \(s.work.label("tr"))") { focus(s.event) }
            }))
        }
        m.addItem(ActionItem("Bugünün özeti") { [weak self] in self?.showSummary() })
        m.addItem(.separator())

        m.addItem(ActionItem(Prefs.hidden ? "Evcil hayvanı göster" : "Evcil hayvanı gizle",
                             key: "p", mods: [.control, .option, .command]) { [weak self] in self?.toggleHidden() })
        m.addItem(ActionItem("Sesi kapat", checked: Prefs.muted) { Prefs.muted.toggle() })
        m.addItem(ActionItem("İzinleri buradan onayla", checked: Prefs.approveHere) { [weak self] in
            Prefs.approveHere.toggle()
            self?.heartbeat()
        })
        m.addItem(.separator())

        m.addItem(submenu("Kişilik", Voices.all.map { v in
            let item = ActionItem(v.label, checked: v.key == Prefs.voice) { [weak self] in
                Prefs.voice = v.key
                self?.show(.sample("done"), sound: false)
            }
            if #available(macOS 14.4, *) { item.subtitle = v.example } else { item.toolTip = v.example }
            return item
        }))

        let langs = [("Otomatik (oturumun diline göre)", "auto"), ("Türkçe", "tr"), ("English", "en")]
        m.addItem(submenu("Dil / Language", langs.map { (t, v) in
            ActionItem(t, checked: Prefs.language == v) { [weak self] in
                Prefs.language = v
                self?.show(.sample("done", lang: v == "auto" ? nil : v), sound: false)
            }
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

        let sizes: [(String, CGFloat)] = [("Küçük", 2), ("Orta", 3), ("Büyük", 4)]
        m.addItem(submenu("Boyut", sizes.map { (t, v) in
            ActionItem(t, checked: Prefs.petScale == v) { [weak self] in self?.applyScale(v) }
        }))
        var clothes: [NSMenuItem] = [
            ActionItem("Otomatik (mevsime göre)", checked: Prefs.outfit == "auto") { [weak self] in
                Prefs.outfit = "auto"; self?.pet.outfit = .current
            },
            .separator(),
        ]
        clothes += Outfit.allCases.map { o in
            ActionItem(o.label, checked: Prefs.outfit == o.rawValue) { [weak self] in
                Prefs.outfit = o.rawValue; self?.pet.outfit = .current
            }
        }
        m.addItem(submenu("Kıyafet", clothes))

        let breakChoices = [("Kapalı", 0), ("25 dakikada bir", 25), ("50 dakikada bir", 50), ("90 dakikada bir", 90)]
        m.addItem(submenu("Davranış", [
            ActionItem("Claude ne yapıyorsa onu yapsın", checked: Prefs.mimic) { Prefs.mimic.toggle() },
            ActionItem("Ekranda gezsin, pencerelere tırmansın", checked: Prefs.roam) { [weak self] in self?.setRoam(!Prefs.roam) },
            ActionItem("Her oturuma bir mini pet", checked: Prefs.minis) { Prefs.minis.toggle() },
            ActionItem("Tıklayınca konuşsun", checked: Prefs.talk) { Prefs.talk.toggle() },
            ActionItem("Akşam günün özetini göstersin", checked: Prefs.daily) { Prefs.daily.toggle() },
            .separator(),
            submenu("Mola hatırlatması", breakChoices.map { (t, v) in
                ActionItem(t, checked: Prefs.breakAfter == v) { Prefs.breakAfter = v }
            }),
        ]))
        m.addItem(ActionItem(Prefs.night ? "Gündüz moduna geç" : "Gece moduna geç") { [weak self] in
            Prefs.night.toggle()
            self?.show(.sample("done"), sound: false)
        })
        m.addItem(.separator())

        var trickItems: [NSMenuItem] = PetView.tricks.map { (title, a) in
            ActionItem(title) { [weak self] in self?.pet.perform(a) }
        }
        trickItems.append(.separator())
        trickItems.append(ActionItem("Rastgele numara") { [weak self] in self?.pet.trick() })
        trickItems.append(ActionItem("Kendi kendine numara yapsın", checked: Prefs.autoTricks) { Prefs.autoTricks.toggle() })
        m.addItem(submenu("Numaralar", trickItems))
        if pet.sleeping { m.addItem(ActionItem("Uyandır") { [weak self] in self?.pet.wake() }) }
        m.addItem(submenu("Test balonu", [
            ActionItem("Oturum bitti") { [weak self] in self?.show(.sample("done")) },
            ActionItem("Soru soruyor") { [weak self] in self?.show(.sample("ask")) },
            ActionItem("Seni bekliyor") { [weak self] in self?.show(.sample("idle")) },
            ActionItem("İzin istiyor (deneme)") { [weak self] in self?.show(.sample("perm")) },
            ActionItem("Mola hatırlatması") { [weak self] in self?.remindBreak(max(25, Prefs.breakAfter)) },
        ]))
        m.addItem(ActionItem("Tüm kartları kapat") { [weak self] in self?.stack.clear() })
        m.addItem(ActionItem("Konumu sıfırla") { [weak self] in
            guard let self else { return }
            Prefs.origin = nil
            self.roamer.settle()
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
    let samples: [(PetEvent, Int)] = [(.sample("done"), 0), (.sample("done"), 1), (.sample("ask"), 0), (.sample("perm"), 0)]
    var views: [NSView] = []
    let savedNight = Prefs.d.object(forKey: "night")
    for (night, lang) in [(true, "tr"), (false, "en")] {
        Prefs.d.set(night, forKey: "night")
        for (e, detail) in samples {
            var ev = PetEvent.sample(e.kind, lang: lang)
            ev.lang = lang
            views.append(CardView(event: ev, detail: detail, theme: Theme.current))
        }
    }
    if let savedNight { Prefs.d.set(savedNight, forKey: "night") } else { Prefs.d.removeObject(forKey: "night") }
    let gallery = PoseGallery()
    let gap: CGFloat = 16
    let colW: CGFloat = 450
    let rowsH = views.prefix(samples.count).map { $0.frame.height + gap }.reduce(0, +)
        .maximum(views.suffix(samples.count).map { $0.frame.height + gap }.reduce(0, +))
    let width = max(colW * 2 + gap * 3, gallery.frame.width + gap * 2)
    let canvas = NSView(frame: NSRect(x: 0, y: 0, width: width, height: rowsH + gallery.frame.height + gap * 2))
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
    gallery.frame.origin = NSPoint(x: gap, y: gap)
    canvas.addSubview(gallery)
    let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

extension CGFloat { func maximum(_ o: CGFloat) -> CGFloat { Swift.max(self, o) } }

// MARK: - Main

let app = NSApplication.shared
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    snapshot(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot-extras"), i + 1 < args.count {
    extrasSnapshot(to: args[i + 1])
    exit(0)
}
if args.contains("--selftest") { exit(selfTest() ? 0 : 1) }
app.setActivationPolicy(.accessory)
let delegate = App()
App.shared = delegate
app.delegate = delegate
app.run()
