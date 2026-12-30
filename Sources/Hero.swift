// His hero suit: worn for the grappling hook, for falling, and for a proper
// three-point landing. An original design: navy suit, gold star, teal cape with a gold hem.

import AppKit

struct HeroLook: Equatable {
    enum Cape { case calm, trailing, billowing, spread }     // standing · pulled up · falling · just landed
    enum Stance { case standing, proud, crouched, rising, diving }

    var cape = Cape.calm
    var stance = Stance.standing
    var t = 0.0                  // drives the cloth
    var glare = false            // eyes narrowed

    /// The landing, second by second: slam down, look up, rise, hands on hips.
    static func landing(_ t: Double) -> HeroLook {
        switch t {
        case ..<0.95: return HeroLook(cape: .spread, stance: .crouched, t: t, glare: t < 0.5)
        case ..<1.10: return HeroLook(cape: .calm, stance: .rising, t: t)
        default:      return HeroLook(cape: .calm, stance: .proud, t: t)
        }
    }
    static let landingTime = 2.3
}

extension Sprite {
    static func drawHero(_ pose: Pose, _ hero: HeroLook, at origin: NSPoint, scale s: CGFloat) {
        let suit = rgb(0.17, 0.21, 0.45), lit = rgb(0.25, 0.31, 0.60), shade = rgb(0.11, 0.13, 0.31)
        let glove = rgb(0.13, 0.68, 0.66), gloveDark = rgb(0.07, 0.48, 0.50)
        let gold = rgb(1.0, 0.80, 0.27), goldDark = rgb(0.84, 0.58, 0.14)
        let cloth = rgb(0.10, 0.60, 0.60), fold = rgb(0.06, 0.44, 0.47), hem = goldDark

        // crouching lowers everything; the ground is then at row 16 (or 18) instead of 20
        let low = hero.stance == .crouched ? 4 : hero.stance == .rising ? 2 : 0
        func px(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: NSColor) {
            guard w > 0, h > 0 else { return }
            c.setFill()
            NSRect(x: origin.x + CGFloat(x) * s, y: origin.y + CGFloat(rows - y - h - low) * s,
                   width: CGFloat(w) * s, height: CGFloat(h) * s).fill()
        }
        let ground = rows - low

        // ---- cape, column by column so it can ripple ----
        func wave(_ x: Int, _ speed: Double, _ amp: Double) -> Int {
            Int((sin(Double(x) * 0.5 + hero.t * speed) * amp).rounded())
        }
        for x in -9..<33 {
            let c = (x + 10) % 5 == 0 ? fold : cloth
            let side = max(0, max(3 - x, x - 20))            // how far outside the shoulders
            switch hero.cape {
            case .calm where side <= 3:
                let bottom = min(ground, 18 + wave(x, 3, 1.0) + (side > 1 ? 1 : 0)), top = 8 + side * 2
                px(x, top, 1, bottom - top, c); px(x, bottom - 1, 1, 1, hem)
            case .trailing where side <= 3:
                let bottom = 24 + wave(x, 13, 1.8) - side, top = 8 + side * 3
                px(x, top, 1, bottom - top, c); px(x, bottom - 1, 1, 1, hem)
            case .billowing where side <= 4:                 // the air pushes it up over his head
                let top = -3 + wave(x, 12, 1.8) + side, bottom = 12 - side
                px(x, top, 1, bottom - top, c); px(x, top, 1, 1, hem)
            case .spread where side <= 11:                   // fans out over the ground, then settles
                let settle = min(1, max(0, (hero.t - 0.3) / 0.6))
                let reach = 11 - Int(settle * 5)
                guard side <= reach else { continue }
                let top = 6 + side + wave(x, 9, 0.6 * (1 - settle))
                px(x, top, 1, ground - top, c); px(x, ground - 1, 1, 1, hem)
            default: break
            }
        }

        // ---- legs ----
        func boot(_ x: Int, _ y: Int, _ h: Int) {
            px(x, y, 2, h, suit); px(x, y + h - 2, 2, 2, glove); px(x, y + h - 2, 2, 1, gold)
        }
        switch hero.stance {
        case .standing, .proud, .rising:
            for (i, x) in [4, 8, 14, 18].enumerated() {
                let lifted = (pose.step == 1 && i % 2 == 0) || (pose.step == 2 && i % 2 == 1)
                boot(x, 16, (lifted ? 3 : 4) - (low > 0 ? 2 : 0))
            }
        case .diving:                                        // tucked, one after the other
            boot(5, 16, 3); boot(9, 16, 2); boot(13, 16, 3); boot(17, 16, 2)
        case .crouched:                                      // one foot planted, one knee down
            px(0, 12, 5, 2, suit); px(0, 14, 5, 2, glove); px(0, 14, 5, 1, gold)
        }

        // ---- body: skin above, suit below ----
        px(4, 4, 16, 6, body)
        px(4, 10, 16, 6, suit)
        px(4, 10, 1, 6, lit); px(18, 10, 2, 6, shade)
        px(4, 14, 16, 1, goldDark); px(10, 14, 4, 1, gold)              // belt
        px(4, 9, 16, 1, gloveDark); px(4, 9, 2, 1, gold); px(18, 9, 2, 1, gold)   // collar and clasps
        px(11, 10, 2, 1, gold); px(9, 11, 6, 1, gold); px(10, 12, 4, 1, gold)  // star
        px(10, 13, 1, 1, gold); px(13, 13, 1, 1, gold)

        // ---- arms ----
        func side(_ left: Bool, _ y: Int) {
            px(left ? 0 : 20, y, 4, 4, suit); px(left ? 0 : 22, y, 2, 4, glove); px(left ? 2 : 21, y, 1, 4, gold)
        }
        func raised(_ left: Bool, _ y: Int = 1) {
            let x = left ? 1 : 20
            px(x, y, 3, 8, suit); px(x, y, 3, 3, glove); px(x, y + 3, 3, 1, gold)
        }
        switch hero.stance {
        case .crouched:
            // fist into the ground
            px(20, 7, 3, 6, suit); px(20, 11, 3, 1, gold)
            px(19, 12, 5, 4, glove); px(19, 15, 5, 1, gloveDark)
            // the other arm thrown back
            px(1, 6, 3, 3, suit); px(-1, 4, 3, 3, suit); px(-2, 3, 3, 1, gold); px(-3, 0, 4, 3, glove)
        case .proud:                                         // hands on hips
            for l in [true, false] {
                px(l ? 1 : 20, 9, 3, 2, suit); px(l ? 0 : 22, 10, 2, 3, suit)
                px(l ? 1 : 21, 13, 2, 1, gold); px(l ? 2 : 20, 13, 2, 2, glove)
            }
        case .diving:
            raised(false, -1); side(true, 7)                 // one fist first… upwards, he falls feet down
        case .standing, .rising:
            switch pose.arms {
            case .waveUp: side(true, 8); raised(false)
            case .up: raised(true); raised(false)
            case .leftUp: raised(true); side(false, 8)
            default: side(true, 8); side(false, 8)
            }
        }

        // ---- mask ----
        px(4, 5, 16, 3, suit); px(4, 5, 16, 1, lit)
        let flick = wave(3, 9, 1)                            // the knot's two ends
        px(20, 5, 2, 1, glove); px(22, 5 + flick, 2, 1, glove); px(20, 6, 1, 1, gloveDark); px(21, 7 - flick, 2, 1, gloveDark)
        let lx = Int(pose.look.x), ly = pose.look.y < 0 ? -1 : 0, white = gray(1)
        if hero.glare {                                      // two slits
            px(6, 7, 3, 1, white); px(15, 7, 3, 1, white)
        } else if pose.eyes == .blink || pose.eyes == .happy {
            px(6, 7, 2, 1, white); px(16, 7, 2, 1, white)
        } else {                                             // sharp, slanting towards the nose
            px(6 + lx, 6 + ly, 2, 1, white); px(6 + lx, 7 + ly, 3, 1, white)
            px(16 + lx, 6 + ly, 2, 1, white); px(15 + lx, 7 + ly, 3, 1, white)
        }
    }
}
