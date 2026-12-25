// Getting around: he walks along the bottom of the screen, climbs up the side of
// open windows, sits on their top edge, and falls (softly) when a window goes away.
//
// Window positions come from the public window list. That needs no permission;
// window titles and contents are never read.

import AppKit

final class Roamer {
    private enum Ground: Equatable { case floor, window(CGWindowID) }
    private enum State {
        case rest(Ground)
        case walk(to: CGFloat, on: Ground, then: (() -> Void)?)
        case climb(CGWindowID, landing: CGFloat, lastFrame: NSRect)
        case fall
    }
    private struct Win { let id: CGWindowID; let frame: NSRect }

    private unowned let window: NSPanel
    private unowned let pet: PetView
    /// False while there are cards, a hover, work to act out… he stays put then.
    var mayWander: () -> Bool = { true }
    var onMove: () -> Void = {}
    var onRest: () -> Void = {}

    private var state = State.fall
    private var vy: CGFloat = 0
    private var ticks = 0
    private var nextTrip = Date().addingTimeInterval(12)
    private var perchFrame: NSRect?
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

    /// Dropped by hand, or just switched on: come down to whatever is underneath.
    func drop() {
        if pet.sleeping { pet.wake() }
        wins = scan()
        vy = 0
        state = .fall
        pet.roam = .fall
    }

    func hold() { pet.roam = nil; state = .rest(.floor); perchFrame = nil }

    /// Menu → "Biraz gezin".
    func stroll() {
        if case .rest(let g) = state { wins = scan(); wander(on: g, climbOK: true) }
    }

    private func rest(_ g: Ground) {
        state = .rest(g)
        pet.roam = nil
        vy = 0
        nextTrip = Date().addingTimeInterval(Roamer.eager ? 1 : .random(in: 14...40))
        if case .window(let id) = g { perchFrame = wins.first { $0.id == id }?.frame } else { perchFrame = nil }
        onRest()
    }

    // MARK: every frame

    func tick(dt: CGFloat) {
        guard !pet.dragging else { return }
        ticks += 1
        let look = ticks % 4 == 0
        switch state {
        case .rest(let g):
            if look { keepFooting(g) }
            if case .rest = state, Date() > nextTrip {
                if mayWander() { wins = scan(); wander(on: g, climbOK: true) }
                else { nextTrip = Date().addingTimeInterval(4) }
            }

        case .walk(let x, let g, let then):
            if look { keepFooting(g) }
            guard case .walk = state else { return }
            if !mayWander() { rest(g); return }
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

    private func wander(on g: Ground, climbOK: Bool) {
        let a = area
        switch g {
        case .floor:
            if climbOK, Double.random(in: 0...1) < 0.6, let c = climbable().randomElement() {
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
