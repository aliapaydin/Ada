import AppKit
import SwiftUI

// MARK: - Renk seçici

@MainActor
final class ColorPalette: ObservableObject {
    @Published private(set) var colors: [String] = []     // "#RRGGBB"
    @Published private(set) var lastCopied: String?

    private let key = "colorPalette"
    private var sampler: NSColorSampler?

    init() {
        colors = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    /// Ekrandan renk al (sistemin damlalığı)
    func pick() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.sampler = nil
                    if let color { self?.add(color) }
                }
            }
        }
    }

    private func add(_ color: NSColor) {
        guard let hex = Self.hex(color) else { return }
        colors.removeAll { $0 == hex }
        colors.insert(hex, at: 0)
        if colors.count > 12 { colors.removeLast(colors.count - 12) }
        UserDefaults.standard.set(colors, forKey: key)
        copy(hex)
    }

    func copy(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        lastCopied = hex
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                if self?.lastCopied == hex { self?.lastCopied = nil }
            }
        }
    }

    func copyRGB(_ hex: String) {
        guard let c = Self.color(hex)?.usingColorSpace(.sRGB) else { return }
        let rgb = "rgb(\(Int(c.redComponent * 255)), \(Int(c.greenComponent * 255)), \(Int(c.blueComponent * 255)))"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rgb, forType: .string)
        lastCopied = hex
    }

    func remove(_ hex: String) {
        colors.removeAll { $0 == hex }
        UserDefaults.standard.set(colors, forKey: key)
    }

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }

    static func color(_ hex: String) -> NSColor? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255,
                       alpha: 1)
    }

    /// Renk açıksa üstüne koyu yazı
    static func isLight(_ hex: String) -> Bool {
        guard let c = color(hex)?.usingColorSpace(.sRGB) else { return false }
        let l = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return l > 0.62
    }
}

// MARK: - Kestirmeler

@MainActor
final class ShortcutsService: ObservableObject {
    @Published private(set) var all: [String] = []
    @Published private(set) var running: String?
    @Published private(set) var lastResult: (name: String, ok: Bool)?

    private var loaded = false

    func load(force: Bool = false) {
        guard force || !loaded else { return }
        loaded = true
        Task {
            let out = await Self.shell("/usr/bin/shortcuts", ["list"])
            all = (out ?? "")
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
    }

    func run(_ name: String) {
        guard running == nil else { return }
        running = name
        Task {
            let out = await Self.shell("/usr/bin/shortcuts", ["run", name])
            running = nil
            lastResult = (name, out != nil)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if lastResult?.name == name { lastResult = nil }
        }
    }

    /// Basit Process çalıştırıcı (çıkış kodu 0 değilse nil)
    static func shell(_ tool: String, _ args: [String]) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { continuation.resume(returning: nil); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                continuation.resume(returning: p.terminationStatus == 0 ? String(data: data, encoding: .utf8) ?? "" : nil)
            }
        }
    }
}

// MARK: - Tepemdeki uçaklar (OpenSky)

@MainActor
final class FlightService: ObservableObject {
    struct Plane: Identifiable {
        let id: String           // icao24
        let callsign: String
        let country: String
        let altitudeFt: Int
        let speedKt: Int
        let heading: Double
        let verticalRate: Double // m/s
        let distanceKm: Double
        let bearing: Double      // merkezden uçağa yön (derece)
    }

    @Published private(set) var planes: [Plane] = []
    @Published private(set) var updated: Date?
    @Published private(set) var status: String?

    let radiusKm: Double = 60
    private var center: (lat: Double, lon: Double)?
    private var timer: Timer?
    private var loading = false

    func start(lat: Double?, lon: Double?) {
        if let lat, let lon { center = (lat, lon) }
        refresh()
        guard timer == nil else { return }
        // Anonim OpenSky kotası sınırlı: 5 dakikada bir yeterli
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func setCenter(lat: Double, lon: Double) {
        let changed = center.map { abs($0.lat - lat) > 0.01 || abs($0.lon - lon) > 0.01 } ?? true
        center = (lat, lon)
        if changed && timer != nil { refresh() }
    }

    func refresh() {
        guard !loading, let c = center else {
            if center == nil { status = "Konum için hava durumu şehrini ayarla" }
            return
        }
        loading = true
        Task {
            await load(c)
            loading = false
        }
    }

    private func load(_ c: (lat: Double, lon: Double)) async {
        let dLat = radiusKm / 111.0
        let dLon = radiusKm / (111.0 * max(0.2, cos(c.lat * .pi / 180)))
        var comps = URLComponents(string: "https://opensky-network.org/api/states/all")!
        comps.queryItems = [
            URLQueryItem(name: "lamin", value: String(format: "%.3f", c.lat - dLat)),
            URLQueryItem(name: "lamax", value: String(format: "%.3f", c.lat + dLat)),
            URLQueryItem(name: "lomin", value: String(format: "%.3f", c.lon - dLon)),
            URLQueryItem(name: "lomax", value: String(format: "%.3f", c.lon + dLon))
        ]
        guard let url = comps.url else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 { status = "OpenSky günlük kotası doldu, sonra tekrar denenecek"; return }
            guard code == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                status = "Uçuş verisi alınamadı"
                return
            }
            let states = json["states"] as? [[Any]] ?? []
            var result: [Plane] = []
            for s in states where s.count >= 12 {
                let onGround = s[8] as? Bool ?? false
                guard !onGround,
                      let lon = Self.num(s[5]), let lat = Self.num(s[6]) else { continue }
                let icao = s[0] as? String ?? UUID().uuidString
                let call = (s[1] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let alt = Self.num(s[7]) ?? Self.num(s.count > 13 ? s[13] : nil) ?? 0
                let dist = Self.distanceKm(c.lat, c.lon, lat, lon)
                guard dist <= radiusKm else { continue }
                result.append(Plane(id: icao,
                                    callsign: call.isEmpty ? icao.uppercased() : call,
                                    country: s[2] as? String ?? "",
                                    altitudeFt: Int(alt * 3.28084),
                                    speedKt: Int((Self.num(s[9]) ?? 0) * 1.94384),
                                    heading: Self.num(s[10]) ?? 0,
                                    verticalRate: Self.num(s[11]) ?? 0,
                                    distanceKm: dist,
                                    bearing: Self.bearing(c.lat, c.lon, lat, lon)))
            }
            planes = result.sorted { $0.distanceKm < $1.distanceKm }
            updated = Date()
            status = planes.isEmpty ? "Şu an \(Int(radiusKm)) km içinde uçak yok" : nil
        } catch {
            status = "Bağlantı yok"
        }
    }

    private static func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    private static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180, dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    private static func bearing(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let φ1 = lat1 * .pi / 180, φ2 = lat2 * .pi / 180, Δλ = (lon2 - lon1) * .pi / 180
        let y = sin(Δλ) * cos(φ2)
        let x = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(Δλ)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}

// MARK: - Cihaz pilleri

@MainActor
final class DeviceBatteryService: ObservableObject {
    struct Device: Identifiable {
        var id: String { name + kind }
        let name: String
        let kind: String         // headphones, mouse, keyboard, trackpad, other
        let levels: [(label: String, value: Int)]
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var diskFree: Double = 0
    @Published private(set) var diskTotal: Double = 0

    private var timer: Timer?
    private var loading = false

    func start() {
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        readDisk()
        guard !loading else { return }
        loading = true
        Task {
            let out = await ShortcutsService.shell("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
            devices = Self.parse(out ?? "")
            loading = false
        }
    }

    private func readDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
            diskTotal = Double(v.volumeTotalCapacity ?? 0)
        }
    }

    private static func parse(_ json: String) -> [Device] {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }

        var result: [Device] = []
        for item in items {
            let connected = item["device_connected"] as? [[String: Any]] ?? []
            for entry in connected {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    var levels: [(String, Int)] = []
                    let keys: [(String, String)] = [
                        ("device_batteryLevelLeft", "Sol"), ("device_batteryLevelRight", "Sağ"),
                        ("device_batteryLevelCase", "Kutu"), ("device_batteryLevelMain", ""),
                        ("device_batteryLevel", "")
                    ]
                    for (key, label) in keys {
                        if let raw = info[key] as? String,
                           let v = Int(raw.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) {
                            levels.append((label, v))
                        }
                    }
                    guard !levels.isEmpty else { continue }
                    let minor = (info["device_minorType"] as? String ?? "").lowercased()
                    let kind: String
                    if minor.contains("headphone") || minor.contains("headset") || name.lowercased().contains("airpods") { kind = "headphones" }
                    else if minor.contains("mouse") { kind = "mouse" }
                    else if minor.contains("keyboard") { kind = "keyboard" }
                    else if minor.contains("trackpad") { kind = "trackpad" }
                    else { kind = "other" }
                    result.append(Device(name: name, kind: kind, levels: levels.map { (label: $0.0, value: $0.1) }))
                }
            }
        }
        return result.sorted { $0.name < $1.name }
    }

    static func symbol(for kind: String, name: String) -> String {
        switch kind {
        case "headphones": return name.lowercased().contains("max") ? "airpodsmax" : (name.lowercased().contains("pro") ? "airpodspro" : "airpods")
        case "mouse": return "magicmouse.fill"
        case "keyboard": return "keyboard.fill"
        case "trackpad": return "rectangle.and.hand.point.up.left.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: - Haber başlıkları (RSS / Atom)

@MainActor
final class NewsService: ObservableObject {
    struct Headline: Identifiable, Hashable {
        var id: String { link + title }
        let title: String
        let link: String
        let source: String
        let date: Date?
    }

    @Published private(set) var headlines: [Headline] = []
    @Published private(set) var failed = false

    private var timer: Timer?
    private var feeds: [String] = []

    func start(feeds: [String]) {
        self.feeds = feeds
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func update(feeds: [String]) {
        self.feeds = feeds
        if timer != nil { refresh() }
    }

    func refresh() {
        let feeds = self.feeds
        Task {
            var all: [Headline] = []
            for feed in feeds {
                guard let url = URL(string: feed),
                      let result = try? await URLSession.shared.data(from: url) else { continue }
                let parser = FeedParser(data: result.0, fallbackSource: url.host?.replacingOccurrences(of: "www.", with: "") ?? feed)
                all.append(contentsOf: parser.parse().prefix(8))
            }
            let sorted = all.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            headlines = Array(sorted.prefix(12))
            failed = headlines.isEmpty && !feeds.isEmpty
        }
    }
}

/// Basit RSS 2.0 + Atom ayrıştırıcı
final class FeedParser: NSObject, XMLParserDelegate {
    private let data: Data
    private var source: String
    private var items: [NewsService.Headline] = []
    private var inItem = false
    private var current = ""
    private var title = "", link = "", dateText = ""
    private var channelTitleTaken = false

    init(data: Data, fallbackSource: String) {
        self.data = data
        self.source = fallbackSource
    }

    func parse() -> [NewsService.Headline] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        current = ""
        if name == "item" || name == "entry" {
            inItem = true
            title = ""; link = ""; dateText = ""
        }
        if inItem && name == "link", let href = attributes["href"], link.isEmpty {
            link = href   // Atom
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        current += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        current += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if inItem {
            switch name {
            case "title": title = text
            case "link": if link.isEmpty { link = text }
            case "pubDate", "published", "updated", "dc:date": if dateText.isEmpty { dateText = text }
            case "item", "entry":
                inItem = false
                if !title.isEmpty {
                    items.append(.init(title: title, link: link, source: source, date: Self.date(dateText)))
                }
            default: break
            }
        } else if name == "title" && !channelTitleTaken && !text.isEmpty {
            source = text
            channelTitleTaken = true
        }
        current = ""
    }

    private static func date(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: text) { return d }
        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z"] {
            rfc.dateFormat = format
            if let d = rfc.date(from: text) { return d }
        }
        return nil
    }
}

// MARK: - Geri sayım günleri

struct CountdownEvent: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var emoji: String
    var date: Date
    var created = Date()
    /// SF Symbol (yeni eklenenlerde); yoksa emoji gösterilir
    var symbol: String? = nil

    var daysLeft: Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
    }

    var progress: Double {
        let total = date.timeIntervalSince(created)
        guard total > 0 else { return 1 }
        return min(1, max(0, Date().timeIntervalSince(created) / total))
    }

    /// Saat bilgisi de olan (gece yarısı olmayan) geri sayım mı
    var hasTime: Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) != 0 || (c.minute ?? 0) != 0
    }

    /// "12 gün 5 saat", "04:12:09", "Geçti"
    static func remainingText(to date: Date, now: Date = Date()) -> String {
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return "Geçti" }
        let total = Int(interval)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if days > 0 { return hours > 0 ? "\(days) gün \(hours) saat" : "\(days) gün" }
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}

@MainActor
final class CountdownStore: ObservableObject {
    @Published var events: [CountdownEvent] = [] { didSet { save() } }

    private let key = "countdownEvents"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([CountdownEvent].self, from: data) {
            events = decoded
        } else {
            // Örnek: bir sonraki yılbaşı
            let cal = Calendar.current
            let year = cal.component(.year, from: Date()) + 1
            if let ny = cal.date(from: DateComponents(year: year, month: 1, day: 1)) {
                events = [CountdownEvent(title: "Yılbaşı", emoji: "🎄", date: ny)]
            }
        }
    }

    /// Geçmişte kalanlar en sonda, yaklaşanlar tarihe göre
    var sorted: [CountdownEvent] {
        events.sorted {
            let a = $0.daysLeft < 0, b = $1.daysLeft < 0
            if a != b { return !a }
            return $0.date < $1.date
        }
    }

    func add(title: String, emoji: String, date: Date) {
        events.append(CountdownEvent(title: title, emoji: emoji.isEmpty ? "📅" : emoji, date: date))
    }

    func add(title: String, symbol: String, date: Date) {
        events.append(CountdownEvent(title: title, emoji: "📅", date: date, symbol: symbol))
    }

    func remove(_ id: UUID) {
        events.removeAll { $0.id == id }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(events) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - Ekran görüntüsü

@MainActor
enum ScreenshotTaker {
    /// Bölge seçtirerek ekran görüntüsü alır; dosyanın URL'sini döndürür (vazgeçilirse nil)
    static func capture() async -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'saat' HH.mm.ss"
        let folder = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let url = folder.appendingPathComponent("Ada Ekran Görüntüsü \(formatter.string(from: Date())).png")

        _ = await ShortcutsService.shell("/usr/sbin/screencapture", ["-i", "-x", url.path])
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        if let image = NSImage(contentsOf: url) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        }
        return url
    }
}

// MARK: - Ay evresi

enum MoonPhase {
    /// 0 = yeni ay, 0.5 = dolunay, 1 = yeni ay
    static func phase(at date: Date) -> Double {
        let synodic = 29.530588853
        let reference = Date(timeIntervalSince1970: 947_182_440) // 2000-01-06 18:14 UTC yeni ay
        let days = date.timeIntervalSince(reference) / 86400
        let p = days.truncatingRemainder(dividingBy: synodic) / synodic
        return p < 0 ? p + 1 : p
    }

    static func illumination(_ phase: Double) -> Double {
        (1 - cos(phase * 2 * .pi)) / 2
    }

    static func name(_ phase: Double) -> String {
        switch phase {
        case ..<0.03, 0.97...: return "Yeni ay"
        case ..<0.22: return "Hilal (büyüyen)"
        case ..<0.28: return "İlk dördün"
        case ..<0.47: return "Şişkin ay (büyüyen)"
        case ..<0.53: return "Dolunay"
        case ..<0.72: return "Şişkin ay (küçülen)"
        case ..<0.78: return "Son dördün"
        default: return "Hilal (küçülen)"
        }
    }
}
