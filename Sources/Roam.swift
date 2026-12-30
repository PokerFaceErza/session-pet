// Getting around. He lives where he was put down (his home) and goes for a trip now
// and then: along the bottom of the screen, up the side of open windows and along
// their top edge, or with his grappling hook to the top of the screen, where he
// walks upside down under the menu bar. After a few stops the hook takes him home.
//
// Window positions come from the public window list. That needs no permission;
// window titles and contents are never read.

import AppKit

final class Roamer {
    private enum Ground: Equatable { case home, floor, ceiling, window(CGWindowID) }
    private enum State {
        case rest(Ground)
        case walk(to: CGFloat, on: Ground, then: (() -> Void)?)
        case climb(CGWindowID, landing: CGFloat, lastFrame: NSRect)
        case grapple(to: Ground, Grapple)
        case fall
    }
    private struct Win { let id: CGWindowID; let frame: NSRect }

    private unowned let window: NSPanel
    private unowned let pet: PetView
    /// False while someone needs him to hold still: cards, a hover, a speech bubble…
    var calm: () -> Bool = { true }
    /// The window origin of his home spot.
    var home: () -> NSPoint = { .zero }
    var onMove: () -> Void = {}

    private var state = State.rest(.home)
    private var stops = 0                 // how many more stops before heading home
    private var vy: CGFloat = 0
    private var ticks = 0
    private var nextTrip = Date().addingTimeInterval(12)
    private var perchFrame: NSRect?
    private let rope = RopeView()
    private var wins: [Win] = []
    /// Tests don't want to wait half a minute between walks.
    private static let eager = ProcessInfo.processInfo.environment["SESSIONPET_EAGER"] != nil

    init(window: NSPanel, pet: PetView) {
        self.window = window
        self.pet = pet
    }

    // MARK: geometry

    /// The point between his feet, in screen coordinates.
    private var feet: NSPoint {
        get { NSPoint(x: window.frame.minX + window.frame.width / 2, y: window.frame.minY + PetView.footInset) }
        set { window.setFrameOrigin(NSPoint(x: newValue.x - window.frame.width / 2, y: newValue.y - PetView.footInset)) }
    }
    private var half: CGFloat { pet.spriteSize.width / 2 }
    private var tall: CGFloat { pet.spriteSize.height + 8 }
    private var homeFeet: NSPoint {
        let o = home()
        return NSPoint(x: o.x + window.frame.width / 2, y: o.y + PetView.footInset)
    }
    /// Hanging from the menu bar: his feet touch it, the rest of him is below.
    private var ceiling: CGFloat { area.maxY - pet.spriteRect.height }

    private var area: NSRect {
        let p = feet
        let s = NSScreen.screens.first { $0.frame.insetBy(dx: -2, dy: -2).contains(p) }
            ?? NSScreen.screens.min { abs($0.frame.midX - p.x) < abs($1.frame.midX - p.x) }
        return (s ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    }

    /// Ordinary windows on screen, front to back.
    private func scan() -> [Win] {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let top = NSScreen.screens.first?.frame.height ?? 0      // window list counts from the top-left
        let me = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  w[kCGWindowOwnerPID as String] as? Int32 != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict), r.width > 60, r.height > 60 else { return nil }
            return Win(id: id, frame: NSRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height))
        }
    }

    /// Is `id` the window you actually see just below its top edge at x?
    private func visibleTop(_ id: CGWindowID, at x: CGFloat) -> Bool {
        guard let w = wins.first(where: { $0.id == id }) else { return false }
        let p = NSPoint(x: x, y: w.frame.maxY - 3)
        return wins.first { $0.frame.contains(p) }?.id == id
    }

    private func hasHeadroom(_ f: NSRect) -> Bool { f.maxY + tall <= area.maxY }

    // MARK: control

    /// Let go: come down to whatever is underneath.
    private func drop() {
        rope.hide()
        pet.upsideDown = false
        wins = scan()
        vy = 0
        state = .fall
        pet.roam = .fall
    }

    /// Back at his spot right away: put down by hand, resized, or roaming switched off.
    func settle() {
        window.setFrameOrigin(home())
        rest(.home)
        onMove()
    }

    /// Menu → "Biraz gezin".
    func stroll() {
        guard case .rest(let g) = state else { return }
        if g == .home { leave() } else { wander(on: g) }
    }

    /// Menu → "Süper kahraman inişi": jump from wherever he is. On the ground already → false.
    func jumpNow() -> Bool {
        guard case .rest(let g) = state else { return true }
        if g == .floor { return false }
        stops = 1
        pet.away = true
        drop()
        return true
    }

    /// Menu → "Kanca at": up to the top right now, or home when he already hangs there.
    func hookNow() {
        guard case .rest(let g) = state else { return }
        if g == .ceiling { goHome() } else { stops = 1; goUp() }
    }

    func goHome() {
        stops = 0
        if case .rest(.home) = state { return }
        if case .grapple(.home, _) = state { return }
        shoot(to: .home, at: homeFeet)
    }

    /// The hook goes to the top of the screen above the goal; the rope does the rest.
    private func shoot(to g: Ground, at goal: NSPoint) {
        let s = NSScreen.screens.first { $0.frame.contains(goal) }
        let top = (s?.visibleFrame ?? area).maxY
        let floor = min(feet.y, goal.y, area.minY)
        let swing = g == .home ? min(90, abs(goal.x - feet.x) * 0.25, max(0, min(feet.y, goal.y) - floor)) : 0
        pet.away = true
        state = .grapple(to: g, Grapple(start: feet, goal: goal, anchor: NSPoint(x: goal.x, y: top), dip: swing))
    }

    private func rest(_ g: Ground) {
        rope.hide()
        state = .rest(g)
        pet.roam = nil
        pet.upsideDown = g == .ceiling
        pet.away = g != .home
        vy = 0
        nextTrip = Date().addingTimeInterval(Roamer.eager ? 1 : g == .home ? .random(in: 25...60) : .random(in: 3...8))
        if case .window(let id) = g { perchFrame = wins.first { $0.id == id }?.frame } else { perchFrame = nil }
    }

    // MARK: every frame

    func tick(dt: CGFloat) {
        guard !pet.dragging else { rope.hide(); return }
        ticks += 1
        let look = ticks % 4 == 0
        // a session started working: he acts that out at home
        let wanted = pet.work != nil
        switch state {
        case .rest(let g):
            if look { keepFooting(g) }
            guard case .rest = state else { return }
            if g != .home && wanted && calm() { goHome(); return }
            guard Date() > nextTrip else { return }
            if calm() && pet.idle {
                if g == .home { leave() } else if stops > 0 { wander(on: g) } else { goHome() }
            } else {
                nextTrip = Date().addingTimeInterval(3)
            }

        case .walk(let x, let g, let then):
            if look { keepFooting(g) }
            guard case .walk = state else { return }
            if !calm() { rest(g); return }
            if wanted { goHome(); return }
            let d = x - feet.x
            let step = dt * 13 * pet.scale
            pet.roam = .walk(d > 0 ? 1 : -1)
            if abs(d) <= step {
                feet = NSPoint(x: x, y: feet.y)
                if let then { then() } else { rest(g) }
            } else {
                feet = NSPoint(x: feet.x + (d > 0 ? step : -step), y: feet.y)
            }
            onMove()

        case .grapple(let to, var g):
            g.clock += Double(dt)
            state = .grapple(to: to, g)
            pet.upsideDown = false
            feet = g.feet
            switch g.stage {
            case .aim:
                pet.roam = .aim(g.anchor.x > feet.x + 30 ? 1 : g.anchor.x < feet.x - 30 ? -1 : 0)
            case .done:
                rest(to)
                if to == .home { pet.arrive() }
            case .shoot, .latch, .pull:
                pet.roam = g.stage == .pull ? .zip : .aim(0)
                let from = pet.muzzle.offset(window.frame.origin)
                let tip = NSPoint(x: from.x + (g.anchor.x - from.x) * g.reach, y: from.y + (g.anchor.y - from.y) * g.reach)
                // one panel big enough for the whole flight
                let pts = [g.start, g.goal, g.anchor]
                let lo = NSPoint(x: pts.map { $0.x }.min()!, y: pts.map { $0.y }.min()! - g.dip)
                let hi = NSPoint(x: pts.map { $0.x }.max()!, y: pts.map { $0.y }.max()!)
                let area = NSRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y).insetBy(dx: -60, dy: -40).integral
                rope.show(from: from, to: tip, slack: g.stage == .shoot ? 9 * (1 - g.reach) + 3 : 0,
                          spark: g.stage == .latch, unit: max(1.5, pet.scale * 0.8), area: area, behind: window)
            }
            onMove()

        case .climb(let id, let landing, let lastFrame):
            if look {
                wins = scan()
                guard let f = wins.first(where: { $0.id == id })?.frame, f == lastFrame, hasHeadroom(f) else { drop(); return }
            }
            pet.roam = .climb
            let y = feet.y + dt * 22 * pet.scale
            if y >= lastFrame.maxY {
                feet = NSPoint(x: feet.x, y: lastFrame.maxY)
                perchFrame = lastFrame
                state = .walk(to: landing, on: .window(id), then: nil)
            } else {
                feet = NSPoint(x: feet.x, y: y)
            }
            onMove()

        case .fall:
            if look { wins = scan() }
            fall(dt)
        }
    }

    private func fall(_ dt: CGFloat) {
        pet.roam = .fall
        vy = min(vy + 1500 * dt, 1100)
        let from = feet, to = from.y - vy * dt
        let floor = area.minY
        // the highest visible window edge between here and there
        let ledge = wins.filter {
            $0.frame.maxY <= from.y + 1 && $0.frame.maxY >= to && $0.frame.maxY > floor + 20
                && from.x > $0.frame.minX + 8 && from.x < $0.frame.maxX - 8
                && hasHeadroom($0.frame) && visibleTop($0.id, at: from.x)
        }.max { $0.frame.maxY < $1.frame.maxY }
        if let ledge {
            land(at: ledge.frame.maxY, on: .window(ledge.id))
        } else if to <= floor {
            land(at: floor, on: .floor)
        } else {
            feet = NSPoint(x: from.x, y: to)
            onMove()
        }
    }

    private func land(at y: CGFloat, on g: Ground) {
        let a = area
        feet = NSPoint(x: min(max(feet.x, a.minX + half), a.maxX - half), y: y)
        let hard = vy > 250
        rest(g)
        if hard { pet.land() }
        onMove()
    }

    /// Ride along when the window under him moves; fall when it goes away.
    private func keepFooting(_ g: Ground) {
        switch g {
        case .home:
            break
        case .ceiling:
            if abs(feet.y - ceiling) > 0.5 { feet = NSPoint(x: feet.x, y: ceiling); onMove() }
        case .floor:
            let floor = area.minY
            if feet.y > floor + 3 { drop() }
            else if feet.y < floor - 0.5 { feet = NSPoint(x: feet.x, y: floor); onMove() }
        case .window(let id):
            wins = scan()
            guard let f = wins.first(where: { $0.id == id })?.frame, hasHeadroom(f) else { drop(); return }
            if let old = perchFrame, old != f {
                let dx = f.minX - old.minX
                // the whole desktop sliding sideways (switching Spaces) must not carry him off screen
                let a = area, nx = feet.x + dx
                guard nx > a.minX + half * 0.5, nx < a.maxX - half * 0.5 else { drop(); return }
                feet = NSPoint(x: feet.x + dx, y: f.maxY)
                if case .walk(let x, let g, let then) = state { state = .walk(to: x + dx, on: g, then: then) }
                onMove()
            }
            perchFrame = f
            if feet.x < f.minX || feet.x > f.maxX || !visibleTop(id, at: min(max(feet.x, f.minX + 2), f.maxX - 2)) { drop() }
        }
    }

    // MARK: trips

    /// Off he goes: up on the hook, or a jump down.
    private func leave() {
        stops = .random(in: 2...4)
        pet.away = true
        if Bool.random() { goUp() } else { drop() }
    }

    private func goUp() {
        let a = area
        let x = feet.x + .random(in: -260...260)
        shoot(to: .ceiling, at: NSPoint(x: min(max(x, a.minX + half + 6), a.maxX - half - 6), y: ceiling))
    }

    private func wander(on g: Ground) {
        stops -= 1
        wins = scan()
        let a = area
        switch g {
        case .home:
            leave()
        case .ceiling:
            if Double.random(in: 0...1) < 0.3 {
                drop()                                    // lets go
            } else {
                state = .walk(to: strollTarget(a.minX + half + 6, a.maxX - half - 6), on: .ceiling, then: nil)
            }
        case .floor:
            let dice = Double.random(in: 0...1)
            if dice < 0.3 {
                goUp()
            } else if dice < 0.7, let c = climbable().randomElement() {
                state = .walk(to: c.side, on: .floor) { [weak self] in
                    self?.state = .climb(c.id, landing: c.landing, lastFrame: c.frame)
                }
            } else {
                state = .walk(to: strollTarget(a.minX + half + 6, a.maxX - half - 6), on: .floor, then: nil)
            }
        case .window(let id):
            guard let f = wins.first(where: { $0.id == id })?.frame else { drop(); return }
            let lo = max(f.minX + half * 0.6, a.minX + half), hi = min(f.maxX - half * 0.6, a.maxX - half)
            // step off the nearer edge that has free space beside it
            let edges = [f.minX - half - 6, f.maxX + half + 6].filter { $0 > a.minX + half && $0 < a.maxX - half }
            if Double.random(in: 0...1) < 0.45, let off = edges.min(by: { abs($0 - feet.x) < abs($1 - feet.x) }) {
                let edge = off < f.midX ? f.minX + 2 : f.maxX - 2
                state = .walk(to: edge, on: g) { [weak self] in
                    guard let self else { return }
                    self.feet = NSPoint(x: off, y: self.feet.y)
                    self.drop()
                }
            } else if lo < hi {
                state = .walk(to: strollTarget(lo, hi), on: g, then: nil)
            } else {
                nextTrip = Date().addingTimeInterval(20)
            }
        }
    }

    private func strollTarget(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        guard lo < hi else { return feet.x }
        let reach = CGFloat.random(in: 80...320) * (Bool.random() ? 1 : -1)
        var x = feet.x + reach
        if x < lo || x > hi { x = feet.x - reach }
        return min(max(x, lo), hi)
    }

    private func climbable() -> [(id: CGWindowID, frame: NSRect, side: CGFloat, landing: CGFloat)] {
        let a = area
        return wins.prefix(12).compactMap { w in
            let f = w.frame
            guard f.width >= 220, f.maxY > a.minY + 90, hasHeadroom(f), f.intersects(a) else { return nil }
            // a side he can reach from the floor, and a visible spot to step onto up there
            let sides: [(CGFloat, CGFloat)] = [(f.minX, f.minX + half + 16), (f.maxX, f.maxX - half - 16)]
            let ok = sides.filter { s in
                s.0 > a.minX + half && s.0 < a.maxX - half && visibleTop(w.id, at: s.1)
            }
            guard let s = ok.min(by: { abs($0.0 - feet.x) < abs($1.0 - feet.x) }) else { return nil }
            let further = s.1 + (s.0 == f.minX ? 1 : -1) * .random(in: 0...max(1, min(260, f.width - 2 * half - 40)))
            return (w.id, f, s.0, visibleTop(w.id, at: further) ? further : s.1)
        }
    }
}

private extension NSPoint {
    func offset(_ o: NSPoint) -> NSPoint { NSPoint(x: x + o.x, y: y + o.y) }
}
