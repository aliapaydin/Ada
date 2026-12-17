import SwiftUI

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings: AdaSettings
    @ObservedObject var media: MediaController
    @ObservedObject var timer: TimerController
    @ObservedObject var pomodoro: PomodoroController
    @ObservedObject var stopwatch: StopwatchController
    let ns: Namespace.ID

    private var size: CGSize {
        model.expanded ? model.expandedSize : model.collapsedSize
    }

    private var shape: NotchShape {
        model.expanded
            ? NotchShape(topRadius: 14, bottomRadius: 32)
            : NotchShape(topRadius: model.collapsedEar, bottomRadius: 12)
    }

    private var anim: Animation { settings.animationStyle.animation }

    /// Açık tema yalnızca ada açıkken: kapalıyken notch'la kaynaşması için hep siyah
    private var lightExpanded: Bool { model.isLight && model.expanded }

    private var showBackdrop: Bool {
        model.expanded && model.tab == .home && settings.dynamicBackdrop
    }

    private var showGlow: Bool {
        model.expanded && settings.artworkGlow && media.track != nil && !showBackdrop
            && (model.tab == .media || model.tab == .home)
    }

    var body: some View {
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            shape.fill(LinearGradient(colors: [Color(white: 0.995), Color(red: 0.93, green: 0.94, blue: 0.965)],
                                      startPoint: .top, endPoint: .bottom))
                .opacity(lightExpanded ? 1 : 0)

            if showBackdrop {
                HomeBackdrop(weather: model.weather, isLight: lightExpanded)
                    .transition(.opacity.animation(.easeInOut(duration: 0.6)))
            }

            if showGlow {
                GlowBackground(color: model.accent,
                               image: model.tab == .media ? media.artwork : nil,
                               isLight: lightExpanded)
                    .transition(.opacity)
            }

            content
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .overlay {
            if lightExpanded {
                shape.stroke(Color.black.opacity(0.08), lineWidth: 1)
            }
        }
        .shadow(color: .black.opacity(model.expanded ? (lightExpanded ? 0.22 : 0.55) : 0), radius: 22, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay {
            NotchCrabLayer(model: model, crab: model.crab, settings: settings)
        }
        .foregroundStyle(.primary)
        .environment(\.colorScheme, lightExpanded ? .light : .dark)
        .environment(\.cardStyle, CardStyle(darkness: settings.cardDarkness, blur: settings.cardBlur))
        .animation(.easeInOut(duration: 0.35), value: lightExpanded)
        .animation(anim, value: model.expanded)
        .animation(anim, value: model.hasLiveActivity)
        .animation(anim, value: model.system.current)
        .animation(anim, value: model.tab)
        .animation(.easeInOut(duration: 0.8), value: media.artworkColor)
    }

    @ViewBuilder
    private var content: some View {
        if model.expanded {
            ExpandedView(model: model, settings: settings, media: media, timer: timer,
                         pomodoro: pomodoro, stopwatch: stopwatch, ns: ns)
                .transition(.asymmetric(
                    insertion: AnyTransition.blurFade
                        .combined(with: .scale(scale: 0.94, anchor: .top))
                        .animation(anim.delay(0.06)),
                    removal: AnyTransition.blurFade.animation(.easeOut(duration: 0.14))))
        } else if model.hasLiveActivity {
            CollapsedActivity(model: model, media: media, timer: timer,
                              pomodoro: pomodoro, stopwatch: stopwatch, ns: ns)
                .transition(AnyTransition.blurFade.animation(.easeInOut(duration: 0.25)))
        }
    }
}

// MARK: - Arka plan parlaması

struct GlowBackground: View {
    let color: Color
    let image: NSImage?
    var isLight = false

    var body: some View {
        ZStack {
            if let image {
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: 60)
                            .saturation(1.5)
                            .opacity(isLight ? 0.3 : 0.4)
                    }
                    .clipped()
                    .transition(.opacity)
            }
            RadialGradient(colors: [color.opacity(isLight ? 0.22 : 0.38), .clear],
                           center: UnitPoint(x: 0.5, y: 1.15),
                           startRadius: 10, endRadius: 380)
            let top = isLight ? Color(white: 0.99) : Color.black
            LinearGradient(colors: [top.opacity(0.9), top.opacity(0)],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Notch şekli (üstte dışa kıvrılan kulaklar, altta yuvarlak köşeler)

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = topRadius, b = bottomRadius
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Kapalı hal: canlı aktivite

struct CollapsedActivity: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var timer: TimerController
    @ObservedObject var pomodoro: PomodoroController
    @ObservedObject var stopwatch: StopwatchController
    let ns: Namespace.ID

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: model.sideSlot)
            Color.clear.frame(width: model.notchSize.width + model.collapsedEar * 2)
            trailing.frame(width: model.sideSlot)
        }
        .frame(height: model.notchSize.height)
    }

    @ViewBuilder private var leading: some View {
        if let activity = model.shownSystemActivity {
            Image(systemName: activity.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(activity.color)
                .symbolEffect(.bounce, value: activity.id)
                .symbolEffect(.pulse, isActive: activity.ongoing)
                .transition(.blurFade)
                .id(activity.id)
        } else if timer.isRunning {
            Image(systemName: "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(model.accent)
                .symbolEffect(.pulse)
        } else if pomodoro.running {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(pomodoro.phase.color)
                .symbolEffect(.pulse)
        } else if stopwatch.running {
            Image(systemName: "stopwatch")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.yellow)
                .symbolEffect(.pulse)
        }
    }

    @ViewBuilder private var trailing: some View {
        if let activity = model.shownSystemActivity {
            SystemActivityTrailing(activity: activity)
                .transition(.blurFade)
                .id(activity.id)
        } else if timer.isRunning {
            Text(timer.label)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(model.accent)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: timer.label)
        } else if pomodoro.running {
            Text(pomodoro.label)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(pomodoro.phase.color)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: pomodoro.label)
        } else if stopwatch.running {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(StopwatchController.format(stopwatch.elapsed(at: context.date), centiseconds: false))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.yellow)
            }
        }
    }
}

/// Sistem olayının sağ kulağı: pil, yazı ya da simge
struct SystemActivityTrailing: View {
    let activity: SystemActivity

    var body: some View {
        if let level = activity.battery {
            VStack(spacing: 1) {
                BatteryGlyph(level: level, charging: activity.charging,
                             color: level <= 0.2 && !activity.charging ? .red : (activity.charging ? .green : .white))
                if let text = activity.text {
                    Text(text)
                        .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        } else if let text = activity.text {
            Text(text)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(activity.color)
        } else if let symbol = activity.trailingSymbol {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(symbol.hasPrefix("xmark") ? Color.secondary : (symbol == "ellipsis" ? activity.color : Color.green))
                .symbolEffect(.variableColor.iterative, isActive: symbol == "ellipsis")
        }
    }
}

// MARK: - Açık hal

struct ExpandedView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings: AdaSettings
    @ObservedObject var media: MediaController
    @ObservedObject var timer: TimerController
    @ObservedObject var pomodoro: PomodoroController
    @ObservedObject var stopwatch: StopwatchController
    let ns: Namespace.ID

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(model: model, ns: ns)
                .frame(height: model.notchSize.height)

            ZStack {
                switch model.tab {
                case .home:
                    HomeView(model: model, settings: settings, media: media, ns: ns)
                        .transition(.blurFade)
                case .media:
                    MediaView(model: model, media: media, ns: ns)
                        .transition(.blurFade)
                case .timer:
                    TimerView(model: model, timer: timer, pomodoro: pomodoro, stopwatch: stopwatch, ns: ns)
                        .transition(.blurFade)
                case .downloads:
                    DownloadsView(model: model, store: model.downloads)
                        .transition(.blurFade)
                case .inbox:
                    InboxView(model: model)
                        .transition(.blurFade)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 10)
            .padding(.bottom, 18)
        }
        .padding(.horizontal, 30)
    }
}

struct HeaderBar: View {
    @ObservedObject var model: IslandModel
    let ns: Namespace.ID

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(model.visibleTabs, id: \.self) { tab in
                    TabButton(tab: tab,
                              selected: model.tab == tab,
                              dot: tab == .inbox ? model.unread > 0 : (tab == .downloads && !model.downloads.active.isEmpty),
                              dotColor: tab == .downloads ? .blue : .red,
                              ns: ns) { model.tab = tab }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Fiziksel notch'un altı boş kalsın
            Color.clear.frame(width: model.notchSize.width)

            HStack(spacing: 6) {
                if model.editingWidgets && model.tab == .home {
                    Label("Sürükleyerek sırala", systemImage: "hand.draw.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.14)))
                        .symbolEffect(.pulse)
                        .transition(.scale.combined(with: .opacity))
                }
                if !(model.editingWidgets && model.tab == .home) {
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.primary.opacity(0.75))
                            .padding(.trailing, 4)
                    }
                }
                HeaderIcon(symbol: "camera.viewfinder", help: "Ekran görüntüsü al (masaüstüne, panoya ve rafa)") {
                    model.takeScreenshot()
                }
                HeaderIcon(symbol: "gearshape.fill", help: "Ayarlar") { model.openSettings() }
                HeaderIcon(symbol: "power", help: "Ada'yı kapat") { NSApp.terminate(nil) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .animation(.spring(duration: 0.35, bounce: 0.3), value: model.editingWidgets)
        }
    }
}

struct TabButton: View {
    let tab: IslandModel.Tab
    let selected: Bool
    let dot: Bool
    let dotColor: Color
    let ns: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    init(tab: IslandModel.Tab, selected: Bool, dot: Bool, dotColor: Color, ns: Namespace.ID, action: @escaping () -> Void) {
        self.tab = tab
        self.selected = selected
        self.dot = dot
        self.dotColor = dotColor
        self.ns = ns
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(hover ? 0.85 : 0.45))
                .frame(width: 34, height: 22)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color.primary.opacity(0.16))
                            .matchedGeometryEffect(id: "tabPill", in: ns)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if dot {
                        Circle().fill(dotColor)
                            .frame(width: 7, height: 7)
                            .offset(x: -4, y: 2)
                            .transition(.scale)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(tab.title)
    }
}

struct HeaderIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    init(symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.primary.opacity(hover ? 0.95 : 0.5))
                .frame(width: 24, height: 22)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(help)
    }
}
