import AppKit
import Combine
import SwiftUI
import CoreGraphics

// MARK: - Yengeç'in ruh hali motoru

enum CrabMood: Equatable {
    case idle, dance, sweat, tired, sleep, focus, pet, giggle, celebrate, wave, flip, alert
    case coffee, tea, reading, bored, excited, happy, groom, stretch, yawn, lookAround
    case hang, fall, dizzy, climb
}

enum CrabAccessory: Hashable {
    case umbrella, scarf, sunglasses, headphones, glasses, bell
}

/// Yengecin yer değiştirme animasyonu
enum CrabMotion: Equatable {
    case spring, bouncy, linear(Double), easeIn(Double)

    var animation: Animation {
        switch self {
        case .spring: return .spring(duration: 0.5, bounce: 0.3)
        case .bouncy: return .spring(duration: 0.6, bounce: 0.55)
        case .linear(let d): return .linear(duration: d)
        case .easeIn(let d): return .easeIn(duration: d)
        }
    }
}

struct CrabBubble: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// Notch'taki tek yengeç. Ruh hali işlemciye, müziğe, pile, saate, havaya,
/// kopyalananlara, açık uygulamaya ve kullanıcının etkinliğine göre değişir.
@MainActor
final class Crab: ObservableObject {
    @Published private(set) var mood: CrabMood = .idle
    @Published private(set) var accessories: Set<CrabAccessory> = []
    @Published private(set) var bubble: CrabBubble?
    @Published var hovering = false {
        didSet { if hovering && !oldValue { petStarted() } }
    }
    @Published var look = CGPoint.zero                       // -1…1, imlece bakış

    // Konum ve hareket (notch'taki yerine göre)
    @Published private(set) var offset = CGSize.zero
    @Published private(set) var scale: CGFloat = 1
    @Published private(set) var motion: CrabMotion = .spring
    @Published private(set) var walking = false
    @Published private(set) var facingLeft = false

    // Saklambaç
    @Published private(set) var hiding = false
    @Published private(set) var hideSpot = CGPoint(x: 0.5, y: 0.5)

    /// Menü çubuğu görünüyor mu (tam ekranda gizlenir)
    var stageVisible = true {
        didSet {
            guard stageVisible != oldValue, !stageVisible else { return }
            cancelScript()
            bubble = nil
        }
    }

    /// Controller doldurur: menü çubuğunda sağa ne kadar gidebilir, menü çubuğu yüksekliği
    var layout: (@MainActor () -> (strollMax: CGFloat, barHeight: CGFloat))?

    private let settings: AdaSettings
    private let stats: SystemStats
    private let media: MediaController
    private let weather: WeatherService
    private let pomodoro: PomodoroController
    private let water: WaterTracker
    private let calendar: CalendarService

    private var timer: Timer?
    private var action: (mood: CrabMood, until: Date)?
    private var scriptMood: CrabMood?
    private var scriptToken = UUID()
    private var scripted = false
    private var nextChatter = Date().addingTimeInterval(150)
    private var nextFidget = Date().addingTimeInterval(8)
    private var cooldowns: [String: Date] = [:]
    private var daily: Set<String> = []
    private var highCPUSince: Date?
    private var wasCharging: Bool?
    private var lowBatteryWarned = false
    private var lastSong = ""
    private var bubbleWork: DispatchWorkItem?
    private var pasteboardCount = NSPasteboard.general.changeCount
    private var appObserver: Any?
    private var currentApp: (name: String, id: String, since: Date)?

    private var islandOpen = false
    private var seekStart: Date?
    private var hideStart: Date?
    private var taunted = false
    private var nextHide = Date().addingTimeInterval(Double.random(in: 1200...2400))

    init(settings: AdaSettings, stats: SystemStats, media: MediaController, weather: WeatherService,
         pomodoro: PomodoroController, water: WaterTracker, calendar: CalendarService) {
        self.settings = settings
        self.stats = stats
        self.media = media
        self.weather = weather
        self.pomodoro = pomodoro
        self.water = water
        self.calendar = calendar
    }

    private var name: String {
        let n = settings.userName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "dostum" : n
    }

    private var chatty: Bool { settings.crabNotch && settings.crabChattiness > 0 }

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let appName = app?.localizedName ?? ""
            let bundle = app?.bundleIdentifier ?? ""
            MainActor.assumeIsolated { self?.appActivated(name: appName, id: bundle) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.greet() }
        }
    }

    // MARK: Konuşma

    func say(_ text: String, duration: Double = 4.5) {
        guard settings.crabNotch, stageVisible || islandOpen else { return }
        let b = CrabBubble(text: text)
        bubble = b
        bubbleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.bubble?.id == b.id { self?.bubble = nil } }
        }
        bubbleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func act(_ mood: CrabMood, for seconds: Double) {
        action = (mood, Date().addingTimeInterval(seconds))
        if scriptMood == nil { self.mood = mood }
    }

    private func ready(_ key: String, _ seconds: Double) -> Bool {
        let now = Date()
        if let until = cooldowns[key], until > now { return false }
        cooldowns[key] = now.addingTimeInterval(seconds)
        return true
    }

    /// Günde bir kez
    private func once(_ key: String) -> Bool {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let k = "\(key)-\(day)"
        if daily.contains(k) { return false }
        daily.insert(k)
        return true
    }

    private func chance(_ p: Double) -> Bool {
        let boost = settings.crabChattiness == 2 ? 1.5 : 1
        return Double.random(in: 0...1) < min(1, p * boost)
    }

    // MARK: Senaryolar (sarkma, düşme, gezinme…)

    private typealias Step = (after: Double, run: @MainActor () -> Void)

    private func script(_ steps: [Step]) {
        cancelScript()
        scripted = true
        let token = scriptToken
        var time = 0.0
        for (i, step) in steps.enumerated() {
            time += step.after
            let isLast = i == steps.count - 1
            DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.scriptToken == token else { return }
                    step.run()
                    if isLast { self.scripted = false; self.scriptMood = nil }
                }
            }
        }
    }

    private func cancelScript(resetPose: Bool = true) {
        scriptToken = UUID()
        scripted = false
        scriptMood = nil
        if resetPose {
            motion = .spring
            offset = .zero
            scale = 1
            walking = false
            facingLeft = false
        }
    }

    private func pose(_ mood: CrabMood?) {
        scriptMood = mood
        if let mood { self.mood = mood }
    }

    private func move(x: CGFloat? = nil, y: CGFloat? = nil, scale s: CGFloat? = nil, _ m: CrabMotion) {
        motion = m
        offset = CGSize(width: x ?? offset.width, height: y ?? offset.height)
        if let s { scale = s }
    }

    private func walkDuration(to x: CGFloat, speed: Double = 45) -> Double {
        max(0.3, Double(abs(x - offset.width)) / speed)
    }

    /// Menü çubuğunda sağa doğru dolaşıp geri gelir
    func stroll() {
        guard stageVisible, !hiding, !islandOpen else { return }
        let maxX = layout?().strollMax ?? 150
        let target = CGFloat.random(in: max(30, maxX * 0.5)...max(40, maxX))
        let go = walkDuration(to: target)
        let back = Double(target) / 45
        script([
            (0, { [weak self] in
                guard let self else { return }
                self.pose(.idle); self.facingLeft = false; self.walking = true
                self.move(x: target, .linear(go))
            }),
            (go, { [weak self] in
                guard let self else { return }
                self.walking = false
                self.pose(.lookAround)
                if self.chance(0.5) {
                    self.say(["Buralar ne kalabalık, ikonlar her yerde 😅", "Wi‑Fi ikonu benden büyük 😤",
                              "Pil ikonuna bir bakayım… 🔋", "Gezinti molası 🚶 tıp tıp tıp",
                              "Saat burada mı yazıyor? ⏰ ben de bakayım"].randomElement()!, duration: 3)
                }
            }),
            (3, { [weak self] in
                guard let self else { return }
                self.pose(.idle); self.facingLeft = true; self.walking = true
                self.move(x: 0, .linear(back))
            }),
            (back, { [weak self] in
                guard let self else { return }
                self.walking = false; self.facingLeft = false
            })
        ])
    }

    /// Menü çubuğundan aşağı sarkıp klavyeye uzanmaya çalışır; bazen düşer
    func hangDown(forceFall: Bool = false) {
        guard stageVisible, !hiding, !islandOpen else { return }
        let bar = layout?().barHeight ?? 32
        let falls = forceFall || Double.random(in: 0...1) < 0.35
        var steps: [Step] = [
            (0, { [weak self] in
                guard let self else { return }
                self.pose(.hang)
                self.move(y: bar - 6, scale: 1.5, .bouncy)
            }),
            (0.8, { [weak self] in
                self?.say(["Şu tuşlara uzanabilsem… ⌨️😩", "Az kaldı! Az kaldııı 🫳",
                           "Klavyede bir kırıntı mı var? 👀", "Buradan her şey çok büyük görünüyor 😳"].randomElement()!,
                          duration: 3.2)
            })
        ]
        if falls {
            steps += [
                (3.6, { [weak self] in
                    guard let self else { return }
                    self.pose(.fall)
                    self.say("Aaaaa! 😱", duration: 1.4)
                    self.move(y: bar + 190, scale: 1.25, .easeIn(0.55))
                }),
                (0.6, { [weak self] in
                    guard let self else { return }
                    self.pose(.dizzy)
                    self.move(y: bar + 182, .bouncy)
                }),
                (1.0, { [weak self] in
                    self?.say(["İyiyim, iyiyim 😵‍💫", "Kimse görmedi değil mi? 😳",
                               "Ayy kabuğum… 🫠", "Ben bilerek atladım zaten 😎"].randomElement()!, duration: 3)
                }),
                (2.6, { [weak self] in
                    guard let self else { return }
                    self.pose(.climb)
                    self.walking = true
                    self.move(y: 0, scale: 1, .linear(2.4))
                }),
                (2.5, { [weak self] in
                    guard let self else { return }
                    self.walking = false
                    self.pose(.happy)
                    if self.chance(0.6) { self.say("Tamam, yerime döndüm 😅", duration: 2.5) }
                }),
                (2.2, { [weak self] in self?.pose(nil) })
            ]
        } else {
            steps += [
                (3.6, { [weak self] in
                    guard let self else { return }
                    self.pose(.climb)
                    self.move(y: 0, scale: 1, .spring)
                }),
                (0.8, { [weak self] in
                    guard let self else { return }
                    self.pose(.groom)
                    if self.chance(0.4) { self.say("Pff, olmadı. Neyse 😌", duration: 2.5) }
                }),
                (2.5, { [weak self] in self?.pose(nil) })
            ]
        }
        script(steps)
    }

    func fallDown() { hangDown(forceFall: true) }

    func drinkCoffee() {
        act(.coffee, for: 9)
        say(["Kahvemi içiyorum ☕️ sen de ister misin?", "Mmm, kahve ☕️ kabuğum ısındı",
             "Bir yudum kahve, bir yudum mutluluk ☕️"].randomElement()!)
    }

    func drinkTea() {
        act(.tea, for: 9)
        say(["Çay ister misin? 🫖 ince belli bardakta", "Çay saati! 🫖 demli mi açık mı?",
             "Bir çay koydum kendime 🫖 sana da koyayım mı?"].randomElement()!)
    }

    func tellJoke() {
        act(.giggle, for: 3)
        say(Self.jokes.randomElement()!, duration: 6.5)
    }

    // MARK: Kullanıcı etkileşimi

    func tapped() {
        if hiding && islandOpen { found(); return }
        if scripted { return }
        tickle()
    }

    func tickle() {
        switch Int.random(in: 0..<6) {
        case 0, 1: giggle()
        case 2: act(.flip, for: 1.2); say(["Hop! 🤸", "Takla! 🦀💫", "Gördün mü bunu? 😎"].randomElement()!)
        case 3: act(.excited, for: 2.5); say(["Yaşasıııın 🎉", "Coştum! 🥳"].randomElement()!)
        case 4: act(.wave, for: 2.5); say("Selam \(name)! 👋")
        default: act(.dance, for: 3); say("🎶 la la laaa")
        }
    }

    func giggle() {
        act(.giggle, for: 2.6)
        say(["kıkır kıkır 🤭", "hihihi 😆", "kih kih kih 🦀", "pfff… hihi 🤭", "gıdıklanıyorum! 😂"].randomElement()!)
    }

    private func petStarted() {
        guard !hiding, !scripted, ready("pet", 20) else { return }
        say(["Ooo sevgi 🥰", "Biraz daha sev 🥺", "Kabuğumu okşa, hihi 🤭", "❤️❤️❤️"].randomElement()!, duration: 3)
    }

    func chatterNow() { chatter(force: true) }

    // MARK: Saklambaç 🙈

    func startHide() {
        guard settings.crabNotch, !hiding else { return }
        cancelScript()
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
        let range: ClosedRange<Double> = settings.crabChattiness == 2 ? 900...1800 : 1800...3600
        nextHide = Date().addingTimeInterval(Double.random(in: range))
    }

    /// Ada açılıp kapandıkça (controller çağırır)
    func islandChanged(_ open: Bool) {
        islandOpen = open
        cancelScript()
        if open {
            if hiding { seekStart = Date() } else { maybeWander() }
        } else {
            if hiding, seekStart != nil, !taunted {
                taunted = true
                say(["Bulamadın! hihi 🤭", "Sıcak sıcak… ama bulamadın 😛", "Hâlâ saklanıyorum 🙈"].randomElement()!)
            }
            seekStart = nil
        }
    }

    /// Açık adanın alt kenarında yürüyüp etrafa bakar
    private func maybeWander() {
        guard settings.crabNotch, Double.random(in: 0...1) < 0.45 else { return }
        let width = CGFloat(settings.expandedWidth)
        let target = -CGFloat.random(in: 80...max(120, width - 120))
        let go = Double(abs(target)) / 70
        script([
            (Double.random(in: 1.2...3), { [weak self] in
                guard let self else { return }
                self.facingLeft = true; self.walking = true
                self.move(x: target, .linear(go))
            }),
            (go, { [weak self] in
                guard let self else { return }
                self.walking = false; self.facingLeft = false
                self.pose(.lookAround)
                if self.chance(0.5) {
                    self.say(["Adanın içi ne ferah! 🏝️", "Şu widget'lara bak 👀 hepsi benim",
                              "Buralarda saklanacak çok yer var… 🤔", "Tıp tıp tıp 🦀 gezintideyim"].randomElement()!,
                             duration: 3)
                }
            }),
            (3.5, { [weak self] in
                guard let self else { return }
                self.pose(nil)
                self.walking = true
                self.move(x: 0, .linear(go))
            }),
            (go, { [weak self] in self?.walking = false })
        ])
    }

    // MARK: Dış olaylar

    func react(to message: IslandMessage) {
        switch message.app {
        case "Zamanlayıcı", "Pomodoro":
            act(.celebrate, for: 3)
            if chatty { say(["Aferin! 🎉", "Süre doldu, sen harikasın ✨", "Bir mola hak ettin 🍪"].randomElement()!) }
        case "Toplantı":
            act(.alert, for: 8)
            say("\(message.title) 🔔", duration: 6)
        case "Su":
            if chatty { say("Ben denizde yaşıyorum, sen de bir bardak iç 🌊💧") }
        case "Ada":
            if message.title.contains("çıktı") { act(.celebrate, for: 2.5); say("Yeni kabuğum geldi! 🎁") }
        default:
            break
        }
    }

    func songChanged(title: String, artist: String) {
        defer { lastSong = title }
        guard !title.isEmpty, title != lastSong, chatty, !scripted, ready("song", 150), chance(0.55) else { return }

        // Her şarkı için hep aynı fikir (rastgele ama tutarlı)
        var h: UInt64 = 5381
        for b in (title + artist).utf8 { h = (h &* 33) &+ UInt64(b) }
        let who = artist.isEmpty ? "" : " — \(artist)"
        switch h % 10 {
        case 0...5:
            act(.dance, for: 4)
            say(["🎶 \(title)\(who)… güzel şarkı 👍",
                 artist.isEmpty ? "İyi seçim 😎" : "\(artist) mı? iyi seçim 😎",
                 "\(title)! Kıskaçlarım kendiliğinden sallanıyor 🦀🎶"].randomElement()!)
        case 6, 7:
            act(.excited, for: 3.5)
            say(["Bu benim şarkım!! 😍 \(title)", "Sesi açar mısın? 🔊 \(title) bayılırım",
                 "\(title)\(who) 💃 dans pistine!"].randomElement()!)
        default:
            act(.bored, for: 3)
            say(["\(title)… hmm, bana pek göre değil 😅", "Bunu geçsek mi? ⏭️ şaka şaka",
                 "\(title) mı? Zevkler ve kabuklar tartışılmaz 🤷"].randomElement()!)
        }
    }

    /// Sistem olayları (AirPods, Wi‑Fi, indirme)
    func systemEvent(_ text: String) {
        guard chatty, !scripted, !hiding, ready("system", 60), chance(0.6) else { return }
        act(.excited, for: 2)
        say(text, duration: 3.5)
    }

    func fileDragStarted() {
        guard ready("drag", 30) else { return }
        say("Bana ver, rafa koyayım! 📦")
    }

    func screenshotTaken() {
        pasteboardCount = NSPasteboard.general.changeCount
        act(.excited, for: 2)
        say("Gülümse 📸 kıkır!")
    }

    // MARK: Döngü

    private func tick() {
        let now = Date()
        if let a = action, a.until < now { action = nil }
        checkEvents(now)
        checkRoutines(now)
        checkClipboard()
        checkHideAndSeek(now)

        let newMood = resolveMood(now)
        if newMood != mood { mood = newMood }
        let acc = resolveAccessories(newMood)
        if acc != accessories { accessories = acc }

        if now >= nextFidget {
            fidget()
            nextFidget = now.addingTimeInterval(Double.random(in: settings.crabChattiness == 2 ? 5...11 : 7...16))
        }
        if now >= nextChatter {
            chatter(force: false)
            scheduleNextChatter()
        }
    }

    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: UInt32.max) ?? .null)
    }

    private func baseMood(_ now: Date) -> CrabMood {
        let hour = Calendar.current.component(.hour, from: now)
        let sleepAfter: Double = (hour >= 23 || hour < 7) ? 90 : 300
        if idleSeconds > sleepAfter { return .sleep }
        if let b = stats.battery, b <= 15, !stats.charging { return .tired }
        if stats.cpu > 0.85 { return .sweat }
        if media.isPlaying { return .dance }
        if pomodoro.running && pomodoro.phase == .work { return .focus }
        return .idle
    }

    private func resolveMood(_ now: Date) -> CrabMood {
        if let s = scriptMood { return s }
        if hovering && !hiding && !scripted { return .pet }
        if let a = action { return a.mood }
        return baseMood(now)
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
        if mood == .focus || mood == .reading { set.insert(.glasses); set.remove(.sunglasses) }
        if mood == .alert { set.insert(.bell) }
        // Sarkarken / düşerken şemsiye uçmasın 😄
        if ([.hang, .fall, .dizzy, .climb, .coffee, .tea, .reading] as [CrabMood]).contains(mood) { set.remove(.umbrella) }
        return set
    }

    // MARK: Kıpırdanmalar

    private func fidget() {
        guard settings.crabNotch, stageVisible, !scripted, action == nil, !hiding, !hovering else { return }
        let base = baseMood(Date())
        guard base == .idle || base == .dance else { return }
        let hour = Calendar.current.component(.hour, from: Date())

        var options: [(String, Double)] = [
            ("look", 3), ("groom", 2), ("stretch", 1.5), ("happy", 2), ("excited", 1), ("giggle", 0.8)
        ]
        if idleSeconds > 40 { options.append(("bored", 3)) }
        if hour >= 22 || hour < 8 || (14...16).contains(hour) { options.append(("yawn", 1.2)) }
        if !islandOpen {
            options += [("stroll", 2.5), ("hang", 1.2), ("flip", 0.5)]
        }
        if base == .dance { options = options.filter { $0.0 != "bored" && $0.0 != "yawn" } }

        let total = options.reduce(0.0) { $0 + $1.1 }
        var r = Double.random(in: 0..<total)
        var pick = options[0].0
        for (k, w) in options {
            if r < w { pick = k; break }
            r -= w
        }

        switch pick {
        case "look": act(.lookAround, for: 3)
        case "groom":
            act(.groom, for: 3.5)
            if chance(0.15) { say(["Kabuğumu parlatıyorum ✨", "Bakımlı yengeç mutlu yengeçtir 💅"].randomElement()!, duration: 2.8) }
        case "stretch":
            act(.stretch, for: 2.6)
            if chance(0.1) { say("Biraz esneyelim 🙆", duration: 2.5) }
        case "happy": act(.happy, for: 3)
        case "excited": act(.excited, for: 2.2)
        case "giggle": act(.giggle, for: 2)
        case "bored":
            act(.bored, for: 4)
            if chance(0.2) { say(["Sıkıldıııım 😮‍💨", "Bir şeyler yapalım mı? 🥱", "Tık tık tık… 🦀"].randomElement()!, duration: 3) }
        case "yawn": act(.yawn, for: 2.6)
        case "stroll": stroll()
        case "hang": hangDown()
        case "flip": act(.flip, for: 1.2)
        default: break
        }
    }

    // MARK: Gün içi rutinler

    private func checkRoutines(_ now: Date) {
        guard settings.crabNotch, stageVisible, idleSeconds < 10, !scripted else { return }
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let weekday = cal.component(.weekday, from: now)       // 1 Pazar … 6 Cuma, 7 Cumartesi
        let workday = (2...6).contains(weekday)

        if (6..<12).contains(hour), once("morning") {
            morning(weekday: weekday)
            return
        }
        guard chatty else { return }
        if workday, hour == 12, minute >= 15, once("lunch") {
            act(.happy, for: 3)
            say(["Öğle arası! 🍽️ bir şeyler yedin mi?", "Karnım acıktı 🍤 …ama karides değil, o arkadaşım"].randomElement()!)
        } else if (15...16).contains(hour), once("tea") {
            drinkTea()
        } else if weekday == 6, hour >= 16, once("friday") {
            act(.celebrate, for: 4)
            say(["Sonunda hafta sonu! 🎉🦀", "Cuma akşamı geldi 🥳 laptop kapanıyor mu?",
                 "Hafta sonu modu: AÇIK 😎🏖️"].randomElement()!, duration: 5)
        } else if workday, weekday != 6, hour == 18, once("evening") {
            act(.wave, for: 2.5)
            say(["Mesai bitti mi? 🌇 kapatıyoruz değil mi", "Bugünlük bu kadar mı? 😌 eline sağlık"].randomElement()!)
        }
    }

    private func morning(weekday: Int) {
        var text: String
        switch weekday {
        case 2: text = "Günaydın \(name) ☀️ Pazartesi… kahvemi iki kat yapayım ☕️☕️"
        case 6: text = "Günaydın \(name) ☀️ Bugün cuma 😎 son düzlük!"
        case 7, 1: text = "Günaydın \(name) ☀️ Hafta sonu ve sen bilgisayardasın? 😄"
        default: text = "Günaydın \(name) ☀️"
        }
        if let w = weather.current, weekday != 2 {
            text += " \(w.city)'de \(Int(w.temperature.rounded()))°, \(w.summary.lowercased())"
        }
        act(.wave, for: 2.5)
        say(text, duration: 5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Bool.random() {
                    self.drinkCoffee()
                } else {
                    self.act(.coffee, for: 9)
                    self.say("Ben kahvemi aldım ☕️ çay ister misin? 🫖")
                }
            }
        }
    }

    // MARK: Kopyalananlar 📋

    private func checkClipboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != pasteboardCount else { return }
        pasteboardCount = pb.changeCount
        guard chatty, stageVisible, !scripted, !hiding, ready("clip", settings.crabChattiness == 2 ? 30 : 60),
              chance(0.5) else { return }

        let comment: String?
        if let text = pb.string(forType: .string) {
            comment = Self.clipComment(text)
        } else if let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]),
                  !files.isEmpty {
            comment = files.count == 1 ? "Bir dosya kopyaladın 📁 nereye taşıyoruz?" : "\(files.count) dosya kopyaladın 📁 taşınma mı var?"
        } else if pb.canReadItem(withDataConformingToTypes: ["public.image"]) {
            comment = ["Bir resim kopyaladın 🖼️ güzelmiş!", "Resim mi? 🖼️ bana da göster… ooo"].randomElement()!
        } else {
            comment = nil
        }
        guard let comment else { return }
        act(.reading, for: 5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            MainActor.assumeIsolated { self?.say(comment, duration: 4.5) }
        }
    }

    static func clipComment(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        let digits = text.filter(\.isNumber).count

        // Şifre / anahtar / kart numarası gibi görünüyorsa bakmasın
        let noSpace = !text.contains(where: \.isWhitespace)
        let hasLetter = text.contains(where: \.isLetter)
        let looksSecret = noSpace && text.count >= 16 && text.count <= 200 && digits >= 3 && hasLetter
            && !text.hasPrefix("http") && !text.contains("@")
        if looksSecret || digits >= 12 && text.count <= 30
            || ["password", "şifre", "parola", "token", "secret", "api_key", "apikey"].contains(where: { lower.contains($0) }) {
            return "Bunu görmedim, gözlerimi kapattım 🙈"
        }

        if text.hasPrefix("http"), let host = URL(string: text)?.host {
            if host.contains("github") { return "GitHub linki! 🐙 yıldız verelim mi?" }
            if host.contains("youtu") { return "Video mu? 🍿 ben de izlerim" }
            if host.contains("sifirgecikme") { return "Sıfır Gecikme! 🚀 bizim site" }
            if host.contains("teams") || host.contains("zoom") { return "Toplantı linki 🎧 hazır mıyız?" }
            return ["Bir link 🔗 \(host)… nereye gidiyoruz?", "\(host) mı? 🔗 bir bakayım… ilginç"].randomElement()!
        }
        if noSpace, text.contains("@"), text.contains("."), text.count < 80 {
            return "Bir e-posta adresi 📧 kime yazıyoruz?"
        }
        let upper = text.uppercased()
        if upper.contains("SELECT ") && upper.contains(" FROM ") {
            return ["SQL! 🤓 SELECT * FROM kahve WHERE sıcak = 1 😄", "JOIN'lere dikkat, NULL'lar pusuda 👀",
                    "Sorgu güzel 👌 WHERE koşulunu unutma ama 😅"].randomElement()!
        }
        if ["CALCULATE(", "SUMX(", "FILTER(", "SELECTEDVALUE("].contains(where: { upper.contains($0) }) {
            return ["DAX! 📊 CALCULATE'in bağlamına dikkat 😄", "Ölçü mü yazıyoruz? 📊 filtre bağlamı kimin elinde 👀"].randomElement()!
        }
        if text.hasPrefix("=") && text.contains("(") {
            return ["Formül! 🧮 Excel büyücüsü 🪄", "DÜŞEYARA mı o? 🦀 ben de hep yana bakarım"].randomElement()!
        }
        let codeSigns = ["func ", "def ", "import ", "=>", "let ", "var ", "class ", "return ", "{\n", "};"]
        if codeSigns.contains(where: { text.contains($0) }) {
            return ["Kod mu bu? 🤓 parantezler yerinde mi?", "Bunu derleyince bir şey patlamaz değil mi? 😅",
                    "Stack Overflow'dan mı aldın? 😏 kimseye söylemem"].randomElement()!
        }
        if text.allSatisfy({ $0.isNumber || ",.% -+".contains($0) }) {
            return "Bir sayı: \(text.prefix(18)) 🧮 hesap mı yapıyoruz?"
        }
        if text.count > 400 {
            return ["Ooo, uzun bir metin 📜 okumaya üşendim 😅", "\(text.count) karakter! Roman mı yazıyoruz? 📚"].randomElement()!
        }
        let words = text.split(whereSeparator: \.isWhitespace).count
        if text.count <= 28 && words <= 4 {
            return ["\"\(text)\" mı? 🤔 güzel seçim", "\"\(text)\"… not aldım 📝"].randomElement()!
        }
        return ["Okudum, anladım 🧐 …galiba", "Hmm, ilginç 🤔", "Kopyaladın, yapıştırırsın, ben izlerim 👀"].randomElement()!
    }

    // MARK: Üzerinde çalıştığın şeyler 💼

    private func appActivated(name appName: String, id: String) {
        let previous = currentApp
        currentApp = (appName, id, Date())
        guard chatty, !scripted, !hiding, previous?.id != id, !id.isEmpty,
              !id.contains("aliapaydin.ada"), ready("app", 300), ready("app-\(id)", 2700), chance(0.3) else { return }
        guard let line = Self.appLine(name: appName, id: id) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.say(line, duration: 4) }
        }
    }

    static func appLine(name: String, id: String) -> String? {
        let i = id.lowercased()
        let options: [String]
        if i.contains("xcode") {
            options = ["Xcode! Beni mi geliştiriyorsun? 🥹 güzel çiz ama", "Derleme başarılı olsun 🤞", "Bug avına mı çıktık? 🐛🔍"]
        } else if i.contains("excel") {
            options = ["Excel zamanı 📊 hücreler seni bekliyor", "DÜŞEYARA mı ÇAPRAZARA mı? 😄", "Pivot tablo mu? 🌀 ben döndüm bile"]
        } else if i.contains("powerbi") || i.contains("power-bi") || name.contains("Power BI") {
            options = ["Rapor mu hazırlıyoruz? 📊 ölçüler doğru mu bakalım", "Dashboard'a bir yengeç görseli koysak? 🦀📊"]
        } else if i.contains("teams") {
            options = ["Teams açıldı… toplantı mı var? 🎧", "Mikrofon kapalı mı? 🤫", "Kamera açılırsa ben saklanırım 🙈"]
        } else if i.contains("outlook") || i.contains("com.apple.mail") {
            options = ["Mailler mailler 📨 kolay gelsin", "Gelen kutusu sıfır mı? 🤞", "Reply all'a basmadan önce bir düşün 😬"]
        } else if i.contains("terminal") || i.contains("iterm") || i.contains("warp") || i.contains("ghostty") {
            options = ["Terminal! 😎 hacker modu açık", "rm -rf yazarken dikkat 😬", "Benim en sevdiğim dil: shell 🐚"]
        } else if i.contains("vscode") || i.contains("cursor") || i.contains("zed") {
            options = ["Kod zamanı 👨‍💻 ben de yanındayım", "Bugün kaç satır yazacağız? 🤓"]
        } else if i.contains("safari") || i.contains("chrome") || i.contains("arc") || i.contains("edge") || i.contains("firefox") || i.contains("brave") {
            options = ["Ne araştırıyoruz? 🔍", "Sekme sayısı kontrolden çıkmasın 😅", "İnternette yengeç videosu var mı bakalım mı? 🦀"]
        } else if i.contains("spotify") || i.contains("com.apple.music") {
            options = ["Müzik seçimi bende mi? 🎶", "Bir şarkı aç da dans edeyim 💃"]
        } else if i.contains("finder") {
            options = ["Dosya mı arıyoruz? 📁", "Masaüstü biraz kalabalık değil mi? 😅"]
        } else if i.contains("notes") || i.contains("notion") || i.contains("obsidian") {
            options = ["Not mu alıyoruz? 📝", "Yapılacaklar listesine 'yengeci sev' ekle 🥺"]
        } else if i.contains("whatsapp") || i.contains("messages") || i.contains("telegram") || i.contains("slack") {
            options = ["Kiminle yazışıyoruz? 👀 …tamam tamam bakmıyorum", "Mesaj mesaj 💬 selam söyle"]
        } else if i.contains("rdc") || i.contains("remote") || i.contains("windows") || i.contains("parallels") {
            options = ["Windows tarafına mı geçtik? 🪟 orada da kolay gelsin", "Uzak masaüstü! Oradaki Power BI'a selam 📊"]
        } else if i.contains("flightsimulator") || name.lowercased().contains("flight") {
            options = ["Kalkışa hazır mıyız kaptan? ✈️"]
        } else {
            options = ["\(name) açıldı, kolay gelsin 💪"]
        }
        return options.randomElement()
    }

    // MARK: Olaylar

    private func checkEvents(_ now: Date) {
        if stats.cpu > 0.85 {
            highCPUSince = highCPUSince ?? now
            if let since = highCPUSince, now.timeIntervalSince(since) > 15, chatty, ready("cpu", 600) {
                say(["Fanlar kalkışa geçti ✈️🔥", "Çok çalıştın, bilgisayar terledi 😅",
                     "İşlemci %\(Int(stats.cpu * 100))… ben de terledim! 💦"].randomElement()!)
            }
        } else {
            highCPUSince = nil
        }

        if let level = stats.battery {
            if let prev = wasCharging, prev != stats.charging, stats.charging {
                act(.celebrate, for: 2)
                if chatty { say("Oh be, şarj geldi ⚡️ teşekkürler!") }
            }
            wasCharging = stats.charging
            if level <= 15 && !stats.charging && !lowBatteryWarned {
                lowBatteryWarned = true
                say("Pilim %\(level)… gözlerim kapanıyor 🥱 şarja takar mısın?", duration: 6)
            }
            if level > 25 { lowBatteryWarned = false }
        }

        let hour = Calendar.current.component(.hour, from: now)
        if hour < 5, idleSeconds < 60, chatty, ready("night", 3600) {
            let time = now.formatted(.dateTime.hour().minute())
            act(.yawn, for: 2.6)
            say("Saat \(time)… yatmıyor muyuz \(name)? 😴")
        }

        // Aynı uygulamada çok uzun süre
        if let app = currentApp, idleSeconds < 30, chatty, now.timeIntervalSince(app.since) > 3000,
           !app.id.contains("aliapaydin.ada"), ready("long-\(app.id)", 3600) {
            let mins = Int(now.timeIntervalSince(app.since) / 60)
            act(.stretch, for: 3)
            say("\(mins) dakikadır \(app.name)'desin 👀 biraz esneyelim mi?")
        }
    }

    private func checkHideAndSeek(_ now: Date) {
        if hiding {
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
        guard chatty, stageVisible, !islandOpen, !scripted, mood == .idle || mood == .dance, idleSeconds < 30 else {
            nextHide = now.addingTimeInterval(120)
            return
        }
        startHide()
    }

    private func scheduleNextChatter() {
        let range: ClosedRange<Double>
        switch settings.crabChattiness {
        case 2: range = 100...220
        case 1: range = 360...720
        default: range = 3600...7200
        }
        nextChatter = Date().addingTimeInterval(Double.random(in: range))
    }

    private func greet() {
        let hour = Calendar.current.component(.hour, from: Date())
        if (6..<12).contains(hour) { return }      // sabah rutini kendi selamlar
        var text: String
        switch hour {
        case 12..<18: text = "İyi günler \(name) 👋"
        case 18..<23: text = "İyi akşamlar \(name) 🌙"
        default: text = "Gece kuşu \(name) 🦉"
        }
        if let w = weather.current {
            text += " \(w.city)'de \(Int(w.temperature.rounded()))°, \(w.summary.lowercased())"
        }
        act(.wave, for: 2.5)
        say(text)
    }

    private func chatter(force: Bool) {
        guard force || chatty else { return }
        guard force || (mood != .sleep && !scripted && !hiding) else { return }

        if !force && Double.random(in: 0...1) < 0.2 { giggle(); return }
        if Double.random(in: 0...1) < 0.3 { tellJoke(); return }

        let now = Date()
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let weekday = cal.component(.weekday, from: now)
        var lines: [String] = [
            "Yan yan yürümek zor iş 🦀",
            "Notch'un yanı çok rahat valla 😌",
            "Beni sevmeyi unutma, üstüme gel 🥺",
            "Bugün harika gidiyorsun 💪",
            "Bir mola ver, gözlerini dinlendir 👀",
            "Kabuğum yeni cilalandı ✨",
            "Arada bir menü çubuğunda gezintiye çıkıyorum 🚶 fark ettin mi?"
        ]
        if (8..<11).contains(hour) { lines += ["Kahveni içtin mi? ☕️", "Güne enerjik başladık mı? ⚡️"] }
        if (13..<17).contains(hour) { lines += ["Çay ister misin? 🫖", "Öğleden sonra rehaveti… 🥱"] }
        if (18..<22).contains(hour) { lines.append("Günü kapatıyor muyuz? 🌇") }
        if weekday == 6 { lines += ["Cuma! Hafta sonuna az kaldı 😎", "Cuma enerjisi 🕺"] }
        if weekday == 2 { lines.append("Pazartesi sendromu mu? Ben de 😮‍💨") }
        if let w = weather.current {
            lines.append("Dışarıda \(Int(w.temperature.rounded()))°, \(w.summary.lowercased()) \(w.isDay ? "☀️" : "🌙")")
        }
        if let m = calendar.nextMeeting, m.start > now.addingTimeInterval(15 * 60), m.start < now.addingTimeInterval(3 * 3600) {
            lines.append("Sıradaki: \(m.title), saat \(m.start.formatted(.dateTime.hour().minute())) 📅")
        }
        if let app = currentApp, !app.id.contains("aliapaydin.ada"), !app.name.isEmpty {
            let mins = Int(now.timeIntervalSince(app.since) / 60)
            if mins >= 10 { lines.append("\(mins) dakikadır \(app.name) üzerinde çalışıyorsun, kolay gelsin 💪") }
        }
        if media.isPlaying, let t = media.track { lines.append("🎶 \(t.title) çalıyor, kıskaçlarım ritim tutuyor") }
        if pomodoro.completedToday > 0 { lines.append("Bugün \(pomodoro.completedToday) 🍅 yaptın, süpersin!") }
        if settings.widgets.contains(.water) { lines.append("\(water.count)/\(settings.waterGoal) bardak su 💧 devam!") }
        if stats.cpu < 0.08 { lines.append("Bilgisayar da ben de çok sakiniz 😌") }

        act(.happy, for: 2.5)
        say(lines.randomElement()!)
    }

    static let jokes = [
        "Programcı neden denize girmez? C'yi sever ama Java'da boğulur 😄",
        "SQL sorgusu bara girmiş, iki masaya sormuş: 'JOIN olabilir miyim?' 😂",
        "En sevdiğim Excel fonksiyonu DÜŞEYARA… çünkü ben de hep yana bakarım 🦀",
        "Yengeçler neden iyi DJ olur? Hep yan yan scratch yaparlar 🎧",
        "Neden hiç tatile gitmiyorum? Zaten sahildeyim 🏖️",
        "Kahvesiz kod yazmak kabuksuz yengeç gibi 🫠",
        "Bug buldum! 🐛 …şaka şaka, ekranda kırıntı varmış",
        "Power BI'da en sevdiğim görsel: scatter… biz de yan yan dağılırız 😄",
        "Bilgisayar neden üşümüş? Windows'u açık bırakmışlar 🥶",
        "Bana neden yengeç diyorlar? Çünkü hep kıskaçlıyorum… seni sevgiyle 🤗",
        "Bulut bilişim mi? Ben deniz bilişimi yapıyorum 🌊💻",
        "Toplantı mail olabilirdi, mail de mesaj, mesaj da emoji 👍",
        "Ctrl+Z hayatta da olsaydı, dünkü pizzayı geri alırdım 🍕"
    ]
}
