import AppKit
import SwiftUI
import AVFoundation

// MARK: - Pano geçmişi

@MainActor
final class ClipboardHistory: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        let text: String?
        let image: NSImage?
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var lastCopiedID: UUID?

    private var lastChange = 0
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        lastChange = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount

        // Parola yöneticilerinin "gizli" işaretlediği içerikleri asla saklama
        let types = pb.types ?? []
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            || types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) {
            return
        }

        if let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.removeAll { $0.text == text }
            items.insert(Item(text: text, image: nil), at: 0)
        } else if let image = NSImage(pasteboard: pb) {
            items.insert(Item(text: nil, image: image), at: 0)
        } else {
            return
        }
        if items.count > 12 { items.removeLast(items.count - 12) }
    }

    func copy(_ item: Item) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let text = item.text {
            pb.setString(text, forType: .string)
        } else if let image = item.image {
            pb.writeObjects([image])
        }
        lastChange = pb.changeCount
        if let i = items.firstIndex(of: item) {
            items.remove(at: i)
            items.insert(item, at: 0)
        }
        lastCopiedID = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                if self?.lastCopiedID == item.id { self?.lastCopiedID = nil }
            }
        }
    }

    func clear() { items.removeAll() }
}

// MARK: - Dosya rafı

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var files: [URL] = []
    @Published var isTargeted = false

    func add(_ urls: [URL]) {
        for url in urls where !files.contains(url) {
            files.append(url)
        }
    }

    func accept(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.add([url]) }
                }
            }
        }
    }

    func remove(_ url: URL) { files.removeAll { $0 == url } }
    func clear() { files.removeAll() }

    func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

// MARK: - Ayna (kamera)

/// Kamera yalnızca widget'ın üstüne gelince açılır. Ayrılınca kapanır ve
/// 10 saniyelik "dinlenme" başlar; süre dolmadan tekrar açılmaz.
/// Tüm oturum işlemleri kendi kuyruğunda yapılır (ana thread asla beklemez).
@MainActor
final class CameraMirror: ObservableObject {
    enum Status { case idle, starting, running, denied, unavailable }

    let session = AVCaptureSession()
    let cooldown: TimeInterval = 10

    @Published private(set) var status: Status = .idle
    @Published private(set) var cooldownEnd: Date?

    /// Tek, kalıcı önizleme view'ı (layer-hosting). Her açılışta yeni katman
    /// oluşturmak ikinci seferde boş/boyutsuz önizlemeye yol açıyordu.
    lazy var previewView: NSView = {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.backgroundColor = NSColor.black.cgColor
        let view = NSView()
        view.layer = layer          // önce layer, sonra wantsLayer → katman view'ı tam doldurur
        view.wantsLayer = true
        return view
    }()

    private var configured = false
    private var hovering = false
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "ada.camera")

    var isCoolingDown: Bool {
        guard let end = cooldownEnd else { return false }
        return end > Date()
    }

    func hoverChanged(_ inside: Bool) {
        hovering = inside
        pending?.cancel()
        pending = nil

        if inside {
            // Dinlenme sürüyorsa süre dolunca (hâlâ üstündeysen) aç
            let wait = isCoolingDown ? (cooldownEnd?.timeIntervalSinceNow ?? 0) : 0.25
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.hovering else { return }
                    self.cooldownEnd = nil
                    self.start()
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, wait), execute: work)
        } else if status == .running || status == .starting {
            stopSession()
            cooldownEnd = Date().addingTimeInterval(cooldown)
        }
    }

    /// Widget kaldırılınca vs.
    func forceStop() {
        hoverChanged(false)
    }

    private func start() {
        // swift run ile (Info.plist olmadan) kamera izni istemek uygulamayı kapatır
        guard AdaSettings.isBundled else { status = .unavailable; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if !granted { self.status = .denied }
                        else if self.hovering { self.run() }
                    }
                }
            }
        default:
            status = .denied
        }
    }

    private func run() {
        status = .starting
        let session = self.session
        let needsConfig = !configured
        configured = true
        queue.async { [weak self] in
            var ok = true
            if needsConfig { ok = CameraMirror.configure(session) }
            if ok && !session.isRunning { session.startRunning() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !ok {
                        self.configured = false
                        self.status = .unavailable
                    } else if self.hovering {
                        self.attachPreview()
                        self.status = .running
                    } else {
                        // Açılırken fare ayrıldıysa hemen kapat
                        self.stopSession()
                    }
                }
            }
        }
    }

    private func attachPreview() {
        guard let layer = previewView.layer as? AVCaptureVideoPreviewLayer else { return }
        if layer.session !== session { layer.session = session }
        layer.frame = previewView.bounds
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true      // ayna gibi göster
        }
    }

    private func stopSession() {
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
        status = .idle
    }

    /// Dahili kamerayı tercih et (iPhone Süreklilik Kamerası beklemeye sokabiliyor)
    nonisolated private static func configure(_ session: AVCaptureSession) -> Bool {
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera],
                                                         mediaType: .video,
                                                         position: .unspecified)
        guard let device = discovery.devices.first ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.medium) { session.sessionPreset = .medium }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        return true
    }
}

// MARK: - Döviz ve altın

@MainActor
final class CurrencyService: ObservableObject {
    struct Quote: Identifiable {
        let id: String
        let title: String
        let value: Double
        let change: Double?      // yüzde
        let history: [Double]
    }

    @Published private(set) var quotes: [Quote] = []
    @Published private(set) var failed = false
    @Published private(set) var updated: Date?

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        Task { await load() }
    }

    private struct Series: Decodable {
        let rates: [String: [String: Double]]
    }

    private func load() async {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let start = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()

        guard let url = URL(string: "https://api.frankfurter.dev/v1/\(formatter.string(from: start))..?base=USD&symbols=TRY,EUR") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let series = try JSONDecoder().decode(Series.self, from: data)
            let days = series.rates.keys.sorted()
            let usdTry = days.compactMap { series.rates[$0]?["TRY"] }
            let eurTry = days.compactMap { day -> Double? in
                guard let t = series.rates[day]?["TRY"], let e = series.rates[day]?["EUR"], e > 0 else { return nil }
                return t / e
            }

            var result: [Quote] = []
            if let q = Self.quote(id: "usd", title: "USD/TRY", series: usdTry) { result.append(q) }
            if let q = Self.quote(id: "eur", title: "EUR/TRY", series: eurTry) { result.append(q) }

            if let rate = usdTry.last, let ounce = await goldUSDPerOunce() {
                result.append(Quote(id: "gold", title: "Gram altın",
                                    value: ounce * rate / 31.1034768,
                                    change: nil, history: []))
            }
            quotes = result
            failed = result.isEmpty
            updated = Date()
        } catch {
            failed = quotes.isEmpty
        }
    }

    private static func quote(id: String, title: String, series: [Double]) -> Quote? {
        guard let last = series.last else { return nil }
        var change: Double?
        if series.count >= 2 {
            let prev = series[series.count - 2]
            if prev > 0 { change = (last / prev - 1) * 100 }
        }
        return Quote(id: id, title: title, value: last, change: change, history: series)
    }

    /// xaus.com — anahtarsız anlık altın (USD / ons)
    private func goldUSDPerOunce() async -> Double? {
        guard let url = URL(string: "https://xaus.com/api/v1/spot"),
              let result = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any] else { return nil }
        if let v = json["spot_usd_oz"] as? Double { return v }
        if let v = json["spot_usd_oz"] as? NSNumber { return v.doubleValue }
        if let xau = json["xau"] as? [String: Any], let v = xau["price"] as? Double { return v }
        return nil
    }
}

// MARK: - METAR

@MainActor
final class MetarService: ObservableObject {
    struct Report {
        let station: String
        let raw: String
        let windDirection: Int?
        let variable: Bool
        let windSpeed: Int
        let gust: Int?
        let visibilityKm: String
        let qnh: Int?
        let temperature: Int?
        let dewpoint: Int?
        let clouds: [String]
        let category: String
        let time: Date?
    }

    @Published private(set) var report: Report?
    @Published private(set) var failed = false

    private var station = ""
    private var timer: Timer?

    func start(station: String) {
        refresh(station: station)
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh(station: self.station)
            }
        }
    }

    func refresh(station requested: String) {
        let id = requested.trimmingCharacters(in: .whitespaces).uppercased()
        guard id.count == 4 else { return }
        station = id
        Task { await load(id) }
    }

    private func load(_ id: String) async {
        guard let url = URL(string: "https://aviationweather.gov/api/data/metar?ids=\(id)&format=json") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let m = list.first else { failed = true; return }

            func num(_ key: String) -> Double? {
                if let v = m[key] as? Double { return v }
                if let v = m[key] as? Int { return Double(v) }
                if let v = m[key] as? NSNumber { return v.doubleValue }
                if let s = m[key] as? String { return Double(s.replacingOccurrences(of: "+", with: "")) }
                return nil
            }

            let variable = (m["wdir"] as? String)?.uppercased() == "VRB"
            var visibility = "—"
            if let miles = num("visib") {
                let km = miles * 1.609
                let plus = (m["visib"] as? String)?.contains("+") == true
                visibility = km >= 9.9 || plus ? "10+ km" : String(format: "%.1f km", km)
            }
            let clouds = (m["clouds"] as? [[String: Any]] ?? []).compactMap { layer -> String? in
                guard let cover = layer["cover"] as? String else { return nil }
                if let base = layer["base"] as? Int { return "\(cover) \(base) ft" }
                if let base = layer["base"] as? Double { return "\(cover) \(Int(base)) ft" }
                return cover
            }

            report = Report(station: (m["icaoId"] as? String) ?? id,
                            raw: (m["rawOb"] as? String) ?? "",
                            windDirection: variable ? nil : num("wdir").map { Int($0) },
                            variable: variable,
                            windSpeed: Int(num("wspd") ?? 0),
                            gust: num("wgst").map { Int($0) },
                            visibilityKm: visibility,
                            qnh: num("altim").map { Int($0.rounded()) },
                            temperature: num("temp").map { Int($0.rounded()) },
                            dewpoint: num("dewp").map { Int($0.rounded()) },
                            clouds: clouds,
                            category: (m["fltCat"] as? String) ?? "",
                            time: num("obsTime").map { Date(timeIntervalSince1970: $0) })
            failed = false
        } catch {
            failed = true
        }
    }
}

// MARK: - Ağ hızı

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var down: Double = 0    // byte/sn
    @Published private(set) var up: Double = 0
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []
    @Published private(set) var ip = "—"
    @Published private(set) var interface = ""

    private var timer: Timer?
    private var last: (rx: UInt64, tx: UInt64, time: Date)?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        last = nil
    }

    private func sample() {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var address = "—", iface = ""

        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return }
        defer { freeifaddrs(head) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            defer { cursor = p.pointee.ifa_next }
            let name = String(cString: p.pointee.ifa_name)
            let flags = p.pointee.ifa_flags
            guard name.hasPrefix("en"),
                  flags & UInt32(IFF_UP) != 0,
                  flags & UInt32(IFF_LOOPBACK) == 0,
                  let addr = p.pointee.ifa_addr else { continue }

            let family = addr.pointee.sa_family
            if family == UInt8(AF_LINK), let raw = p.pointee.ifa_data {
                let stats = raw.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(stats.ifi_ibytes)
                tx += UInt64(stats.ifi_obytes)
            } else if family == UInt8(AF_INET), address == "—" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    address = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    iface = name
                }
            }
        }

        ip = address
        interface = iface
        let now = Date()
        if let last {
            let dt = now.timeIntervalSince(last.time)
            // Sayaçlar 32 bit; taşma olursa bu örneği atla
            if dt > 0, rx >= last.rx, tx >= last.tx {
                down = Double(rx - last.rx) / dt
                up = Double(tx - last.tx) / dt
                downHistory.append(down)
                upHistory.append(up)
                if downHistory.count > 40 { downHistory.removeFirst(downHistory.count - 40) }
                if upHistory.count > 40 { upHistory.removeFirst(upHistory.count - 40) }
            }
        }
        last = (rx, tx, now)
    }

    static func format(_ bytesPerSecond: Double) -> String {
        let kb = bytesPerSecond / 1024
        if kb < 1 { return "0 KB/s" }
        if kb < 1024 { return String(format: "%.0f KB/s", kb) }
        return String(format: "%.1f MB/s", kb / 1024)
    }
}

// MARK: - Pomodoro

@MainActor
final class PomodoroController: ObservableObject {
    enum Phase {
        case work, shortBreak, longBreak

        var title: String {
            switch self {
            case .work: return "Odak"
            case .shortBreak: return "Kısa mola"
            case .longBreak: return "Uzun mola"
            }
        }

        var color: Color {
            switch self {
            case .work: return .orange
            case .shortBreak: return .green
            case .longBreak: return .teal
            }
        }
    }

    @Published private(set) var phase: Phase = .work
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var running = false
    @Published private(set) var completedToday = 0

    var onPhaseEnd: (@MainActor (String) -> Void)?

    private let settings: AdaSettings
    private var endDate: Date?
    private var ticker: Timer?
    private var cycle = 0

    init(settings: AdaSettings) {
        self.settings = settings
        remaining = duration(.work)
        completedToday = Self.loadToday()
    }

    var progress: Double {
        let total = duration(phase)
        return total > 0 ? 1 - remaining / total : 0
    }

    var label: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func toggle() { running ? pause() : resume() }

    func resume() {
        endDate = Date().addingTimeInterval(remaining)
        running = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        endDate = nil
        running = false
        ticker?.invalidate()
        ticker = nil
    }

    func skip() { advance(completed: false) }

    func reset() {
        pause()
        phase = .work
        cycle = 0
        remaining = duration(.work)
    }

    private func duration(_ phase: Phase) -> TimeInterval {
        switch phase {
        case .work: return TimeInterval(settings.pomodoroWork * 60)
        case .shortBreak: return TimeInterval(settings.pomodoroShortBreak * 60)
        case .longBreak: return TimeInterval(settings.pomodoroLongBreak * 60)
        }
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { advance(completed: true) }
    }

    private func advance(completed: Bool) {
        if phase == .work {
            if completed {
                completedToday = Self.loadToday() + 1
                Self.saveToday(completedToday)
                cycle += 1
            }
            phase = (cycle > 0 && cycle % 4 == 0) ? .longBreak : .shortBreak
        } else {
            phase = .work
        }
        remaining = duration(phase)
        if completed {
            NSSound(named: "Hero")?.play()
            onPhaseEnd?(phase == .work ? "Mola bitti, odak zamanı 🍅" : "Harika iş! \(phase.title) zamanı ☕️")
        }
        if running { endDate = Date().addingTimeInterval(remaining) }
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func loadToday() -> Int {
        let d = UserDefaults.standard
        return d.string(forKey: "pomodoroDate") == todayKey() ? d.integer(forKey: "pomodoroCount") : 0
    }

    private static func saveToday(_ count: Int) {
        UserDefaults.standard.set(todayKey(), forKey: "pomodoroDate")
        UserDefaults.standard.set(count, forKey: "pomodoroCount")
    }
}

// MARK: - Su takibi

@MainActor
final class WaterTracker: ObservableObject {
    @Published private(set) var count = 0

    var onReminder: (@MainActor () -> Void)?

    private let settings: AdaSettings
    private var timer: Timer?
    private var lastNudge = Date()

    init(settings: AdaSettings) {
        self.settings = settings
        count = Self.loadToday()
    }

    var progress: Double { min(1, Double(count) / Double(max(1, settings.waterGoal))) }

    func start() {
        guard timer == nil else { return }
        lastNudge = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func add() {
        count = Self.loadToday() + 1
        Self.saveToday(count)
        lastNudge = Date()
    }

    func undo() {
        count = max(0, Self.loadToday() - 1)
        Self.saveToday(count)
    }

    private func check() {
        count = Self.loadToday()   // gece yarısı sıfırlansın
        let minutes = settings.waterReminderMinutes
        let hour = Calendar.current.component(.hour, from: Date())
        guard minutes > 0, (9..<22).contains(hour), count < settings.waterGoal,
              Date().timeIntervalSince(lastNudge) >= Double(minutes * 60) else { return }
        lastNudge = Date()
        onReminder?()
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func loadToday() -> Int {
        let d = UserDefaults.standard
        return d.string(forKey: "waterDate") == todayKey() ? d.integer(forKey: "waterCount") : 0
    }

    private static func saveToday(_ count: Int) {
        UserDefaults.standard.set(todayKey(), forKey: "waterDate")
        UserDefaults.standard.set(count, forKey: "waterCount")
    }
}

// MARK: - GitHub katkıları

@MainActor
final class GitHubService: ObservableObject {
    struct Day: Identifiable {
        var id: String { date }
        let date: String
        let count: Int
        let level: Int
    }

    @Published private(set) var columns: [[Day]] = []
    @Published private(set) var total = 0
    @Published private(set) var streak = 0
    @Published private(set) var failed = false
    @Published private(set) var user = ""

    let weeks = 20
    private var timer: Timer?

    private struct Response: Decodable {
        struct Contribution: Decodable {
            let date: String
            let count: Int
            let level: Int
        }
        let contributions: [Contribution]
    }

    func start(user: String) {
        refresh(user: user)
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh(user: self.user)
            }
        }
    }

    func refresh(user requested: String) {
        let name = requested.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        user = name
        Task { await load(name) }
    }

    private func load(_ name: String) async {
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github-contributions-api.jogruber.de/v4/\(encoded)?y=last") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(Response.self, from: data)
            let today = Self.formatter.string(from: Date())
            let all = response.contributions
                .filter { $0.date <= today }
                .sorted { $0.date < $1.date }
                .map { Day(date: $0.date, count: $0.count, level: $0.level) }
            guard let lastDay = all.last, let lastDate = Self.formatter.date(from: lastDay.date) else {
                failed = true
                return
            }

            // Sütunlar Pazar'dan başlar (GitHub düzeni)
            let weekday = Calendar(identifier: .gregorian).component(.weekday, from: lastDate) - 1
            let startIndex = max(0, all.count - 1 - weekday - 7 * (weeks - 1))
            let slice = Array(all[startIndex...])
            var cols: [[Day]] = []
            var i = 0
            while i < slice.count {
                cols.append(Array(slice[i..<min(i + 7, slice.count)]))
                i += 7
            }
            columns = cols
            total = slice.reduce(0) { $0 + $1.count }

            var s = 0
            for (offset, day) in all.reversed().enumerated() {
                if day.count > 0 { s += 1 }
                else if offset == 0 { continue }   // bugün henüz katkı yoksa seriyi bozma
                else { break }
            }
            streak = s
            failed = false
        } catch {
            failed = true
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

// MARK: - Günün sözü

struct Quote {
    let text: String
    let author: String
}

enum Quotes {
    static let all: [Quote] = [
        Quote(text: "Hayatta en hakiki mürşit ilimdir.", author: "Mustafa Kemal Atatürk"),
        Quote(text: "İlim ilim bilmektir, ilim kendin bilmektir.", author: "Yunus Emre"),
        Quote(text: "Önce çalışır hale getir, sonra doğru yap, sonra hızlandır.", author: "Kent Beck"),
        Quote(text: "Erken optimizasyon tüm kötülüklerin anasıdır.", author: "Donald Knuth"),
        Quote(text: "Bütün modeller yanlıştır, ama bazıları işe yarar.", author: "George E. P. Box"),
        Quote(text: "Laf ucuz. Bana kodu göster.", author: "Linus Torvalds"),
        Quote(text: "Programlar insanların okuması için yazılmalı; makinelerin çalıştırması ise tesadüftür.", author: "Abelson & Sussman"),
        Quote(text: "Gelecek zaten burada; sadece eşit dağılmamış.", author: "William Gibson"),
        Quote(text: "Geleceği tahmin etmenin en iyi yolu onu icat etmektir.", author: "Alan Kay"),
        Quote(text: "Dilimizdeki en tehlikeli cümle: \"Hep böyle yaptık.\"", author: "Grace Hopper"),
        Quote(text: "İyi tasarım, mümkün olduğunca az tasarımdır.", author: "Dieter Rams"),
        Quote(text: "Mükemmellik, eklenecek bir şey kalmadığında değil, çıkarılacak bir şey kalmadığında gelir.", author: "Antoine de Saint-Exupéry"),
        Quote(text: "Hayal gücü bilgiden daha önemlidir.", author: "Albert Einstein"),
        Quote(text: "Önemli olan, soru sormayı bırakmamaktır.", author: "Albert Einstein"),
        Quote(text: "Kısa bir ömrümüz yok; ömrümüzün çoğunu biz harcıyoruz.", author: "Seneca"),
        Quote(text: "Yolumuza çıkan engel, yolun ta kendisi olur.", author: "Marcus Aurelius"),
        Quote(text: "İnsanları olaylar değil, olaylar hakkındaki yargıları rahatsız eder.", author: "Epiktetos"),
        Quote(text: "Sorgulanmamış bir hayat yaşanmaya değmez.", author: "Sokrates"),
        Quote(text: "Bin millik yolculuk tek bir adımla başlar.", author: "Lao Tzu"),
        Quote(text: "Damlaya damlaya göl olur.", author: "Atasözü"),
        Quote(text: "Bugünün işini yarına bırakma.", author: "Atasözü")
    ]

    static func forToday(offset: Int) -> Quote {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let index = ((day + offset) % all.count + all.count) % all.count
        return all[index]
    }
}

// MARK: - Kronometre

@MainActor
final class StopwatchController: ObservableObject {
    @Published private(set) var running = false
    /// Her turun bittiği andaki toplam süre (en yeni başta)
    @Published private(set) var laps: [TimeInterval] = []

    private var accumulated: TimeInterval = 0
    private var startDate: Date?

    var hasTime: Bool { running || accumulated > 0 }

    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (startDate.map { date.timeIntervalSince($0) } ?? 0)
    }

    func toggle() {
        if running {
            accumulated = elapsed(at: Date())
            startDate = nil
            running = false
        } else {
            startDate = Date()
            running = true
        }
    }

    func lap() {
        guard running else { return }
        laps.insert(elapsed(at: Date()), at: 0)
        if laps.count > 50 { laps.removeLast() }
    }

    func reset() {
        running = false
        startDate = nil
        accumulated = 0
        laps = []
    }

    static func format(_ t: TimeInterval, centiseconds: Bool = true) -> String {
        let total = max(0, t)
        let h = Int(total) / 3600
        let m = (Int(total) % 3600) / 60
        let s = Int(total) % 60
        let cs = Int((total - floor(total)) * 100)
        let base = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        return centiseconds ? base + String(format: ",%02d", cs) : base
    }
}
