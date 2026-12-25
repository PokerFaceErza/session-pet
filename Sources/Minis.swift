// One little helper per running session. They only show up when two or more
// sessions work at the same time, line up next to the big one, and each wears
// the colours its project has in claude-statusline.

import AppKit

/// Two colours a sprite's body fades between, left to right.
struct Ramp: Equatable {
    let a: UInt32, b: UInt32

    func color(_ t: CGFloat) -> NSColor {
        func ch(_ v: UInt32, _ shift: UInt32) -> CGFloat { CGFloat((v >> shift) & 0xFF) / 255 }
        func mix(_ s: UInt32) -> CGFloat { ch(a, s) + (ch(b, s) - ch(a, s)) * t }
        return NSColor(srgbRed: mix(16), green: mix(8), blue: mix(0), alpha: 1)
    }

    // same table and same hash as claude-statusline, so the colours match
    static let all = [Ramp(a: 0x39ff88, b: 0x22e0ff), Ramp(a: 0xff6a2b, b: 0xffc21e),
                      Ramp(a: 0xb26bff, b: 0xff3d94), Ramp(a: 0x22e0ff, b: 0x39ff88),
                      Ramp(a: 0xff3d94, b: 0xb26bff), Ramp(a: 0xffc21e, b: 0xff6a2b),
                      Ramp(a: 0x5aa9ff, b: 0xb26bff), Ramp(a: 0xb8ff29, b: 0x39ff88)]

    static func forProject(_ cwd: String) -> Ramp {
        var h = 0
        for u in (cwd as NSString).lastPathComponent.unicodeScalars {
            // macOS's bash 3.2 reads a non-ASCII letter as its first byte, sign-extended
            let first = Int(String(u).utf8.first!)
            h = (h * 31 + ((first < 128 ? first : first - 256) & 65535)) % 9973
        }
        return all[h % all.count]
    }
}

final class MiniRow: NSView {
    private struct Mini {
        var session: LiveSession
        var ramp: Ramp
        var born = Date()
        var leaving: Date?
        var dizzyUntil = Date.distantPast
        var seed = Double.random(in: 0...3)
    }

    private var minis: [Mini] = []
    private(set) var panel: NSPanel!
    private var scale: CGFloat = 1.5
    var hover: Int?
    private var goal = NSPoint.zero
    private var onRight = false               // does the row grow to the right of the big one?
    var lang = "tr"
    var onOpen: ((LiveSession) -> Void)?

    static let most = 5
    private var cell: CGFloat { CGFloat(Sprite.cols) * scale + 14 }
    private var tall: CGFloat { CGFloat(Sprite.rows) * scale }
    var isEmpty: Bool { minis.isEmpty }
    /// How much room the row takes above the ground (cards start higher then).
    var height: CGFloat { minis.isEmpty ? 0 : tall + 12 }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 460, height: 90))
        panel = makePanel(frame, shadow: false)
        panel.ignoresMouseEvents = true
        panel.contentView = self
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(_ live: [LiveSession], petScale: CGFloat) {
        scale = max(1, petScale / 2)
        let show = Prefs.minis && live.count >= 2 ? Array(live.prefix(MiniRow.most)) : []
        let now = Date()
        for s in show {
            if let i = minis.firstIndex(where: { $0.session.id == s.id }) {
                if s.errors > minis[i].session.errors { minis[i].dizzyUntil = now.addingTimeInterval(2.2) }
                minis[i].session = s
                minis[i].leaving = nil
            } else {
                minis.append(Mini(session: s, ramp: .forProject(s.cwd)))
            }
        }
        for i in minis.indices where minis[i].leaving == nil && !show.contains(where: { $0.id == minis[i].session.id }) {
            minis[i].leaving = now            // a little happy dance, then off he goes
        }
    }

    func hide() { minis = []; panel.orderOut(nil) }

    // MARK: placement

    private func rect(_ i: Int) -> NSRect {
        let x = onRight ? CGFloat(i) * cell : bounds.width - CGFloat(i + 1) * cell
        return NSRect(x: x + 7, y: 4, width: cell - 14, height: tall)
    }

    func tick(pet: NSRect) {
        let now = Date()
        minis.removeAll { $0.leaving.map { now.timeIntervalSince($0) > 2.4 } ?? false }
        guard !minis.isEmpty else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let vf = (NSScreen.screens.first { $0.frame.intersects(pet) } ?? NSScreen.main)?.visibleFrame ?? pet
        let side = pet.midX <= vf.midX        // same side as the cards, where there is room
        let arriving = !panel.isVisible || side != onRight
        onRight = side
        goal = NSPoint(x: onRight ? pet.maxX + 2 : pet.minX - 2 - frame.width, y: pet.minY - 4)
        if arriving {
            panel.setFrameOrigin(goal)
            panel.orderFrontRegardless()
        } else {
            // trot after him like ducklings
            let o = panel.frame.origin
            let n = NSPoint(x: o.x + (goal.x - o.x) * 0.16, y: o.y + (goal.y - o.y) * 0.35)
            if abs(n.x - o.x) + abs(n.y - o.y) > 0.2 { panel.setFrameOrigin(n) }
        }
        let local = convert(panel.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        hover = minis.indices.first { rect($0).insetBy(dx: -5, dy: -3).contains(local) }
        let pass = hover == nil
        if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        if let h = hover, minis.indices.contains(h) { onOpen?(minis[h].session) }
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let now = Date()
        let trotting = abs(goal.x - panel.frame.minX) > 3
        for (i, m) in minis.enumerated() {
            let t = now.timeIntervalSince(m.born) + m.seed
            var p: Pose
            var lift: CGFloat = 0
            var alpha: CGFloat = min(1, CGFloat(now.timeIntervalSince(m.born) / 0.4))
            if let gone = m.leaving {
                let g = now.timeIntervalSince(gone)
                p = Pose()
                p.eyes = .happy; p.blush = true
                p.arms = Int(g * 7) % 2 == 0 ? .up : .down
                lift = CGFloat(abs(sin(g * 8))) * 5
                alpha = min(1, CGFloat((2.4 - g) / 0.6))
            } else if now < m.dizzyUntil {
                p = Pose.dizzy(t)
            } else {
                p = Pose.working(m.session.work, t)
            }
            if trotting { p.step = Int(t * 9) % 2 + 1 }
            let r = rect(i)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(max(0, alpha))
            NSColor(white: 0, alpha: 0.2).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.midX - r.width * 0.36, y: r.minY - 3, width: r.width * 0.72, height: 3.5)).fill()
            Sprite.draw(p, at: NSPoint(x: r.minX, y: r.minY + lift), scale: scale, ramp: m.ramp)
            NSGraphicsContext.restoreGraphicsState()
        }
        if let h = hover, minis.indices.contains(h) { drawLabel(minis[h], over: rect(h)) }
    }

    private func drawLabel(_ m: Mini, over r: NSRect) {
        let theme = Theme.current
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let s = NSMutableAttributedString(string: m.session.name, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: theme.accent, .paragraphStyle: style])
        s.append(NSAttributedString(string: "  " + m.session.work.label(lang), attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: theme.fg, .paragraphStyle: style]))
        let w = min(ceil(s.size().width) + 18, bounds.width)
        let x = min(max(r.midX - w / 2, 0), bounds.width - w)
        let box = NSRect(x: x, y: r.maxY + 3, width: w, height: 21)
        theme.bg.setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        s.draw(with: NSRect(x: box.minX + 9, y: box.minY + 3, width: w - 16, height: 15),
               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
