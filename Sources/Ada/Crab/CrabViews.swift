import AppKit
import Combine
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

    private let shell = (top: Color(red: 1.0, green: 0.45, blue: 0.30), bottom: Color(red: 0.86, green: 0.22, blue: 0.17))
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

    func draw(_ context: inout GraphicsContext, in rect: CGRect) {
        // Tasarım kutusu 100 x 100; yengeç y=30…100 arasında, üstte şapka/şemsiye payı
        let s = min(rect.width, rect.height) / 100
        let ox = rect.midX - 50 * s
        let oy = rect.midY - 50 * s
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ox + x * s, y: oy + (y + 16) * s) }
        func R(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
            CGRect(x: ox + x * s, y: oy + (y + 16) * s, width: w * s, height: h * s)
        }

        // Gövde hareketi
        var bounce = 0.0, tilt = 0.0, shake = 0.0
        switch mood {
        case .dance: bounce = -abs(sin(t * 2 * .pi)) * 5; tilt = sin(t * .pi) * 9
        case .giggle: shake = sin(t * 42) * 1.6; bounce = -abs(sin(t * 12)) * 2.5
        case .celebrate: bounce = -abs(sin(t * 6)) * 9
        case .sweat: shake = sin(t * 30) * 0.8
        case .flip: tilt = (t.truncatingRemainder(dividingBy: 1.2) / 1.2) * 360
        case .pet: tilt = sin(t * 3) * 6
        case .sleep: bounce = sin(t * 1.4) * 1.2
        case .tired: tilt = 7; bounce = 2
        case .alert: shake = sin(t * 25) * 1
        default: bounce = sin(t * 2) * 0.8
        }
        if walking && mood != .sleep { bounce += -abs(sin(t * legSpeed)) * 1.5 }

        var gc = context
        let pivot = P(50, 52)
        gc.translateBy(x: pivot.x + shake * s, y: pivot.y + bounce * s)
        gc.rotate(by: .degrees(tilt))
        if facingLeft { gc.scaleBy(x: -1, y: 1) }
        gc.translateBy(x: -pivot.x, y: -pivot.y)

        drawLegs(&gc, P)
        drawArms(&gc, P)
        drawBody(&gc, R, P)
        drawFace(&gc, R, P)
        drawEyes(&gc, R, P)
        drawAccessories(&gc, R, P)

        // Efektler (gövdeyle dönmesin)
        drawEffects(&context, R, P)
    }

    // MARK: Parçalar

    private func drawLegs(_ gc: inout GraphicsContext, _ P: (Double, Double) -> CGPoint) {
        var path = Path()
        for side in [-1.0, 1.0] {
            for i in 0..<3 {
                let baseX = 50 + side * (12 + Double(i) * 7)
                let baseY = 60.0
                let knee: CGPoint, foot: CGPoint
                if walking && mood != .sleep {
                    let swing = sin(t * legSpeed + Double(i) * 2.1 + (side > 0 ? .pi : 0))
                    knee = P(baseX + side * 9, baseY + 3 + swing * 3)
                    foot = P(baseX + side * 13 + swing * 4, baseY + 14 - abs(swing) * 3)
                } else if seated {
                    let swing = sin(t * 1.8 + Double(i) * 1.3 + (side > 0 ? 0.8 : 0))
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
        gc.stroke(path, with: .color(limb), style: StrokeStyle(lineWidth: 3.4 * scale(P), lineCap: .round, lineJoin: .round))
    }

    private func scale(_ P: (Double, Double) -> CGPoint) -> Double {
        Double(P(1, 0).x - P(0, 0).x)
    }

    private func drawArms(_ gc: inout GraphicsContext, _ P: (Double, Double) -> CGPoint) {
        let s = scale(P)
        let openMoods: [CrabMood] = [.giggle, .celebrate, .pet, .dance, .alert, .wave]
        let open = openMoods.contains(mood) ? 0.45 + 0.3 * abs(sin(t * 8)) : 0.18 + 0.1 * sin(t * 1.5)

        for side in [-1.0, 1.0] {
            var lift = 0.0
            switch mood {
            case .wave where side > 0: lift = -14 + sin(t * 10) * 9
            case .celebrate: lift = -16 + sin(t * 8) * 4
            case .dance: lift = sin(t * 2 * .pi + (side > 0 ? .pi : 0)) * 9
            case .pet: lift = -7
            case .tired, .sleep: lift = 8
            default: lift = sin(t * 1.3 + side) * 1.5
            }
            let shoulder = P(50 + side * 24, 52)
            let elbow = P(50 + side * 34, 48 + lift * 0.5)
            let center = P(50 + side * 38, 36 + lift)

            var arm = Path()
            arm.move(to: shoulder)
            arm.addLine(to: elbow)
            arm.addLine(to: center)
            gc.stroke(arm, with: .color(limb), style: StrokeStyle(lineWidth: 4.2 * s, lineCap: .round, lineJoin: .round))

            // Kıskaç: ağzı yukarı-dışarı bakan "pac-man"
            let dir = side > 0 ? -Double.pi / 3 : -2 * Double.pi / 3
            let r = 8.5 * s
            var claw = Path()
            claw.move(to: center)
            var a = dir + open
            let end = dir + 2 * .pi - open
            while a <= end {
                claw.addLine(to: CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r))
                a += 0.15
            }
            claw.closeSubpath()
            gc.fill(claw, with: .linearGradient(Gradient(colors: [shell.top, shell.bottom]),
                                                startPoint: CGPoint(x: center.x, y: center.y - r),
                                                endPoint: CGPoint(x: center.x, y: center.y + r)))
        }
    }

    private func drawBody(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint) {
        let body = Path(ellipseIn: R(22, 36, 56, 34))
        gc.fill(body, with: .linearGradient(Gradient(colors: [shell.top, shell.bottom]),
                                            startPoint: P(50, 36), endPoint: P(50, 70)))
        // Parlama ve benekler
        gc.fill(Path(ellipseIn: R(32, 39, 22, 7)), with: .color(.white.opacity(0.28)))
        for (x, y, r) in [(62.0, 44.0, 2.4), (68.0, 50.0, 1.8), (34.0, 52.0, 1.6)] {
            gc.fill(Path(ellipseIn: R(x - r, y - r, 2 * r, 2 * r)), with: .color(.white.opacity(0.18)))
        }
    }

    private func drawFace(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint) {
        let s = scale(P)
        // Yanak pembeliği
        let blush = ([.pet, .giggle, .celebrate] as [CrabMood]).contains(mood) ? 0.75 : 0.45
        gc.fill(Path(ellipseIn: R(30, 54, 9, 4.5)), with: .color(Color.pink.opacity(blush)))
        gc.fill(Path(ellipseIn: R(61, 54, 9, 4.5)), with: .color(Color.pink.opacity(blush)))

        var mouth = Path()
        switch mood {
        case .giggle, .celebrate, .pet, .dance:
            mouth.move(to: P(44, 55))
            mouth.addQuadCurve(to: P(56, 55), control: P(50, 65))
            mouth.closeSubpath()
            gc.fill(mouth, with: .color(dark))
            gc.fill(Path(ellipseIn: R(47.5, 58.5, 5, 3)), with: .color(Color(red: 1, green: 0.45, blue: 0.5)))
        case .sleep:
            gc.stroke(Path(ellipseIn: R(48.3, 56, 3.4, 3.4)), with: .color(dark), lineWidth: 1.4 * s)
        case .tired, .sweat:
            mouth.move(to: P(45, 58))
            mouth.addQuadCurve(to: P(50, 57), control: P(47.5, 56))
            mouth.addQuadCurve(to: P(55, 58), control: P(52.5, 59))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
        case .focus, .alert:
            mouth.move(to: P(46, 57.5))
            mouth.addLine(to: P(54, 57.5))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
        default:
            mouth.move(to: P(44.5, 55.5))
            mouth.addQuadCurve(to: P(55.5, 55.5), control: P(50, 61))
            gc.stroke(mouth, with: .color(dark), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
        }
    }

    private func drawEyes(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                          _ P: (Double, Double) -> CGPoint) {
        let s = scale(P)
        // Göz sapları
        var stalks = Path()
        stalks.move(to: P(44, 40)); stalks.addLine(to: P(42, 27))
        stalks.move(to: P(56, 40)); stalks.addLine(to: P(58, 27))
        gc.stroke(stalks, with: .color(limb), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))

        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        for ex in [42.0, 58.0] {
            let c = P(ex, 23)
            let r = 6.6 * s
            let eyeRect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            switch mood {
            case .sleep:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(shell.top))
                var line = Path()
                line.move(to: CGPoint(x: c.x - r * 0.6, y: c.y + r * 0.1))
                line.addQuadCurve(to: CGPoint(x: c.x + r * 0.6, y: c.y + r * 0.1), control: CGPoint(x: c.x, y: c.y + r * 0.6))
                gc.stroke(line, with: .color(dark), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
            case .giggle, .pet, .celebrate:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(.white))
                var arc = Path()                          // ^ ^
                arc.move(to: CGPoint(x: c.x - r * 0.55, y: c.y + r * 0.25))
                arc.addQuadCurve(to: CGPoint(x: c.x + r * 0.55, y: c.y + r * 0.25), control: CGPoint(x: c.x, y: c.y - r * 0.7))
                gc.stroke(arc, with: .color(dark), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
            default:
                gc.fill(Path(ellipseIn: eyeRect), with: .color(.white))
                gc.stroke(Path(ellipseIn: eyeRect), with: .color(dark.opacity(0.25)), lineWidth: 0.6 * s)
                if blink {
                    var line = Path()
                    line.move(to: CGPoint(x: c.x - r * 0.6, y: c.y))
                    line.addLine(to: CGPoint(x: c.x + r * 0.6, y: c.y))
                    gc.stroke(line, with: .color(dark), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
                } else {
                    let lx = (facingLeft ? -look.x : look.x) * 2.4 * s
                    let ly = look.y * 2.2 * s
                    let pr = 3.1 * s
                    gc.fill(Path(ellipseIn: CGRect(x: c.x + lx - pr, y: c.y + ly - pr, width: 2 * pr, height: 2 * pr)),
                            with: .color(Color(white: 0.08)))
                    gc.fill(Path(ellipseIn: CGRect(x: c.x + lx - pr * 0.2, y: c.y + ly - pr * 0.75, width: pr * 0.7, height: pr * 0.7)),
                            with: .color(.white))
                }
                if mood == .tired {
                    // Yarı kapalı göz kapağı
                    var lid = Path()
                    lid.addRect(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: r * 1.05))
                    var clipped = gc
                    clipped.clip(to: Path(ellipseIn: eyeRect))
                    clipped.fill(lid, with: .color(shell.top))
                }
            }
        }
    }

    private func drawAccessories(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                                 _ P: (Double, Double) -> CGPoint) {
        let s = scale(P)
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
            gc.fill(Path(roundedRect: R(27, 60, 46, 7), cornerRadius: 3.5 * s), with: .color(Color(red: 0.2, green: 0.45, blue: 0.95)))
            for k in 0..<5 {
                gc.fill(Path(R(31 + Double(k) * 9, 60, 3.5, 7)), with: .color(.white.opacity(0.85)))
            }
            let sway = sin(t * 3) * 2
            gc.fill(Path(roundedRect: R(62 + sway, 64, 6, 12), cornerRadius: 3 * s), with: .color(Color(red: 0.2, green: 0.45, blue: 0.95)))
        }
        if accessories.contains(.umbrella) {
            let hand = P(88, 36)
            var stick = Path(); stick.move(to: hand); stick.addLine(to: P(70, -8))
            gc.stroke(stick, with: .color(Color(white: 0.25)), lineWidth: 1.6 * s)
            var canopy = Path()
            let c = P(70, -8), rr = 24 * s
            canopy.move(to: CGPoint(x: c.x - rr, y: c.y))
            var a = Double.pi
            while a <= 2 * .pi { canopy.addLine(to: CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr * 0.75)); a += 0.1 }
            canopy.closeSubpath()
            gc.fill(canopy, with: .linearGradient(Gradient(colors: [Color(red: 0.35, green: 0.55, blue: 1), Color(red: 0.6, green: 0.3, blue: 0.95)]),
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

    private func drawEffects(_ gc: inout GraphicsContext, _ R: (Double, Double, Double, Double) -> CGRect,
                             _ P: (Double, Double) -> CGPoint) {
        let s = scale(P)
        switch mood {
        case .sweat:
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
                gc.draw(Text("❤️").font(.system(size: (7 + ph * 5) * s)),
                        at: P(50 + sin(Double(k) * 2 + ph * 6) * 16, 14 - ph * 26))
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
        case .alert:
            gc.draw(Text("!").font(.system(size: 14 * s, weight: .heavy, design: .rounded)).foregroundStyle(Color.yellow),
                    at: P(50, 6 - abs(sin(t * 6)) * 4))
        case .giggle:
            let ph = (t * 1.5).truncatingRemainder(dividingBy: 1)
            gc.draw(Text("✨").font(.system(size: 8 * s)).foregroundStyle(Color.white.opacity(1 - ph)),
                    at: P(78 + ph * 6, 18 - ph * 12))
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
    var legSpeed: Double = 6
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

    var body: some View {
        CrabFigure(mood: peeking ? .idle : crab.mood,
                   accessories: peeking ? [] : crab.accessories,
                   look: crab.look,
                   seated: !crab.walking, walking: crab.walking,
                   legSpeed: 12, facingLeft: crab.facingLeft)
            .frame(width: 36, height: 36)
            // Saklanırken yalnızca gözleri görünür 👀
            .mask(alignment: .top) {
                Rectangle().frame(height: peeking ? 19 : 36)
            }
            .scaleEffect(crab.hovering ? 1.18 : 1, anchor: .top)
            .animation(.spring(duration: 0.35, bounce: 0.5), value: crab.hovering)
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
        ZStack(alignment: .top) {
            if settings.crabNotch && (model.expanded || !crab.hiding) {
                NotchCrabView(crab: crab, peeking: crab.hiding)
                    .offset(x: place.dx, y: place.top)
                    .transition(.scale.combined(with: .opacity))
                if let bubble = crab.bubble {
                    if model.expanded {
                        // Açıkken yengecin soluna, adanın içine
                        CrabBubbleView(text: bubble.text, tailX: 0.93)
                            .frame(width: 260, alignment: .trailing)
                            .offset(x: place.dx - 150, y: place.top - 26)
                            .id(bubble.id)
                            .transition(.scale(scale: 0.3, anchor: .topTrailing).combined(with: .opacity))
                    } else {
                        CrabBubbleView(text: bubble.text, tailX: 0.5)
                            .offset(x: place.dx, y: place.top + 34)
                            .id(bubble.id)
                            .transition(.scale(scale: 0.3, anchor: .top).combined(with: .opacity))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.55, bounce: 0.35), value: model.expanded)
        .animation(.spring(duration: 0.4, bounce: 0.4), value: crab.bubble)
        .animation(.spring(duration: 0.4, bounce: 0.3), value: model.hasLiveActivity)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: crab.hiding)
        .animation(.linear(duration: crab.walkDuration), value: crab.wanderX)
    }
}

// MARK: - Menü çubuğu yengeci

final class WalkState {
    var x: Double = 0
    var dir: Double = 1
    var last: Date?
}

struct MenuCrabView: View {
    @ObservedObject var crab: Crab
    @ObservedObject var stats: SystemStats
    let walk: WalkState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
            GeometryReader { geo in
                let crabWidth: CGFloat = 24
                let x = advance(context.date, width: Double(geo.size.width - crabWidth))
                let moving = crab.mood != .sleep && crab.mood != .pet
                CrabFigure(mood: crab.mood, accessories: crab.accessories,
                           look: CGPoint(x: walk.dir, y: 0),
                           seated: false, walking: moving,
                           legSpeed: 8 + stats.cpu * 30,
                           facingLeft: walk.dir < 0)
                    .frame(width: crabWidth, height: geo.size.height)
                    .offset(x: x)
            }
        }
    }

    private func advance(_ date: Date, width: Double) -> Double {
        let dt = min(0.1, walk.last.map { date.timeIntervalSince($0) } ?? 0)
        walk.last = date
        let moving = crab.mood != .sleep && crab.mood != .pet
        var speed = moving ? 6 + stats.cpu * 80 : 0          // RunCat gibi: işlemci arttıkça hızlanır
        if crab.mood == .tired { speed *= 0.4 }
        if crab.mood == .dance { speed *= 0.6 }
        walk.x += walk.dir * speed * dt
        if walk.x >= width { walk.x = width; walk.dir = -1 }
        else if walk.x <= 0 { walk.x = 0; walk.dir = 1 }
        return walk.x
    }
}

final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
final class MenuBarCrab: NSObject {
    private let crab: Crab
    private let stats: SystemStats
    private var item: NSStatusItem?
    private var bubblePanel: NSPanel?
    private var observer: AnyCancellable?
    private let walk = WalkState()

    var onOpenSettings: (@MainActor () -> Void)?

    init(crab: Crab, stats: SystemStats) {
        self.crab = crab
        self.stats = stats
        super.init()
    }

    func setEnabled(_ on: Bool) {
        on ? install() : remove()
    }

    private func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: 78)
        guard let button = item.button else { return }
        let host = PassthroughHostingView(rootView: MenuCrabView(crab: crab, stats: stats, walk: walk))
        host.sizingOptions = []
        host.frame = button.bounds
        host.autoresizingMask = [.width, .height]
        button.addSubview(host)
        button.toolTip = "Yengeç 🦀"
        item.menu = makeMenu()
        self.item = item

        observer = crab.$menuBubble.sink { [weak self] bubble in
            MainActor.assumeIsolated { self?.showBubble(bubble?.text) }
        }
    }

    private func remove() {
        hideBubble()
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
        observer = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: "")
            mi.target = self
            menu.addItem(mi)
        }
        add("Gıdıkla 🤭", #selector(tickle))
        add("Bir şey söyle 💬", #selector(chat))
        add("Saklambaç oynayalım 🙈", #selector(hideAndSeek))
        menu.addItem(.separator())
        add("Ayarlar…", #selector(settings))
        add("Menüden kaldır", #selector(hide))
        menu.addItem(.separator())
        add("Ada'dan çık", #selector(quit))
        return menu
    }

    @objc private func tickle() { crab.tickle() }
    @objc private func chat() { crab.chatterNow() }
    @objc private func hideAndSeek() { crab.startHide() }
    @objc private func settings() { onOpenSettings?() }
    @objc private func hide() { AdaSettings.shared.crabMenuBar = false }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Baloncuk (menü çubuğunun altında)

    private func showBubble(_ text: String?) {
        guard let text, let button = item?.button, let window = button.window else {
            hideBubble()
            return
        }
        let host = NSHostingView(rootView: CrabBubbleView(text: text).padding(6))
        let size = host.fittingSize
        let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = window.screen?.frame ?? NSScreen.main?.frame ?? .zero
        var x = buttonFrame.midX - size.width / 2
        x = min(max(x, screen.minX + 6), screen.maxX - size.width - 6)
        let frame = NSRect(x: x, y: buttonFrame.minY - size.height - 2, width: size.width, height: size.height)

        let panel = bubblePanel ?? {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            return p
        }()
        bubblePanel = panel
        panel.contentView = host
        panel.setFrame(frame, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 1
        }
    }

    private func hideBubble() {
        guard let panel = bubblePanel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                if panel.alphaValue < 0.01 { panel.orderOut(nil) }
            }
        })
    }
}
