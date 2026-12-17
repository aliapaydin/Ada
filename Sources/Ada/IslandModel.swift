import SwiftUI

struct IslandMessage: Identifiable, Decodable {
    var id = UUID()
    var title: String
    var body: String?
    var app: String?
    var icon: String?      // SF Symbol adı, ör. "bubble.left.fill"
    var bundleID: String?  // yakalanan bildirimlerde uygulama ikonu için
    var date = Date()

    enum CodingKeys: String, CodingKey { case title, body, app, icon }
}

enum TimerMode: String, CaseIterable {
    case timer, stopwatch, focus, countdown

    var title: String {
        switch self {
        case .timer: return "Zamanlayıcı"
        case .stopwatch: return "Kronometre"
        case .focus: return "Odak"
        case .countdown: return "Geri sayım"
        }
    }

    var symbol: String {
        switch self {
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .focus: return "brain.head.profile"
        case .countdown: return "calendar.badge.clock"
        }
    }
}

@MainActor
final class IslandModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case home, media, timer, downloads, inbox

        var symbol: String {
            switch self {
            case .home: return "square.grid.2x2.fill"
            case .media: return "music.note"
            case .timer: return "timer"
            case .downloads: return "arrow.down.circle.fill"
            case .inbox: return "tray.full.fill"
            }
        }

        var title: String {
            switch self {
            case .home: return "Ana sayfa"
            case .media: return "Medya"
            case .timer: return "Zamanlayıcı"
            case .downloads: return "İndirilenler"
            case .inbox: return "Bildirimler"
            }
        }
    }

    @Published var expanded = false
    @Published var tab: Tab = .home
    @Published var messages: [IslandMessage] = []
    @Published var unread = 0
    @Published var notchSize = CGSize(width: 185, height: 32)
    /// Ayarlar penceresinde seçili bölüm
    @Published var settingsSection: String? = "general"
    /// Günün sözü widget'ında "başka söz" sayacı
    @Published var quoteOffset = 0
    /// Ayarlar açıkken widget'lar düzenlenebilir (titreşir, sürüklenir)
    @Published var editingWidgets = false
    @Published var draggingWidget: WidgetKind?
    /// Dosya sürüklenirken raf widget'ına odaklan
    @Published var focusShelf = false
    @Published var timerMode: TimerMode = .timer
    /// macOS koyu modda mı (tema "Sistem" iken kullanılır)
    @Published var systemIsDark = true
    /// Kenar kaydırma sırasında hangi widget'a kadar kaydırıldı
    var dragScrollIndex = 0

    /// Bildirim geldiğinde ada kendi kendine açıldıysa true
    var peeking = false

    var openSettings: @MainActor () -> Void = {}
    var takeScreenshot: @MainActor () -> Void = {}
    var sendTestNotification: @MainActor () -> Void = {}

    let settings: AdaSettings
    let media: MediaController
    let timer: TimerController
    let weather: WeatherService
    let stats: SystemStats
    let calendar: CalendarService
    let clipboard: ClipboardHistory
    let shelf: ShelfStore
    let camera: CameraMirror
    let currency: CurrencyService
    let metar: MetarService
    let network: NetworkMonitor
    let pomodoro: PomodoroController
    let water: WaterTracker
    let github: GitHubService
    let stopwatch: StopwatchController
    let updater: Updater
    let palette: ColorPalette
    let shortcuts: ShortcutsService
    let flights: FlightService
    let devices: DeviceBatteryService
    let news: NewsService
    let countdowns: CountdownStore
    let system: SystemActivityMonitor
    let downloads = DownloadsStore()
    /// Menü çubuğu görünüyor mu (tam ekranda gizlenir)
    @Published var menuBarVisible = true
    /// Geri sayım sekmesinde yeni geri sayım ekleniyor
    @Published var countdownEditing = false
    /// Maskot 🦀 (ilk erişimde oluşur)
    lazy var crab: Crab = Crab(settings: settings, stats: stats, media: media, weather: weather,
                               pomodoro: pomodoro, water: water, calendar: calendar)

    let expandedHeight: CGFloat = 250
    /// Kapalıyken notch'un iki yanında açılan "canlı aktivite" alanı
    let sideSlot: CGFloat = 46
    /// Kapalı haldeki kulak (üst köşe kıvrımı) yarıçapı
    let collapsedEar: CGFloat = 6

    init() {
        settings = AdaSettings.shared
        media = MediaController(settings: AdaSettings.shared)
        timer = TimerController()
        weather = WeatherService()
        stats = SystemStats()
        calendar = CalendarService()
        clipboard = ClipboardHistory()
        shelf = ShelfStore()
        camera = CameraMirror()
        currency = CurrencyService()
        metar = MetarService()
        network = NetworkMonitor()
        pomodoro = PomodoroController(settings: AdaSettings.shared)
        water = WaterTracker(settings: AdaSettings.shared)
        github = GitHubService()
        stopwatch = StopwatchController()
        updater = Updater()
        palette = ColorPalette()
        shortcuts = ShortcutsService()
        flights = FlightService()
        devices = DeviceBatteryService()
        news = NewsService()
        countdowns = CountdownStore()
        system = SystemActivityMonitor(settings: AdaSettings.shared, stats: stats)
    }

    /// Notch yengeci şu an ekranda mı?
    var crabVisible: Bool {
        settings.crabNotch && (expanded || (!crab.hiding && menuBarVisible))
    }

    /// Yengecin yeri: ortaya göre yatay kayma ve üstten mesafe
    var crabPlacement: (dx: CGFloat, top: CGFloat) {
        if expanded {
            if crab.hiding {
                // Adanın içinde bir yerde, sadece gözleri dışarıda
                return (expandedSize.width * (crab.hideSpot.x - 0.5), expandedSize.height * crab.hideSpot.y - 18)
            }
            return (expandedSize.width / 2 - 34 + crab.offset.width, expandedSize.height - 20 + crab.offset.height)
        }
        return (collapsedSize.width / 2 + 24 + crab.offset.width,
                max(0, (notchSize.height - 36) / 2) + crab.offset.height)
    }

    var expandedSize: CGSize {
        CGSize(width: settings.expandedWidth, height: expandedHeight)
    }

    /// Başlıkta görünen sekmeler (İndirilenler ayardan kapatılabilir)
    var visibleTabs: [Tab] {
        Tab.allCases.filter { $0 != .downloads || settings.liveDownloads }
    }

    /// Zamanlayıcı / kronometre / odak sürüyor mu (müzik artık notch'u genişletmiyor)
    var hasTimerActivity: Bool {
        settings.showLiveActivity && (timer.isRunning || stopwatch.running || pomodoro.running)
    }

    var hasLiveActivity: Bool {
        hasTimerActivity || system.current != nil
    }

    /// Kapalı halde gösterilecek sistem olayı (kısa olaylar her şeyin önüne geçer)
    var shownSystemActivity: SystemActivity? {
        guard let a = system.current else { return nil }
        return (system.isTransient || !hasTimerActivity) ? a : nil
    }

    var collapsedSize: CGSize {
        let base = notchSize.width + collapsedEar * 2
        return CGSize(width: base + (hasLiveActivity ? sideSlot * 2 : 0),
                      height: notchSize.height)
    }

    /// Vurgu rengi: ayardan ya da çalan şarkının kapağından
    var accent: Color {
        settings.accent == .artwork ? media.artworkColor : settings.accent.color
    }

    var isLight: Bool {
        switch settings.theme {
        case .light: return true
        case .dark: return false
        case .system: return !systemIsDark
        }
    }

    func addMessage(_ message: IslandMessage) {
        messages.insert(message, at: 0)
        if messages.count > 30 { messages.removeLast(messages.count - 30) }
        unread += 1
    }
}
