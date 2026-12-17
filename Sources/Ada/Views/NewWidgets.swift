import SwiftUI

// Not: @State kullanan view'larda açık init var (macOS 27 SDK'da @State makrosu).

// MARK: - Sıradaki toplantı

struct MeetingWidget: View {
    @ObservedObject var calendar: CalendarService
    let accent: Color

    var body: some View {
        WidgetCard(width: 222) {
            TimelineView(.periodic(from: .now, by: 20)) { context in
                if calendar.status != .ok {
                    EmptyState(icon: "calendar.badge.exclamationmark", title: "Sıradaki toplantı",
                               subtitle: calendar.status == .unavailable ? "Ada'yı .app olarak çalıştır" : "Takvim izni gerekli")
                } else if let meeting = calendar.nextMeeting {
                    content(meeting, now: context.date)
                } else {
                    EmptyState(icon: "cup.and.saucer.fill", title: "Toplantı yok", subtitle: "Önümüzdeki 24 saat boş 🎉")
                }
            }
        }
    }

    private func content(_ m: CalendarService.Item, now: Date) -> some View {
        let started = m.start <= now
        let minutes = Int((started ? m.end : m.start).timeIntervalSince(now) / 60)
        let soon = !started && minutes <= 5
        let countdown: String = {
            if started { return "Sürüyor · \(minutes) dk kaldı" }
            if minutes < 60 { return "\(max(minutes, 0)) dk sonra" }
            return "\(minutes / 60) sa \(minutes % 60) dk sonra"
        }()

        return VStack(alignment: .leading, spacing: 5) {
            Label("Sıradaki toplantı", systemImage: "video.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(accent)
            Text(m.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
            Text("\(m.start.formatted(.dateTime.hour().minute())) – \(m.end.formatted(.dateTime.hour().minute()))")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(countdown)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(soon ? Color.orange : (started ? Color.green : Color.primary))
                .symbolEffect(.pulse, isActive: soon)
            Spacer(minLength: 0)
            if let url = m.joinURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Katıl · \(Self.service(url))", systemImage: "video.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(soon || started ? Color.green : accent))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            } else if let location = m.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    static func service(_ url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        if host.contains("teams") { return "Teams" }
        if host.contains("zoom") { return "Zoom" }
        if host.contains("meet.google") { return "Meet" }
        if host.contains("webex") { return "Webex" }
        return "Bağlantı"
    }
}

// MARK: - Renk seçici

struct ColorPickerWidget: View {
    @ObservedObject var palette: ColorPalette

    var body: some View {
        WidgetCard(width: 214) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Renk seçici", systemImage: "eyedropper.halffull")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.pink)
                    Spacer()
                    if let copied = palette.lastCopied {
                        Text("\(copied) kopyalandı")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .transition(.blurFade)
                    }
                }
                Button { palette.pick() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eyedropper").font(.system(size: 13, weight: .bold))
                        Text("Ekrandan renk al").font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(LinearGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple],
                                                              startPoint: .leading, endPoint: .trailing)))
                    .foregroundStyle(Color.white)
                    .shadow(color: .pink.opacity(0.35), radius: 6, y: 2)
                }
                .buttonStyle(.plain)

                if palette.colors.isEmpty {
                    Text("Aldığın renkler burada birikir; tıkla, HEX kopyalansın.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 6), count: 4), spacing: 6) {
                        ForEach(Array(palette.colors.prefix(8)), id: \.self) { hex in
                            ColorSwatch(hex: hex, copied: palette.lastCopied == hex) { palette.copy(hex) }
                                .contextMenu {
                                    Button("HEX kopyala (\(hex))") { palette.copy(hex) }
                                    Button("RGB kopyala") { palette.copyRGB(hex) }
                                    Divider()
                                    Button("Paletten sil") { withAnimation(.smooth) { palette.remove(hex) } }
                                }
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.spring(duration: 0.4, bounce: 0.3), value: palette.colors)
                }
                Spacer(minLength: 0)
            }
            .animation(.smooth, value: palette.lastCopied)
        }
    }
}

struct ColorSwatch: View {
    let hex: String
    let copied: Bool
    let action: () -> Void
    @State private var hover = false

    init(hex: String, copied: Bool, action: @escaping () -> Void) {
        self.hex = hex
        self.copied = copied
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: ColorPalette.color(hex) ?? .gray))
                .frame(width: 42, height: 28)
                .overlay {
                    if copied {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                    } else if hover {
                        Text(String(hex.dropFirst()))
                            .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    }
                }
                .foregroundStyle(ColorPalette.isLight(hex) ? Color.black : Color.white)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
                .scaleEffect(hover ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
        .help(hex)
    }
}

// MARK: - Kestirmeler

struct ShortcutsWidget: View {
    @ObservedObject var shortcuts: ShortcutsService
    @ObservedObject var settings: AdaSettings

    var body: some View {
        let names = settings.shortcutNames.isEmpty ? Array(shortcuts.all.prefix(6)) : settings.shortcutNames
        WidgetCard(width: 214) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Kestirmeler", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.purple)
                if names.isEmpty {
                    Text(shortcuts.all.isEmpty ? "Kestirme bulunamadı.\nKestirmeler uygulamasından oluştur." : "Ayarlar › Widget'lar'dan seç")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(Array(names.prefix(6)), id: \.self) { name in
                            ShortcutButton(name: name,
                                           running: shortcuts.running == name,
                                           done: shortcuts.lastResult?.name == name ? shortcuts.lastResult?.ok : nil) {
                                shortcuts.run(name)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct ShortcutButton: View {
    let name: String
    let running: Bool
    let done: Bool?
    let action: () -> Void
    @State private var hover = false

    init(name: String, running: Bool, done: Bool?, action: @escaping () -> Void) {
        self.name = name
        self.running = running
        self.done = done
        self.action = action
    }

    private var tint: Color {
        let palette: [Color] = [.purple, .pink, .orange, .blue, .teal, .indigo, .green, .red]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    private var symbol: String {
        if running { return "hourglass" }
        if let done { return done ? "checkmark.circle.fill" : "xmark.octagon.fill" }
        return "bolt.fill"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: running)
                Text(name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.gradient).opacity(hover ? 1 : 0.85))
            .foregroundStyle(Color.white)
            .scaleEffect(hover ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
        .help(name)
    }
}

// MARK: - Tepemdeki uçaklar

struct FlightsWidget: View {
    @ObservedObject var flights: FlightService
    let accent: Color

    var body: some View {
        WidgetCard(width: 286) {
            HStack(spacing: 10) {
                RadarView(planes: flights.planes, radius: flights.radiusKm, accent: Color.cyan)
                    .frame(width: 120, height: 120)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Label("Tepemde", systemImage: "airplane")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.cyan)
                        Spacer()
                        HeaderIcon(symbol: "arrow.clockwise", help: "Yenile") { flights.refresh() }
                    }
                    if flights.planes.isEmpty {
                        Text(flights.status ?? "Gökyüzü taranıyor…")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(flights.planes.prefix(4))) { plane in
                            PlaneRow(plane: plane)
                        }
                    }
                    Spacer(minLength: 0)
                    if let updated = flights.updated {
                        HStack(spacing: 3) {
                            Text("\(flights.planes.count) uçak ·")
                            Text(updated, style: .relative)
                        }
                        .font(.system(size: 8.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    }
                }
            }
        }
    }
}

struct PlaneRow: View {
    let plane: FlightService.Plane

    private var altitude: String {
        plane.altitudeFt >= 10000 ? "FL\(plane.altitudeFt / 100)" : "\(plane.altitudeFt) ft"
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "airplane")
                .font(.system(size: 9))
                .rotationEffect(.degrees(plane.heading - 90))
                .foregroundStyle(Color.cyan)
                .frame(width: 12)
            Text(plane.callsign)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(altitude)
                .font(.system(size: 9.5).monospacedDigit())
            Image(systemName: plane.verticalRate > 1 ? "arrow.up.right" : (plane.verticalRate < -1 ? "arrow.down.right" : "arrow.right"))
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(plane.verticalRate > 1 ? Color.green : (plane.verticalRate < -1 ? Color.orange : Color.secondary))
            Text("\(Int(plane.distanceKm)) km")
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
        .help("\(plane.callsign) · \(plane.country) · \(plane.speedKt) kt")
    }
}

/// Dönen tarama çizgisiyle mini radar; uçaklar tarama geçtikçe parlar
struct RadarView: View {
    let planes: [FlightService.Plane]
    let radius: Double
    let accent: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let R = min(size.width, size.height) / 2 - 2
                let sweep = (t * 75).truncatingRemainder(dividingBy: 360)   // pusula derecesi

                func point(_ bearing: Double, _ r: Double) -> CGPoint {
                    let a = (bearing - 90) * .pi / 180
                    return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                }

                // Zemin
                gc.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
                        with: .radialGradient(Gradient(colors: [accent.opacity(0.18), accent.opacity(0.04)]),
                                              center: c, startRadius: 0, endRadius: R))
                for i in 1...3 {
                    let r = R * Double(i) / 3
                    gc.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                              with: .color(accent.opacity(0.25)), lineWidth: 0.8)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: c.x - R, y: c.y)); cross.addLine(to: CGPoint(x: c.x + R, y: c.y))
                cross.move(to: CGPoint(x: c.x, y: c.y - R)); cross.addLine(to: CGPoint(x: c.x, y: c.y + R))
                gc.stroke(cross, with: .color(accent.opacity(0.15)), lineWidth: 0.6)

                // Tarama yelpazesi
                var wedge = Path()
                wedge.move(to: c)
                var a = sweep - 45
                while a <= sweep {
                    wedge.addLine(to: point(a, R))
                    a += 3
                }
                wedge.closeSubpath()
                gc.fill(wedge, with: .linearGradient(Gradient(colors: [accent.opacity(0), accent.opacity(0.4)]),
                                                     startPoint: point(sweep - 45, R * 0.7),
                                                     endPoint: point(sweep, R * 0.7)))
                var line = Path()
                line.move(to: c)
                line.addLine(to: point(sweep, R))
                gc.stroke(line, with: .color(accent.opacity(0.9)), lineWidth: 1.2)

                // Uçaklar
                for plane in planes {
                    let r = min(1, plane.distanceKm / radius) * R
                    let p = point(plane.bearing, r)
                    var diff = (sweep - plane.bearing).truncatingRemainder(dividingBy: 360)
                    if diff < 0 { diff += 360 }
                    let glow = 0.35 + 0.65 * exp(-diff / 70)
                    gc.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
                            with: .color(accent.opacity(glow * 0.25)))
                    gc.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                            with: .color(accent.opacity(glow)))
                    // Gidiş yönü çizgisi
                    var tail = Path()
                    let hd = (plane.heading - 90) * .pi / 180
                    tail.move(to: p)
                    tail.addLine(to: CGPoint(x: p.x + cos(hd) * 7, y: p.y + sin(hd) * 7))
                    gc.stroke(tail, with: .color(accent.opacity(glow * 0.8)), lineWidth: 1)
                }

                // Merkez: sen
                gc.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(.white))
                gc.draw(Text("K").font(.system(size: 7, weight: .bold)).foregroundStyle(accent.opacity(0.7)),
                        at: CGPoint(x: c.x, y: c.y - R + 6))
            }
        }
    }
}

// MARK: - Gökyüzü (ay evresi, gün doğumu / batımı)

struct SkyWidget: View {
    @ObservedObject var weather: WeatherService

    var body: some View {
        WidgetCard(width: 226) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let phase = MoonPhase.phase(at: context.date)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        MoonView(phase: phase)
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(MoonPhase.name(phase))
                                .font(.system(size: 12, weight: .semibold))
                            Text("%\(Int((MoonPhase.illumination(phase) * 100).rounded())) aydınlık")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    if let sunrise = weather.current?.sunrise, let sunset = weather.current?.sunset {
                        let total = sunset.timeIntervalSince(sunrise)
                        let progress = total > 0 ? context.date.timeIntervalSince(sunrise) / total : 0
                        SunArc(progress: progress)
                            .frame(height: 40)
                        HStack {
                            Label(sunrise.formatted(.dateTime.hour().minute()), systemImage: "sunrise.fill")
                            Spacer()
                            Text("\(Int(total) / 3600) sa \((Int(total) % 3600) / 60) dk")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label(sunset.formatted(.dateTime.hour().minute()), systemImage: "sunset.fill")
                        }
                        .font(.system(size: 9.5, weight: .medium))
                        .symbolRenderingMode(.multicolor)
                    } else {
                        Text("Gün doğumu için hava durumu şehrini ayarla")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct MoonView: View {
    let phase: Double

    var body: some View {
        Canvas { gc, size in
            let R = min(size.width, size.height) / 2 - 3
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disk = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R))

            // Parlama + karanlık yüz
            gc.fill(Path(ellipseIn: CGRect(x: c.x - R - 3, y: c.y - R - 3, width: 2 * R + 6, height: 2 * R + 6)),
                    with: .radialGradient(Gradient(colors: [Color.yellow.opacity(0.18), .clear]),
                                          center: c, startRadius: R * 0.8, endRadius: R + 3))
            gc.fill(disk, with: .color(Color.gray.opacity(0.25)))

            // Aydınlık kısım: büyüyen ayda sağda, küçülende solda
            let waxing = phase < 0.5
            let p = waxing ? phase : 1 - phase
            let rx = R * cos(p * 2 * .pi)
            var lit = Path()
            var theta = -Double.pi / 2
            lit.move(to: CGPoint(x: c.x, y: c.y - R))
            while theta <= .pi / 2 {                       // dış kenar (yarım daire)
                lit.addLine(to: CGPoint(x: c.x + R * cos(theta), y: c.y + R * sin(theta)))
                theta += 0.05
            }
            theta = .pi / 2
            while theta >= -.pi / 2 {                      // sınır çizgisi (elips)
                lit.addLine(to: CGPoint(x: c.x + rx * cos(theta), y: c.y + R * sin(theta)))
                theta -= 0.05
            }
            lit.closeSubpath()
            if !waxing {
                lit = lit.applying(CGAffineTransform(translationX: -c.x, y: 0)
                    .concatenating(CGAffineTransform(scaleX: -1, y: 1))
                    .concatenating(CGAffineTransform(translationX: c.x, y: 0)))
            }
            gc.fill(lit, with: .linearGradient(Gradient(colors: [Color(white: 1), Color(red: 1, green: 0.94, blue: 0.78)]),
                                               startPoint: CGPoint(x: c.x, y: c.y - R), endPoint: CGPoint(x: c.x, y: c.y + R)))

            // Krater lekeleri
            gc.clip(to: lit)
            for (dx, dy, r) in [(-0.3, -0.25, 0.18), (0.25, 0.1, 0.13), (-0.05, 0.35, 0.1), (0.35, -0.35, 0.08)] {
                gc.fill(Path(ellipseIn: CGRect(x: c.x + dx * R - r * R, y: c.y + dy * R - r * R, width: 2 * r * R, height: 2 * r * R)),
                        with: .color(Color.gray.opacity(0.18)))
            }
        }
    }
}

struct SunArc: View {
    let progress: Double

    var body: some View {
        Canvas { gc, size in
            let base = size.height - 4
            let h = size.height - 10
            func pt(_ f: Double) -> CGPoint {
                CGPoint(x: 6 + (size.width - 12) * f, y: base - h * sin(.pi * f))
            }
            var arc = Path()
            arc.move(to: pt(0))
            var f = 0.0
            while f <= 1 { arc.addLine(to: pt(f)); f += 0.02 }
            gc.stroke(arc, with: .color(Color.primary.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: base))
            horizon.addLine(to: CGPoint(x: size.width, y: base))
            gc.stroke(horizon, with: .color(Color.primary.opacity(0.2)), lineWidth: 1)

            if progress > 0 && progress < 1 {
                var done = Path()
                done.move(to: pt(0))
                var g = 0.0
                while g <= progress { done.addLine(to: pt(g)); g += 0.02 }
                gc.stroke(done, with: .color(Color.orange.opacity(0.8)), lineWidth: 1.6)
                let s = pt(progress)
                gc.fill(Path(ellipseIn: CGRect(x: s.x - 10, y: s.y - 10, width: 20, height: 20)),
                        with: .radialGradient(Gradient(colors: [Color.yellow.opacity(0.6), .clear]), center: s, startRadius: 0, endRadius: 10))
                gc.fill(Path(ellipseIn: CGRect(x: s.x - 4.5, y: s.y - 4.5, width: 9, height: 9)), with: .color(.yellow))
            }
        }
    }
}

// MARK: - Cihaz pilleri

struct DevicesWidget: View {
    @ObservedObject var devices: DeviceBatteryService
    @ObservedObject var stats: SystemStats

    var body: some View {
        WidgetCard(width: 232) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Cihazlar", systemImage: "battery.100percent.bolt")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.green)
                    Spacer()
                    HeaderIcon(symbol: "arrow.clockwise", help: "Yenile") { devices.refresh() }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        if let level = stats.battery {
                            DeviceRow(symbol: "laptopcomputer", name: "MacBook",
                                      levels: [(label: stats.charging ? "⚡︎" : "", value: level)])
                        }
                        ForEach(devices.devices) { d in
                            DeviceRow(symbol: DeviceBatteryService.symbol(for: d.kind, name: d.name), name: d.name, levels: d.levels)
                        }
                        if devices.diskTotal > 0 {
                            let usedRatio = 1 - devices.diskFree / devices.diskTotal
                            HStack(spacing: 8) {
                                Image(systemName: "internaldrive.fill").font(.system(size: 12)).frame(width: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text("Disk").font(.system(size: 10.5, weight: .semibold))
                                        Spacer()
                                        Text(String(format: "%.0f GB boş", devices.diskFree / 1_000_000_000))
                                            .font(.system(size: 9.5).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    ProgressBar(value: usedRatio, tint: usedRatio > 0.9 ? .red : .blue)
                                        .frame(height: 4)
                                }
                            }
                        }
                        if devices.devices.isEmpty {
                            Text("Bağlı Bluetooth cihazı yok")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }
}

struct DeviceRow: View {
    let symbol: String
    let name: String
    let levels: [(label: String, value: Int)]

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                HStack(spacing: 8) {
                    ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                        HStack(spacing: 3) {
                            if !level.label.isEmpty {
                                Text(level.label).font(.system(size: 8.5)).foregroundStyle(.secondary)
                            }
                            MiniBattery(value: level.value).frame(width: 20, height: 9)
                            Text("%\(level.value)").font(.system(size: 9.5).monospacedDigit())
                        }
                    }
                }
            }
        }
    }
}

struct MiniBattery: View {
    let value: Int

    private var color: Color { value <= 15 ? .red : (value <= 35 ? .orange : .green) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2.5).stroke(Color.primary.opacity(0.4), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color)
                    .frame(width: max(0, (geo.size.width - 3) * CGFloat(value) / 100))
                    .padding(1.5)
            }
        }
    }
}

// MARK: - Haber başlıkları

struct NewsWidget: View {
    @ObservedObject var news: NewsService

    var body: some View {
        WidgetCard(width: 270) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Haberler", systemImage: "newspaper.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.orange)
                    Spacer()
                    HeaderIcon(symbol: "arrow.clockwise", help: "Yenile") { news.refresh() }
                }
                if news.headlines.isEmpty {
                    Text(news.failed ? "Haber kaynaklarına ulaşılamadı" : "Başlıklar yükleniyor…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                } else {
                    // 3'erli sayfalar halinde 8 saniyede bir kayar
                    TimelineView(.periodic(from: .now, by: 8)) { context in
                        let pages = max(1, Int(ceil(Double(news.headlines.count) / 3)))
                        let page = Int(context.date.timeIntervalSinceReferenceDate / 8) % pages
                        let slice = Array(news.headlines.dropFirst(page * 3).prefix(3))
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(slice) { item in
                                HeadlineRow(item: item)
                            }
                        }
                        .id(page)
                        .transition(.blurFade.combined(with: .offset(y: 8)))
                        .animation(.smooth(duration: 0.5), value: page)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct HeadlineRow: View {
    let item: NewsService.Headline
    @State private var hover = false

    init(item: NewsService.Headline) {
        self.item = item
    }

    var body: some View {
        Button {
            if let url = URL(string: item.link) { NSWorkspace.shared.open(url) }
        } label: {
            HStack(alignment: .top, spacing: 6) {
                Circle().fill(Color.orange).frame(width: 4, height: 4).padding(.top, 5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .underline(hover)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 3) {
                        Text(item.source).lineLimit(1)
                        if let date = item.date {
                            Text("·")
                            Text(date, style: .relative)
                        }
                    }
                    .font(.system(size: 8.5))
                    .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Geri sayım (Zamanlayıcı sekmesi)

struct CountdownDaysPanel: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: CountdownStore
    let accent: Color

    var body: some View {
        ZStack {
            if model.countdownEditing {
                CountdownEditor(store: store, accent: accent) {
                    withAnimation(.spring(duration: 0.4, bounce: 0.2)) { model.countdownEditing = false }
                }
                .transition(.blurFade.combined(with: .scale(scale: 0.96)))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.sorted) { event in
                            CountdownCard(event: event, accent: accent) {
                                withAnimation(.spring(duration: 0.35, bounce: 0.2)) { store.remove(event.id) }
                            }
                            .transition(.blurFade.combined(with: .scale(scale: 0.9)))
                        }
                        AddCountdownCard(accent: accent) {
                            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { model.countdownEditing = true }
                        }
                    }
                    .padding(.horizontal, 2)
                    .animation(.spring(duration: 0.4, bounce: 0.25), value: store.events)
                }
                .transition(.blurFade)
            }
        }
    }
}

struct AddCountdownCard: View {
    let accent: Color
    let action: () -> Void
    @State private var hover = false

    init(accent: Color, action: @escaping () -> Void) {
        self.accent = accent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(accent.opacity(hover ? 0.22 : 0.12)))
                Text("Geri sayım ekle")
                    .font(.system(size: 11, weight: .semibold))
                Text("isim · simge · tarih")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 120, height: 140)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hover ? 0.25 : 0.12),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            )
            .contentShape(Rectangle())
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.smooth(duration: 0.2)) { hover = h } }
    }
}

struct CountdownCard: View {
    let event: CountdownEvent
    let accent: Color
    let onDelete: () -> Void
    @State private var hover = false

    init(event: CountdownEvent, accent: Color, onDelete: @escaping () -> Void) {
        self.event = event
        self.accent = accent
        self.onDelete = onDelete
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .frame(width: 140, height: 140)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(6)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { h in withAnimation(.smooth(duration: 0.2)) { hover = h } }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let left = event.date.timeIntervalSince(now)
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: event.progress)
                    .stroke(AngularGradient(colors: [accent.opacity(0.4), accent], center: .center),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if let symbol = event.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(accent)
                } else {
                    Text(event.emoji).font(.system(size: 22))
                }
            }
            .frame(width: 50, height: 50)

            remaining(left: left, now: now)

            Text(event.title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Text(event.hasTime
                 ? event.date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(TR.locale))
                 : event.date.formatted(.dateTime.day().month(.abbreviated).year().locale(TR.locale)))
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func remaining(left: TimeInterval, now: Date) -> some View {
        if left <= 0 {
            Text(event.daysLeft == 0 ? "Bugün! 🎉" : "Geçti")
                .font(.system(size: 17, weight: .bold, design: .rounded))
        } else if left < 86400 {
            Text(CountdownEvent.remainingText(to: event.date, now: now))
                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(countsDown: true))
                .foregroundStyle(accent)
        } else {
            let days = Int(left) / 86400
            let hours = (Int(left) % 86400) / 3600
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(days)")
                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text("gün")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                if hours > 0 && days < 30 {
                    Text("\(hours)")
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    Text("sa")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Adanın içinden yeni geri sayım: isim, simge, gün / ay / saat
struct CountdownEditor: View {
    let store: CountdownStore
    let accent: Color
    let onClose: () -> Void

    @State private var title = ""
    @State private var symbol = "gift.fill"
    @State private var day: Int
    @State private var month: Int
    @State private var hour: Int
    @State private var minute: Int

    static let symbols = ["gift.fill", "birthday.cake.fill", "airplane", "beach.umbrella.fill", "heart.fill",
                          "party.popper.fill", "star.fill", "graduationcap.fill", "briefcase.fill", "car.fill",
                          "soccerball", "music.note", "gamecontroller.fill", "house.fill", "flag.checkered", "sparkles"]

    init(store: CountdownStore, accent: Color, onClose: @escaping () -> Void) {
        self.store = store
        self.accent = accent
        self.onClose = onClose
        let next = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        let c = Calendar.current.dateComponents([.day, .month], from: next)
        _day = State(initialValue: c.day ?? 1)
        _month = State(initialValue: c.month ?? 1)
        _hour = State(initialValue: 9)
        _minute = State(initialValue: 0)
    }

    /// Seçilen gün/ay/saatin bir sonraki gerçekleşmesi
    private var target: Date {
        let cal = Calendar.current
        let now = Date()
        var year = cal.component(.year, from: now)
        for _ in 0..<2 {
            var comps = DateComponents(year: year, month: month, day: 1, hour: hour, minute: minute)
            let range = cal.date(from: comps).flatMap { cal.range(of: .day, in: .month, for: $0) }
            comps.day = min(day, range?.count ?? 28)
            if let d = cal.date(from: comps), d > now { return d }
            year += 1
        }
        return now
    }

    private var monthName: String {
        let names = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
        return names[(month - 1 + 12) % 12]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(accent.opacity(0.16)))
                    .symbolEffect(.bounce, value: symbol)
                TextField("Geri sayım adı (ör. Tatil)", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .frame(width: 190, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Self.symbols, id: \.self) { sym in
                            Button {
                                withAnimation(.snappy) { symbol = sym }
                            } label: {
                                Image(systemName: sym)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(symbol == sym ? accent : Color.primary.opacity(0.7))
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(symbol == sym ? accent.opacity(0.25) : Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                ValueStepper(label: "Gün", value: "\(day)", accent: accent,
                             minus: { day = day <= 1 ? 31 : day - 1 },
                             plus: { day = day >= 31 ? 1 : day + 1 })
                ValueStepper(label: "Ay", value: monthName, accent: accent,
                             minus: { month = month <= 1 ? 12 : month - 1 },
                             plus: { month = month >= 12 ? 1 : month + 1 })
                ValueStepper(label: "Saat", value: String(format: "%02d", hour), accent: accent,
                             minus: { hour = (hour + 23) % 24 },
                             plus: { hour = (hour + 1) % 24 })
                ValueStepper(label: "Dakika", value: String(format: "%02d", minute), accent: accent,
                             minus: { minute = (minute + 55) % 60 },
                             plus: { minute = (minute + 5) % 60 })
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(target.formatted(.dateTime.day().month(.wide).year().weekday(.wide).hour().minute().locale(TR.locale)))
                        .font(.system(size: 10.5, weight: .medium))
                    Text(CountdownEvent.remainingText(to: target) + " kaldı")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accent)
                }
                Spacer(minLength: 0)
                Chip("Vazgeç") { onClose() }
                Chip("Kaydet", tint: accent) {
                    let name = title.trimmingCharacters(in: .whitespaces)
                    store.add(title: name.isEmpty ? "Geri sayım" : name, symbol: symbol, date: target)
                    onClose()
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

/// − değer + kutusu
struct ValueStepper: View {
    let label: String
    let value: String
    let accent: Color
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                stepButton("minus", minus)
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                    .frame(minWidth: 38)
                stepButton("plus", plus)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private func stepButton(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(accent)
                .frame(width: 22, height: 22)
                .background(Circle().fill(accent.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}
