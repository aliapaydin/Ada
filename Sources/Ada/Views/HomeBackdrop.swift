import SwiftUI

/// Ana sayfa arka planı: günün saatine (gün doğumu/batımına göre) ve hava durumuna göre
/// canlı çizilen sahne. Gökyüzü renkleri yumuşakça geçer; güneş/ay, yıldızlar, kayan yıldız,
/// sürüklenen bulutlar, yağmur, kar, sis ve şimşek parçacıklarla anime edilir.
struct HomeBackdrop: View {
    @ObservedObject var weather: WeatherService
    let isLight: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            let scene = SkyScene(date: context.date, weather: weather.current, isLight: isLight)
            Canvas { gc, size in
                scene.draw(&gc, size: size, t: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .overlay {
            // Okunabilirlik: notch çevresi ve alt kısım biraz daha koyu/açık
            let edge = isLight ? Color.white : Color.black
            LinearGradient(stops: [
                .init(color: edge.opacity(isLight ? 0.55 : 0.6), location: 0),
                .init(color: edge.opacity(isLight ? 0.15 : 0.15), location: 0.3),
                .init(color: edge.opacity(isLight ? 0.25 : 0.35), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Sahne

struct SkyScene {
    enum Weather { case clear, partly, cloudy, fog, rain, snow, storm }

    let weatherKind: Weather
    let isDay: Bool
    let sunProgress: Double          // 0 doğuş … 1 batış
    let top: RGB
    let bottom: RGB
    let nightness: Double            // 0 gündüz … 1 tam gece
    let isLight: Bool

    init(date: Date, weather: WeatherService.Current?, isLight: Bool) {
        self.isLight = isLight
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let sunrise = weather?.sunrise ?? start.addingTimeInterval(7 * 3600)
        let sunset = weather?.sunset ?? start.addingTimeInterval(18 * 3600)

        weatherKind = Self.kind(weather?.code ?? 0)
        let total = max(1, sunset.timeIntervalSince(sunrise))
        sunProgress = date.timeIntervalSince(sunrise) / total
        isDay = date >= sunrise.addingTimeInterval(-1200) && date <= sunset.addingTimeInterval(1200)

        // Gökyüzü renk anahtar kareleri (gün doğumu/batımına göre dakika)
        let m = 60.0
        let keys: [(Date, Palette)] = [
            (sunrise.addingTimeInterval(-70 * m), .night),
            (sunrise.addingTimeInterval(-15 * m), .dawn),
            (sunrise.addingTimeInterval(60 * m), .day),
            (sunset.addingTimeInterval(-80 * m), .day),
            (sunset.addingTimeInterval(-10 * m), .golden),
            (sunset.addingTimeInterval(35 * m), .dusk),
            (sunset.addingTimeInterval(90 * m), .night)
        ]
        var a = Palette.night, b = Palette.night, f = 0.0
        if date <= keys.first!.0 || date >= keys.last!.0 {
            a = .night; b = .night
        } else {
            for i in 0..<(keys.count - 1) where date >= keys[i].0 && date < keys[i + 1].0 {
                a = keys[i].1; b = keys[i + 1].1
                f = date.timeIntervalSince(keys[i].0) / keys[i + 1].0.timeIntervalSince(keys[i].0)
            }
        }
        f = f * f * (3 - 2 * f)   // yumuşak geçiş
        var t = a.top.mix(b.top, f)
        var bo = a.bottom.mix(b.bottom, f)
        nightness = a.darkness * (1 - f) + b.darkness * f

        // Kapalı havada renkler grileşsin
        let gray = RGB(0.36, 0.39, 0.46).mix(RGB(0.12, 0.13, 0.17), nightness)
        switch weatherKind {
        case .cloudy, .fog: t = t.mix(gray, 0.55); bo = bo.mix(gray, 0.5)
        case .rain, .snow: t = t.mix(gray, 0.6); bo = bo.mix(gray, 0.55)
        case .storm: t = t.mix(RGB(0.08, 0.08, 0.12), 0.7); bo = bo.mix(gray, 0.6)
        case .partly: t = t.mix(gray, 0.15)
        case .clear: break
        }
        // Açık temada pastel
        if isLight {
            t = t.mix(RGB(1, 1, 1), 0.45)
            bo = bo.mix(RGB(1, 1, 1), 0.5)
        }
        top = t
        bottom = bo
    }

    static func kind(_ code: Int) -> Weather {
        switch code {
        case 0: return .clear
        case 1, 2: return .partly
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95...99: return .storm
        default: return .clear
        }
    }

    // MARK: Çizim

    func draw(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let rect = CGRect(origin: .zero, size: size)

        // 1) Gökyüzü
        gc.fill(Path(rect), with: .linearGradient(Gradient(colors: [top.color, bottom.color]),
                                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

        // 2) Yıldızlar ve kayan yıldız (gece, açık havada)
        let starVisibility = nightness * (weatherKind == .clear ? 1 : (weatherKind == .partly ? 0.6 : 0.1)) * (isLight ? 0.5 : 1)
        if starVisibility > 0.05 { drawStars(&gc, size: size, t: t, alpha: starVisibility) }

        // 3) Güneş ya da ay
        if isDay && sunProgress > -0.05 && sunProgress < 1.05 {
            drawSun(&gc, size: size, t: t)
        } else {
            drawMoon(&gc, size: size, t: t)
        }

        // 4) Uzak tepeler (derinlik)
        drawHills(&gc, size: size, t: t)

        // 5) Hava olayları
        switch weatherKind {
        case .partly: drawClouds(&gc, size: size, t: t, count: 3, darkness: 0)
        case .cloudy: drawClouds(&gc, size: size, t: t, count: 6, darkness: 0.2)
        case .fog: drawClouds(&gc, size: size, t: t, count: 3, darkness: 0.1); drawFog(&gc, size: size, t: t)
        case .rain: drawClouds(&gc, size: size, t: t, count: 5, darkness: 0.45); drawRain(&gc, size: size, t: t, heavy: false)
        case .snow: drawClouds(&gc, size: size, t: t, count: 4, darkness: 0.15); drawSnow(&gc, size: size, t: t)
        case .storm:
            drawClouds(&gc, size: size, t: t, count: 6, darkness: 0.65)
            drawRain(&gc, size: size, t: t, heavy: true)
            drawLightning(&gc, size: size, t: t)
        case .clear: break
        }
    }

    private func rnd(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i * 127 + salt * 311) * 12.9898) * 43758.5453
        return x - floor(x)
    }

    private func drawStars(_ gc: inout GraphicsContext, size: CGSize, t: Double, alpha: Double) {
        for i in 0..<70 {
            let x = rnd(i, 1) * size.width
            let y = rnd(i, 2) * size.height * 0.75
            let r = 0.6 + rnd(i, 3) * 1.3
            let tw = 0.35 + 0.65 * abs(sin(t * (0.6 + rnd(i, 4) * 1.8) + rnd(i, 5) * 6))
            gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                    with: .color(.white.opacity(alpha * tw * 0.9)))
        }
        // Kayan yıldız: ~11 sn'de bir, 0.9 sn sürer
        let cycle = 11.0
        let k = t.truncatingRemainder(dividingBy: cycle)
        if k < 0.9 {
            let n = Int(t / cycle)
            let p = k / 0.9
            let sx = size.width * (0.2 + rnd(n, 7) * 0.6), sy = size.height * (0.05 + rnd(n, 8) * 0.25)
            let head = CGPoint(x: sx + 140 * p, y: sy + 55 * p)
            var trail = Path()
            trail.move(to: CGPoint(x: head.x - 46, y: head.y - 18))
            trail.addLine(to: head)
            gc.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(alpha * (1 - p))]),
                                                   startPoint: CGPoint(x: head.x - 46, y: head.y - 18), endPoint: head),
                      style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }

    private func drawSun(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let p = min(max(sunProgress, 0), 1)
        let x = size.width * (0.08 + 0.84 * p)
        let y = size.height * (0.95 - 0.75 * sin(.pi * p))
        let c = CGPoint(x: x, y: y)
        let low = 1 - sin(.pi * p)                 // ufka yakınken turuncu
        let core = RGB(1, 0.95, 0.7).mix(RGB(1, 0.6, 0.35), low)
        let hidden = weatherKind == .cloudy || weatherKind == .rain || weatherKind == .storm || weatherKind == .fog
        let a = hidden ? 0.25 : 1.0

        gc.fill(Path(ellipseIn: CGRect(x: x - 160, y: y - 160, width: 320, height: 320)),
                with: .radialGradient(Gradient(colors: [core.color.opacity(0.55 * a), core.color.opacity(0)]),
                                      center: c, startRadius: 0, endRadius: 160))
        // Yavaşça dönen ışınlar
        if !hidden {
            for i in 0..<12 {
                let ang = Double(i) / 12 * 2 * .pi + t * 0.08
                var ray = Path()
                ray.move(to: c)
                ray.addLine(to: CGPoint(x: x + cos(ang - 0.05) * 130, y: y + sin(ang - 0.05) * 130))
                ray.addLine(to: CGPoint(x: x + cos(ang + 0.05) * 130, y: y + sin(ang + 0.05) * 130))
                ray.closeSubpath()
                gc.fill(ray, with: .radialGradient(Gradient(colors: [core.color.opacity(0.16), .clear]),
                                                   center: c, startRadius: 10, endRadius: 130))
            }
        }
        gc.fill(Path(ellipseIn: CGRect(x: x - 20, y: y - 20, width: 40, height: 40)),
                with: .radialGradient(Gradient(colors: [RGB(1, 1, 0.92).color.opacity(a), core.color.opacity(a)]),
                                      center: c, startRadius: 0, endRadius: 20))
    }

    private func drawMoon(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let c = CGPoint(x: size.width * 0.82, y: size.height * 0.32 + sin(t * 0.2) * 2)
        let hidden = weatherKind == .cloudy || weatherKind == .rain || weatherKind == .storm
        let a = (hidden ? 0.3 : 1.0) * (isLight ? 0.6 : 1)
        gc.fill(Path(ellipseIn: CGRect(x: c.x - 90, y: c.y - 90, width: 180, height: 180)),
                with: .radialGradient(Gradient(colors: [Color.white.opacity(0.18 * a), .clear]),
                                      center: c, startRadius: 0, endRadius: 90))
        let phase = MoonPhase.phase(at: Date())
        let R = 15.0
        gc.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
                with: .color(Color.white.opacity(0.12 * a)))
        // Basit evre: aydınlık disk + gölge diski kaydırılarak
        var lit = gc
        lit.clip(to: Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)))
        lit.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
                 with: .color(RGB(1, 0.97, 0.86).color.opacity(0.95 * a)))
        let shift = (phase < 0.5 ? -1.0 : 1.0) * 2 * R * (1 - abs(phase - 0.5) * 2)
        lit.fill(Path(ellipseIn: CGRect(x: c.x - R + shift, y: c.y - R, width: 2 * R, height: 2 * R)),
                 with: .color(top.mix(bottom, 0.3).color.opacity(0.92)))
    }

    private func drawHills(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let layers: [(height: Double, amp: Double, speed: Double, alpha: Double)] = [
            (0.22, 10, 0.015, 0.22), (0.13, 7, 0.03, 0.32)
        ]
        let shade = isLight ? RGB(0.55, 0.58, 0.68) : RGB(0.02, 0.03, 0.08)
        for (i, l) in layers.enumerated() {
            var p = Path()
            let baseY = size.height * (1 - l.height)
            p.move(to: CGPoint(x: 0, y: size.height))
            var x = 0.0
            while x <= size.width + 4 {
                let y = baseY
                    + sin(x / size.width * 2.6 * .pi + Double(i) * 1.7 + t * l.speed) * l.amp
                    + sin(x / size.width * 7.1 * .pi + Double(i)) * l.amp * 0.35
                p.addLine(to: CGPoint(x: x, y: y))
                x += 6
            }
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.closeSubpath()
            gc.fill(p, with: .color(shade.color.opacity(l.alpha + nightness * 0.2)))
        }
    }

    private func drawClouds(_ gc: inout GraphicsContext, size: CGSize, t: Double, count: Int, darkness: Double) {
        let base = isLight ? RGB(1, 1, 1) : RGB(0.92, 0.93, 0.97).mix(RGB(0.35, 0.37, 0.43), nightness)
        let tone = base.mix(RGB(0.25, 0.27, 0.32), darkness)
        gc.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            for i in 0..<count {
                let speed = 6 + rnd(i, 11) * 10
                let span = size.width + 260
                let x = (rnd(i, 12) * span + t * speed).truncatingRemainder(dividingBy: span) - 130
                let y = size.height * (0.12 + rnd(i, 13) * 0.45)
                let w = 110 + rnd(i, 14) * 90
                let alpha = (0.32 + rnd(i, 15) * 0.25) * (isLight ? 0.9 : 0.8)
                for j in 0..<5 {
                    let ox = (Double(j) - 2) * w * 0.18
                    let oy = sin(Double(j) * 1.3 + Double(i)) * 8 - (j == 2 ? 10 : 0)
                    let r = w * (0.22 + rnd(i * 5 + j, 16) * 0.12)
                    layer.fill(Path(ellipseIn: CGRect(x: x + ox - r, y: y + oy - r * 0.7, width: 2 * r, height: 1.4 * r)),
                               with: .color(tone.color.opacity(alpha)))
                }
            }
        }
    }

    private func drawRain(_ gc: inout GraphicsContext, size: CGSize, t: Double, heavy: Bool) {
        let n = heavy ? 140 : 85
        let color = (isLight ? RGB(0.35, 0.45, 0.6) : RGB(0.75, 0.82, 0.95)).color
        var path = Path()
        for i in 0..<n {
            let speed = 260 + rnd(i, 21) * 160
            let len = 9 + rnd(i, 22) * 9
            let x = (rnd(i, 23) * (size.width + 60) + t * 35).truncatingRemainder(dividingBy: size.width + 60) - 30
            let y = (rnd(i, 24) * (size.height + 40) + t * speed).truncatingRemainder(dividingBy: size.height + 40) - 20
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - len * 0.18, y: y - len))
        }
        gc.stroke(path, with: .color(color.opacity(heavy ? 0.45 : 0.35)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
    }

    private func drawSnow(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<70 {
            let speed = 14 + rnd(i, 31) * 22
            let r = 1 + rnd(i, 32) * 2.2
            let baseX = rnd(i, 33) * size.width
            let x = baseX + sin(t * (0.6 + rnd(i, 34)) + Double(i)) * 14
            let y = (rnd(i, 35) * (size.height + 20) + t * speed).truncatingRemainder(dividingBy: size.height + 20) - 10
            gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                    with: .color(Color.white.opacity(isLight ? 0.95 : 0.8)))
        }
    }

    private func drawFog(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        gc.drawLayer { layer in
            layer.addFilter(.blur(radius: 18))
            for i in 0..<4 {
                let y = size.height * (0.35 + Double(i) * 0.15)
                let x = sin(t * 0.05 + Double(i) * 1.9) * 80 - 60
                layer.fill(Path(roundedRect: CGRect(x: x, y: y, width: size.width + 120, height: 26), cornerRadius: 13),
                           with: .color(Color.white.opacity(isLight ? 0.35 : 0.13)))
            }
        }
    }

    private func drawLightning(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let cycle = 6.5
        let k = t.truncatingRemainder(dividingBy: cycle)
        // Çift çakma: 0-0.08 ve 0.18-0.28 arası
        let flash: Double
        if k < 0.08 { flash = 1 - k / 0.08 }
        else if k > 0.18 && k < 0.28 { flash = 0.7 * (1 - (k - 0.18) / 0.1) }
        else { flash = 0 }
        guard flash > 0 else { return }
        gc.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.white.opacity(0.35 * flash)))
        // Yıldırım çizgisi
        let n = Int(t / cycle)
        var x = size.width * (0.2 + rnd(n, 41) * 0.6)
        var y = 0.0
        var bolt = Path()
        bolt.move(to: CGPoint(x: x, y: y))
        while y < size.height * 0.75 {
            y += 14 + rnd(Int(y) + n, 42) * 14
            x += (rnd(Int(y) * 3 + n, 43) - 0.5) * 26
            bolt.addLine(to: CGPoint(x: x, y: y))
        }
        gc.stroke(bolt, with: .color(Color.white.opacity(0.9 * flash)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
    }
}

// MARK: - Renk yardımcıları

struct RGB {
    var r: Double, g: Double, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r; self.g = g; self.b = b
    }

    func mix(_ o: RGB, _ f: Double) -> RGB {
        let k = min(max(f, 0), 1)
        return RGB(r + (o.r - r) * k, g + (o.g - g) * k, b + (o.b - b) * k)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}

struct Palette {
    let top: RGB
    let bottom: RGB
    let darkness: Double

    static let night  = Palette(top: RGB(0.02, 0.04, 0.12), bottom: RGB(0.09, 0.09, 0.24), darkness: 1)
    static let dawn   = Palette(top: RGB(0.22, 0.20, 0.45), bottom: RGB(0.98, 0.60, 0.45), darkness: 0.35)
    static let day    = Palette(top: RGB(0.14, 0.42, 0.85), bottom: RGB(0.55, 0.78, 0.98), darkness: 0)
    static let golden = Palette(top: RGB(0.33, 0.24, 0.55), bottom: RGB(1.00, 0.55, 0.30), darkness: 0.15)
    static let dusk   = Palette(top: RGB(0.08, 0.08, 0.28), bottom: RGB(0.62, 0.28, 0.45), darkness: 0.6)
}
