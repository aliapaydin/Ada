import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

// Not: Bu dosyadaki view'larda @State yok ya da açık init var
// (macOS 27 SDK'da @State makrosu otomatik init'i gizleyebiliyor).

// MARK: - Yardımcılar

/// 0...1 aralığına normalleştir (grafikler için)
func normalized(_ values: [Double], sharedMax: Double? = nil) -> [Double] {
    guard let lo = values.min(), let hi = values.max() else { return [] }
    if let sharedMax { return values.map { sharedMax > 0 ? $0 / sharedMax : 0 } }
    let span = hi - lo
    return values.map { span > 0 ? ($0 - lo) / span : 0.5 }
}

// MARK: - Ay takvimi

struct MonthCalendarWidget: View {
    @ObservedObject var calendar: CalendarService
    let accent: Color

    private var monthDate: Date {
        Calendar.current.date(byAdding: .month, value: calendar.monthOffset, to: Date()) ?? Date()
    }

    private var monthTitle: String {
        monthDate.formatted(.dateTime.month(.wide).year().locale(TR.locale)).capitalized
    }

    var body: some View {
        let events = calendar.eventsByDay(inMonthOf: monthDate)
        WidgetCard(width: 236) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Button { withAnimation(.smooth(duration: 0.35)) { calendar.goToToday() } } label: {
                        Text(monthTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(calendar.monthOffset == 0 ? accent : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .help("Bugüne dön")
                    Spacer()
                    HStack(spacing: 0) {
                        HeaderIcon(symbol: "chevron.left", help: "Önceki ay") {
                            withAnimation(.smooth(duration: 0.35)) { calendar.shiftMonth(-1) }
                        }
                        HeaderIcon(symbol: "chevron.right", help: "Sonraki ay") {
                            withAnimation(.smooth(duration: 0.35)) { calendar.shiftMonth(1) }
                        }
                    }
                    .scaleEffect(0.85)
                }
                .frame(height: 20)

                ZStack {
                    MonthGrid(calendar: calendar, month: monthDate, events: events, accent: accent)
                        .id(calendar.monthOffset)
                        .transition(.asymmetric(
                            insertion: .move(edge: calendar.monthForward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: calendar.monthForward ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(height: 106)
                .clipped()

                Text(footer(events))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
        }
        .onHover { h in
            if !h { calendar.hoveredDay = nil }
        }
    }

    private func footer(_ events: [Int: [CalendarService.Item]]) -> String {
        if let day = calendar.hoveredDay {
            let list = events[day] ?? []
            let dayText = "\(day) \(monthDate.formatted(.dateTime.month(.abbreviated).locale(TR.locale)))"
            guard let first = list.first else { return "\(dayText) · etkinlik yok" }
            let time = first.allDay ? "Tüm gün" : first.start.formatted(.dateTime.hour().minute())
            let more = list.count > 1 ? " (+\(list.count - 1))" : ""
            return "\(dayText) · \(time) \(first.title)\(more)"
        }
        if calendar.status != .ok { return "Sağ üstteki oklarla ay değiştir" }
        return "Bir günün üstüne gel: etkinlikleri gör"
    }
}

struct MonthGrid: View {
    @ObservedObject var calendar: CalendarService
    let month: Date
    let events: [Int: [CalendarService.Item]]
    let accent: Color

    private let weekdays = ["Pt", "Sa", "Ça", "Pe", "Cu", "Ct", "Pz"]

    var body: some View {
        let cal = Calendar.current
        let interval = cal.dateInterval(of: .month, for: month)
        let first = interval?.start ?? month
        let dayCount = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (cal.component(.weekday, from: first) + 5) % 7      // Pazartesi = 0
        let isThisMonth = cal.isDate(month, equalTo: Date(), toGranularity: .month)
        let today = cal.component(.day, from: Date())
        let rows = Int(ceil(Double(lead + dayCount) / 7))

        VStack(spacing: 1) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(weekdays[i])
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(i >= 5 ? Color.primary.opacity(0.35) : Color.primary.opacity(0.5))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 12)

            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let day = row * 7 + col - lead + 1
                        if day >= 1 && day <= dayCount {
                            dayCell(day, weekend: col >= 5, isToday: isThisMonth && day == today)
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(height: 15)
            }
            Spacer(minLength: 0)
        }
    }

    private func dayCell(_ day: Int, weekend: Bool, isToday: Bool) -> some View {
        let dayEvents = events[day] ?? []
        let hovered = calendar.hoveredDay == day
        return Text("\(day)")
            .font(.system(size: 9.5, weight: isToday ? .bold : .medium).monospacedDigit())
            .foregroundStyle(isToday ? Color.white : (weekend ? Color.primary.opacity(0.5) : Color.primary.opacity(0.9)))
            .frame(width: 20, height: 14)
            .background {
                if isToday {
                    Capsule().fill(accent)
                } else if hovered {
                    Capsule().fill(Color.primary.opacity(0.18))
                }
            }
            .overlay(alignment: .bottom) {
                if !dayEvents.isEmpty && !isToday {
                    HStack(spacing: 1.5) {
                        ForEach(Array(dayEvents.prefix(3).enumerated()), id: \.offset) { _, ev in
                            Circle().fill(ev.color).frame(width: 2.5, height: 2.5)
                        }
                    }
                    .offset(y: 2.5)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onHover { h in
                if h { calendar.hoveredDay = day }
                else if calendar.hoveredDay == day { calendar.hoveredDay = nil }
            }
    }
}

// MARK: - Pano geçmişi

struct ClipboardWidget: View {
    @ObservedObject var clipboard: ClipboardHistory
    let accent: Color

    var body: some View {
        WidgetCard(width: 224) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Pano", systemImage: "doc.on.clipboard.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.blue)
                    Spacer()
                    if !clipboard.items.isEmpty {
                        Button("Temizle") { withAnimation(.smooth) { clipboard.clear() } }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                if clipboard.items.isEmpty {
                    Spacer()
                    Text("Kopyaladıkların burada birikir.\nTıkla, tekrar kopyalansın.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    Spacer()
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(clipboard.items) { item in
                                ClipRow(item: item, copied: clipboard.lastCopiedID == item.id, accent: accent) {
                                    withAnimation(.smooth) { clipboard.copy(item) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ClipRow: View {
    let item: ClipboardHistory.Item
    let copied: Bool
    let accent: Color
    let action: () -> Void
    @State private var hover = false

    init(item: ClipboardHistory.Item, copied: Bool, accent: Color, action: @escaping () -> Void) {
        self.item = item
        self.copied = copied
        self.accent = accent
        self.action = action
    }

    private var isLink: Bool {
        guard let t = item.text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return t.hasPrefix("http://") || t.hasPrefix("https://")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let image = item.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    Text("Görsel")
                        .font(.system(size: 10.5))
                } else {
                    Image(systemName: isLink ? "link" : "text.alignleft")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text((item.text ?? "").replacingOccurrences(of: "\n", with: " ").prefix(90))
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if copied {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(accent)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.12 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

// MARK: - Dosya rafı

struct ShelfWidget: View {
    @ObservedObject var shelf: ShelfStore
    let accent: Color
    var highlight = false

    var body: some View {
        WidgetCard(width: 214) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Label("Raf", systemImage: "tray.and.arrow.down.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.teal)
                    Spacer()
                    if !shelf.files.isEmpty {
                        HeaderIcon(symbol: "airplayaudio", help: "Hepsini AirDrop'la") { shelf.airDrop(shelf.files) }
                        HeaderIcon(symbol: "trash", help: "Rafı boşalt") { withAnimation(.smooth) { shelf.clear() } }
                    }
                }

                ZStack {
                    if shelf.files.isEmpty {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundStyle(shelf.isTargeted ? accent : Color.primary.opacity(0.25))
                            .overlay {
                                VStack(spacing: 4) {
                                    Image(systemName: "arrow.down.doc.fill")
                                        .font(.system(size: 20))
                                        .symbolEffect(.bounce, value: shelf.isTargeted)
                                    Text("Dosyaları buraya bırak")
                                        .font(.system(size: 10.5, weight: .medium))
                                }
                                .foregroundStyle(shelf.isTargeted ? accent : Color.secondary)
                            }
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(shelf.files, id: \.self) { url in
                                    ShelfItem(url: url, shelf: shelf)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .overlay {
                            if shelf.isTargeted {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(accent, lineWidth: 1.5)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(.smooth, value: shelf.files)
                .animation(.easeOut(duration: 0.15), value: shelf.isTargeted)

                if !shelf.files.isEmpty {
                    Text("Sürükleyip götür · çift tık aç · sağ tık seçenekler")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(accent, lineWidth: highlight || shelf.isTargeted ? 2 : 0)
                .shadow(color: accent.opacity(0.8), radius: highlight ? 10 : 0)
        }
        .scaleEffect(highlight && !shelf.isTargeted ? 1.04 : (shelf.isTargeted ? 1.06 : 1))
        .animation(.spring(duration: 0.4, bounce: 0.35), value: highlight)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: shelf.isTargeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $shelf.isTargeted) { providers in
            shelf.accept(providers)
            return true
        }
    }
}

struct ShelfItem: View {
    let url: URL
    @ObservedObject var shelf: ShelfStore

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 42, height: 42)
            Text(url.lastPathComponent)
                .font(.system(size: 9))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 58)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .contextMenu {
            Button("AirDrop ile gönder") { shelf.airDrop([url]) }
            Button("Finder'da göster") { shelf.reveal(url) }
            Button("Aç") { NSWorkspace.shared.open(url) }
            Divider()
            Button("Raftan kaldır") { withAnimation(.smooth) { shelf.remove(url) } }
        }
        .help(url.path)
    }
}

// MARK: - Ayna

struct CameraPreview: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.layer?.frame = nsView.bounds
    }
}

struct MirrorWidget: View {
    @ObservedObject var camera: CameraMirror

    var body: some View {
        WidgetCard(width: 204) {
            ZStack {
                if camera.status == .running {
                    CameraPreview(view: camera.previewView)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if camera.status == .starting {
                    ProgressView().controlSize(.small)
                } else if camera.cooldownEnd != nil {
                    MirrorCooldown(camera: camera)
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                Label("Ayna", systemImage: "sparkles")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.45)))
                    .padding(4)
            }
            .animation(.easeInOut(duration: 0.3), value: camera.status)
        }
        .onHover { camera.hoverChanged($0) }
        .onDisappear { camera.hoverChanged(false) }
    }

    @ViewBuilder private var placeholder: some View {
        VStack(spacing: 6) {
            Image(systemName: camera.status == .idle ? "person.crop.square" : "video.slash")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(statusText)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var statusText: String {
        switch camera.status {
        case .denied: return "Kamera izni yok\nSistem Ayarları › Gizlilik › Kamera"
        case .unavailable: return AdaSettings.isBundled ? "Kamera bulunamadı" : "Ayna için Ada'yı .app olarak çalıştır"
        default: return "Görmek için üstüne gel"
        }
    }
}

/// Kamera kapandıktan sonraki 10 saniyelik geri sayım
struct MirrorCooldown: View {
    @ObservedObject var camera: CameraMirror

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let remaining = max(0, (camera.cooldownEnd ?? context.date).timeIntervalSince(context.date))
            if remaining > 0 {
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.1), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: remaining / camera.cooldown)
                            .stroke(Color.cyan, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.1), value: remaining)
                        Text("\(Int(remaining.rounded(.up)))")
                            .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: Int(remaining.rounded(.up)))
                    }
                    .frame(width: 54, height: 54)
                    Text("Kamera dinleniyor")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .transition(.blurFade)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.square")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Görmek için üstüne gel")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .transition(.blurFade)
            }
        }
    }
}

// MARK: - Döviz ve altın

struct CurrencyWidget: View {
    @ObservedObject var currency: CurrencyService

    var body: some View {
        WidgetCard(width: 204) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label("Piyasa", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.green)
                    Spacer()
                    if let updated = currency.updated {
                        Text(updated, format: .dateTime.hour().minute())
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
                if currency.quotes.isEmpty {
                    if currency.failed {
                        EmptyState(icon: "wifi.exclamationmark", title: "Piyasa", subtitle: "Şu an alınamadı")
                    } else {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ForEach(currency.quotes) { q in
                        CurrencyRow(quote: q)
                    }
                    Spacer(minLength: 0)
                    Text("Kur: ECB günlük · Altın: anlık")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

struct CurrencyRow: View {
    let quote: CurrencyService.Quote

    private var color: Color {
        guard let change = quote.change else { return Color.primary.opacity(0.6) }
        return change >= 0 ? .green : .red
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(quote.title)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 62, alignment: .leading)
            if quote.history.count > 1 {
                Sparkline(values: normalized(quote.history))
                    .stroke(color, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                    .frame(width: 40, height: 14)
            } else {
                Image(systemName: "sparkle")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.yellow)
                    .frame(width: 40)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(quote.value.formatted(.number.precision(.fractionLength(2)).locale(TR.locale)))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                if let change = quote.change {
                    Text(String(format: "%@%.2f%%", change >= 0 ? "▲ " : "▼ ", abs(change)))
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(color)
                }
            }
        }
    }
}

// MARK: - Dünya saatleri

struct WorldClockWidget: View {
    @ObservedObject var settings: AdaSettings

    var body: some View {
        WidgetCard(width: 226) {
            TimelineView(.everyMinute) { context in
                let zones = Array(settings.worldClockZones.prefix(4))
                VStack(spacing: 7) {
                    if zones.isEmpty {
                        EmptyState(icon: "globe", title: "Şehir yok", subtitle: "Ayarlar › Widget'lar'dan ekle")
                    }
                    ForEach(zones, id: \.identifier) { zone in
                        WorldClockRow(zone: zone, date: context.date)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct WorldClockRow: View {
    let zone: TimeZone
    let date: Date

    private static let names: [String: String] = [
        "Istanbul": "İstanbul", "Cairo": "Kahire", "Manila": "Manila", "London": "Londra",
        "New_York": "New York", "Los_Angeles": "Los Angeles", "Berlin": "Berlin", "Paris": "Paris",
        "Tokyo": "Tokyo", "Dubai": "Dubai", "Riyadh": "Riyad", "Moscow": "Moskova", "Amsterdam": "Amsterdam",
        "Athens": "Atina", "Singapore": "Singapur", "Kolkata": "Kalküta", "Shanghai": "Şanghay", "Sydney": "Sidney"
    ]

    private var city: String {
        let raw = zone.identifier.components(separatedBy: "/").last ?? zone.identifier
        return Self.names[raw] ?? raw.replacingOccurrences(of: "_", with: " ")
    }

    private var hour: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.component(.hour, from: date)
    }

    private var isDay: Bool { (7..<19).contains(hour) }

    private var sky: [Color] {
        switch hour {
        case 5..<7: return [Color(red: 0.98, green: 0.6, blue: 0.4), Color(red: 0.45, green: 0.4, blue: 0.75)]
        case 7..<17: return [Color(red: 0.35, green: 0.7, blue: 1), Color(red: 0.2, green: 0.45, blue: 0.9)]
        case 17..<20: return [Color(red: 1, green: 0.55, blue: 0.3), Color(red: 0.6, green: 0.25, blue: 0.55)]
        default: return [Color(red: 0.1, green: 0.12, blue: 0.3), Color(red: 0.02, green: 0.03, blue: 0.1)]
        }
    }

    private var diffText: String {
        let diff = Double(zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 3600
        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = .current
        var zoneCal = Calendar(identifier: .gregorian)
        zoneCal.timeZone = zone
        let dayDiff = zoneCal.component(.day, from: date) - localCal.component(.day, from: date)
        let dayText = dayDiff > 0 ? " · yarın" : (dayDiff < 0 ? " · dün" : "")
        if diff == 0 { return "Aynı saat" + dayText }
        let sign = diff > 0 ? "+" : "−"
        let value = abs(diff).truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(abs(diff))) : String(format: "%.1f", abs(diff))
        return "\(sign)\(value) sa\(dayText)"
    }

    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom))
                .frame(width: 34, height: 26)
                .overlay {
                    Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 11))
                }
            VStack(alignment: .leading, spacing: 0) {
                Text(city).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(diffText).font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: TR.locale, timeZone: zone)))
                .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
        }
    }
}

// MARK: - METAR

struct MetarWidget: View {
    @ObservedObject var metar: MetarService
    let accent: Color

    private func categoryColor(_ c: String) -> Color {
        switch c {
        case "VFR": return .green
        case "MVFR": return .blue
        case "IFR": return .red
        case "LIFR": return .purple
        default: return .gray
        }
    }

    var body: some View {
        WidgetCard(width: 216) {
            if let r = metar.report {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text(r.station)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                        if !r.category.isEmpty {
                            Text(r.category)
                                .font(.system(size: 8.5, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(categoryColor(r.category).opacity(0.85)))
                        }
                        Spacer()
                        if let t = r.time {
                            Text(t, style: .relative)
                                .font(.system(size: 8.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    HStack(spacing: 10) {
                        WindRose(direction: r.windDirection, variable: r.variable, accent: accent)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(windText(r))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                            Text("Görüş \(r.visibilityKm)")
                            if let q = r.qnh { Text("QNH \(q)") }
                            if let t = r.temperature, let d = r.dewpoint { Text("\(t)° / \(d)°") }
                        }
                        .font(.system(size: 10))
                    }
                    Text(r.clouds.isEmpty ? "Bulut bildirilmemiş" : r.clouds.joined(separator: "  "))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(r.raw)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            } else if metar.failed {
                EmptyState(icon: "airplane", title: "METAR", subtitle: "Rapor alınamadı")
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func windText(_ r: MetarService.Report) -> String {
        if r.windSpeed == 0 { return "Rüzgâr sakin" }
        let dir = r.variable ? "VRB" : String(format: "%03d°", r.windDirection ?? 0)
        let gust = r.gust.map { " G\($0)" } ?? ""
        return "\(dir) \(r.windSpeed)\(gust) kt"
    }
}

struct WindRose: View {
    let direction: Int?
    let variable: Bool
    let accent: Color

    var body: some View {
        ZStack {
            Circle().fill(Color.primary.opacity(0.05))
            Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
            ForEach(Array(["K", "D", "G", "B"].enumerated()), id: \.offset) { i, letter in
                Text(letter)
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(0.4))
                    .offset(y: -21)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
            if let direction, !variable {
                // Ok rüzgârın estiği yönü gösterir (geldiği yönün tersi)
                Image(systemName: "location.north.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(accent)
                    .rotationEffect(.degrees(Double(direction) + 180))
                    .animation(.spring(duration: 0.8, bounce: 0.3), value: direction)
            } else {
                Text(variable ? "VRB" : "—")
                    .font(.system(size: 9, weight: .bold))
            }
        }
    }
}

// MARK: - Ağ hızı

struct NetworkWidget: View {
    @ObservedObject var network: NetworkMonitor

    var body: some View {
        let peak = max(network.downHistory.max() ?? 0, network.upHistory.max() ?? 0, 1)
        WidgetCard(width: 186) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label("Ağ", systemImage: "network")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.cyan)
                    Spacer()
                    Text(network.interface)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.cyan)
                    Text(NetworkMonitor.format(network.down))
                        .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                }
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.circle.fill").foregroundStyle(Color.pink)
                    Text(NetworkMonitor.format(network.up))
                        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                }
                ZStack {
                    Sparkline(values: normalized(network.downHistory, sharedMax: peak), closed: true)
                        .fill(LinearGradient(colors: [Color.cyan.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    Sparkline(values: normalized(network.downHistory, sharedMax: peak))
                        .stroke(Color.cyan, lineWidth: 1.4)
                    Sparkline(values: normalized(network.upHistory, sharedMax: peak))
                        .stroke(Color.pink.opacity(0.85), lineWidth: 1.2)
                }
                .frame(height: 30)
                .animation(.smooth, value: network.downHistory)
                Text(network.ip)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }
}

// MARK: - Pomodoro

struct PomodoroWidget: View {
    @ObservedObject var pomodoro: PomodoroController

    var body: some View {
        WidgetCard(width: 176) {
            VStack(spacing: 6) {
                HStack {
                    Text(pomodoro.phase.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(pomodoro.phase.color)
                        .contentTransition(.opacity)
                    Spacer()
                    Text("🍅 \(pomodoro.completedToday)")
                        .font(.system(size: 10, weight: .semibold))
                        .contentTransition(.numericText())
                }
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: pomodoro.progress)
                        .stroke(pomodoro.phase.color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: pomodoro.phase.color.opacity(0.6), radius: 6)
                        .animation(.linear(duration: 0.5), value: pomodoro.remaining)
                    Text(pomodoro.label)
                        .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: pomodoro.label)
                }
                .frame(width: 78, height: 78)
                HStack(spacing: 8) {
                    ControlButton(symbol: "arrow.counterclockwise", size: 11) { pomodoro.reset() }
                    ControlButton(symbol: pomodoro.running ? "pause.fill" : "play.fill", size: 15, prominent: true) { pomodoro.toggle() }
                    ControlButton(symbol: "forward.end.fill", size: 11) { pomodoro.skip() }
                }
            }
            .animation(.smooth, value: pomodoro.phase)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Su

struct WaterWidget: View {
    @ObservedObject var water: WaterTracker
    @ObservedObject var settings: AdaSettings

    var body: some View {
        WidgetCard(width: 150) {
            VStack(spacing: 6) {
                HStack {
                    Label("Su", systemImage: "drop.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.cyan)
                    Spacer()
                    Text("\(water.count)/\(settings.waterGoal)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                WaterGlass(progress: water.progress)
                    .frame(width: 54, height: 72)
                    .onTapGesture { withAnimation(.smooth(duration: 0.6)) { water.add() } }
                    .help("Bir bardak ekle")
                HStack(spacing: 6) {
                    ControlButton(symbol: "minus", size: 10) { withAnimation(.smooth(duration: 0.6)) { water.undo() } }
                    ControlButton(symbol: "plus", size: 13, prominent: true) { withAnimation(.smooth(duration: 0.6)) { water.add() } }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct WaterGlass: View {
    let progress: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                WaveShape(progress: progress, phase: t * 2.2)
                    .fill(LinearGradient(colors: [Color.cyan, Color.blue], startPoint: .top, endPoint: .bottom))
                    .opacity(0.9)
                WaveShape(progress: progress, phase: t * 1.6 + 1.3)
                    .fill(Color.cyan.opacity(0.35))
                GlassShape().stroke(Color.primary.opacity(0.45), lineWidth: 1.5)
            }
            .clipShape(GlassShape())
            .overlay(GlassShape().stroke(Color.primary.opacity(0.45), lineWidth: 1.5))
        }
    }
}

struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = rect.width * 0.12
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - 6))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - inset - 6, y: rect.maxY),
                       control: CGPoint(x: rect.maxX - inset, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + inset + 6, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + inset, y: rect.maxY - 6),
                       control: CGPoint(x: rect.minX + inset, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct WaveShape: Shape {
    var progress: Double
    var phase: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard progress > 0 else { return p }
        let level = rect.maxY - rect.height * CGFloat(min(progress, 1))
        let amplitude: CGFloat = progress >= 1 ? 1 : 3
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        while x <= rect.maxX {
            let rel = Double((x - rect.minX) / rect.width)
            let y = level + amplitude * CGFloat(sin(rel * .pi * 2 + phase))
            p.addLine(to: CGPoint(x: x, y: y))
            x += 2
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Uygulama başlatıcı

struct LaunchApp: Identifiable {
    let id: String
    let url: URL
    let name: String
}

@MainActor
func launchApps(for bundleIDs: [String]) -> [LaunchApp] {
    bundleIDs.compactMap { id in
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return LaunchApp(id: id, url: url, name: name)
    }
}

struct LauncherWidget: View {
    @ObservedObject var settings: AdaSettings

    var body: some View {
        let apps = Array(launchApps(for: settings.launcherApps).prefix(8))
        WidgetCard(width: 206) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Uygulamalar", systemImage: "square.grid.3x3.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.purple)
                if apps.isEmpty {
                    Text("Ayarlar › Widget'lar'dan uygulama ekle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 6), count: 4), spacing: 8) {
                        ForEach(apps) { app in
                            LaunchIcon(app: app)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct LaunchIcon: View {
    let app: LaunchApp
    @State private var hover = false
    @State private var bounce = 0

    init(app: LaunchApp) {
        self.app = app
    }

    private var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.id }
    }

    var body: some View {
        Button {
            bounce += 1
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        } label: {
            VStack(spacing: 2) {
                if let icon = AppIconCache.icon(for: app.id) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 34, height: 34)
                        .scaleEffect(hover ? 1.15 : 1)
                        .offset(y: hover ? -2 : 0)
                        .shadow(color: .black.opacity(hover ? 0.5 : 0), radius: 6, y: 3)
                        .symbolEffect(.bounce, value: bounce)
                }
                Circle()
                    .fill(Color.primary.opacity(isRunning ? 0.8 : 0))
                    .frame(width: 3, height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.2)) { hover = h } }
        .help(app.name)
    }
}

// MARK: - Günün sözü

struct QuoteWidget: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let quote = Quotes.forToday(offset: model.quoteOffset)
        WidgetCard(width: 236) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [Color.pink, model.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Spacer()
                    HeaderIcon(symbol: "arrow.triangle.2.circlepath", help: "Başka bir söz") {
                        withAnimation(.smooth(duration: 0.45)) { model.quoteOffset += 1 }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(quote.text)
                        .font(.system(size: 13, weight: .medium, design: .serif))
                        .lineSpacing(2)
                        .lineLimit(5)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Text("— \(quote.author)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .id(model.quoteOffset)
                .transition(.blurFade.combined(with: .offset(y: 6)))
            }
        }
    }
}

// MARK: - GitHub

struct GitHubWidget: View {
    @ObservedObject var github: GitHubService

    private func color(_ level: Int) -> Color {
        switch level {
        case 0: return Color.primary.opacity(0.08)
        case 1: return Color(red: 0.05, green: 0.27, blue: 0.16)
        case 2: return Color(red: 0.0, green: 0.43, blue: 0.2)
        case 3: return Color(red: 0.15, green: 0.65, blue: 0.25)
        default: return Color(red: 0.22, green: 0.83, blue: 0.33)
        }
    }

    var body: some View {
        WidgetCard(width: 264) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.green)
                    Text(github.user.isEmpty ? "GitHub" : "@\(github.user)")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    if github.streak > 0 {
                        Text("🔥 \(github.streak) gün")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                if github.columns.isEmpty {
                    if github.failed {
                        EmptyState(icon: "exclamationmark.triangle", title: "GitHub", subtitle: "Kullanıcı bulunamadı ya da bağlantı yok")
                    } else {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    HStack(alignment: .top, spacing: 2.5) {
                        ForEach(Array(github.columns.enumerated()), id: \.offset) { _, week in
                            VStack(spacing: 2.5) {
                                ForEach(week) { day in
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(color(day.level))
                                        .frame(width: 9, height: 9)
                                        .help("\(day.date): \(day.count) katkı")
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Text("Son \(github.weeks) haftada \(github.total) katkı")
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach(0..<5, id: \.self) { l in
                                RoundedRectangle(cornerRadius: 1.5).fill(color(l)).frame(width: 7, height: 7)
                            }
                        }
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}
