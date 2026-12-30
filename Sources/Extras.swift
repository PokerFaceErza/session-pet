// The things that make him feel alive: seasonal outfits, talking, break
// reminders and the end-of-day summary.

import AppKit

// MARK: - Outfits

enum Outfit: String, CaseIterable {
    case none, santa, party, shades, pajama

    var label: String {
        switch self {
        case .none: return "Kıyafetsiz"
        case .santa: return "Noel Baba şapkası"
        case .party: return "Parti şapkası"
        case .shades: return "Güneş gözlüğü"
        case .pajama: return "Pijama"
        }
    }

    /// What he puts on by himself for this date and hour.
    static func forDate(_ date: Date, calendar: Calendar = .current) -> Outfit {
        let c = calendar.dateComponents([.month, .day, .hour], from: date)
        let (m, d, h) = (c.month!, c.day!, c.hour!)
        if (m == 12 && d == 31 && h >= 18) || (m == 1 && d == 1) { return .party }
        if h < 6 { return .pajama }
        if m == 12 && d >= 10 { return .santa }
        if (6...8).contains(m) && (9..<19).contains(h) { return .shades }
        return .none
    }

    /// The menu's choice, or the season's when it is on automatic.
    static var current: Outfit { Outfit(rawValue: Prefs.outfit) ?? forDate(Date()) }
}

// MARK: - Statistics (kept only on this Mac)

/// Per-day counts in ~/.claude/pet/stats.json.
final class Stats {
    struct Day: Codable {
        var tasks = 0                             // finished turns
        var seconds = 0.0                         // time with at least one session working
        var perSession: [String: Double] = [:]    // session id → seconds
        var names: [String: String] = [:]         // session id → name
    }
    private var days: [String: Day]
    private let url = petDir.appendingPathComponent("stats.json")
    private var dirty = false

    static func key(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    init() {
        days = (try? JSONDecoder().decode([String: Day].self, from: Data(contentsOf: url))) ?? [:]
        if days[Stats.key()] == nil { seedToday() }
    }

    /// Made-up numbers for the preview; never saved.
    static var demo: Stats {
        let s = Stats()
        s.days = [Stats.key(): Day(tasks: 18, seconds: 11_400, perSession: ["a": 6_300, "b": 3_600, "c": 1_500],
                                   names: ["a": "blog-sitesi", "b": "session-pet", "c": "My App"]),
                  Stats.key(Date().addingTimeInterval(-86400)): Day(tasks: 11)]
        return s
    }

    var today: Day { days[Stats.key()] ?? Day() }
    func day(_ d: Date) -> Day? { days[Stats.key(d)] }

    /// First run of the day: count what the inbox already knows about today.
    private func seedToday() {
        guard let text = try? String(contentsOf: inboxURL, encoding: .utf8) else { return }
        let key = Stats.key()
        for line in text.split(separator: "\n") {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let e = PetEvent(json: o), Stats.key(Date(timeIntervalSince1970: e.ts)) == key else { continue }
            note(e)
        }
    }

    func note(_ e: PetEvent) {
        guard e.kind == "done" || e.kind == "idle", !e.sessionId.isEmpty else { return }
        var d = today
        if e.kind == "done" { d.tasks += 1 }
        d.perSession[e.sessionId, default: 0] += 0
        d.names[e.sessionId] = e.session
        days[Stats.key()] = d
        dirty = true
    }

    func addWork(_ sessions: [LiveSession], seconds: Double) {
        guard !sessions.isEmpty else { return }
        var d = today
        d.seconds += seconds
        for s in sessions { d.perSession[s.id, default: 0] += seconds; d.names[s.id] = s.name }
        days[Stats.key()] = d
        dirty = true
    }

    func save() {
        guard dirty else { return }
        dirty = false
        for k in days.keys.sorted().dropLast(60) { days[k] = nil }
        guard let data = try? JSONEncoder().encode(days) else { return }
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func duration(_ s: Double, _ lang: String) -> String {
        let m = Int((s / 60).rounded()), h = m / 60
        let (hh, mm) = lang == "en" ? ("h", "min") : ("sa", "dk")
        return h > 0 ? "\(h) \(hh) \(m % 60) \(mm)" : "\(max(1, m)) \(mm)"
    }

    func summary(lang: String) -> PetEvent {
        let d = today, en = lang == "en"
        var e = PetEvent(json: ["kind": "summary", "ts": Date().timeIntervalSince1970, "lang": lang])!
        e.session = en ? "Today's summary" : "Bugünün özeti"
        guard !d.perSession.isEmpty else {
            e.hint = en ? "Nothing yet today. A fresh page!" : "Bugün henüz bir şey yapmadık. Tertemiz bir sayfa!"
            return e
        }
        let n = d.perSession.count
        e.hint = d.tasks >= 15 ? (en ? "What a day! Look what we did:" : "Ne gündü ama! Bak neler yaptık:")
                               : (en ? "Here's what we did today:" : "Bugün birlikte bunları yaptık:")
        e.points = [en ? "\(n) session\(n == 1 ? "" : "s"), \(d.tasks) finished task\(d.tasks == 1 ? "" : "s")"
                       : "\(n) oturum, \(d.tasks) biten iş"]
        if d.seconds >= 60 {
            e.points.append(en ? "Claude worked for \(Stats.duration(d.seconds, lang))"
                               : "Claude toplam \(Stats.duration(d.seconds, lang)) çalıştı")
        }
        if let top = d.perSession.max(by: { $0.value < $1.value }), top.value >= 60, let name = d.names[top.key] {
            e.points.append(en ? "Most time on: \(name) (\(Stats.duration(top.value, lang)))"
                               : "En çok uğraştığımız: \(name) (\(Stats.duration(top.value, lang)))")
        }
        if let y = day(Date().addingTimeInterval(-86400)), y.tasks > 0, d.tasks > y.tasks {
            e.points.append(en ? "\(d.tasks - y.tasks) more than yesterday" : "Dünden \(d.tasks - y.tasks) iş fazla")
        }
        return e
    }
}

// MARK: - What he says

enum Chat {
    static func greeting(_ hour: Int, _ lang: String) -> String {
        let en = lang == "en"
        switch hour {
        case 5..<11:  return en ? "Good morning! ☀️" : "Günaydın! ☀️"
        case 11..<17: return en ? "Hello there!" : "Merhaba!"
        case 17..<22: return en ? "Good evening!" : "İyi akşamlar!"
        default:      return en ? "Still up?" : "Hâlâ ayakta mısın?"
        }
    }

    private static let own: [String: (tr: [String], en: [String])] = [
        "duz": (["Buradayım.", "Bir şey lazım mı?", "Hazırım."],
                ["I'm here.", "Need anything?", "Ready."]),
        "nazik": (["Seni gördüğüme sevindim :)", "Harika gidiyorsun :)", "Kendine iyi bak, olur mu? :)"],
                  ["So nice to see you :)", "You're doing great :)", "Take care of yourself, okay? :)"]),
        "coskulu": (["HADİ BİR ŞEY YAPALIM! :D", "BUGÜN ÇOK GÜZEL BİR GÜN!!", "SEN BİR EFSANESİN :D"],
                    ["LET'S MAKE SOMETHING! :D", "TODAY IS SUCH A GOOD DAY!!", "YOU ARE A LEGEND :D"]),
        "rahat": (["Acelesi yok :]", "Takılıyorum öyle :]", "Bi kahve? :]"],
                  ["No rush :]", "Just chilling :]", "Coffee? :]"]),
        "kahya": (["Emrinizdeyim efendim.", "Bir arzunuz var mıydı efendim?", "Her şey yolunda efendim."],
                  ["At your service.", "May I be of assistance?", "All is in order."]),
        "yaramaz": (["gıdıklama! >:3", "ben bir şey yapmadım.", "klavyeni ben yemedim. yemin ederim."],
                    ["no tickling! >:3", "i didn't do anything.", "i did not eat your keyboard. promise."]),
    ]

    /// A line for when he is clicked. Prefers something true about right now.
    static func line(lang: String, stats: Stats.Day, live: [LiveSession], outfit: Outfit) -> String {
        let en = lang == "en"
        var facts: [String] = []
        if let s = live.max(by: { $0.lastStep < $1.lastStep }) {
            facts.append(en ? "\(s.name) is \(s.work.label(lang))." : "\(s.name) şu an \(s.work.label(lang)).")
        }
        if live.count > 1 { facts.append(en ? "\(live.count) sessions running at once!" : "Aynı anda \(live.count) oturum çalışıyor!") }
        if stats.tasks > 0 {
            facts.append(en ? "We've finished \(stats.tasks) task\(stats.tasks == 1 ? "" : "s") today!" : "Bugün \(stats.tasks) iş bitirdik!")
        }
        switch outfit {
        case .santa: facts.append(en ? "Do you like my hat? 🎅" : "Şapkamı beğendin mi? 🎅")
        case .party: facts.append(en ? "Happy New Year! 🎉" : "Mutlu yıllar! 🎉")
        case .shades: facts.append(en ? "Too cool. 😎" : "Hava da ne sıcak. 😎")
        case .pajama: facts.append(en ? "Isn't it bedtime? 🌙" : "Uyku vakti gelmedi mi? 🌙")
        case .none: break
        }
        let mine = own[Prefs.voice] ?? own["duz"]!
        let pool = en ? mine.en : mine.tr
        return (Double.random(in: 0...1) < 0.55 ? facts.randomElement() : nil) ?? pool.randomElement()!
    }

    static func breakLine(_ minutes: Int, _ lang: String) -> String {
        let en = lang == "en"
        let lines = en
            ? ["\(minutes) minutes without a break. Had some water? 💧",
               "You've been at it for \(minutes) minutes. Stretch with me!",
               "Look at something far away for a bit. \(minutes) minutes is a lot 👀"]
            : ["\(minutes) dakikadır aralıksız çalışıyorsun. Su içtin mi? 💧",
               "\(minutes) dakika oldu. Benimle bir gerin!",
               "Biraz uzağa bak, gözlerin dinlensin. \(minutes) dakikadır ekrandasın 👀"]
        return lines.randomElement()!
    }
}

// MARK: - Break timer

/// Notices how long someone has been at the computer without a real pause.
struct BreakTimer {
    private var since: Date?
    private var lastCheck = Date()

    /// Seconds since the last key press, click or mouse move.
    static var idle: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Minutes of unbroken use once it reaches `limit`, else nil. Five quiet minutes count as a break.
    mutating func check(now: Date = Date(), idle: Double = BreakTimer.idle, limit: Int) -> Int? {
        defer { lastCheck = now }
        if idle > 300 || now.timeIntervalSince(lastCheck) > 300 { since = nil; return nil }   // away, or the Mac slept
        guard let s = since else { since = now; return nil }
        let minutes = Int(now.timeIntervalSince(s) / 60)
        return limit > 0 && minutes >= limit ? minutes : nil
    }

    mutating func restart(now: Date = Date()) { since = now }
}

// MARK: - Speech bubble

final class BubbleView: NSView {
    let text: NSAttributedString
    private let theme = Theme.current
    static let tail: CGFloat = 8
    var tailX: CGFloat = 0 { didSet { if tailX != oldValue { needsDisplay = true } } }
    var below = false { didSet { if below != oldValue { needsDisplay = true } } }   // hangs under him, tail on top

    init(_ s: String) {
        let style = NSMutableParagraphStyle(); style.alignment = .center
        text = NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: Theme.current.fg, .paragraphStyle: style])
        let r = text.boundingRect(with: NSSize(width: 220, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading])
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(r.width) + 26, height: ceil(r.height) + 18 + BubbleView.tail))
        tailX = frame.width / 2
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSRect(x: 1, y: below ? 1 : BubbleView.tail, width: bounds.width - 2, height: bounds.height - BubbleView.tail - 1)
        let p = NSBezierPath(roundedRect: body, xRadius: 9, yRadius: 9)
        let t = NSBezierPath()
        let x = min(max(tailX, 18), bounds.width - 18)
        let root = below ? body.maxY - 1 : body.minY + 1
        t.move(to: NSPoint(x: x - 7, y: root))
        t.line(to: NSPoint(x: x, y: below ? bounds.height - 1 : 1))
        t.line(to: NSPoint(x: x + 7, y: root))
        t.close()
        p.append(t)
        theme.bg.setFill(); p.fill()
        text.draw(with: NSRect(x: 13, y: body.minY + 8, width: bounds.width - 26, height: body.height - 16),
                  options: [.usesLineFragmentOrigin, .usesFontLeading])
    }
}

/// One bubble at a time, floating above his head and following him around.
final class Speech {
    private var panel: NSPanel?
    private var view: BubbleView?
    private var timer: Timer?
    var visible: Bool { panel != nil }

    func say(_ s: String, over pet: NSRect, seconds: Double? = nil) {
        hide()
        let v = BubbleView(s)
        let p = makePanel(v.frame, shadow: true)
        p.ignoresMouseEvents = true
        p.contentView = v
        p.alphaValue = 0
        panel = p; view = v
        follow(pet)
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
        let t = seconds ?? min(9, 2.6 + Double(s.count) * 0.055)
        timer = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { [weak self] _ in self?.hide() }
    }

    func follow(_ pet: NSRect) {
        guard let p = panel, let v = view else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(pet) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? pet
        let s = v.frame.size
        let x = min(max(pet.midX - s.width / 2, vf.minX + 4), vf.maxX - s.width - 4)
        v.below = pet.maxY + 14 + s.height > vf.maxY
        let y = v.below ? pet.minY - 12 - s.height : pet.maxY + 14
        p.setFrameOrigin(NSPoint(x: x, y: y))
        v.tailX = pet.midX - x
    }

    func hide() {
        timer?.invalidate(); timer = nil
        guard let p = panel else { return }
        panel = nil; view = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; p.animator().alphaValue = 0 },
                                             completionHandler: { p.orderOut(nil) })
    }
}
