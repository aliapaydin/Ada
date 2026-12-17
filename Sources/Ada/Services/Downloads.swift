import AppKit
import SwiftUI

/// İndirilenler klasörünü izler: süren indirmeler + son inen dosyalar
@MainActor
final class DownloadsStore: ObservableObject {
    struct Item: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let name: String
        let size: Int64
        let date: Date
        let isFolder: Bool
    }

    struct Active: Identifiable, Equatable {
        let id: String
        let url: URL
        let name: String
        let bytes: Int64
        let total: Int64?
        let speed: Double                 // bayt/sn

        var progress: Double? {
            guard let total, total > 0 else { return nil }
            return min(1, Double(bytes) / Double(total))
        }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var active: [Active] = []

    /// Bir indirme bitince (yengeç için)
    var onFinished: ((String) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var poll: Timer?
    private var lastBytes: [String: (bytes: Int64, time: Date)] = [:]
    private var lastActiveNames: Set<String> = []

    static let partialSuffixes = [".crdownload", ".download", ".part", ".partial", ".opdownload"]

    var folder: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    func setEnabled(_ on: Bool) {
        on ? start() : stop()
    }

    private func start() {
        guard source == nil, let url = folder else { return }
        let fd = Darwin.open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        source = src
        refresh()
    }

    private func stop() {
        source?.cancel()
        source = nil
        poll?.invalidate()
        poll = nil
        items = []
        active = []
    }

    // MARK: Tarama

    func refresh() {
        guard let url = folder else { return }
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .addedToDirectoryDateKey, .fileSizeKey, .isDirectoryKey]
        guard let contents = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles]) else { return }
        let now = Date()
        var newItems: [Item] = []
        var newActive: [Active] = []

        for file in contents {
            let name = file.lastPathComponent
            let values = try? file.resourceValues(forKeys: Set(keys))
            let isDir = values?.isDirectory ?? false

            if let suffix = Self.partialSuffixes.first(where: { name.hasSuffix($0) }) {
                var bytes = Int64(values?.fileSize ?? 0)
                var total: Int64?
                var modified = values?.contentModificationDate ?? .distantPast
                let display = String(name.dropLast(suffix.count))

                if suffix == ".download", isDir {
                    // Safari: paketin içindeki Info.plist ilerlemeyi tutar
                    if let info = NSDictionary(contentsOf: file.appendingPathComponent("Info.plist")) {
                        bytes = (info["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value ?? bytes
                        total = (info["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
                    }
                    if let inner = try? fm.contentsOfDirectory(at: file, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
                        for f in inner {
                            let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                            if let m = v?.contentModificationDate, m > modified { modified = m }
                            if total == nil, f.pathExtension != "plist" { bytes = max(bytes, Int64(v?.fileSize ?? 0)) }
                        }
                    }
                }

                let key = file.path
                let previous = lastBytes[key]
                let changed = previous.map { $0.bytes != bytes } ?? false
                // Yarım kalmış eski dosyalar sayılmasın: son 90 sn'de değişmiş olmalı
                guard changed || now.timeIntervalSince(modified) < 90 else { continue }

                var speed = 0.0
                if let previous, now.timeIntervalSince(previous.time) > 0.2 {
                    speed = max(0, Double(bytes - previous.bytes) / now.timeIntervalSince(previous.time))
                }
                lastBytes[key] = (bytes, now)
                newActive.append(Active(id: key, url: file, name: display.isEmpty ? name : display,
                                        bytes: bytes, total: total, speed: speed))
            } else {
                let date = values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast
                newItems.append(Item(url: file, name: name, size: Int64(values?.fileSize ?? 0), date: date, isFolder: isDir))
            }
        }

        newItems.sort { $0.date > $1.date }
        newItems = Array(newItems.prefix(14))
        if newItems != items { items = newItems }
        if newActive != active { active = newActive }

        // Biten indirmeler
        let names = Set(newActive.map(\.name))
        let finished = lastActiveNames.subtracting(names)
        if let done = finished.first, newItems.contains(where: { $0.name == done }) {
            onFinished?(done)
        }
        lastActiveNames = names
        lastBytes = lastBytes.filter { key, _ in newActive.contains { $0.id == key } }

        // İndirme sürerken saniyede bir bak
        if newActive.isEmpty {
            poll?.invalidate()
            poll = nil
        } else if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    // MARK: Eylemler

    func open(_ item: Item) { NSWorkspace.shared.open(item.url) }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func openFolder() {
        if let folder { NSWorkspace.shared.open(folder) }
    }

    func copy(_ item: Item) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item.url as NSURL])
    }

    func trash(_ item: Item) {
        NSWorkspace.shared.recycle([item.url]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
        }
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - İndirilenler sekmesi

struct DownloadsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: DownloadsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("İndirilenler")
                    .font(.system(size: 13, weight: .semibold))
                if !store.active.isEmpty {
                    Text("\(store.active.count) indiriliyor")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.blue.opacity(0.15)))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()
                Chip("Klasörü aç") { store.openFolder() }
            }

            if !store.active.isEmpty {
                VStack(spacing: 6) {
                    ForEach(store.active.prefix(2)) { item in
                        ActiveDownloadRow(item: item) { store.reveal(item.url) }
                    }
                }
                .transition(.blurFade.combined(with: .offset(y: -6)))
            }

            if store.items.isEmpty && store.active.isEmpty {
                EmptyState(icon: "arrow.down.circle", title: "İndirilenler boş",
                           subtitle: "İndirdiğin dosyalar burada görünecek")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.items) { item in
                            DownloadCard(item: item, store: store, shelf: model.shelf)
                                .transition(.blurFade.combined(with: .scale(scale: 0.9)))
                        }
                    }
                    .padding(.horizontal, 1)
                    .animation(.spring(duration: 0.4, bounce: 0.2), value: store.items)
                }
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.2), value: store.active)
        .onAppear { store.refresh() }
    }
}

struct ActiveDownloadRow: View {
    let item: DownloadsStore.Active
    let reveal: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.blue)
                .symbolEffect(.pulse)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(detail)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let p = item.progress {
                    ProgressView(value: p)
                        .progressViewStyle(.linear)
                        .tint(.blue)
                        .animation(.linear(duration: 0.9), value: p)
                } else {
                    IndeterminateBar()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
        .onTapGesture(perform: reveal)
    }

    private var detail: String {
        var parts: [String] = []
        if let total = item.total, total > 0 {
            parts.append("\(DownloadsStore.sizeText(item.bytes)) / \(DownloadsStore.sizeText(total))")
        } else {
            parts.append(DownloadsStore.sizeText(item.bytes))
        }
        if item.speed > 1024 { parts.append("\(DownloadsStore.sizeText(Int64(item.speed)))/sn") }
        if let total = item.total, total > item.bytes, item.speed > 1024 {
            let secs = Int(Double(total - item.bytes) / item.speed)
            parts.append(secs >= 60 ? "~\(secs / 60) dk" : "~\(secs) sn")
        }
        return parts.joined(separator: " · ")
    }
}

/// Boyutu bilinmeyen indirmeler için kayan çubuk
struct IndeterminateBar: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            GeometryReader { geo in
                let t = context.date.timeIntervalSinceReferenceDate
                let w = geo.size.width
                let x = (t.truncatingRemainder(dividingBy: 1.4) / 1.4) * (w + 60) - 60
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [.blue.opacity(0), .blue, .blue.opacity(0)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 60)
                        .offset(x: x)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 4)
    }
}

struct DownloadCard: View {
    let item: DownloadsStore.Item
    let store: DownloadsStore
    let shelf: ShelfStore
    @State private var hover = false

    init(item: DownloadsStore.Item, store: DownloadsStore, shelf: ShelfStore) {
        self.item = item
        self.store = store
        self.shelf = shelf
    }

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 42, height: 42)
                .scaleEffect(hover ? 1.08 : 1)
            Text(item.name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(height: 26, alignment: .top)
            Text(subtitle)
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(width: 92, height: 112)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.primary.opacity(hover ? 0.1 : 0.05)))
        .contentShape(Rectangle())
        .onTapGesture { store.open(item) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Aç") { store.open(item) }
            Button("Finder'da göster") { store.reveal(item.url) }
            Button("Rafa ekle") { shelf.add([item.url]) }
            Button("Kopyala") { store.copy(item) }
            Divider()
            Button("Çöp sepetine at", role: .destructive) { store.trash(item) }
        }
        .onHover { h in withAnimation(.smooth(duration: 0.18)) { hover = h } }
        .help(item.name)
    }

    private var subtitle: String {
        let time = item.date.formatted(.relative(presentation: .named).locale(TR.locale))
        return item.isFolder ? time : "\(DownloadsStore.sizeText(item.size)) · \(time)"
    }
}
