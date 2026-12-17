import SwiftUI

// MARK: - Medya

struct MediaView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    let ns: Namespace.ID

    var body: some View {
        if let track = media.track {
            HStack(spacing: 22) {
                ArtworkView(image: media.artwork, size: 134, corner: 24, accent: model.accent)
                    .matchedGeometryEffect(id: "artwork", in: ns)
                    .shadow(color: model.accent.opacity(0.55), radius: 24, y: 10)
                    .scaleEffect(track.isPlaying ? 1 : 0.93)
                    .animation(.spring(duration: 0.5, bounce: 0.35), value: track.isPlaying)

                VStack(alignment: .leading, spacing: 5) {
                    SourceBadge(source: track.source, bundleID: track.bundleID)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 18, weight: .bold))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .id(track.title)
                    .transition(.blurFade.combined(with: .offset(y: 6)))
                    .animation(.smooth(duration: 0.4), value: track.title)

                    TimelineView(.periodic(from: .now, by: 0.25)) { context in
                        let pos = media.position(at: context.date)
                        VStack(spacing: 4) {
                            ProgressBar(value: track.duration > 0 ? pos / track.duration : 0, tint: model.accent)
                                .frame(height: 5)
                            HStack {
                                Text(Self.time(pos))
                                Spacer()
                                Text(track.duration > 0 ? "-" + Self.time(track.duration - pos) : "")
                            }
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 6)

                    HStack(spacing: 22) {
                        ControlButton(symbol: "backward.fill", size: 17) { media.previous() }
                        ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 26, prominent: true) { media.playPause() }
                        ControlButton(symbol: "forward.fill", size: 17) { media.next() }
                        Spacer(minLength: 0)
                        if track.isPlaying {
                            EqualizerBars(color: model.accent, height: 20)
                                .frame(width: 26, height: 20)
                                .transition(.blurFade)
                        }
                    }
                    .animation(.smooth, value: track.isPlaying)
                }
            }
            .padding(.horizontal, 6)
        } else {
            EmptyState(icon: "music.note.list",
                       title: "Şu an çalan bir şey yok",
                       subtitle: "Spotify, Music, YouTube ya da tarayıcıda Spotify Web'i başlat",
                       warning: media.blockedBrowsers.isEmpty ? nil
                           : "⚠️ \(media.blockedBrowsers.joined(separator: ", ")): Apple Events'ten JavaScript izni kapalı. Ayarlar › Medya'ya bak.")
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Zamanlayıcı sekmesi (Zamanlayıcı · Kronometre · Odak)

struct TimerView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var timer: TimerController
    @ObservedObject var pomodoro: PomodoroController
    @ObservedObject var stopwatch: StopwatchController
    let ns: Namespace.ID

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(TimerMode.allCases, id: \.self) { mode in
                    ModeButton(mode: mode,
                               selected: model.timerMode == mode,
                               active: isActive(mode),
                               ns: ns) {
                        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { model.timerMode = mode }
                    }
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.primary.opacity(0.07)))

            ZStack {
                switch model.timerMode {
                case .timer:
                    CountdownPanel(model: model, timer: timer)
                        .transition(.blurFade.combined(with: .offset(x: -12)))
                case .stopwatch:
                    StopwatchPanel(stopwatch: stopwatch)
                        .transition(.blurFade)
                case .focus:
                    FocusPanel(pomodoro: pomodoro)
                        .transition(.blurFade.combined(with: .offset(x: 12)))
                case .countdown:
                    CountdownDaysPanel(model: model, store: model.countdowns, accent: model.accent)
                        .transition(.blurFade.combined(with: .offset(x: 12)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func isActive(_ mode: TimerMode) -> Bool {
        switch mode {
        case .timer: return timer.isRunning
        case .stopwatch: return stopwatch.running
        case .focus: return pomodoro.running
        case .countdown: return false
        }
    }
}

struct ModeButton: View {
    let mode: TimerMode
    let selected: Bool
    let active: Bool
    let ns: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    init(mode: TimerMode, selected: Bool, active: Bool, ns: Namespace.ID, action: @escaping () -> Void) {
        self.mode = mode
        self.selected = selected
        self.active = active
        self.ns = ns
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(mode.title)
                    .font(.system(size: 11, weight: .semibold))
                if active {
                    Circle().fill(Color.green).frame(width: 5, height: 5)
                        .transition(.scale)
                }
            }
            .foregroundStyle(selected ? Color.primary : Color.primary.opacity(hover ? 0.8 : 0.5))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background {
                if selected {
                    Capsule()
                        .fill(Color.primary.opacity(0.13))
                        .matchedGeometryEffect(id: "timerModePill", in: ns)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

// MARK: Zamanlayıcı

struct CountdownPanel: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var timer: TimerController

    var body: some View {
        HStack(spacing: 26) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
                Circle()
                    .trim(from: 0, to: timer.isRunning ? timer.progress : 0)
                    .stroke(AngularGradient(colors: [model.accent.opacity(0.45), model.accent], center: .center),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: model.accent.opacity(0.6), radius: 8)
                    .animation(.linear(duration: 0.25), value: timer.remaining)
                VStack(spacing: 2) {
                    Text(timer.isRunning ? timer.label : "0:00")
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: timer.label)
                    Text(timer.isRunning ? "kalan" : "hazır")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 8), count: 3),
                          alignment: .leading, spacing: 8) {
                    ForEach([1, 5, 10, 15, 25, 45], id: \.self) { m in
                        Chip("\(m) dk", tint: model.accent) { timer.start(minutes: Double(m)) }
                    }
                }
                if timer.isRunning {
                    HStack(spacing: 8) {
                        Chip("+1 dk") { timer.add(minutes: 1) }
                        Chip("+5 dk") { timer.add(minutes: 5) }
                        Chip("Durdur", tint: .red) { timer.stop() }
                    }
                    .frame(width: 226)
                    .transition(.blurFade.combined(with: .offset(y: 6)))
                }
            }
            .animation(.smooth, value: timer.isRunning)
            Spacer(minLength: 0)
        }
    }
}

// MARK: Kronometre

struct StopwatchPanel: View {
    @ObservedObject var stopwatch: StopwatchController

    var body: some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !stopwatch.running)) { context in
                    Text(StopwatchController.format(stopwatch.elapsed(at: context.date)))
                        .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(stopwatch.running ? Color.primary : Color.primary.opacity(0.75))
                }
                HStack(spacing: 10) {
                    ControlButton(symbol: "arrow.counterclockwise", size: 13) {
                        withAnimation(.smooth) { stopwatch.reset() }
                    }
                    ControlButton(symbol: stopwatch.running ? "pause.fill" : "play.fill", size: 20, prominent: true) {
                        stopwatch.toggle()
                    }
                    ControlButton(symbol: "flag.fill", size: 13) {
                        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { stopwatch.lap() }
                    }
                    .opacity(stopwatch.running ? 1 : 0.35)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Turlar")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                if stopwatch.laps.isEmpty {
                    Text("🏁 ile tur ekle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            ForEach(Array(stopwatch.laps.enumerated()), id: \.offset) { index, total in
                                let number = stopwatch.laps.count - index
                                let previous = index + 1 < stopwatch.laps.count ? stopwatch.laps[index + 1] : 0
                                HStack {
                                    Text("Tur \(number)")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("+" + StopwatchController.format(total - previous))
                                        .foregroundStyle(.secondary)
                                    Text(StopwatchController.format(total))
                                        .frame(width: 64, alignment: .trailing)
                                }
                                .font(.system(size: 10.5).monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(index == 0 ? 0.08 : 0.04)))
                                .transition(.blurFade.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                }
            }
            .frame(width: 210)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Odak (Pomodoro)

struct FocusPanel: View {
    @ObservedObject var pomodoro: PomodoroController

    private let phases: [PomodoroController.Phase] = [.work, .shortBreak, .longBreak]

    var body: some View {
        HStack(spacing: 26) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
                Circle()
                    .trim(from: 0, to: pomodoro.progress)
                    .stroke(AngularGradient(colors: [pomodoro.phase.color.opacity(0.5), pomodoro.phase.color], center: .center),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: pomodoro.phase.color.opacity(0.6), radius: 8)
                    .animation(.linear(duration: 0.5), value: pomodoro.remaining)
                VStack(spacing: 2) {
                    Text(pomodoro.label)
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: pomodoro.label)
                    Text(pomodoro.phase.title.lowercased())
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(pomodoro.phase.color)
                }
            }
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(phases, id: \.self) { phase in
                        Text(phase.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(phase == pomodoro.phase ? phase.color.opacity(0.3) : Color.primary.opacity(0.06)))
                            .foregroundStyle(phase == pomodoro.phase ? Color.primary : Color.secondary)
                    }
                }
                HStack(spacing: 10) {
                    ControlButton(symbol: "arrow.counterclockwise", size: 13) { pomodoro.reset() }
                    ControlButton(symbol: pomodoro.running ? "pause.fill" : "play.fill", size: 20, prominent: true) {
                        pomodoro.toggle()
                    }
                    ControlButton(symbol: "forward.end.fill", size: 13) { pomodoro.skip() }
                }
                HStack(spacing: 3) {
                    Text("Bugün").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                    if pomodoro.completedToday == 0 {
                        Text("henüz odak yok").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                    } else {
                        ForEach(0..<min(pomodoro.completedToday, 10), id: \.self) { _ in
                            Text("🍅").font(.system(size: 11)).transition(.scale)
                        }
                        if pomodoro.completedToday > 10 {
                            Text("+\(pomodoro.completedToday - 10)").font(.system(size: 10, weight: .semibold))
                        }
                    }
                }
            }
            .animation(.smooth, value: pomodoro.phase)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Bildirimler

struct InboxView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        Group {
            if model.messages.isEmpty {
                EmptyState(icon: "tray",
                           title: "Bildirim yok",
                           subtitle: "curl -d \"Merhaba\" http://\(ProcessInfo.processInfo.hostName):\(model.settings.port)")
            } else {
                VStack(spacing: 8) {
                    HStack {
                        Text("Bildirimler").font(.system(size: 13, weight: .semibold))
                        Text("\(model.messages.count)")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.12)))
                        Spacer()
                        Button("Temizle") {
                            withAnimation(.smooth) { model.messages.removeAll() }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(model.messages) { message in
                                MessageRow(message: message) {
                                    withAnimation(.smooth) {
                                        model.messages.removeAll { $0.id == message.id }
                                    }
                                }
                                .transition(.blurFade.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                }
            }
        }
        .onAppear { model.unread = 0 }
        .onChange(of: model.messages.count) { _, _ in model.unread = 0 }
    }
}

struct MessageRow: View {
    let message: IslandMessage
    let onDelete: () -> Void
    @State private var hover = false

    init(message: IslandMessage, onDelete: @escaping () -> Void) {
        self.message = message
        self.onDelete = onDelete
    }

    private var tint: Color {
        let palette: [Color] = [.blue, .purple, .pink, .orange, .green, .teal, .indigo]
        let key = message.app ?? message.title
        let sum = key.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let appIcon = AppIconCache.icon(for: message.bundleID) {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 30, height: 30)
            } else {
                Image(systemName: message.icon ?? "bell.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(LinearGradient(colors: [tint, tint.opacity(0.5)],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing)))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message.app ?? "Bildirim")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                    Spacer()
                    if hover {
                        Button(action: onDelete) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                    } else {
                        Text(message.date, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(message.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let body = message.body, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.primary.opacity(hover ? 0.1 : 0.06)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}
