// The pet himself: how he is drawn, and everything he does on his own.

import AppKit

// MARK: - Pose

enum Eyes { case open, blink, happy, wide, sleep }
enum Arms { case down, up, half, waveUp, waveDown, leftUp, leftHalf }

/// Things he can pull out and play with.
enum Prop: Equatable {
    case none, laptop, barbellHigh, barbellLow, juice(CGFloat), headphones, coffee, pizza(Int), partyHat
}

struct Pose {
    var eyes: Eyes = .open
    var look = CGPoint.zero      // pupils: x -1 left / +1 right, y -1 up / +1 down
    var arms: Arms = .down
    var step = 0                 // 0 standing · 1/2 walking frames
    var blush = false
    var squash = 0               // 1 = breathing out while asleep
    var prop = Prop.none
}

// MARK: - Sprite

/// Drawn on a 24×20 grid of small squares (y grows downward), so the face can
/// show tiny expressions: ^ ^ eyes, blushing, looking around.
enum Sprite {
    static let cols = 24, rows = 20     // top 4 rows: room for raised arms
    static let body = NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)
    static let dark = NSColor(srgbRed: 0.07, green: 0.06, blue: 0.06, alpha: 1)
    static let blush = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.64, alpha: 1)

    static func draw(_ pose: Pose, at o: NSPoint, scale s: CGFloat) {
        func px(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: NSColor) {
            c.setFill()
            NSRect(x: o.x + CGFloat(x) * s, y: o.y + CGFloat(rows - y - h) * s,
                   width: CGFloat(w) * s, height: CGFloat(h) * s).fill()
        }
        let q = pose.squash

        // legs: four thin ones; walking lifts every other leg
        for (i, x) in [4, 8, 14, 18].enumerated() {
            let lifted = (pose.step == 1 && i % 2 == 0) || (pose.step == 2 && i % 2 == 1)
            px(x, 16, 2, lifted ? 3 : 4, body)
        }
        // body
        px(4, 4 + q, 16, 12 - q, body)
        // arms: down = short stubs at the sides, half = lifted a bit, up = tall and raised
        enum A { case down, half, up }
        func arm(_ left: Bool, _ a: A) {
            switch a {
            case .down: px(left ? 0 : 20, 8 + q, 4, 4, body)
            case .half: px(left ? 0 : 20, 6 + q, 4, 4, body)
            case .up:   px(left ? 1 : 20, 1 + q, 3, 8, body)
            }
        }
        switch pose.arms {
        case .down:     arm(true, .down); arm(false, .down)
        case .up:       arm(true, .up);   arm(false, .up)
        case .waveUp:   arm(true, .down); arm(false, .up)
        case .waveDown: arm(true, .down); arm(false, .half)
        case .leftUp:   arm(true, .up);   arm(false, .down)
        case .half:     arm(true, .half); arm(false, .half)
        case .leftHalf: arm(true, .half); arm(false, .down)
        }
        // eyes
        let lx = Int(pose.look.x), ly = Int(pose.look.y)
        for ex in [6, 16] {
            let x = ex + lx, y = 6 + q
            switch pose.eyes {
            case .open:  px(x, y + ly, 2, 2, dark)
            case .wide:  px(x, y - 1 + ly, 2, 3, dark)
            case .blink: px(x, y + 1, 2, 1, dark)
            case .sleep: px(ex - 1, y + 1, 4, 1, dark)
            case .happy:                       // ^
                px(ex, y, 2, 1, dark)
                px(ex - 1, y + 1, 1, 1, dark)
                px(ex + 2, y + 1, 1, 1, dark)
            }
        }
        if pose.blush {
            px(4, 9 + q, 2, 1, blush)
            px(18, 9 + q, 2, 1, blush)
        }
        drawProp(pose.prop, px)
    }

    static func gray(_ w: CGFloat) -> NSColor { NSColor(white: w, alpha: 1) }
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func drawProp(_ prop: Prop, _ px: (Int, Int, Int, Int, NSColor) -> Void) {
        switch prop {
        case .none:
            break
        case .laptop:                           // lid facing us, keyboard under his arms
            px(5, 11, 14, 6, gray(0.80))
            px(5, 11, 14, 1, gray(0.90))
            px(11, 13, 2, 2, gray(0.95))        // logo
            px(3, 17, 18, 1, gray(0.55))        // base
        case .barbellHigh, .barbellLow:
            let y = prop == .barbellHigh ? 0 : 6
            px(-5, y, 34, 1, gray(0.72))        // bar
            px(-7, y - 2, 2, 5, gray(0.20)); px(-4, y - 1, 1, 3, gray(0.35))
            px(29, y - 2, 2, 5, gray(0.20)); px(27, y - 1, 1, 3, gray(0.35))
        case .juice(let level):
            px(25, 9, 5, 8, rgb(0.85, 0.93, 1.0, 0.35))       // glass
            let h = max(0, min(7, Int((level * 7).rounded())))
            if h > 0 { px(25, 17 - h, 5, h, rgb(0.45, 0.78, 0.30)) }
            px(27, 6, 1, 9, rgb(0.20, 0.40, 0.85))            // straw
            px(19, 6, 8, 1, rgb(0.20, 0.40, 0.85))
        case .headphones:
            let navy = rgb(0.18, 0.28, 0.62), pad = rgb(0.30, 0.42, 0.80)
            px(3, 1, 18, 1, navy)
            px(3, 2, 1, 3, navy); px(20, 2, 1, 3, navy)
            px(2, 5, 3, 5, navy); px(19, 5, 3, 5, navy)
            px(3, 6, 1, 3, pad);  px(20, 6, 1, 3, pad)
        case .coffee:
            px(22, 8, 5, 6, gray(0.95))
            px(22, 8, 5, 1, rgb(0.42, 0.26, 0.16))
            px(27, 9, 1, 1, gray(0.95)); px(28, 9, 1, 3, gray(0.95)); px(27, 11, 1, 1, gray(0.95))
        case .pizza(let bites):
            let cut = min(3, max(0, bites)) * 2               // bites come off the side near his mouth
            let crust = rgb(0.72, 0.45, 0.20), cheese = rgb(1.0, 0.82, 0.35)
            for i in 0..<5 {
                let x = 21 + i, end = 29
                let left = max(x, 21 + cut)
                if end > left { px(left, 7 + i, end - left, 1, i == 0 ? crust : cheese) }
            }
            if cut < 4 { px(25, 9, 1, 1, rgb(0.85, 0.20, 0.20)) }
            px(27, 8, 1, 1, rgb(0.85, 0.20, 0.20))
        case .partyHat:
            px(11, 0, 2, 1, rgb(1.0, 0.85, 0.30))
            px(11, 1, 2, 1, rgb(1.0, 0.50, 0.65))
            px(10, 2, 4, 1, rgb(0.45, 0.75, 1.0))
            px(9, 3, 6, 1, rgb(1.0, 0.50, 0.65))
        }
    }

    static func image(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            let s = size / CGFloat(cols)
            draw(Pose(), at: NSPoint(x: 0, y: (size - s * CGFloat(rows)) / 2), scale: s)
            return true
        }
    }
}

// MARK: - Particles

struct Particle {
    enum Kind { case heart, zzz, confetti, sparkle, question, note, code, sweat, steam, crumb }
    var kind: Kind
    var x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat
    var life: Double
    var age = 0.0
    var color = NSColor.white
    var label = ""

    var alpha: CGFloat { CGFloat(max(0, min(1, (life - age) / (life * 0.4)))) }

    static let confettiColors: [NSColor] = [
        NSColor(srgbRed: 1.0, green: 0.80, blue: 0.30, alpha: 1),
        NSColor(srgbRed: 0.45, green: 0.80, blue: 1.0, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.50, blue: 0.65, alpha: 1),
        NSColor(srgbRed: 0.55, green: 0.90, blue: 0.55, alpha: 1),
        Sprite.body,
    ]

    func draw(scale s: CGFloat) {
        let a = alpha
        func px(_ dx: Int, _ dy: Int, _ c: NSColor, _ u: CGFloat) {
            c.withAlphaComponent(a).setFill()
            NSRect(x: x + CGFloat(dx) * u, y: y - CGFloat(dy) * u, width: u, height: u).fill()
        }
        func text(_ t: String, _ size: CGFloat, _ c: NSColor) {
            let str = NSAttributedString(string: t, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: size, weight: .heavy),
                .foregroundColor: c.withAlphaComponent(a)])
            let sz = str.size()
            str.draw(at: NSPoint(x: x - sz.width / 2, y: y - sz.height / 2))
        }
        switch kind {
        case .heart:
            let u = max(2, s * 0.8)
            let c = NSColor(srgbRed: 1.0, green: 0.42, blue: 0.58, alpha: 1)
            for (dy, row) in [".x.x.", "xxxxx", ".xxx.", "..x.."].enumerated() {
                for (dx, ch) in row.enumerated() where ch == "x" { px(dx - 2, dy, c, u) }
            }
        case .sparkle:
            let u = max(2, s * 0.7)
            let c = NSColor(srgbRed: 1.0, green: 0.86, blue: 0.40, alpha: 1)
            for (dx, dy) in [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)] { px(dx, dy, c, u) }
        case .confetti:
            color.withAlphaComponent(a).setFill()
            NSRect(x: x, y: y, width: s, height: s).fill()
        case .zzz:
            text("z", 8 + CGFloat(age) * 5, NSColor(srgbRed: 0.70, green: 0.82, blue: 1.0, alpha: 1))
        case .question:
            text("?", 16, NSColor(srgbRed: 0.40, green: 0.62, blue: 1.0, alpha: 1))
        case .note:
            text(label.isEmpty ? "♪" : label, 14, NSColor(srgbRed: 0.75, green: 0.65, blue: 1.0, alpha: 1))
        case .code:
            text(label, 9, NSColor(srgbRed: 0.45, green: 0.92, blue: 0.55, alpha: 1))
        case .steam:
            text("~", 11, NSColor(white: 0.85, alpha: 1))
        case .sweat:
            let u = max(2, s * 0.6)
            let c = NSColor(srgbRed: 0.55, green: 0.80, blue: 1.0, alpha: 1)
            px(0, 0, c, u); px(0, 1, c, u); px(-1, 1, c, u)
        case .crumb:
            NSColor(srgbRed: 1.0, green: 0.82, blue: 0.35, alpha: a).setFill()
            NSRect(x: x, y: y, width: s * 0.7, height: s * 0.7).fill()
        }
    }
}

// MARK: - Pet view

final class PetView: NSView {
    enum Action {
        case none, look, wave, hop, walk, think, dance, sparkle, love, party, stretch, sing
        case laptop, lift, juice, music, coffee, pizza, nap
    }

    /// Everything he can be asked to do from the menu, in menu order.
    static let tricks: [(String, Action)] = [
        ("Bilgisayarda kod yaz", .laptop), ("Ağırlık kaldır", .lift), ("Meyve suyu iç", .juice),
        ("Kulaklıkla müzik dinle", .music), ("Kahve iç", .coffee), ("Pizza ye", .pizza),
        ("Dans et", .dance), ("Şarkı söyle", .sing), ("Parti yap", .party), ("El salla", .wave),
        ("Düşün", .think), ("Parılda", .sparkle), ("Sevgi göster", .love), ("Etrafına bak", .look),
        ("Biraz gezin", .walk), ("Zıpla", .hop), ("Gerin", .stretch), ("Uyu", .nap),
    ]

    var scale: CGFloat = 3 { didSet { needsDisplay = true } }
    var waiting = false
    var onClick: (() -> Void)?
    var onMoved: ((Bool) -> Void)?

    private(set) var hovering = false
    private(set) var dragging = false
    private(set) var sleeping = false
    var lastActivity = Date()

    private var phase = 0.0
    private var action = Action.none
    private var actionStart = Date()
    private var actionLength = 0.0
    private var nextAction = Date().addingTimeInterval(5)
    private var blinkUntil = Date.distantPast
    private var nextBlink = Date().addingTimeInterval(2.5)
    private var lastZ = Date.distantPast
    private var lastEmit = Date.distantPast
    private var particles: [Particle] = []
    private var walkX: CGFloat = 0
    private var walkTarget: CGFloat = 0
    private var lookAt = CGPoint.zero
    private var lastMouse = NSPoint.zero
    private var patDistance: CGFloat = 0
    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero
    private var wiggle = 0

    /// Seconds without anything happening before he dozes off.
    static let sleepAfter: TimeInterval = 240

    var spriteSize: NSSize {
        NSSize(width: CGFloat(Sprite.cols) * scale, height: CGFloat(Sprite.rows) * scale)
    }
    /// Where he stands inside the view (without hops), for hit-testing and card anchoring.
    var spriteRect: NSRect {
        NSRect(x: (bounds.width - spriteSize.width) / 2 + walkX, y: 10,
               width: spriteSize.width, height: spriteSize.height - 4 * scale)
    }

    static func windowSize(scale: CGFloat) -> NSSize {
        NSSize(width: CGFloat(Sprite.cols) * scale + 110, height: CGFloat(Sprite.rows) * scale + 80)
    }

    // MARK: mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        dragging = false
        lastActivity = Date()
    }

    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downMouse.x, dy = p.y - downMouse.y
        if abs(dx) + abs(dy) > 3 { dragging = true }
        if dragging {
            window?.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
            onMoved?(false)
        }
    }

    override func mouseUp(with e: NSEvent) {
        if dragging {
            dragging = false
            onMoved?(true)
            start(.hop, 0.6)                      // little landing bounce
        } else {
            if sleeping { wake() }
            onClick?()
        }
    }

    override func rightMouseDown(with e: NSEvent) { onClick?() }

    // MARK: reactions

    func react(_ kind: String) {
        lastActivity = Date()
        sleeping = false
        switch kind {
        case "done":
            start(.party, 2.0)
            burst(.confetti, 26)
        case "ask", "idle", "perm":
            start(.wave, 2.2)
        case "end":
            start(.wave, 1.4)
        default:
            start(.hop, 0.8)
        }
    }

    /// Menu → Numaralar: do this one right now.
    func perform(_ a: Action) {
        lastActivity = Date()
        if a == .nap { action = .none; sleeping = true; return }
        sleeping = false
        start(a, length(of: a))
        if a == .party { burst(.confetti, 24) }
    }

    /// Menu → "Rastgele numara".
    func trick() {
        if sleeping { wake(); return }
        let picks = PetView.tricks.map { $0.1 }.filter { $0 != .nap && $0 != .look && $0 != .walk }
        perform(picks.randomElement()!)
    }

    func wake() {
        sleeping = false
        lastActivity = Date()
        start(.stretch, 1.4)
    }

    private func start(_ a: Action, _ len: Double) {
        action = a
        actionStart = Date()
        actionLength = len
        let head = headPoint
        switch a {
        case .think:   particles.append(Particle(kind: .question, x: head.x + spriteSize.width * 0.3, y: head.y + 10, vx: 3, vy: 6, life: len))
        case .sparkle: burst(.sparkle, 5)
        case .love:    particles.append(Particle(kind: .heart, x: head.x, y: head.y + 6, vx: 0, vy: 22, life: 1.6))
        case .sing:    particles.append(Particle(kind: .note, x: head.x + spriteSize.width * 0.35, y: head.y, vx: 10, vy: 18, life: 1.6))
        case .walk:
            let room = min(26, max(0, (bounds.width - spriteSize.width) / 2 - 8))
            walkTarget = CGFloat.random(in: -room...room)
        default: break
        }
        lastEmit = .distantPast
    }

    private func length(of a: Action) -> Double {
        switch a {
        case .look: return 1.8
        case .wave: return 1.6
        case .hop: return 0.8
        case .walk: return 5
        case .think: return 2.2
        case .dance: return 2.4
        case .sparkle: return 1.2
        case .love: return 1.6
        case .party: return 2.0
        case .stretch: return 1.4
        case .sing: return 2.4
        case .laptop: return 9
        case .lift: return 6
        case .juice: return 5
        case .music: return 7
        case .coffee: return 6
        case .pizza: return 5
        case .nap, .none: return 0
        }
    }

    private func pickIdle() {
        if waiting { start(.wave, 1.6); return }           // "hey, over here!"
        let calm: [(Action, Double)] = [(.look, 3), (.walk, 2)]
        let fun: [(Action, Double)] = [(.hop, 1.2), (.wave, 1), (.think, 1), (.dance, 0.9), (.sparkle, 1),
                                       (.love, 0.6), (.sing, 0.8), (.stretch, 0.5),
                                       (.laptop, 1.2), (.lift, 0.7), (.juice, 0.7), (.music, 0.9),
                                       (.coffee, 0.7), (.pizza, 0.6)]
        let table = Prefs.autoTricks ? calm + fun : calm
        var r = Double.random(in: 0..<table.reduce(0) { $0 + $1.1 })
        for (a, w) in table {
            r -= w
            if r < 0 { start(a, length(of: a)); return }
        }
    }

    private var headPoint: NSPoint {
        NSPoint(x: spriteRect.midX, y: spriteRect.maxY + hopOffset(at: Date()))
    }

    private func burst(_ kind: Particle.Kind, _ n: Int) {
        let r = spriteRect
        for _ in 0..<n {
            switch kind {
            case .confetti:
                particles.append(Particle(kind: .confetti, x: r.midX, y: r.maxY,
                                          vx: .random(in: -90...90), vy: .random(in: 80...190), life: 1.6,
                                          color: Particle.confettiColors.randomElement()!))
            default:
                particles.append(Particle(kind: kind, x: .random(in: r.minX - 10...r.maxX + 10),
                                          y: .random(in: r.midY...r.maxY + 18), vx: 0, vy: 4,
                                          life: .random(in: 0.6...1.1)))
            }
        }
    }

    // MARK: animation clock

    func tick(dt: Double) {
        phase += dt
        let now = Date()

        // where's the mouse? he watches it, and likes head pats
        let m = NSEvent.mouseLocation
        if let w = window {
            let local = convert(w.convertPoint(fromScreen: m), from: nil)
            let r = spriteRect
            hovering = r.insetBy(dx: -4, dy: -4).contains(local)
            lookAt = CGPoint(x: local.x < r.midX - 40 ? -1 : (local.x > r.midX + 40 ? 1 : 0),
                             y: local.y > r.maxY + 30 ? -1 : (local.y < r.minY - 30 ? 1 : 0))
            if hovering && !dragging {
                lastActivity = now
                if sleeping { wake() }
                if local.y > r.midY { patDistance += hypot(m.x - lastMouse.x, m.y - lastMouse.y) }
                if patDistance > 70 {
                    patDistance = 0
                    particles.append(Particle(kind: .heart, x: local.x, y: r.maxY + 4,
                                              vx: .random(in: -10...10), vy: 24, life: 1.5))
                    if action == .none || action == .look { start(.love, 1.2) }
                }
            } else {
                patDistance = max(0, patDistance - 3)
            }
        }
        lastMouse = m

        // blinking (sometimes twice)
        if !sleeping && now > nextBlink {
            blinkUntil = now.addingTimeInterval(0.12)
            nextBlink = now.addingTimeInterval(Double.random(in: 0...1) < 0.2 ? 0.28 : .random(in: 2.2...5.5))
        }

        // dozing off when nothing happens for a while
        if !sleeping && !waiting && !dragging && action == .none
            && now.timeIntervalSince(lastActivity) > PetView.sleepAfter {
            sleeping = true
        }
        if sleeping && now.timeIntervalSince(lastZ) > 1.3 {
            lastZ = now
            let r = spriteRect
            particles.append(Particle(kind: .zzz, x: r.maxX - 4, y: r.maxY + 2, vx: 7, vy: 12, life: 2.4))
        }

        // actions
        if action != .none && now.timeIntervalSince(actionStart) > actionLength {
            action = .none
            nextAction = now.addingTimeInterval(.random(in: 3.5...8))
        }
        if action == .none && !sleeping && !dragging && now > nextAction { pickIdle() }
        if action == .walk {
            let d = walkTarget - walkX
            let stepSize = CGFloat(dt) * 4.5 * scale
            if abs(d) <= stepSize { walkX = walkTarget; action = .none
                nextAction = now.addingTimeInterval(.random(in: 3.5...8))
            } else { walkX += d > 0 ? stepSize : -stepSize }
        }
        if dragging { wiggle += 1 }
        emitWhileBusy(now)

        // particles
        for i in particles.indices {
            particles[i].age += dt
            particles[i].x += particles[i].vx * CGFloat(dt)
            particles[i].y += particles[i].vy * CGFloat(dt)
            if particles[i].kind == .confetti { particles[i].vy -= 260 * CGFloat(dt) }
        }
        particles.removeAll { $0.age >= $0.life }

        needsDisplay = true
    }

    private func emitWhileBusy(_ now: Date) {
        let every: Double
        switch action {
        case .laptop: every = 0.55
        case .music: every = 0.8
        case .coffee: every = 0.7
        case .lift: every = 1.1
        case .pizza: every = 0.35
        default: return
        }
        guard now.timeIntervalSince(lastEmit) > every else { return }
        lastEmit = now
        let r = spriteRect
        let t = now.timeIntervalSince(actionStart)
        switch action {
        case .laptop:
            let bits = ["</>", "{ }", "01", ";", "fn", "=>", "[]", "if"]
            particles.append(Particle(kind: .code, x: r.midX + .random(in: -14...14), y: r.minY + r.height * 0.55,
                                      vx: .random(in: -6...6), vy: 20, life: 1.4, label: bits.randomElement()!))
        case .music:
            particles.append(Particle(kind: .note, x: r.minX + .random(in: 0...r.width), y: r.maxY + 4,
                                      vx: .random(in: -8...8), vy: 18, life: 1.6, label: ["♪", "♫"].randomElement()!))
        case .coffee:
            particles.append(Particle(kind: .steam, x: r.minX + 24.5 * scale, y: r.maxY - 2 * scale,
                                      vx: .random(in: -3...3), vy: 12, life: 1.3))
        case .lift:
            if t > 1.5 {
                particles.append(Particle(kind: .sweat, x: r.minX + 5 * scale, y: r.maxY - 1 * scale,
                                          vx: -12, vy: 6, life: 0.9))
            }
        case .pizza:
            particles.append(Particle(kind: .crumb, x: r.minX + 21 * scale, y: r.minY + r.height * 0.45,
                                      vx: .random(in: -10...10), vy: -14, life: 0.7))
        default: break
        }
    }

    private func hopOffset(at now: Date) -> CGFloat {
        let t = now.timeIntervalSince(actionStart)
        switch action {
        case .hop:   return CGFloat(abs(sin(t * .pi * 2.5))) * 4 * scale
        case .party: return CGFloat(abs(sin(t * 9))) * 3.5 * scale
        case .dance: return CGFloat(abs(sin(t * 8))) * 1.5 * scale
        case .love:  return CGFloat(abs(sin(t * 6))) * 1 * scale
        case .music: return CGFloat(abs(sin(t * 5))) * 1 * scale
        default:     return 0
        }
    }

    func currentPose(at now: Date) -> Pose {
        var p = Pose()
        let t = now.timeIntervalSince(actionStart)
        p.look = lookAt
        switch action {
        case .look:
            p.look = CGPoint(x: t < 0.6 ? -1 : (t < 1.3 ? 1 : 0), y: 0)
        case .wave:
            p.arms = Int(t * 6) % 2 == 0 ? .waveUp : .waveDown
            p.eyes = .happy
        case .walk:
            p.step = Int(phase * 7) % 2 + 1
            p.look = CGPoint(x: walkTarget > walkX ? 1 : -1, y: 0)
        case .think:
            p.look = CGPoint(x: 1, y: -1)
            p.arms = .leftUp
        case .dance:
            p.arms = Int(t * 4) % 2 == 0 ? .up : .down
            p.step = Int(t * 8) % 2 + 1
            p.eyes = .happy
        case .sparkle, .sing:
            p.eyes = .happy
            p.step = action == .sing ? Int(t * 3) % 2 + 1 : 0
        case .love:
            p.eyes = .happy
            p.blush = true
        case .party:
            p.arms = Int(t * 7) % 2 == 0 ? .up : .down
            p.eyes = .happy
            p.blush = true
            p.prop = .partyHat
        case .laptop:                       // types away, eyes on the screen
            p.prop = .laptop
            p.arms = Int(t * 7) % 2 == 0 ? .leftHalf : .waveDown
            p.look = CGPoint(x: 0, y: 1)
            if t > actionLength - 1.2 { p.eyes = .happy; p.arms = .up }   // it compiled!
        case .lift:                         // up… down… up…
            let high = Int(t / 0.9) % 2 == 1
            p.prop = high ? .barbellHigh : .barbellLow
            p.arms = high ? .up : .half
            p.eyes = high ? .blink : .open
            if t > actionLength - 1.0 { p.prop = .barbellLow; p.arms = .half; p.eyes = .happy; p.blush = true }
        case .juice:
            p.prop = .juice(CGFloat(max(0, 1 - t / (actionLength - 0.8))))
            p.arms = .waveDown
            p.eyes = t > actionLength - 0.8 ? .happy : (Int(t * 2) % 3 == 0 ? .blink : .open)
            p.look = CGPoint(x: 1, y: 0)
        case .music:
            p.prop = .headphones
            p.eyes = .happy
            p.step = Int(t * 4) % 2 + 1
        case .coffee:
            p.prop = .coffee
            p.arms = .waveDown
            p.eyes = Int(t) % 3 == 2 ? .happy : .open
            p.look = CGPoint(x: 1, y: 0)
        case .pizza:
            p.prop = .pizza(Int(t / (actionLength / 4)))
            p.arms = .waveDown
            p.eyes = .happy
            p.blush = t > actionLength - 1
        case .nap:
            break
        case .stretch:
            p.arms = .up
            p.eyes = t < 0.8 ? .sleep : .wide
        case .hop, .none:
            break
        }
        if hovering && (action == .none || action == .look) { p.eyes = .happy; p.blush = true }
        if now < blinkUntil && (p.eyes == .open || p.eyes == .wide) { p.eyes = .blink }
        if sleeping {
            p = Pose()
            p.eyes = .sleep
            p.squash = Int(phase * 0.9) % 2
        }
        if dragging {
            p.eyes = .wide
            p.arms = .up
            p.step = (wiggle / 2) % 2 + 1
            p.look = .zero
        }
        return p
    }

    override func draw(_ dirtyRect: NSRect) {
        let now = Date()
        let s = scale
        let hop = hopOffset(at: now)
        let r = spriteRect
        let origin = NSPoint(x: r.minX, y: r.minY + hop)

        // shadow
        let sw = r.width * (0.8 - min(0.4, hop / (40 * s)))
        NSColor(white: 0, alpha: 0.22).setFill()
        NSBezierPath(ovalIn: NSRect(x: r.midX - sw / 2, y: r.minY - 5, width: sw, height: 5)).fill()

        Sprite.draw(currentPose(at: now), at: origin, scale: s)

        if waiting && !sleeping && Int(phase * 2.5) % 2 == 0 {
            // little "!" speech bubble above his head
            let b = NSRect(x: r.midX + r.width * 0.28, y: origin.y + r.height + 4, width: 14, height: 18)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: b, xRadius: 3, yRadius: 3).fill()
            Sprite.dark.setFill()
            NSRect(x: b.midX - 1.5, y: b.minY + 7, width: 3, height: 8).fill()
            NSRect(x: b.midX - 1.5, y: b.minY + 2.5, width: 3, height: 3).fill()
        }
        for p in particles { p.draw(scale: s) }
    }
}

// MARK: - Preview (for --snapshot)

/// Draws a row of expressions so the look can be checked without a screen.
final class PoseGallery: NSView {
    let items: [(String, Pose, [Particle])]
    let scale: CGFloat = 4

    init() {
        func pose(_ f: (inout Pose) -> Void) -> Pose { var p = Pose(); f(&p); return p }
        items = [
            ("normal", Pose(), []),
            ("göz kırpma", pose { $0.eyes = .blink }, []),
            ("sevinç", pose { $0.eyes = .happy; $0.blush = true }, [Particle(kind: .heart, x: 60, y: 128, vx: 0, vy: 0, life: 9)]),
            ("el sallama", pose { $0.eyes = .happy; $0.arms = .waveUp }, []),
            ("parti", pose { $0.eyes = .happy; $0.blush = true; $0.arms = .up },
             PoseGallery.confetti()),
            ("düşünme", pose { $0.look = CGPoint(x: 1, y: -1); $0.arms = .leftUp }, [Particle(kind: .question, x: 104, y: 124, vx: 0, vy: 0, life: 9)]),
            ("uyku", pose { $0.eyes = .sleep; $0.squash = 1 }, [Particle(kind: .zzz, x: 100, y: 112, vx: 0, vy: 0, life: 9, age: 1),
                                                                   Particle(kind: .zzz, x: 110, y: 128, vx: 0, vy: 0, life: 9, age: 2)]),
            ("yürüme", pose { $0.step = 1; $0.look = CGPoint(x: 1, y: 0) }, []),
            ("havada", pose { $0.eyes = .wide; $0.arms = .up; $0.step = 2 }, []),
            ("bilgisayar", pose { $0.prop = .laptop; $0.arms = .leftHalf; $0.look = CGPoint(x: 0, y: 1) },
             [Particle(kind: .code, x: 40, y: 112, vx: 0, vy: 0, life: 9, label: "</>"),
              Particle(kind: .code, x: 70, y: 124, vx: 0, vy: 0, life: 9, label: "{ }")]),
            ("halter", pose { $0.prop = .barbellHigh; $0.arms = .up; $0.eyes = .blink },
             [Particle(kind: .sweat, x: 26, y: 104, vx: 0, vy: 0, life: 9)]),
            ("meyve suyu", pose { $0.prop = .juice(0.6); $0.arms = .waveDown; $0.look = CGPoint(x: 1, y: 0) }, []),
            ("müzik", pose { $0.prop = .headphones; $0.eyes = .happy },
             [Particle(kind: .note, x: 92, y: 118, vx: 0, vy: 0, life: 9, label: "♫")]),
            ("kahve", pose { $0.prop = .coffee; $0.arms = .waveDown; $0.look = CGPoint(x: 1, y: 0) },
             [Particle(kind: .steam, x: 108, y: 106, vx: 0, vy: 0, life: 9)]),
            ("pizza", pose { $0.prop = .pizza(1); $0.arms = .waveDown; $0.eyes = .happy }, []),
            ("parti şapkası", pose { $0.prop = .partyHat; $0.eyes = .happy; $0.blush = true; $0.arms = .up }, []),
        ]
        super.init(frame: NSRect(x: 0, y: 0, width: 8 * 140 + 20, height: 2 * 170))
    }
    required init?(coder: NSCoder) { fatalError() }

    static func confetti() -> [Particle] {
        var out: [Particle] = []
        for i in 0..<14 {
            let x = CGFloat(12 + i * 7)
            let y = CGFloat(122 + (i * 37) % 22)
            out.append(Particle(kind: .confetti, x: x, y: y, vx: 0, vy: 0, life: 9,
                                color: Particle.confettiColors[i % 5]))
        }
        return out
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1).setFill()
        bounds.fill()
        for (i, (label, pose, parts)) in items.enumerated() {
            let ox = 20 + CGFloat(i % 8) * 140
            let oy: CGFloat = i < 8 ? 170 : 0
            NSGraphicsContext.saveGraphicsState()
            let tr = NSAffineTransform(); tr.translateX(by: ox, yBy: oy); tr.concat()
            Sprite.draw(pose, at: NSPoint(x: 10, y: 34), scale: scale)
            for p in parts { p.draw(scale: scale) }
            NSGraphicsContext.restoreGraphicsState()
            let str = NSAttributedString(string: label, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor(white: 0.7, alpha: 1)])
            str.draw(at: NSPoint(x: ox + 58 - str.size().width / 2, y: oy + 8))
        }
    }
}
