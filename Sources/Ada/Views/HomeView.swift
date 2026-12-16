import SwiftUI
import UniformTypeIdentifiers

// MARK: - Ana sayfa (widget'lar)

struct HomeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings: AdaSettings
    @ObservedObject var media: MediaController
    let ns: Namespace.ID

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if media.track != nil && !model.editingWidgets {
                        NowPlayingCard(model: model, media: media, ns: ns)
                            .transition(.blurFade.combined(with: .scale(scale: 0.9)))
                    }
                    ForEach(settings.widgets) { kind in
                        EditableWidget(kind: kind,
                                       editing: model.editingWidgets,
                                       isDragging: model.draggingWidget == kind,
                                       model: model,
                                       settings: settings) {
                            widget(kind)
                        }
                        .id(kind.rawValue)
                        .transition(.blurFade.combined(with: .scale(scale: 0.85)))
                    }
                    if settings.widgets.isEmpty && media.track == nil {
                        WidgetCard(width: 260) {
                            EmptyState(icon: "square.grid.2x2",
                                       title: "Widget yok",
                                       subtitle: "Ayarlar › Widget'lar'dan ekleyebilirsin")
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
                .animation(.spring(duration: 0.4, bounce: 0.25), value: settings.widgets)
                .animation(settings.animationStyle.animation, value: media.track == nil)
                .animation(.smooth(duration: 0.3), value: model.editingWidgets)
            }
            .overlay {
                if model.editingWidgets && model.draggingWidget != nil {
                    HStack {
                        EdgeScrollZone(direction: -1) { step(-1, proxy) }
                        Spacer()
                        EdgeScrollZone(direction: 1) { step(1, proxy) }
                    }
                    .transition(.opacity)
                }
            }
            .onChange(of: model.draggingWidget) { _, dragging in
                if let dragging, let i = settings.widgets.firstIndex(of: dragging) {
                    model.dragScrollIndex = i
                }
            }
            .onAppear {
                if model.focusShelf { scrollToShelf(proxy) }
            }
            .onChange(of: model.focusShelf) { _, focus in
                if focus { scrollToShelf(proxy) }
            }
        }
    }

    /// Sürüklerken kenara gelince widget'lar arasında kaydır
    private func step(_ direction: Int, _ proxy: ScrollViewProxy) {
        let widgets = settings.widgets
        guard !widgets.isEmpty else { return }
        let next = min(max(model.dragScrollIndex + direction, 0), widgets.count - 1)
        model.dragScrollIndex = next
        withAnimation(.smooth(duration: 0.3)) {
            proxy.scrollTo(widgets[next].rawValue, anchor: direction > 0 ? .trailing : .leading)
        }
    }

    private func scrollToShelf(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            withAnimation(.smooth(duration: 0.45)) {
                proxy.scrollTo(WidgetKind.shelf.rawValue, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func widget(_ kind: WidgetKind) -> some View {
        switch kind {
        case .clock: ClockWidget(accent: model.accent)
        case .weather: WeatherWidget(weather: model.weather)
        case .calendar: CalendarWidget(calendar: model.calendar, accent: model.accent)
        case .battery: BatteryWidget(stats: model.stats)
        case .system: SystemWidget(stats: model.stats, accent: model.accent)
        case .note: NoteWidget(settings: settings)
        case .month: MonthCalendarWidget(calendar: model.calendar, accent: model.accent)
        case .clipboard: ClipboardWidget(clipboard: model.clipboard, accent: model.accent)
        case .shelf: ShelfWidget(shelf: model.shelf, accent: model.accent, highlight: model.focusShelf)
        case .mirror: MirrorWidget(camera: model.camera)
        case .currency: CurrencyWidget(currency: model.currency)
        case .worldClock: WorldClockWidget(settings: settings)
        case .metar: MetarWidget(metar: model.metar, accent: model.accent)
        case .network: NetworkWidget(network: model.network)
        case .water: WaterWidget(water: model.water, settings: settings)
        case .launcher: LauncherWidget(settings: settings)
        case .quote: QuoteWidget(model: model)
        case .github: GitHubWidget(github: model.github)
        case .meeting: MeetingWidget(calendar: model.calendar, accent: model.accent)
        case .colorPicker: ColorPickerWidget(palette: model.palette)
        case .shortcuts: ShortcutsWidget(shortcuts: model.shortcuts, settings: settings)
        case .flights: FlightsWidget(flights: model.flights, accent: model.accent)
        case .sky: SkyWidget(weather: model.weather)
        case .devices: DevicesWidget(devices: model.devices, stats: model.stats)
        case .news: NewsWidget(news: model.news)
        }
    }
}

// MARK: - Düzenleme modu (titreme, sürükle-bırak sıralama, kaldırma)

struct EditableWidget<Content: View>: View {
    let kind: WidgetKind
    let editing: Bool
    let isDragging: Bool
    let model: IslandModel
    let settings: AdaSettings
    let content: Content

    init(kind: WidgetKind, editing: Bool, isDragging: Bool, model: IslandModel, settings: AdaSettings,
         @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.editing = editing
        self.isDragging = isDragging
        self.model = model
        self.settings = settings
        self.content = content()
    }

    private var seed: Double {
        Double(WidgetKind.allCases.firstIndex(of: kind) ?? 0) * 1.37
    }

    var body: some View {
        content
            .allowsHitTesting(!editing)   // düzenlerken widget içi tıklamalar sürüklemeyi bozmasın
            .modifier(Jiggle(active: editing && !isDragging, seed: seed))
            .opacity(isDragging ? 0.35 : 1)
            .scaleEffect(isDragging ? 0.92 : 1)
            .overlay(alignment: .topLeading) {
                if editing {
                    Button {
                        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
                            settings.widgets.removeAll { $0 == kind }
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.red)
                            .font(.system(size: 17))
                            .shadow(color: .black.opacity(0.5), radius: 3)
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
                    .help("Kaldır")
                }
            }
            .contentShape(Rectangle())
            .modifier(ReorderModifier(enabled: editing, kind: kind, model: model, settings: settings))
            .animation(.spring(duration: 0.35, bounce: 0.3), value: editing)
            .animation(.smooth(duration: 0.2), value: isDragging)
    }
}

/// Sürükleme sırasında kenarda bekleyince kaydırma yapan görünmez bölge
struct EdgeScrollZone: View {
    let direction: Int
    let onStep: @MainActor () -> Void

    var body: some View {
        LinearGradient(colors: [Color.primary.opacity(0.12), .clear],
                       startPoint: direction < 0 ? .leading : .trailing,
                       endPoint: direction < 0 ? .trailing : .leading)
            .frame(width: 46)
            .overlay {
                Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onDrop(of: [UTType.text], delegate: EdgeDropDelegate(onStep: onStep))
    }
}

@MainActor
final class EdgeScroller {
    static let shared = EdgeScroller()
    private var timer: Timer?

    func start(_ step: @escaping @MainActor () -> Void) {
        stop()
        step()
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { _ in
            MainActor.assumeIsolated { step() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

struct EdgeDropDelegate: DropDelegate {
    let onStep: @MainActor () -> Void

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated { EdgeScroller.shared.start(onStep) }
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated { EdgeScroller.shared.stop() }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { EdgeScroller.shared.stop() }
        return true
    }
}

struct Jiggle: ViewModifier {
    let active: Bool
    let seed: Double

    // Yapı hep aynı kalır (yalnızca genlik değişir); böylece sürükleme sırasında
    // view yeniden yaratılıp sürükleme kopmaz.
    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let amp = active ? 1.0 : 0.0
            content
                .rotationEffect(.degrees(sin(t * 13 + seed) * 1.2 * amp))
                .offset(y: sin(t * 9 + seed * 1.7) * 0.7 * amp)
        }
    }
}

struct ReorderModifier: ViewModifier {
    let enabled: Bool
    let kind: WidgetKind
    let model: IslandModel
    let settings: AdaSettings

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrag {
                    MainActor.assumeIsolated { model.draggingWidget = kind }
                    return NSItemProvider(object: kind.rawValue as NSString)
                }
                .onDrop(of: [UTType.text], delegate: WidgetDropDelegate(target: kind, model: model, settings: settings))
        } else {
            content
        }
    }
}

struct WidgetDropDelegate: DropDelegate {
    let target: WidgetKind
    let model: IslandModel
    let settings: AdaSettings

    func validateDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { model.draggingWidget != nil }
    }

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated {
            guard let dragging = model.draggingWidget, dragging != target,
                  let from = settings.widgets.firstIndex(of: dragging),
                  let to = settings.widgets.firstIndex(of: target) else { return }
            withAnimation(.spring(duration: 0.38, bounce: 0.3)) {
                settings.widgets.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            withAnimation(.smooth(duration: 0.25)) { model.draggingWidget = nil }
        }
        return true
    }
}

// MARK: - Kart kabı

struct WidgetCard<Content: View>: View {
    let width: CGFloat
    let content: Content
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cardStyle) private var style

    init(width: CGFloat = 150, @ViewBuilder content: () -> Content) {
        self.width = width
        self.content = content()
    }

    var body: some View {
        content
            .padding(12)
            .frame(width: width, height: 168, alignment: .topLeading)
            .background {
                if scheme == .light {
                    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                    shape
                        .fill(.ultraThinMaterial)
                        .opacity(style.blur)
                        .overlay(shape.fill(Color.white.opacity(min(1, 0.3 + style.darkness * 0.9 + (hover ? 0.1 : 0)))))
                        .shadow(color: .black.opacity(hover ? 0.12 : 0.07), radius: hover ? 10 : 6, y: 3)
                } else {
                    // Buzlu cam: bulanık zemin + koyu ton + üstte hafif ışık
                    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                    shape
                        .fill(.ultraThinMaterial)
                        .opacity(style.blur)                // buzlu cam miktarı (ayarlardan)
                        .overlay(shape.fill(Color.black.opacity(max(0, style.darkness - (hover ? 0.06 : 0)))))
                        .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(hover ? 0.10 : 0.07), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.primary.opacity(scheme == .light ? 0.08 : 0.16),
                                                          Color.primary.opacity(0.03)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .scaleEffect(hover ? 1.015 : 1)
            .onHover { h in withAnimation(.snappy(duration: 0.2)) { hover = h } }
    }
}

// MARK: - Şimdi çalıyor

struct NowPlayingCard: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    let ns: Namespace.ID

    var body: some View {
        WidgetCard(width: 220) {
            if let track = media.track {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 10) {
                        ArtworkView(image: media.artwork, size: 58, corner: 13, accent: model.accent)
                            .matchedGeometryEffect(id: "artwork", in: ns)
                            .shadow(color: model.accent.opacity(0.5), radius: 10, y: 4)
                            .onTapGesture { model.tab = .media }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(2)
                            Text(track.artist)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    SourceBadge(source: track.source, bundleID: track.bundleID)
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        let pos = media.position(at: context.date)
                        ProgressBar(value: track.duration > 0 ? pos / track.duration : 0, tint: model.accent)
                            .frame(height: 4)
                    }
                    .frame(height: 4)
                    HStack(spacing: 14) {
                        ControlButton(symbol: "backward.fill", size: 12) { media.previous() }
                        ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 16, prominent: true) { media.playPause() }
                        ControlButton(symbol: "forward.fill", size: 12) { media.next() }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Saat

struct ClockWidget: View {
    let accent: Color

    var body: some View {
        WidgetCard {
            TimelineView(.animation(minimumInterval: 0.1, paused: false)) { context in
                VStack(spacing: 8) {
                    AnalogClock(date: context.date, accent: accent)
                    VStack(spacing: 1) {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(TR.locale)))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct AnalogClock: View {
    let date: Date
    let accent: Color

    var body: some View {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1_000_000_000
        let m = Double(c.minute ?? 0) + s / 60
        let h = Double((c.hour ?? 0) % 12) + m / 60

        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.primary.opacity(0.12), Color.primary.opacity(0.03)],
                                     center: .center, startRadius: 0, endRadius: 40))
            Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            ForEach(0..<12, id: \.self) { i in
                Capsule()
                    .fill(Color.primary.opacity(i % 3 == 0 ? 0.75 : 0.25))
                    .frame(width: i % 3 == 0 ? 2 : 1.5, height: i % 3 == 0 ? 7 : 4)
                    .offset(y: -30)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            hand(width: 3.5, length: 17, angle: h * 30, color: Color.primary)
            hand(width: 2.5, length: 25, angle: m * 6, color: Color.primary.opacity(0.9))
            hand(width: 1.2, length: 29, angle: s * 6, color: accent)
            Circle().fill(accent).frame(width: 6, height: 6)
        }
        .frame(width: 74, height: 74)
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Double, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(angle))
    }
}

// MARK: - Hava durumu

struct WeatherWidget: View {
    @ObservedObject var weather: WeatherService

    var body: some View {
        WidgetCard {
            if let w = weather.current {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(w.city)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "location.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: w.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 36))
                        .symbolEffect(.bounce, value: w.code)
                        .frame(height: 46)
                    Text("\(Int(w.temperature.rounded()))°")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .contentTransition(.numericText())
                    Text(w.summary)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("↑ \(Int(w.high.rounded()))°   ↓ \(Int(w.low.rounded()))°")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            } else if weather.failed {
                EmptyState(icon: "wifi.exclamationmark", title: "Hava durumu", subtitle: "Şu an alınamadı")
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Takvim

struct CalendarWidget: View {
    @ObservedObject var calendar: CalendarService
    let accent: Color

    var body: some View {
        WidgetCard(width: 200) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Date().formatted(.dateTime.day()))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                    Text(Date().formatted(.dateTime.weekday(.wide).locale(TR.locale)).capitalized)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                switch calendar.status {
                case .ok:
                    if calendar.events.isEmpty {
                        Text("Yaklaşan etkinlik yok 🎉")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(calendar.events.prefix(3)) { event in
                            EventRow(event: event)
                        }
                    }
                case .denied:
                    Text("Takvim izni yok.\nSistem Ayarları › Gizlilik › Takvimler")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Text("Takvim için Ada'yı build-app.sh ile .app olarak çalıştır.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                case .unknown:
                    ProgressView().controlSize(.small)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct EventRow: View {
    let event: CalendarService.Item

    var body: some View {
        HStack(spacing: 7) {
            Capsule()
                .fill(event.color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var timeText: String {
        if event.allDay { return "Tüm gün" }
        let now = Date()
        if event.start <= now {
            return "Şimdi · \(event.end.formatted(.dateTime.hour().minute())) bitiş"
        }
        let prefix = Calendar.current.isDateInTomorrow(event.start) ? "Yarın " : ""
        return prefix + event.start.formatted(.dateTime.hour().minute())
            + " – " + event.end.formatted(.dateTime.hour().minute())
    }
}

// MARK: - Pil

struct BatteryWidget: View {
    @ObservedObject var stats: SystemStats

    var body: some View {
        WidgetCard {
            VStack(spacing: 10) {
                if let level = stats.battery {
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.1), lineWidth: 9)
                        Circle()
                            .trim(from: 0, to: Double(level) / 100)
                            .stroke(AngularGradient(colors: [color(level).opacity(0.6), color(level)], center: .center),
                                    style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: color(level).opacity(0.5), radius: 6)
                            .animation(.smooth, value: level)
                        VStack(spacing: 1) {
                            Image(systemName: stats.charging ? "bolt.fill" : (stats.onAC ? "powerplug.fill" : "battery.75percent"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(stats.charging ? Color.yellow : Color.primary.opacity(0.8))
                                .symbolEffect(.pulse, isActive: stats.charging)
                            Text("%\(level)")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .contentTransition(.numericText())
                        }
                    }
                    .frame(width: 86, height: 86)
                    Text(statusText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                } else {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Color.green)
                    Text("Güç adaptörü")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func color(_ level: Int) -> Color {
        if stats.charging { return .green }
        if level <= 15 { return .red }
        if level <= 35 { return .orange }
        return .green
    }

    private var statusText: String {
        if stats.charging { return "Şarj oluyor" }
        if stats.onAC { return "Prize takılı" }
        if let m = stats.minutesRemaining {
            return m >= 60 ? "\(m / 60) sa \(m % 60) dk kaldı" : "\(m) dk kaldı"
        }
        return "Pilde"
    }
}

// MARK: - Sistem

struct SystemWidget: View {
    @ObservedObject var stats: SystemStats
    let accent: Color

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 5) {
                Label("CPU", systemImage: "cpu")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("%\(Int((stats.cpu * 100).rounded()))")
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.snappy, value: Int(stats.cpu * 100))
                ZStack {
                    Sparkline(values: stats.cpuHistory, closed: true)
                        .fill(LinearGradient(colors: [Color.orange.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    Sparkline(values: stats.cpuHistory)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 28)
                .animation(.smooth, value: stats.cpuHistory)

                Label("RAM", systemImage: "memorychip")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                ProgressBar(value: stats.memUsed / max(stats.memTotal, 1), tint: .mint)
                    .frame(height: 5)
                Text(String(format: "%.1f / %.0f GB", stats.memUsed / 1_073_741_824, stats.memTotal / 1_073_741_824))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Hızlı not

struct NoteWidget: View {
    @ObservedObject var settings: AdaSettings

    var body: some View {
        WidgetCard(width: 200) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Hızlı not", systemImage: "note.text")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.yellow)
                TextEditor(text: $settings.noteText)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
            }
        }
    }
}
