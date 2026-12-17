import SwiftUI
import ServiceManagement

enum AnimationStyle: String, CaseIterable, Identifiable {
    case smooth, bouncy, snappy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smooth: return "Yumuşak"
        case .bouncy: return "Zıplayan"
        case .snappy: return "Çevik"
        }
    }

    var animation: Animation {
        switch self {
        case .smooth: return .smooth(duration: 0.5, extraBounce: 0.05)
        case .bouncy: return .bouncy(duration: 0.55, extraBounce: 0.1)
        case .snappy: return .snappy(duration: 0.32, extraBounce: 0)
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case artwork, blue, purple, pink, orange, green, mint

    var id: String { rawValue }

    var title: String {
        switch self {
        case .artwork: return "Kapak rengi"
        case .blue: return "Mavi"
        case .purple: return "Mor"
        case .pink: return "Pembe"
        case .orange: return "Turuncu"
        case .green: return "Yeşil"
        case .mint: return "Nane"
        }
    }

    var color: Color {
        switch self {
        case .artwork: return Color(red: 0.58, green: 0.48, blue: 1)
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .orange: return .orange
        case .green: return .green
        case .mint: return .mint
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system, dark, light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Sistem"
        case .dark: return "Koyu"
        case .light: return "Açık"
        }
    }
}

enum StartTab: String, CaseIterable, Identifiable {
    case smart, home, media, last

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smart: return "Akıllı (müzik çalıyorsa Medya)"
        case .home: return "Ana sayfa"
        case .media: return "Medya"
        case .last: return "En son açık olan"
        }
    }
}

enum WidgetKind: String, CaseIterable, Identifiable {
    case clock, weather, calendar, battery, system, note
    case month, clipboard, shelf, mirror, currency, worldClock, metar, network, water, launcher, quote, github
    case meeting, colorPicker, shortcuts, flights, sky, devices, news

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clock: return "Saat"
        case .weather: return "Hava durumu"
        case .calendar: return "Yaklaşan etkinlikler"
        case .battery: return "Pil"
        case .system: return "Sistem (CPU / RAM)"
        case .note: return "Hızlı not"
        case .month: return "Ay takvimi"
        case .clipboard: return "Pano geçmişi"
        case .shelf: return "Dosya rafı"
        case .mirror: return "Ayna"
        case .currency: return "Döviz ve altın"
        case .worldClock: return "Dünya saatleri"
        case .metar: return "METAR"
        case .network: return "Ağ hızı"
        case .water: return "Su takibi"
        case .launcher: return "Uygulama başlatıcı"
        case .quote: return "Günün sözü"
        case .github: return "GitHub katkıları"
        case .meeting: return "Sıradaki toplantı"
        case .colorPicker: return "Renk seçici"
        case .shortcuts: return "Kestirmeler"
        case .flights: return "Tepemdeki uçaklar"
        case .sky: return "Gökyüzü"
        case .devices: return "Cihaz pilleri"
        case .news: return "Haber başlıkları"
        }
    }

    var summary: String {
        switch self {
        case .clock: return "Analog + dijital saat ve tarih"
        case .weather: return "Anlık hava, en yüksek / en düşük"
        case .calendar: return "Bugün ve yarının etkinlikleri"
        case .battery: return "Pil yüzdesi, şarj durumu, kalan süre"
        case .system: return "CPU grafiği ve RAM kullanımı"
        case .note: return "Adada duran küçük not defteri"
        case .month: return "Ayı gösterir; kaydırarak aylar arasında gez, günlerin üstüne gelince etkinlikleri gör"
        case .clipboard: return "Son kopyaladıkların; tıkla, tekrar kopyalansın"
        case .shelf: return "Dosyaları adaya bırak, sonra sürükle ya da AirDrop'la"
        case .mirror: return "Toplantı öncesi hızlı kamera aynası (üstüne gelince açılır)"
        case .currency: return "USD/TRY, EUR/TRY, gram altın ve mini grafik"
        case .worldClock: return "Birkaç şehrin saati, gündüz/gece gökyüzü"
        case .metar: return "Havalimanı hava raporu, dönen rüzgâr oku"
        case .network: return "Canlı indirme / yükleme hızı ve IP"
        case .water: return "Dolan bardak, hedef ve hatırlatıcı"
        case .launcher: return "Sık kullandığın uygulamalar tek tıkta"
        case .quote: return "Her gün yeni bir söz"
        case .github: return "Son haftaların katkı ızgarası ve seri"
        case .meeting: return "Bir sonraki toplantıya geri sayım, tek tıkla Teams/Zoom/Meet'e katıl"
        case .colorPicker: return "Ekrandan renk al, HEX/RGB kopyala, son renkler paleti"
        case .shortcuts: return "Kestirmeler uygulamasındaki kısayolları tek tıkla çalıştır"
        case .flights: return "Bulunduğun bölgenin üstündeki uçaklar, dönen radar"
        case .sky: return "Ayın evresi, gün doğumu / batımı ve gün uzunluğu"
        case .devices: return "AirPods, Magic Mouse, klavye pilleri ve disk alanı"
        case .news: return "RSS kaynaklarından kısa başlıklar, kayan sayfalar"
        }
    }

    var symbol: String {
        switch self {
        case .clock: return "clock.fill"
        case .weather: return "cloud.sun.fill"
        case .calendar: return "list.bullet.rectangle.fill"
        case .battery: return "battery.75percent"
        case .system: return "cpu"
        case .note: return "note.text"
        case .month: return "calendar"
        case .clipboard: return "doc.on.clipboard.fill"
        case .shelf: return "tray.and.arrow.down.fill"
        case .mirror: return "person.crop.square.fill"
        case .currency: return "turkishlirasign.circle.fill"
        case .worldClock: return "globe.europe.africa.fill"
        case .metar: return "airplane"
        case .network: return "network"
        case .water: return "drop.fill"
        case .launcher: return "square.grid.3x3.fill"
        case .quote: return "quote.bubble.fill"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .meeting: return "video.fill"
        case .colorPicker: return "eyedropper.halffull"
        case .shortcuts: return "square.stack.3d.up.fill"
        case .flights: return "airplane.departure"
        case .sky: return "moon.stars.fill"
        case .devices: return "airpodspro"
        case .news: return "newspaper.fill"
        }
    }

    var color: Color {
        switch self {
        case .clock: return .indigo
        case .weather: return .cyan
        case .calendar: return .red
        case .battery: return .green
        case .system: return .orange
        case .note: return .yellow
        case .month: return .red
        case .clipboard: return .blue
        case .shelf: return .teal
        case .mirror: return .gray
        case .currency: return .green
        case .worldClock: return .blue
        case .metar: return .indigo
        case .network: return .cyan
        case .water: return .cyan
        case .launcher: return .purple
        case .quote: return .pink
        case .github: return .green
        case .meeting: return .blue
        case .colorPicker: return .pink
        case .shortcuts: return .purple
        case .flights: return .cyan
        case .sky: return .indigo
        case .devices: return .green
        case .news: return .orange
        }
    }
}

@MainActor
final class AdaSettings: ObservableObject {
    static let shared = AdaSettings()

    /// .app paketi olarak mı çalışıyoruz (swift run ile değil)
    static var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    private let d = UserDefaults.standard

    // Genel
    @Published var startTab: StartTab { didSet { d.set(startTab.rawValue, forKey: "startTab") } }
    @Published var openDelay: Double { didSet { d.set(openDelay, forKey: "openDelay") } }
    @Published var closeDelay: Double { didSet { d.set(closeDelay, forKey: "closeDelay") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }

    // Görünüm
    @Published var theme: AppTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    @Published var animationStyle: AnimationStyle { didSet { d.set(animationStyle.rawValue, forKey: "animationStyle") } }
    @Published var accent: AccentChoice { didSet { d.set(accent.rawValue, forKey: "accent") } }
    @Published var artworkGlow: Bool { didSet { d.set(artworkGlow, forKey: "artworkGlow") } }
    @Published var showLiveActivity: Bool { didSet { d.set(showLiveActivity, forKey: "showLiveActivity") } }
    @Published var expandedWidth: Double { didSet { d.set(expandedWidth, forKey: "expandedWidth") } }

    // Medya
    @Published var useSpotifyApp: Bool { didSet { d.set(useSpotifyApp, forKey: "useSpotifyApp") } }
    @Published var useMusicApp: Bool { didSet { d.set(useMusicApp, forKey: "useMusicApp") } }
    @Published var useBrowsers: Bool { didSet { d.set(useBrowsers, forKey: "useBrowsers") } }
    @Published var useSystemMedia: Bool { didSet { d.set(useSystemMedia, forKey: "useSystemMedia") } }
    @Published var browserSites: String { didSet { d.set(browserSites, forKey: "browserSites") } }
    @Published var pollInterval: Double { didSet { d.set(pollInterval, forKey: "pollInterval") } }

    // Widget'lar
    @Published var widgets: [WidgetKind] { didSet { d.set(widgets.map(\.rawValue), forKey: "widgets") } }
    @Published var weatherCity: String { didSet { d.set(weatherCity, forKey: "weatherCity") } }
    @Published var noteText: String { didSet { d.set(noteText, forKey: "noteText") } }

    // Bildirimler
    @Published var serverEnabled: Bool { didSet { d.set(serverEnabled, forKey: "serverEnabled") } }
    @Published var port: Int { didSet { d.set(port, forKey: "port") } }
    @Published var token: String { didSet { d.set(token, forKey: "token") } }
    @Published var peekDuration: Double { didSet { d.set(peekDuration, forKey: "peekDuration") } }
    @Published var notificationSound: Bool { didSet { d.set(notificationSound, forKey: "notificationSound") } }

    // Widget ayarları
    @Published var worldClocks: String { didSet { d.set(worldClocks, forKey: "worldClocks") } }
    @Published var metarStation: String { didSet { d.set(metarStation, forKey: "metarStation") } }
    @Published var githubUser: String { didSet { d.set(githubUser, forKey: "githubUser") } }
    @Published var waterGoal: Int { didSet { d.set(waterGoal, forKey: "waterGoal") } }
    @Published var waterReminderMinutes: Int { didSet { d.set(waterReminderMinutes, forKey: "waterReminderMinutes") } }
    @Published var pomodoroWork: Int { didSet { d.set(pomodoroWork, forKey: "pomodoroWork") } }
    @Published var pomodoroShortBreak: Int { didSet { d.set(pomodoroShortBreak, forKey: "pomodoroShortBreak") } }
    @Published var pomodoroLongBreak: Int { didSet { d.set(pomodoroLongBreak, forKey: "pomodoroLongBreak") } }
    @Published var launcherApps: [String] { didSet { d.set(launcherApps, forKey: "launcherApps") } }

    // Yeni widget ayarları
    @Published var newsFeeds: String { didSet { d.set(newsFeeds, forKey: "newsFeeds") } }
    @Published var shortcutNames: [String] { didSet { d.set(shortcutNames, forKey: "shortcutNames") } }
    @Published var meetingAlert: Bool { didSet { d.set(meetingAlert, forKey: "meetingAlert") } }
    @Published var dynamicBackdrop: Bool { didSet { d.set(dynamicBackdrop, forKey: "dynamicBackdrop") } }
    @Published var cardDarkness: Double { didSet { d.set(cardDarkness, forKey: "cardDarkness") } }
    @Published var cardBlur: Double { didSet { d.set(cardBlur, forKey: "cardBlur") } }

    // Güncellemeler
    @Published var autoCheckUpdates: Bool { didSet { d.set(autoCheckUpdates, forKey: "autoCheckUpdates") } }
    @Published var autoInstallUpdates: Bool { didSet { d.set(autoInstallUpdates, forKey: "autoInstallUpdates") } }

    // Yengeç 🦀
    @Published var userName: String { didSet { d.set(userName, forKey: "userName") } }
    @Published var crabNotch: Bool { didSet { d.set(crabNotch, forKey: "crabNotch") } }
    /// 0 sessiz, 1 ara sıra, 2 geveze
    @Published var crabChattiness: Int { didSet { d.set(crabChattiness, forKey: "crabChattiness") } }

    // Sistem canlı aktiviteleri
    @Published var liveCharging: Bool { didSet { d.set(liveCharging, forKey: "liveCharging") } }
    @Published var liveAudio: Bool { didSet { d.set(liveAudio, forKey: "liveAudio") } }
    @Published var liveNetwork: Bool { didSet { d.set(liveNetwork, forKey: "liveNetwork") } }
    @Published var liveDownloads: Bool { didSet { d.set(liveDownloads, forKey: "liveDownloads") } }

    private init() {
        let defaults: [String: Any] = [
            "startTab": StartTab.home.rawValue,
            "openDelay": 0.08,
            "closeDelay": 0.3,
            "haptics": true,
            "animationStyle": AnimationStyle.smooth.rawValue,
            "theme": AppTheme.dark.rawValue,
            "accent": AccentChoice.artwork.rawValue,
            "artworkGlow": true,
            "showLiveActivity": true,
            "expandedWidth": 660.0,
            "useSpotifyApp": true,
            "useMusicApp": true,
            "useBrowsers": true,
            "useSystemMedia": false,
            "browserSites": "open.spotify.com, music.youtube.com, youtube.com, soundcloud.com",
            "pollInterval": 1.0,
            "widgets": [WidgetKind.clock, .weather, .calendar, .battery, .system].map(\.rawValue),
            "weatherCity": "İzmir",
            "noteText": "",
            "serverEnabled": true,
            "port": 7777,
            "token": "",
            "peekDuration": 4.0,
            "notificationSound": true,
            "worldClocks": "Europe/Istanbul, Africa/Cairo, Asia/Manila",
            "metarStation": "LTFM",
            "githubUser": "aliapaydin",
            "waterGoal": 8,
            "waterReminderMinutes": 60,
            "newsFeeds": "https://feeds.bbci.co.uk/turkce/rss.xml, https://www.theverge.com/rss/index.xml",
            "shortcutNames": [String](),
            "meetingAlert": true,
            "dynamicBackdrop": true,
            "cardDarkness": 0.16,
            "cardBlur": 0.6,
            "autoCheckUpdates": true,
            "autoInstallUpdates": true,
            "userName": "Ali",
            "crabNotch": true,
            "crabChattiness": 1,
            "liveCharging": true,
            "liveAudio": true,
            "liveNetwork": true,
            "liveDownloads": true,
            "pomodoroWork": 25,
            "pomodoroShortBreak": 5,
            "pomodoroLongBreak": 15,
            "launcherApps": ["com.apple.finder", "com.apple.Safari", "com.google.Chrome", "com.apple.Terminal",
                             "com.apple.dt.Xcode", "com.apple.Notes", "com.spotify.client", "com.apple.systempreferences"]
        ]
        d.register(defaults: defaults)

        startTab = StartTab(rawValue: d.string(forKey: "startTab") ?? "") ?? .home
        openDelay = d.double(forKey: "openDelay")
        closeDelay = d.double(forKey: "closeDelay")
        haptics = d.bool(forKey: "haptics")

        animationStyle = AnimationStyle(rawValue: d.string(forKey: "animationStyle") ?? "") ?? .smooth
        theme = AppTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .dark
        accent = AccentChoice(rawValue: d.string(forKey: "accent") ?? "") ?? .artwork
        artworkGlow = d.bool(forKey: "artworkGlow")
        showLiveActivity = d.bool(forKey: "showLiveActivity")
        expandedWidth = d.double(forKey: "expandedWidth")

        useSpotifyApp = d.bool(forKey: "useSpotifyApp")
        useMusicApp = d.bool(forKey: "useMusicApp")
        useBrowsers = d.bool(forKey: "useBrowsers")
        useSystemMedia = d.bool(forKey: "useSystemMedia")
        browserSites = d.string(forKey: "browserSites") ?? ""
        pollInterval = d.double(forKey: "pollInterval")

        widgets = (d.stringArray(forKey: "widgets") ?? []).compactMap(WidgetKind.init(rawValue:))
        weatherCity = d.string(forKey: "weatherCity") ?? "İzmir"
        noteText = d.string(forKey: "noteText") ?? ""

        serverEnabled = d.bool(forKey: "serverEnabled")
        port = d.integer(forKey: "port")
        token = d.string(forKey: "token") ?? ""
        peekDuration = d.double(forKey: "peekDuration")
        notificationSound = d.bool(forKey: "notificationSound")


        worldClocks = d.string(forKey: "worldClocks") ?? ""
        metarStation = d.string(forKey: "metarStation") ?? "LTFM"
        githubUser = d.string(forKey: "githubUser") ?? ""
        waterGoal = max(1, d.integer(forKey: "waterGoal"))
        waterReminderMinutes = d.integer(forKey: "waterReminderMinutes")
        pomodoroWork = max(1, d.integer(forKey: "pomodoroWork"))
        pomodoroShortBreak = max(1, d.integer(forKey: "pomodoroShortBreak"))
        pomodoroLongBreak = max(1, d.integer(forKey: "pomodoroLongBreak"))
        launcherApps = d.stringArray(forKey: "launcherApps") ?? []
        newsFeeds = d.string(forKey: "newsFeeds") ?? ""
        shortcutNames = d.stringArray(forKey: "shortcutNames") ?? []
        meetingAlert = d.bool(forKey: "meetingAlert")
        dynamicBackdrop = d.bool(forKey: "dynamicBackdrop")
        cardDarkness = d.double(forKey: "cardDarkness")
        cardBlur = d.double(forKey: "cardBlur")
        autoCheckUpdates = d.bool(forKey: "autoCheckUpdates")
        autoInstallUpdates = d.bool(forKey: "autoInstallUpdates")
        userName = d.string(forKey: "userName") ?? "Ali"
        crabNotch = d.bool(forKey: "crabNotch")
        crabChattiness = min(2, max(0, d.integer(forKey: "crabChattiness")))
        liveCharging = d.bool(forKey: "liveCharging")
        liveAudio = d.bool(forKey: "liveAudio")
        liveNetwork = d.bool(forKey: "liveNetwork")
        liveDownloads = d.bool(forKey: "liveDownloads")
    }

    var newsFeedList: [String] {
        newsFeeds
            .components(separatedBy: CharacterSet(charactersIn: ", \n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("http") }
    }

    var worldClockZones: [TimeZone] {
        worldClocks
            .components(separatedBy: CharacterSet(charactersIn: ",; \n"))
            .compactMap { TimeZone(identifier: $0.trimmingCharacters(in: .whitespaces)) }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Ada: girişte başlatma ayarlanamadı: \(error)")
            }
        }
    }

    /// "open.spotify.com, youtube.com" -> ["open.spotify.com", "youtube.com"]
    var browserSiteList: [String] {
        browserSites
            .components(separatedBy: CharacterSet(charactersIn: ",; \n"))
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\\", with: "") }
            .filter { !$0.isEmpty }
    }
}
