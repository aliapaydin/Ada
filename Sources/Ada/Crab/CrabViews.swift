import AppKit
import SwiftUI

// MARK: - Çizim (tamamen vektör, Canvas)

struct CrabPainter {
    let mood: CrabMood
    let accessories: Set<CrabAccessory>
    let t: Double
    let look: CGPoint
    let seated: Bool
    let walking: Bool
    let legSpeed: Double
    let facingLeft: Bool

    private let shellTop = Color(red: 1.0, green: 0.45, blue: 0.30)
    private let shellBottom = Color(red: 0.86, green: 0.22, blue: 0.17)
    private let limb = Color(red: 0.80, green: 0.22, blue: 0.16)
    private let dark = Color(red: 0.30, green: 0.05, blue: 0.08)

    init(mood: CrabMood, accessories: Set<CrabAccessory>, t: Double, look: CGPoint,
         seated: Bool, walking: Bool, legSpeed: Double, facingLeft: Bool) {
        self.mood = mood
        self.accessories = accessories
        self.t = t
        self.look = look
        self.seated = seated
        self.walking = walking
        self.legSpeed = legSpeed
        self.facingLeft = facingLeft
    }

    /// Kahve/çay yudumlarken
    private var sipping: Bool {
        (mood == .coffee || mood == .tea) && sin(t * 0.9) > 0.5
    }

    private struct ArmPose {
        var x: Double
        var y: Double
        var open: Double
        var front = false
        var angle: Double
    }

    func draw(_ context: inout GraphicsContext, in rect: CGRect) {
        // Tasarım kutusu 100 x 100; yengeç aşağı kaydırılmış, üstte kollar/şapka payı
        let s = Double(min(rect.width, rect.height) / 100)
        let ox = Double(rect.midX) - 50 * s
        let oy = Double(rect.midY) - 50 * s
        let P: (Double, Double) -> CGPoint = { x, y in CGPoint(x: ox + x * s, y: oy + (y + 16) * s) }
        let R: (Double, Double, Double, Double) -> CGRect = { x, y, w, h in
            CGRect(x: ox + x * s, y: oy + (y + 16) * s, width: w * s, height: h * s)
        }

        // Gövde hareketi
        var bounce = 0.0, tilt = 0.0, shake = 0.0, sx = 1.0, sy = 1.0
        var pivot = P(50, 52)
        switch mood {
        case .dance: bounce = -abs(sin(t * 2 * .pi)) * 5; tilt = sin(t * .pi) * 9
        case .giggle: shake = sin(t * 42) * 1.6; bounce = -abs(sin(t * 12)) * 2.5
        case .celebrate: bounce = -abs(sin(t * 6)) * 9
        case .excited: bounce = -abs(sin(t * 10)) * 7; sy = 1 + abs(sin(t * 10)) * 0.06
        case .happy: tilt = sin(t * 2.5) * 8; bounce = -abs(sin(t * 5)) * 2
        case .sweat: shake = sin(t * 30) * 0.8
        case .flip: tilt = (t.truncatingRemainder(dividingBy: 1.2) / 1.2) * 360
        case .pet: tilt = sin(t * 3) * 6
        case .sleep: bounce = sin(t * 1.4) * 1.2; sy = 1 + sin(t * 1.4) * 0.03
        case .tired: tilt = 7; bounce = 2
        case .bored: tilt = 4 + sin(t * 0.8) * 2; sy = 0.97
        case .alert: shake = sin(t * 25) * 1
        case .groom: tilt = -5 + sin(t * 5) * 1.5
        case .stretch:
            let k = 0.5 + 0.5 * sin(t * 2.5)
            sy = 1 + k * 0.12; sx = 1 - k * 0.06
        case .yawn: sy = 1.07; tilt = sin(t * 1.2) * 3
        case .lookAround: tilt = sin(t * 1.4) * 5
        case .coffee, .tea: tilt = sipping ? -6 : 0; bounce = sin(t * 1.5) * 0.6
        case .reading: tilt = sin(t * 0.7) * 2
        case .hang: pivot = P(50, -6); tilt = sin(t * 2.2) * 10
        case .fall: shake = sin(t * 30) * 1.5; tilt = sin(t * 9) * 14
        case .dizzy: tilt = sin(t * 3) * 8; sy = 0.95
        case .climb: bounce = -abs(sin(t * 7)) * 2
        default: bounce = sin(t * 2) * 0.8
        }
        if walking && mood != .sleep && mood != .climb { bounce += -abs(sin(t * legSpeed)) * 1.5 }

        var gc = context
        gc.translateBy(x: pivot.x + shake * s, y: pivot.y + bounce * s)
        gc.rotate(by: .degrees(tilt))
        gc.translateBy(x: -pivot.x, y: -pivot.y)
        // Ezilme / uzama (tabandan)
        let foot = P(50, 70)
        gc.translateBy(x: foot.x, y: foot.y)
        gc.scaleBy(x: sx * (facingLeft ? -1 : 1), y: sy)
        gc.translateBy(x: -foot.x, y: -foot.y)

        drawLegs(&gc, P, s)
        drawArms(&gc, P, s, front: false)
        drawBody(&gc, R, P)
        drawFace(&gc, R, P, s)
        drawEyes(&gc, P, s)
        drawAccessories(&gc, R, P, s)
        drawHeld(&gc, R, P, s)
        drawArms(&gc, P, s, front: true)

        // Efektler (gövdeyle dönmesin)
        drawEffects(&context, R, P, s)
    }

    // MARK: Bacaklar

    private func drawLegs(_ gc: inout GraphicsContext, _ P: (Double, Double) -> CGPoint, _ s: Double) {
        var path = Path()
        let walk = (walking || mood == .climb) && mood != .sleep
        for side in [-1.0, 1.0] {
            for i in 0..<3 {
                let fi = Double(i)
                let baseX = 50 + side * (12 + fi * 7)
                let baseY = 60.0
                let knee: CGPoint, foot: CGPoint
                if mood == .hang {
                    let kick = sin(t * 5 + fi * 1.7 + (side > 0 ? 1 : 0))
                    knee = P(baseX + side * 4, baseY + 11)
                    foot = P(baseX + side * 2 + kick * 4, baseY + 24 + kick * 3)
                } else if mood == .fall {
                    let flail = sin(t * 20 + fi * 2 + side)
                    knee = P(baseX + side * 9, baseY + 2)
                    foot = P(baseX + side * 15, baseY - 6 + flail * 5)
                } else if walk {
                    let speed = mood == .climb ? 9 : legSpeed
                    let swing = sin(t * speed + fi * 2.1 + (side > 0 ? .pi : 0))
                    knee = P(baseX + side * 9, baseY + 3 + swing * 3)
                    foot = P(baseX + side * 13 + swing * 4, baseY + 14 - abs(swing) * 3)
                } else if seated {
                    let swing = sin(t * 1.8 + fi * 1.3 + (side > 0 ? 0.8 : 0))
                    knee = P(baseX + side * 5, baseY + 9)
                    foot = P(baseX + side * 3 + swing * 4, baseY + 19)
                } else {
                    knee = P(baseX + side * 9, baseY + 4)
                    foot = P(baseX + side * 12, baseY + 14)
                }
                path.move(to: P(baseX, baseY))
                path.addLine(to: knee)
                path.addLine(to: foot)
            }
        }
        gc.stroke(path, with: .color(limb), style: StrokeStyle(lineWidth: 3.4 * s, lineCap: .round, lineJoin: .round))
    }

    // MARK: Kollar ve kıskaçlar

    private func armPose(_ side: Double) -> ArmPose {
        let up = -Double.pi / 2
        let outward = side > 0 ? -Double.pi / 3 : -2 * Double.pi / 3
        let calm = 0.18 + 0.1 * sin(t * 1.5)
        let wide = 0.45 + 0.3 * abs(sin(t * 8))
        let right = side > 0

        switch mood {
        case .wave where right:
            return ArmPose(x: 88, y: 22 + sin(t * 10) * 9, open: wide, angle: outward)
        case .celebrate, .excited:
            return ArmPose(x: 50 + side * 36, y: 18 + sin(t * 16 + side) * 7, open: wide, angle: up + side * 0.4)
        case .dance:
            let lift = sin(t * 2 * .pi + (right ? .pi : 0)) * 9
            return ArmPose(x: 50 + side * 38, y: 36 + lift, open: wide, angle: outward)
        case .pet, .giggle, .happy:
            return ArmPose(x: 50 + side * 38, y: 29 + sin(t * 4 + side) * 2, open: wide, angle: outward)
        case .tired, .sleep, .dizzy:
            return ArmPose(x: 50 + side * 36, y: 50 + sin(t * 1.5 + side) * 1.5, open: 0.12, angle: outward + side * 0.5)
        case .stretch, .yawn:
            return ArmPose(x: 50 + side * 24, y: 4 + sin(t * 2.5) * 3, open: 0.3, angle: up + side * 0.2)
        case .hang:
            return ArmPose(x: 50 + side * 12, y: -6, open: 0.12, angle: up + side * 0.15)
        case .fall:
            return ArmPose(x: 50 + side * 32 + sin(t * 22 + side) * 4, y: 10 + sin(t * 18 + side) * 6,
                           open: wide, angle: up + side * 0.5)
        case .climb:
            return ArmPose(x: 50 + side * 26, y: 6 + sin(t * 7 + (right ? .pi : 0)) * 8, open: 0.2, angle: up)
        case .groom where right:
            return ArmPose(x: 50 + 14 * sin(t * 5), y: 40, open: 0.15, front: true, angle: up - 0.3)
        case .bored where right:
            return ArmPose(x: 84, y: 50 - abs(sin(t * 7)) * 5, open: 0.1, angle: outward)
        case .bored:
            return ArmPose(x: 14, y: 52, open: 0.1, angle: outward)
        case .reading:
            return ArmPose(x: 50 + side * 17, y: 64, open: 0.2, front: true, angle: up - side * 0.6)
        case .coffee where right, .tea where right:
            return sipping
                ? ArmPose(x: 64, y: 52, open: 0.15, front: true, angle: up - 0.5)
                : ArmPose(x: 76, y: 58, open: 0.15, front: true, angle: up - 0.5)
        case .alert:
            return ArmPose(x: 50 + side * 38, y: 30, open: wide, angle: outward)
        case .lookAround:
            return ArmPose(x: 50 + side * 38, y: 38 + sin(t * 1.4) * side * 3, open: calm, angle: outward)
        default:
            return ArmPose(x: 50 + side * 38, y: 36 + sin(t * 1.3 + side) * 1.5, open: calm, angle: outward)
        }
    }

    private func drawArms(_ gc: inout GraphicsContext, _ P: (Double, Double) -> CGPoint, _ s: Double, front: Bool) {
        for side in [-1.0, 1.0] {
            let pose = armPose(side)
            guard pose.front == front else { continue }
            let shoulder = P(50 + side * 22, 54)
            let claw = P(pose.x, pose.y)
            let elbow = CGPoint(x: (shoulder.x + claw.x) / 2 + side * 6 * s, y: (shoulder.y + claw.y) / 2 + 2 * s)

            var arm = Path()
            arm.move(to: shoulder)
            arm.addLine(to: elbow)
            arm.addLine(to: claw)
            gc.stroke(arm, with: .color(limb), style: StrokeStyle(lineWidth: 4.2 * s, lineCap: .round, lineJoin: .round))

            // "Pac-man" kıskaç, ağzı pose.angle yönüne bakar
            let r = 8.5 * s
            var path = Path()
            path.move(to: claw)
            var a = pose.angle + pose.open
            let end = pose.angle + 2 * .pi - pose.open
            while a <= end {
                path.addLine(to: CGPoint(x: claw.x + cos(a) * r, y: claw.y + sin(a) * r))
                a += 0.15
            }
            path.closeSubpath()
            gc.fill(path, with: .linearGradient(Gradient(colors: [shellTop, shellBottom]),
                                                startPoint: CGPoint(x: claw.x, y: claw.y - r),
                                                endPoint: CGPoint(x: claw.x, y: claw.y + r)))
        }
    }

    // MARK: Gövde ve yüz

    private func drawBody(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint) {
        gc.fill(Path(ellipseIn: R(22, 36, 56, 34)),
                with: .linearGradient(Gradient(colors: [shellTop, shellBottom]), startPoint: P(50, 36), endPoint: P(50, 70)))
        gc.fill(Path(ellipseIn: R(32, 39, 22, 7)), with: .color(.white.opacity(mood == .groom ? 0.42 : 0.28)))
        for (x, y, r) in [(62.0, 44.0, 2.4), (68.0, 50.0, 1.8), (34.0, 52.0, 1.6)] {
            gc.fill(Path(ellipseIn: R(x - r, y - r, 2 * r, 2 * r)), with: .color(.white.opacity(0.18)))
        }
    }

    private func drawFace(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint, _ s: Double) {
        let rosy: [CrabMood] = [.pet, .giggle, .celebrate, .happy, .excited]
        let blush = rosy.contains(mood) ? 0.75 : 0.45
        gc.fill(Path(ellipseIn: R(30, 54, 9, 4.5)), with: .color(Color.pink.opacity(blush)))
        gc.fill(Path(ellipseIn: R(61, 54, 9, 4.5)), with: .color(Color.pink.opacity(blush)))

        var mouth = Path()
        switch mood {
        case .giggle, .celebrate, .pet, .dance, .excited, .happy:
            mouth.move(to: P(44, 55))
            mouth.addQuadCurve(to: P(56, 55), control: P(50, 65))
            mouth.closeSubpath()
            gc.fill(mouth, with: .color(dark))
            gc.fill(Path(ellipseIn: R(47.5, 58.5, 5, 3)), with: .color(Color(red: 1, green: 0.45, blue: 0.5)))
        case .yawn:
            let k = 0.7 + 0.3 * sin(t * 2.5)
            gc.fill(Path(ellipseIn: R(46, 53, 8, 9 * k)), with: .color(dark))
        case .fall:
            gc.fill(Path(ellipseIn: R(47, 54, 6, 7)), with: .color(dark))
        case .sleep:
            gc.stroke(Path(ellipseIn: R(48.3, 56, 3.4, 3.4)), with: .color(dark), lineWidth: 1.4 * s)
        case .coffee where sipping, .tea where sipping:
            gc.fill(Path(ellipseIn: R(48.5, 56, 3, 3)), with: .color(dark))
        case .tired, .sweat, .dizzy, .hang:
            mouth.move(to: P(45, 58))
            mouth.addQuadCurve(to: P(50, 57), control: P(47.5, 56))
            mouth.addQuadCurve(to: P(55, 58), control: P(52.5, 59))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
        case .focus, .alert, .bored:
            mouth.move(to: P(46, 57.5))
            mouth.addLine(to: P(54, 57.5))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
        default:
            mouth.move(to: P(44.5, 55.5))
            mouth.addQuadCurve(to: P(55.5, 55.5), control: P(50, 61))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
        }
    }

    private enum EyeStyle { case normal, closed, happy, half, wide, dizzy }

    private func drawEyes(_ gc: inout GraphicsContext, _ P: (Double, Double) -> CGPoint, _ s: Double) {
        var stalks = Path()
        stalks.move(to: P(44, 40)); stalks.addLine(to: P(42, 27))
        stalks.move(to: P(56, 40)); stalks.addLine(to: P(58, 27))
        gc.stroke(stalks, with: .color(limb), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))

        let style: EyeStyle
        switch mood {
        case .sleep, .yawn: style = .closed
        case .coffee, .tea: style = sipping ? .closed : .normal
        case .giggle, .pet, .celebrate, .happy: style = .happy
        case .tired, .bored: style = .half
        case .fall, .excited, .alert: style = .wide
        case .dizzy: style = .dizzy
        default: style = .normal
        }

        var eyeLook = look
        switch mood {
        case .lookAround: eyeLook = CGPoint(x: sin(t * 1.4), y: 0.1)
        case .reading: eyeLook = CGPoint(x: sin(t * 2.2) * 0.9, y: 0.7)
        case .hang: eyeLook = CGPoint(x: sin(t * 1.2) * 0.4, y: 1)
        case .climb, .fall: eyeLook = CGPoint(x: 0, y: -1)
        case .groom: eyeLook = CGPoint(x: 0.6, y: 0.6)
        case .bored: eyeLook = CGPoint(x: -0.3, y: -0.6)
        default: break
        }

        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        for ex in [42.0, 58.0] {
            let c = P(ex, 23)
            let r = (style == .wide ? 7.4 : 6.6) * s
            let eyeRect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)

            switch style {
            case .closed:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(shellTop))
                var line = Path()
                line.move(to: CGPoint(x: c.x - r * 0.6, y: c.y + r * 0.1))
                line.addQuadCurve(to: CGPoint(x: c.x + r * 0.6, y: c.y + r * 0.1), control: CGPoint(x: c.x, y: c.y + r * 0.6))
                gc.stroke(line, with: .color(dark), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
            case .happy:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(.white))
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - r * 0.55, y: c.y + r * 0.25))
                arc.addQuadCurve(to: CGPoint(x: c.x + r * 0.55, y: c.y + r * 0.25), control: CGPoint(x: c.x, y: c.y - r * 0.7))
                gc.stroke(arc, with: .color(dark), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
            case .dizzy:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(.white))
                var spiral = Path()
                var a = t * 6 + (ex > 50 ? 1 : 0)
                var rr = 0.2 * r
                spiral.move(to: CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
                for _ in 0..<26 {
                    a += 0.45
                    rr += 0.026 * r
                    spiral.addLine(to: CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
                }
                gc.stroke(spiral, with: .color(dark), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
            default:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(.white))
                gc.stroke(Path(ellipseIn: eyeRect), with: .color(dark.opacity(0.25)), lineWidth: 0.6 * s)
                if blink && style != .wide {
                    var line = Path()
                    line.move(to: CGPoint(x: c.x - r * 0.6, y: c.y))
                    line.addLine(to: CGPoint(x: c.x + r * 0.6, y: c.y))
                    gc.stroke(line, with: .color(dark), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
                } else {
                    let lx = (facingLeft ? -eyeLook.x : eyeLook.x) * 2.4 * s
                    let ly = eyeLook.y * 2.2 * s
                    let pr = (style == .wide ? 2.3 : 3.1) * s
                    gc.fill(Path(ellipseIn: CGRect(x: c.x + lx - pr, y: c.y + ly - pr, width: 2 * pr, height: 2 * pr)),
                            with: .color(Color(white: 0.08)))
                    gc.fill(Path(ellipseIn: CGRect(x: c.x + lx - pr * 0.2, y: c.y + ly - pr * 0.75,
                                                   width: pr * 0.7, height: pr * 0.7)),
                            with: .color(.white))
                }
                if style == .half {
                    var clipped = gc
                    clipped.clip(to: Path(ellipseIn: eyeRect))
                    clipped.fill(Path(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: r * 1.05)), with: .color(shellTop))
                }
            }
        }
    }

    // MARK: Aksesuarlar ve eldekiler

    private func drawAccessories(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                                 _ P: (Double, Double) -> CGPoint, _ s: Double) {
        if accessories.contains(.sunglasses) {
            gc.fill(Path(roundedRect: R(33, 18.5, 15, 8.5), cornerRadius: 3 * s), with: .color(Color(white: 0.08)))
            gc.fill(Path(roundedRect: R(52, 18.5, 15, 8.5), cornerRadius: 3 * s), with: .color(Color(white: 0.08)))
            var bridge = Path(); bridge.move(to: P(48, 21.5)); bridge.addLine(to: P(52, 21.5))
            gc.stroke(bridge, with: .color(Color(white: 0.08)), lineWidth: 1.6 * s)
            gc.fill(Path(roundedRect: R(35, 19.5, 5, 2), cornerRadius: 1 * s), with: .color(.white.opacity(0.5)))
        }
        if accessories.contains(.glasses) {
            gc.stroke(Path(ellipseIn: R(34.5, 15.5, 15, 15)), with: .color(Color(white: 0.15)), lineWidth: 1.4 * s)
            gc.stroke(Path(ellipseIn: R(50.5, 15.5, 15, 15)), with: .color(Color(white: 0.15)), lineWidth: 1.4 * s)
        }
        if accessories.contains(.headphones) {
            var band = Path()
            band.move(to: P(34, 24))
            band.addQuadCurve(to: P(66, 24), control: P(50, 4))
            gc.stroke(band, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: 2.6 * s, lineCap: .round))
            gc.fill(Path(roundedRect: R(30, 19, 6.5, 11), cornerRadius: 3 * s), with: .color(Color.pink))
            gc.fill(Path(roundedRect: R(63.5, 19, 6.5, 11), cornerRadius: 3 * s), with: .color(Color.pink))
        }
        if accessories.contains(.scarf) {
            let blue = Color(red: 0.2, green: 0.45, blue: 0.95)
            gc.fill(Path(roundedRect: R(27, 60, 46, 7), cornerRadius: 3.5 * s), with: .color(blue))
            for k in 0..<5 {
                gc.fill(Path(R(31 + Double(k) * 9, 60, 3.5, 7)), with: .color(.white.opacity(0.85)))
            }
            let sway = sin(t * 3) * 2
            gc.fill(Path(roundedRect: R(62 + sway, 64, 6, 12), cornerRadius: 3 * s), with: .color(blue))
        }
        if accessories.contains(.umbrella) {
            var stick = Path(); stick.move(to: P(88, 36)); stick.addLine(to: P(70, -8))
            gc.stroke(stick, with: .color(Color(white: 0.25)), lineWidth: 1.6 * s)
            let c = P(70, -8)
            let rr = 24 * s
            var canopy = Path()
            canopy.move(to: CGPoint(x: c.x - rr, y: c.y))
            var a = Double.pi
            while a <= 2 * .pi {
                canopy.addLine(to: CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr * 0.75))
                a += 0.1
            }
            canopy.closeSubpath()
            gc.fill(canopy, with: .linearGradient(Gradient(colors: [Color(red: 0.35, green: 0.55, blue: 1),
                                                                    Color(red: 0.6, green: 0.3, blue: 0.95)]),
                                                  startPoint: CGPoint(x: c.x - rr, y: c.y), endPoint: CGPoint(x: c.x + rr, y: c.y)))
        }
        if accessories.contains(.bell) {
            var bell = gc
            let c = P(88, 30)
            bell.translateBy(x: c.x, y: c.y)
            bell.rotate(by: .degrees(sin(t * 18) * 25))
            bell.fill(Path(ellipseIn: CGRect(x: -5 * s, y: -6 * s, width: 10 * s, height: 11 * s)), with: .color(.yellow))
            bell.fill(Path(ellipseIn: CGRect(x: -1.6 * s, y: 4 * s, width: 3.2 * s, height: 3.2 * s)), with: .color(.orange))
        }
    }

    private func steam(_ gc: inout GraphicsContext, at base: CGPoint, _ s: Double) {
        for k in 0..<2 {
            let ph = (t * 0.8 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
            var p = Path()
            let x0 = base.x + (Double(k) * 4 - 2) * s
            p.move(to: CGPoint(x: x0, y: base.y))
            for j in 1...6 {
                let y = base.y - Double(j) * 2.2 * s - ph * 3 * s
                p.addLine(to: CGPoint(x: x0 + sin(Double(j) * 1.2 + t * 4 + Double(k)) * 1.6 * s, y: y))
            }
            gc.stroke(p, with: .color(.white.opacity(0.55 * (1 - ph))), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
        }
    }

    private func drawHeld(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint, _ s: Double) {
        switch mood {
        case .coffee:
            let pose = armPose(1)
            let cx = pose.x - 3, cy = pose.y - 15
            gc.fill(Path(roundedRect: R(cx - 5, cy, 10, 11), cornerRadius: 2 * s), with: .color(.white))
            gc.fill(Path(R(cx - 5, cy, 10, 2.4)), with: .color(Color(red: 0.42, green: 0.24, blue: 0.12)))
            gc.stroke(Path(ellipseIn: R(cx + 3.5, cy + 3, 4.5, 5)), with: .color(.white), lineWidth: 1.4 * s)
            gc.fill(Path(R(cx - 5, cy + 5, 10, 1.6)), with: .color(Color.orange.opacity(0.7)))
            if !sipping { steam(&gc, at: P(cx, cy - 1), s) }
        case .tea:
            let pose = armPose(1)
            let cx = pose.x - 2, cy = pose.y - 17
            // Tabak
            gc.fill(Path(ellipseIn: R(cx - 7, cy + 13, 14, 3)), with: .color(.white))
            // İnce belli bardak
            var glass = Path()
            glass.move(to: P(cx - 4.5, cy))
            glass.addQuadCurve(to: P(cx - 3.6, cy + 13), control: P(cx - 1.6, cy + 6.5))
            glass.addLine(to: P(cx + 3.6, cy + 13))
            glass.addQuadCurve(to: P(cx + 4.5, cy), control: P(cx + 1.6, cy + 6.5))
            glass.closeSubpath()
            gc.fill(glass, with: .linearGradient(Gradient(colors: [Color(red: 0.85, green: 0.35, blue: 0.1),
                                                                   Color(red: 0.55, green: 0.12, blue: 0.05)]),
                                                 startPoint: P(cx, cy), endPoint: P(cx, cy + 13)))
            gc.stroke(glass, with: .color(.white.opacity(0.8)), lineWidth: 0.8 * s)
            if !sipping { steam(&gc, at: P(cx, cy - 1), s) }
        case .reading:
            var paper = gc
            let c = P(50, 60)
            paper.translateBy(x: c.x, y: c.y)
            paper.rotate(by: .degrees(sin(t * 0.7) * 3 - 2))
            paper.translateBy(x: -c.x, y: -c.y)
            paper.fill(Path(roundedRect: R(32, 47, 36, 25), cornerRadius: 1.5 * s), with: .color(.white))
            paper.fill(Path(R(62, 47, 6, 6)), with: .color(Color(white: 0.88)))
            for k in 0..<4 {
                let w = k == 3 ? 16.0 : 26.0
                paper.fill(Path(roundedRect: R(36, 52 + Double(k) * 4.5, w, 1.6), cornerRadius: 0.8 * s),
                           with: .color(Color(white: 0.6)))
            }
        default:
            break
        }
    }

    // MARK: Efektler

    private func drawEffects(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                             _ P: (Double, Double) -> CGPoint, _ s: Double) {
        func emoji(_ text: String, size: Double, at p: CGPoint, opacity: Double = 1) {
            gc.draw(Text(text).font(.system(size: size * s)).foregroundStyle(Color.white.opacity(opacity)), at: p)
        }

        switch mood {
        case .sweat, .climb, .hang:
            for k in 0..<2 {
                let ph = (t * 1.2 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
                let c = P(70 + Double(k) * 6, 18 + ph * 18)
                gc.fill(Path(ellipseIn: CGRect(x: c.x - 2.3 * s, y: c.y - 2.3 * s, width: 4.6 * s, height: 5.5 * s)),
                        with: .color(Color(red: 0.4, green: 0.75, blue: 1).opacity(1 - ph)))
            }
        case .sleep:
            for k in 0..<3 {
                let ph = (t * 0.45 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                gc.draw(Text("z").font(.system(size: (8 + ph * 7) * s, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(1 - ph)),
                        at: P(68 + ph * 16, 16 - ph * 22))
            }
        case .pet:
            for k in 0..<3 {
                let ph = (t * 0.7 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                emoji("❤️", size: 7 + ph * 5, at: P(50 + sin(Double(k) * 2 + ph * 6) * 16, 14 - ph * 26))
            }
        case .celebrate:
            let colors: [Color] = [.yellow, .pink, .cyan, .green, .orange, .purple]
            for k in 0..<14 {
                let seed = Double((k * 37) % 100) / 100
                let ph = (t * 0.8 + seed).truncatingRemainder(dividingBy: 1)
                let c = P(8 + seed * 84 + sin(ph * 6 + Double(k)) * 4, -14 + ph * 96)
                var piece = gc
                piece.translateBy(x: c.x, y: c.y)
                piece.rotate(by: .degrees(ph * 720 + Double(k) * 30))
                piece.fill(Path(CGRect(x: -2 * s, y: -1 * s, width: 4 * s, height: 2 * s)),
                           with: .color(colors[k % colors.count].opacity(1 - ph * 0.6)))
            }
        case .excited:
            for k in 0..<4 {
                let ph = (t * 1.3 + Double(k) / 4).truncatingRemainder(dividingBy: 1)
                let a = Double(k) * 1.6 + 0.5
                emoji("✨", size: 6 + ph * 4, at: P(50 + cos(a) * (26 + ph * 14), 20 + sin(a) * (14 + ph * 8)), opacity: 1 - ph)
            }
        case .groom:
            let ph = (t * 1.1).truncatingRemainder(dividingBy: 1)
            emoji("✨", size: 6 + ph * 3, at: P(36 + ph * 26, 40 - ph * 4), opacity: 1 - ph)
        case .bored:
            let n = Int((t * 1.2).truncatingRemainder(dividingBy: 4))
            for k in 0..<min(n, 3) {
                gc.fill(Path(ellipseIn: R(72 + Double(k) * 5, 8, 2.6, 2.6)), with: .color(.white.opacity(0.85)))
            }
        case .dizzy:
            for k in 0..<3 {
                let a = t * 3 + Double(k) * 2.094
                emoji("⭐️", size: 6, at: P(50 + cos(a) * 22, 6 + sin(a) * 5))
            }
        case .fall:
            for k in 0..<3 {
                let ph = (t * 3 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                var line = Path()
                let x = 32 + Double(k) * 18
                line.move(to: P(x, -10 - ph * 10))
                line.addLine(to: P(x, -2 - ph * 10))
                gc.stroke(line, with: .color(.white.opacity(0.6 * (1 - ph))), style: StrokeStyle(lineWidth: 1.4 * s, lineCap: .round))
            }
        case .alert:
            gc.draw(Text("!").font(.system(size: 14 * s, weight: .heavy, design: .rounded)).foregroundStyle(Color.yellow),
                    at: P(50, 6 - abs(sin(t * 6)) * 4))
        case .giggle:
            let ph = (t * 1.5).truncatingRemainder(dividingBy: 1)
            emoji("✨", size: 8, at: P(78 + ph * 6, 18 - ph * 12), opacity: 1 - ph)
        case .happy:
            let ph = (t * 0.8).truncatingRemainder(dividingBy: 1)
            emoji("♪", size: 8, at: P(76 + sin(ph * 6) * 3, 14 - ph * 16), opacity: 1 - ph)
        case .yawn:
            let ph = (t * 0.6).truncatingRemainder(dividingBy: 1)
            emoji("~", size: 9, at: P(66 + ph * 8, 48 - ph * 8), opacity: 1 - ph)
        default:
            break
        }
    }
}

/// Yengeç figürü (30 fps animasyon)
struct CrabFigure: View {
    let mood: CrabMood
    let accessories: Set<CrabAccessory>
    var look: CGPoint = .zero
    var seated = false
    var walking = false
    var legSpeed: Double = 10
    var facingLeft = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            Canvas { gc, size in
                CrabPainter(mood: mood, accessories: accessories,
                            t: context.date.timeIntervalSinceReferenceDate,
                            look: look, seated: seated, walking: walking,
                            legSpeed: legSpeed, facingLeft: facingLeft)
                    .draw(&gc, in: CGRect(origin: .zero, size: size))
            }
        }
    }
}

// MARK: - Konuşma baloncuğu

struct BubbleShape: Shape {
    var tailX: CGFloat = 0.5          // kuyruğun yatay konumu (0…1)

    func path(in rect: CGRect) -> Path {
        let tail: CGFloat = 6
        let body = CGRect(x: rect.minX, y: rect.minY + tail, width: rect.width, height: rect.height - tail)
        var p = Path(roundedRect: body, cornerRadius: 11, style: .continuous)
        let x = rect.minX + rect.width * tailX
        p.move(to: CGPoint(x: x - 6, y: body.minY + 0.5))
        p.addLine(to: CGPoint(x: x, y: rect.minY))
        p.addLine(to: CGPoint(x: x + 6, y: body.minY + 0.5))
        p.closeSubpath()
        return p
    }
}

struct CrabBubbleView: View {
    let text: String
    var tailX: CGFloat = 0.5

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black.opacity(0.85))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 230)
            .padding(.horizontal, 11)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .background(
                BubbleShape(tailX: tailX)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            )
            .fixedSize()
    }
}

// MARK: - Notch yengeci

struct NotchCrabView: View {
    @ObservedObject var crab: Crab
    var peeking = false

    private var seated: Bool {
        !crab.walking && !([.hang, .fall, .dizzy, .climb] as [CrabMood]).contains(crab.mood)
    }

    var body: some View {
        CrabFigure(mood: peeking ? .idle : crab.mood,
                   accessories: peeking ? [] : crab.accessories,
                   look: crab.look,
                   seated: seated, walking: crab.walking,
                   legSpeed: 12, facingLeft: crab.facingLeft)
            .frame(width: 36, height: 36)
            // Saklanırken yalnızca gözleri görünür 👀
            .mask(alignment: .top) {
                Rectangle().frame(height: peeking ? 19 : 36)
            }
            .scaleEffect(crab.scale * (crab.hovering ? 1.15 : 1), anchor: .top)
            .animation(.spring(duration: 0.35, bounce: 0.5), value: crab.hovering)
            .animation(crab.motion.animation, value: crab.scale)
            .contentShape(Rectangle())
            .onTapGesture { crab.tapped() }
            .help(peeking ? "Buldun mu? 👀" : "Yengeç 🦀 (tıkla, gıdıkla)")
    }
}

/// Ada penceresinin tamamına yayılan katman: yengeç + baloncuk
struct NotchCrabLayer: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var crab: Crab
    @ObservedObject var settings: AdaSettings

    var body: some View {
        let place = model.crabPlacement
        let height = 36 * crab.scale
        ZStack(alignment: .top) {
            if model.crabVisible {
                NotchCrabView(crab: crab, peeking: crab.hiding)
                    .offset(x: place.dx, y: place.top)
                    .transition(.scale.combined(with: .opacity))
            }
            if settings.crabNotch, model.expanded || model.menuBarVisible, let bubble = crab.bubble {
                Group {
                    if model.expanded {
                        // Açıkken yengecin soluna, adanın içine
                        CrabBubbleView(text: bubble.text, tailX: 0.93)
                            .frame(width: 260, alignment: .trailing)
                            .offset(x: place.dx - 150, y: place.top - 26)
                    } else if crab.offset.height > 80 {
                        // Aşağı düştüyse yanında konuşsun
                        CrabBubbleView(text: bubble.text, tailX: 0.08)
                            .frame(width: 260, alignment: .leading)
                            .offset(x: place.dx + 18 * crab.scale + 136, y: place.top + 4)
                    } else {
                        CrabBubbleView(text: bubble.text, tailX: 0.5)
                            .offset(x: place.dx, y: place.top + height + 2)
                    }
                }
                .id(bubble.id)
                .transition(.scale(scale: 0.3, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.55, bounce: 0.35), value: model.expanded)
        .animation(.spring(duration: 0.4, bounce: 0.4), value: crab.bubble)
        .animation(.spring(duration: 0.4, bounce: 0.3), value: model.hasLiveActivity)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: crab.hiding)
        .animation(crab.motion.animation, value: crab.offset)
    }
}
