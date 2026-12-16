import SwiftUI

// MARK: - Widget kartı stili (Ayarlar › Görünüm)

struct CardStyle: Equatable {
    var darkness: Double = 0.16     // 0 … 0.8
    var blur: Double = 0.6          // 0 … 1
}

private struct CardStyleKey: EnvironmentKey {
    static let defaultValue = CardStyle()
}

extension EnvironmentValues {
    var cardStyle: CardStyle {
        get { self[CardStyleKey.self] }
        set { self[CardStyleKey.self] = newValue }
    }
}

// MARK: - Geçişler

struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

extension AnyTransition {
    /// Bulanıklaşarak kaybolma / netleşerek gelme
    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(radius: 10, opacity: 0),
                  identity: BlurFade(radius: 0, opacity: 1))
    }
}

// MARK: - Kapak

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat
    var accent: Color = AccentChoice.artwork.color

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [accent, accent.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: image)
    }
}

// MARK: - Ekolayzer

struct EqualizerBars: View {
    var color: Color = .green
    var height: CGFloat = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let h = 0.3 + 0.7 * abs(sin(t * (3.1 + Double(i) * 0.9) + Double(i) * 1.7))
                    Capsule()
                        .fill(LinearGradient(colors: [color, color.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 3, height: height * h)
                }
            }
        }
    }
}

// MARK: - İlerleme çubuğu

struct ProgressBar: View {
    var value: Double
    var tint: Color = .white

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.14))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, geo.size.width * min(max(value, 0), 1)))
                    .shadow(color: tint.opacity(0.6), radius: 4)
            }
        }
        .animation(.linear(duration: 0.25), value: value)
    }
}

// MARK: - Sparkline

struct Sparkline: Shape {
    var values: [Double]
    var closed = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let step = rect.width / CGFloat(values.count - 1)
        for (i, v) in values.enumerated() {
            let point = CGPoint(x: rect.minX + CGFloat(i) * step,
                                y: rect.maxY - rect.height * CGFloat(min(max(v, 0), 1)))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        if closed {
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - Butonlar

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let prominent: Bool
    let action: () -> Void
    @State private var hover = false
    @State private var taps = 0

    init(symbol: String, size: CGFloat = 16, prominent: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.size = size
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .frame(width: size + 22, height: size + 18)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.16 : (prominent ? 0.09 : 0))))
                .scaleEffect(hover ? 1.08 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.2)) { hover = h } }
    }
}

struct Chip: View {
    let title: String
    let tint: Color
    let action: () -> Void
    @State private var hover = false

    init(_ title: String, tint: Color = .primary, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(tint.opacity(hover ? 0.3 : 0.16)))
                .scaleEffect(hover ? 1.04 : 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
    }
}

// MARK: - Kaynak rozeti (uygulama ikonuyla)

@MainActor
enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = cache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = icon
        return icon
    }
}

struct SourceBadge: View {
    let source: String
    let bundleID: String?

    var body: some View {
        HStack(spacing: 5) {
            if let icon = AppIconCache.icon(for: bundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 14, height: 14)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 9, weight: .bold))
            }
            Text(source)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

// MARK: - Boş durum

struct EmptyState: View {
    let icon: String
    let title: String
    let subtitle: String
    var warning: String? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.secondary)
                .symbolEffect(.pulse)
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            if let warning {
                Text(warning)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.orange)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Namespace sağlayıcı
// macOS 27 SDK'da property wrapper/makrolar otomatik init'i gizleyebiliyor;
// namespace'i yalnızca bu küçük view tutuyor.

struct NamespaceProvider<Content: View>: View {
    @Namespace private var ns
    let content: (Namespace.ID) -> Content

    init(@ViewBuilder content: @escaping (Namespace.ID) -> Content) {
        self.content = content
    }

    var body: some View { content(ns) }
}

// MARK: - Tarih yardımcıları

enum TR {
    static let locale = Locale(identifier: "tr_TR")
}
