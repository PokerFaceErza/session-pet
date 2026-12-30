// The grappling hook: aim, shoot, latch, and get reeled in. The rope is longer than
// his own window, so it is drawn in a click-through panel right behind him.

import AppKit

/// One shot of the hook, from aiming to arriving.
struct Grapple {
    enum Stage { case aim, shoot, latch, pull, done }

    let start: NSPoint, goal: NSPoint        // where his feet are and will be
    let anchor: NSPoint                      // what the hook bites into
    let dip: CGFloat                         // how far he swings below the straight line
    var clock = 0.0

    private static let aimTime = 0.4, latchTime = 0.14
    private var shootTime: Double { max(0.16, Double(hypot(anchor.x - start.x, anchor.y - start.y)) / 2400) }
    private var pullTime: Double { min(1.5, max(0.5, Double(hypot(goal.x - start.x, goal.y - start.y)) / 620)) }

    var stage: Stage {
        if clock < Grapple.aimTime { return .aim }
        if clock < Grapple.aimTime + shootTime { return .shoot }
        if clock < Grapple.aimTime + shootTime + Grapple.latchTime { return .latch }
        return clock < Grapple.aimTime + shootTime + Grapple.latchTime + pullTime ? .pull : .done
    }

    /// 0…1 while the hook flies out.
    var reach: CGFloat { CGFloat(min(1, max(0, (clock - Grapple.aimTime) / shootTime))) }

    /// His feet right now: still until the hook holds, then pulled along with a swing.
    var feet: NSPoint {
        if stage == .done { return goal }
        let raw = (clock - Grapple.aimTime - shootTime - Grapple.latchTime) / pullTime
        guard raw > 0 else { return start }
        let t = CGFloat(raw * raw * (3 - 2 * raw))                // quick in the middle, soft at both ends
        return NSPoint(x: start.x + (goal.x - start.x) * t,
                       y: start.y + (goal.y - start.y) * t - dip * 4 * t * (1 - t))
    }
}

final class RopeView: NSView {
    private var hand = NSPoint.zero, tip = NSPoint.zero
    private var slack: CGFloat = 0, spark = false
    private var unit: CGFloat = 3
    private(set) lazy var panel: NSPanel = {
        let p = makePanel(NSRect(x: 0, y: 0, width: 10, height: 10), shadow: false)
        p.ignoresMouseEvents = true
        p.contentView = self
        return p
    }()

    /// Everything in screen coordinates. `area` must hold the whole move, so the panel stays put.
    func show(from a: NSPoint, to b: NSPoint, slack: CGFloat, spark: Bool, unit: CGFloat, area: NSRect, behind pet: NSWindow) {
        if panel.frame != area { panel.setFrame(area, display: false) }
        if !panel.isVisible { panel.order(.below, relativeTo: pet.windowNumber) }
        hand = NSPoint(x: a.x - area.minX, y: a.y - area.minY)
        tip = NSPoint(x: b.x - area.minX, y: b.y - area.minY)
        self.slack = slack; self.spark = spark; self.unit = unit
        needsDisplay = true
    }

    func hide() { if panel.isVisible { panel.orderOut(nil) } }

    override func draw(_ dirtyRect: NSRect) {
        RopeView.paint(from: hand, to: tip, slack: slack, spark: spark, unit: unit)
    }

    static func paint(from a: NSPoint, to b: NSPoint, slack: CGFloat, spark: Bool, unit u: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y, len = max(1, hypot(dx, dy))
        // the rope: small squares, wavy while the hook is still flying
        let n = max(1, Int(len / (u * 1.1)))
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            let wave = sin(t * 14) * slack * t * (1 - t) * 4
            let x = a.x + dx * t - dy / len * wave, y = a.y + dy * t + dx / len * wave
            NSColor(white: i % 4 == 0 ? 0.30 : 0.55, alpha: 1).setFill()
            NSRect(x: x - u * 0.35, y: y - u * 0.35, width: u * 0.8, height: u * 0.8).fill()
        }
        // the hook: a shaft and three claws, pointing the way it flies
        NSGraphicsContext.saveGraphicsState()
        let turn = NSAffineTransform()
        turn.translateX(by: b.x, yBy: b.y)
        turn.rotate(byRadians: atan2(dy, dx) - .pi / 2)
        turn.concat()
        for (x, y, w, h, c) in [(-1, -5, 2, 5, 0.45), (-4, -3, 1, 3, 0.70), (3, -3, 1, 3, 0.70), (-3, -5, 2, 2, 0.70),
                                (1, -5, 2, 2, 0.70), (-0.5, -1, 1, 1.5, 0.85)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
            NSColor(white: c, alpha: 1).setFill()
            NSRect(x: x * u, y: y * u, width: w * u, height: h * u).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if spark {
            NSColor(srgbRed: 1.0, green: 0.88, blue: 0.40, alpha: 1).setFill()
            for (x, y) in [(-6, -2), (6, -2), (-5, -6), (5, -6), (-8, -4), (8, -4)] as [(CGFloat, CGFloat)] {
                NSRect(x: b.x + x * u, y: b.y + y * u, width: u, height: u).fill()
            }
        }
    }
}
