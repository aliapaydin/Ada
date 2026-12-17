import AppKit
import Combine
import SwiftUI
import CoreGraphics

// MARK: - Yengeç'in ruh hali motoru

enum CrabMood: Equatable {
    case idle, dance, sweat, tired, sleep, focus, pet, giggle, celebrate, wave, flip, alert
}

enum CrabAccessory: Hashable {
    case umbrella, scarf, sunglasses, headphones, glasses, bell
}

struct CrabBubble: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// İki yengeç (notch + menü çubuğu) aynı beyni paylaşır.
/// Ruh hali işlemci yüküne, müziğe, pile, saate, havaya ve kullanıcının etkinliğine göre değişir.
@MainActor
final class Crab: ObservableObject {
    @Published private(set) var mood: CrabMood = .idle
    @Published private(set) var accessories: Set<CrabAccessory> = []
    @Published private(set) var bubble: CrabBubble?          // notch yengeci
    @Published private(set) var menuBubble: CrabBubble?      // menü çubuğu yengeci
    @Published var hovering = false {
        didSet {
            if hovering && !oldValue { petStarted() }
        }
    }
    @Published var look = CGPoint.zero                       // -1…1, imlece bakış

    // Saklambaç ve ada içinde gezinti
    @Published private(set) var hiding = false
    @Published private(set) var hideSpot = CGPoint(x: 0.5, y: 0.5)   // adanın içinde oransal konum
    @Published private(set) var wanderX: CGFloat = 0                  // açık adada dinlenme yerine göre kayma
    @Published private(set) var walking = false
    @Published private(set) var facingLeft = false
    @Published private(set) var walkDuration: Double = 1

    private var islandOpen = false
    private var seekStart: Date?
    private var hideStart: Date?
    private var taunted = false
    private var nextHide = Date().addingTimeInterval(Double.random(in: 900...1800))
    private var wanderToken = UUID()

    private let settings: AdaSettings
    private let stats: SystemStats
    private let media: MediaController
    private let weather: WeatherService
    private let pomodoro: PomodoroController
    private let water: WaterTracker

    private var timer: Timer?
    private var action: (mood: CrabMood, until: Date)?
    private var nextChatter = Date().addingTimeInterval(120)
    private var cooldowns: [String: Date] = [:]
    private var highCPUSince: Date?
    private var wasCharging: Bool?
    private var lowBatteryWarned = false
    private var lastSong = ""
    private var bubbleWork: DispatchWorkItem?
    private var menuBubbleWork: DispatchWorkItem?

    init(settings: AdaSettings, stats: SystemStats, media: MediaController,
         weather: WeatherService, pomodoro: PomodoroController, water: WaterTracker) {
        self.settings = settings
        self.stats = stats
        self.media = media
        self.weather = weather
        self.pomodoro = pomodoro
        self.water = water
    }

    private var name: String {
        let n = settings.userName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "dostum" : n
    }

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Açılış selamı
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.greet() }
        }
    }

    // MARK: Konuşma

    func say(_ text: String, menu: Bool = false, duration: Double = 4.5) {
        // Hangi yengeç görünüyorsa o konuşsun
        let useMenu = menu ? settings.crabMenuBar : !settings.crabNotch
        if useMenu {
            guard settings.crabMenuBar else { return }
            let b = CrabBubble(text: text)
            menuBubble = b
            menuBubbleWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { if self?.menuBubble?.id == b.id { self?.menuBubble = nil } }
            }
            menuBubbleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        } else {
            guard settings.crabNotch else { return }
            let b = CrabBubble(text: text)
            bubble = b
            bubbleWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { if self?.bubble?.id == b.id { self?.bubble = nil } }
            }
            bubbleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    /// İki yengeç arasında karşılıklı konuşma
    private func dialogue(_ first: String, _ reply: String?, menuFirst: Bool = false) {
        say(first, menu: menuFirst)
        guard let reply, settings.crabNotch, settings.crabMenuBar else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            MainActor.assumeIsolated { self?.say(reply, menu: !menuFirst) }
        }
    }

    private func act(_ mood: CrabMood, for seconds: Double) {
        action = (mood, Date().addingTimeInterval(seconds))
        self.mood = mood
    }

    // MARK: Kullanıcı etkileşimi

    func tickle() {
        switch Int.random(in: 0..<5) {
        case 0: giggle()
        case 1: act(.flip, for: 1.2); say(["Hop! 🤸", "Takla! 🦀💫", "Gördün mü bunu? 😎"].randomElement()!)
        case 2: act(.wave, for: 2.5); say("Selam \(name)! 👋")
        case 3: act(.dance, for: 3); say("🎶 la la laaa")
        default: act(.celebrate, for: 2.5); say(["Yaşasıııın 🎉", "Bugün de harikayız! ✨"].randomElement()!)
        }
    }

    func giggle() {
        act(.giggle, for: 2.6)
        say(["kıkır kıkır 🤭", "hihihi 😆", "kih kih kih 🦀", "pfff… hihi 🤭", "gıdıklanıyorum! 😂"].randomElement()!)
    }

    private func petStarted() {
        guard !hiding, ready("pet", 20) else { return }
        say(["Ooo sevgi 🥰", "Biraz daha sev 🥺", "Kabuğumu okşa, hihi 🤭", "❤️❤️❤️"].randomElement()!, duration: 3)
    }

    func chatterNow() { chatter(force: true) }

    // MARK: Saklambaç 🙈

    /// Notch yengecine tıklanınca: saklanıyorsa bulundu, değilse gıdıklandı
    func tapped() {
        if hiding && islandOpen { found() } else { tickle() }
    }

    func startHide() {
        guard settings.crabNotch, !hiding else { return }
        act(.giggle, for: 2)
        say(["Saklambaç! 🙈 Adanın içine saklanıyorum, bul beni!",
             "Ebe sensin! 🫣 Adayı açıp beni bul",
             "Bir… iki… üç… saklandım bile! 🙈"].randomElement()!, duration: 3.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.hiding else { return }
                self.hideSpot = CGPoint(x: Double.random(in: 0.1...0.9), y: Double.random(in: 0.3...0.85))
                self.hiding = true
                self.hideStart = Date()
                self.taunted = false
                self.seekStart = self.islandOpen ? Date() : nil
                if self.settings.crabMenuBar {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, self.hiding else { return }
                            self.say("Notch'taki kardeşim kayboldu 👀 adayı aç, bul onu!", menu: true)
                        }
                    }
                }
            }
        }
    }

    private func found() {
        let secs = seekStart.map { Int(Date().timeIntervalSince($0)) } ?? 0
        hiding = false
        hideStart = nil
        seekStart = nil
        scheduleNextHide()
        act(.celebrate, for: 3)
        let text: String
        switch secs {
        case ..<4: text = "Ooof, hemen buldun! 😳 Bir dahakine daha iyi saklanacağım"
        case ..<15: text = "Buldun beni! 🎉 \(secs) saniye sürdü"
        default: text = "Sonunda! 😂 \(secs) saniyede buldun, kıkır kıkır"
        }
        say(text, duration: 4)
    }

    private func scheduleNextHide() {
        let range: ClosedRange<Double> = settings.crabChattiness == 2 ? 600...1500 : 1500...3000
        nextHide = Date().addingTimeInterval(Double.random(in: range))
    }

    /// Ada açılıp kapandıkça (controller çağırır)
    func islandChanged(_ open: Bool) {
        islandOpen = open
        wanderToken = UUID()
        if open {
            if hiding { seekStart = Date() } else { maybeWander(wanderToken) }
        } else {
            walking = false
            wanderX = 0
            facingLeft = false
            if hiding, seekStart != nil, !taunted {
                taunted = true
                say(["Bulamadın! hihi 🤭", "Sıcak sıcak… ama bulamadın 😛", "Hâlâ saklanıyorum 🙈"].randomElement()!,
                    menu: true)
            }
            seekStart = nil
        }
    }

    /// Açık adanın alt kenarında yürüyüp etrafa bakar
    private func maybeWander(_ token: UUID) {
        guard settings.crabNotch, Double.random(in: 0...1) < 0.45 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 1.2...3)) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wanderToken == token, self.islandOpen, !self.hiding else { return }
                let width = CGFloat(self.settings.expandedWidth)
                let target = -CGFloat.random(in: 80...(max(120, width - 120)))
                self.walk(to: target)
                DispatchQueue.main.asyncAfter(deadline: .now() + self.walkDuration + 0.3) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.wanderToken == token, self.islandOpen else { return }
                        if Double.random(in: 0...1) < 0.6 {
                            self.say(["Adanın içi ne ferah! 🏝️", "Şu widget'lara bak 👀 hepsi benim",
                                      "Buralarda saklanacak çok yer var… 🤔", "Tıp tıp tıp 🦀 gezintideyim"].randomElement()!,
                                     duration: 3)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                            MainActor.assumeIsolated {
                                guard let self, self.wanderToken == token, self.islandOpen, !self.hiding else { return }
                                self.walk(to: 0)
                            }
                        }
                    }
                }
            }
        }
    }

    private func walk(to target: CGFloat) {
        let distance = abs(target - wanderX)
        guard distance > 1 else { return }
        facingLeft = target < wanderX
        walkDuration = Double(distance) / 70
        walking = true
        wanderX = target
        let token = wanderToken
        DispatchQueue.main.asyncAfter(deadline: .now() + walkDuration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wanderToken == token else { return }
                self.walking = false
                self.facingLeft = false
            }
        }
    }

    // MARK: Dış olaylar

    func react(to message: IslandMessage) {
        switch message.app {
        case "Zamanlayıcı", "Pomodoro":
            act(.celebrate, for: 3)
            if settings.crabChattiness > 0 { say(["Aferin! 🎉", "Süre doldu, sen harikasın ✨", "Bir mola hak ettin 🍪"].randomElement()!) }
        case "Toplantı":
            act(.alert, for: 8)
            say("\(message.title) 🔔", duration: 6)
        case "Su":
            if settings.crabChattiness > 0 { say("Ben denizde yaşıyorum, sen de bir bardak iç 🌊💧") }
        case "Ada":
            if message.title.contains("çıktı") { act(.celebrate, for: 2.5); say("Yeni kabuğum geldi! 🎁") }
        default:
            break
        }
    }

    func songChanged(_ title: String) {
        defer { lastSong = title }
        guard !title.isEmpty, title != lastSong, !lastSong.isEmpty,
              settings.crabChattiness > 0, Double.random(in: 0...1) < 0.35, ready("song", 300) else { return }
        dialogue("🎶 \(title)… bu şarkıyı seviyorum!", "Ben de dans ediyorum 💃")
    }

    func fileDragStarted() {
        guard ready("drag", 30) else { return }
        say("Bana ver, rafa koyayım! 📦")
    }

    func screenshotTaken() {
        say("Gülümse 📸 kıkır!")
    }

    // MARK: Döngü

    private func tick() {
        let now = Date()
        if let a = action, a.until < now { action = nil }
        checkEvents(now)
        checkHideAndSeek(now)

        let newMood = resolveMood(now)
        if newMood != mood { mood = newMood }
        let acc = resolveAccessories(newMood)
        if acc != accessories { accessories = acc }

        if now >= nextChatter {
            chatter(force: false)
            scheduleNextChatter()
        }
    }

    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: UInt32.max) ?? .null)
    }

    private func resolveMood(_ now: Date) -> CrabMood {
        if hovering && !hiding { return .pet }
        if let a = action { return a.mood }
        let hour = Calendar.current.component(.hour, from: now)
        let sleepAfter: Double = (hour >= 23 || hour < 7) ? 90 : 300
        if idleSeconds > sleepAfter { return .sleep }
        if let b = stats.battery, b <= 15, !stats.charging { return .tired }
        if stats.cpu > 0.85 { return .sweat }
        if media.isPlaying { return .dance }
        if pomodoro.running && pomodoro.phase == .work { return .focus }
        return .idle
    }

    private func resolveAccessories(_ mood: CrabMood) -> Set<CrabAccessory> {
        var set: Set<CrabAccessory> = []
        if let w = weather.current {
            switch SkyScene.kind(w.code) {
            case .rain, .storm: set.insert(.umbrella)
            case .snow: set.insert(.scarf)
            case .clear: if w.isDay && w.temperature >= 26 { set.insert(.sunglasses) }
            default: break
            }
            if w.temperature <= 4 { set.insert(.scarf) }
        }
        if media.isPlaying && mood != .sleep { set.insert(.headphones) }
        if mood == .focus { set.insert(.glasses); set.remove(.sunglasses) }
        if mood == .alert { set.insert(.bell) }
        return set
    }

    private func ready(_ key: String, _ seconds: Double) -> Bool {
        let now = Date()
        if let until = cooldowns[key], until > now { return false }
        cooldowns[key] = now.addingTimeInterval(seconds)
        return true
    }

    private func checkEvents(_ now: Date) {
        // İşlemci yanıyor
        if stats.cpu > 0.85 {
            highCPUSince = highCPUSince ?? now
            if let since = highCPUSince, now.timeIntervalSince(since) > 15, settings.crabChattiness > 0, ready("cpu", 600) {
                dialogue(["Fanlar kalkışa geçti ✈️🔥",
                          "Çok çalıştın, bilgisayar terledi 😅",
                          "İşlemci %\(Int(stats.cpu * 100))… ben de koşuyorum! 🏃"].randomElement()!,
                         "Ben de terledim 💦", menuFirst: Bool.random())
            }
        } else {
            highCPUSince = nil
        }

        // Şarj ve pil
        if let level = stats.battery {
            if let prev = wasCharging, prev != stats.charging, stats.charging {
                act(.celebrate, for: 2)
                if settings.crabChattiness > 0 { say("Oh be, şarj geldi ⚡️ teşekkürler!") }
            }
            wasCharging = stats.charging
            if level <= 15 && !stats.charging && !lowBatteryWarned {
                lowBatteryWarned = true
                say("Pilim %\(level)… gözlerim kapanıyor 🥱 şarja takar mısın?", duration: 6)
            }
            if level > 25 { lowBatteryWarned = false }
        }

        // Gece yarısı uyarısı (kullanıcı aktifken)
        let hour = Calendar.current.component(.hour, from: now)
        if hour < 5, idleSeconds < 60, settings.crabChattiness > 0, ready("night", 3600) {
            let time = now.formatted(.dateTime.hour().minute())
            dialogue("Saat \(time)… yatmıyor muyuz \(name)? 😴", "Ben çoktan uyudum zzz 💤", menuFirst: false)
        }
    }

    private func checkHideAndSeek(_ now: Date) {
        if hiding {
            // Kimse aramazsa 10 dakika sonra kendisi çıkar
            if !islandOpen, let start = hideStart, now.timeIntervalSince(start) > 600 {
                hiding = false
                hideStart = nil
                scheduleNextHide()
                act(.wave, for: 2)
                say("Sıkıldım, çıktım 😛 bir dahakine bul beni!")
            }
            return
        }
        guard now >= nextHide else { return }
        guard settings.crabNotch, settings.crabChattiness > 0, !islandOpen,
              mood == .idle || mood == .dance, idleSeconds < 30 else {
            if now >= nextHide { nextHide = now.addingTimeInterval(120) }
            return
        }
        startHide()
    }

    private func scheduleNextChatter() {
        let range: ClosedRange<Double>
        switch settings.crabChattiness {
        case 2: range = 90...210        // Geveze
        case 1: range = 360...720       // Ara sıra
        default: range = 3600...7200    // Sessiz (zaten konuşmaz)
        }
        nextChatter = Date().addingTimeInterval(Double.random(in: range))
    }

    private func greet() {
        let hour = Calendar.current.component(.hour, from: Date())
        var text: String
        switch hour {
        case 5..<12: text = "Günaydın \(name) ☀️"
        case 12..<18: text = "İyi günler \(name) 👋"
        case 18..<23: text = "İyi akşamlar \(name) 🌙"
        default: text = "Gece kuşu \(name) 🦉"
        }
        if let w = weather.current {
            text += " \(w.city)'de \(Int(w.temperature.rounded()))°, \(w.summary.lowercased())"
        }
        act(.wave, for: 2.5)
        dialogue(text, "Ben de buradayım! 🦀")
    }

    private func chatter(force: Bool) {
        guard force || settings.crabChattiness > 0 else { return }
        guard force || mood != .sleep else { return }

        // Bazen sadece kıkırdasın
        if !force && Double.random(in: 0...1) < 0.3 {
            giggle()
            return
        }

        let hour = Calendar.current.component(.hour, from: Date())
        var lines: [(String, String?, Bool)] = [     // (söz, cevap, menü yengeci mi başlasın)
            ("Yan yan yürümek zor iş 🦀", "Bana mı diyorsun? 😏", false),
            ("Notch'un altı çok rahat valla 😌", "Menüde koşmaktan yoruldum 🏃", false),
            ("Beni sevmeyi unutma, üstüme gel 🥺", nil, false),
            ("Bugün harika gidiyorsun 💪", "Kesinlikle! 👏", false),
            ("Bir mola ver, gözlerini dinlendir 👀", nil, false),
            ("Menüde koşmak bacaklarımı yoruyor 🏃", "Ben oturuyorum, hihi 🤭", true),
            ("Buradan manzara güzel ☁️", "Bizim notch'tan daha güzel değil 😤", true),
            ("Kabuğum yeni cilalandı ✨", nil, false)
        ]
        if (13..<16).contains(hour) { lines.append(("Kahve vakti mi? ☕️", "Bana deniz suyu 🌊", false)) }
        if (9..<11).contains(hour) { lines.append(("Güne enerjik başladık mı? ⚡️", nil, false)) }
        if (18..<22).contains(hour) { lines.append(("Günü kapatıyor muyuz? 🌇", nil, false)) }
        if let w = weather.current {
            lines.append(("Dışarıda \(Int(w.temperature.rounded()))°, \(w.summary.lowercased()) \(w.isDay ? "☀️" : "🌙")", nil, false))
        }
        if media.isPlaying, let t = media.track {
            lines.append(("🎶 \(t.title) — güzel seçim!", "Ben de dans ediyorum 💃", false))
        }
        if pomodoro.completedToday > 0 {
            lines.append(("Bugün \(pomodoro.completedToday) 🍅 yaptın, süpersin!", nil, false))
        }
        if settings.widgets.contains(.water) {
            lines.append(("\(water.count)/\(settings.waterGoal) bardak su 💧 devam!", nil, false))
        }
        if stats.cpu < 0.08 {
            lines.append(("Bilgisayar da ben de çok sakiniz 😌", nil, false))
        }
        let pick = lines.randomElement()!
        dialogue(pick.0, pick.1, menuFirst: pick.2)
    }
}
