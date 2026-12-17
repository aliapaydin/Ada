import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService

    private var section: SettingsSection { SettingsSection(rawValue: model.settingsSection ?? "") ?? .general }

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $model.settingsSection) { s in
                Label {
                    Text(s.title)
                } icon: {
                    Image(systemName: s.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(s.color.gradient))
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            Group {
                switch section {
                case .general: GeneralPane(settings: settings)
                case .appearance: AppearancePane(settings: settings, model: model)
                case .media: MediaPane(settings: settings, media: media)
                case .widgets: WidgetsPane(settings: settings, weather: weather, calendar: calendar,
                                           shortcuts: model.shortcuts, countdowns: model.countdowns)
                case .notifications: NotificationsPane(settings: settings, model: model)
                case .crab: CrabPane(settings: settings, crab: model.crab)
                case .about: AboutPane(settings: settings, updater: model.updater)
                }
            }
            .navigationTitle(section.title)
        }
        .frame(minWidth: 740, minHeight: 520)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, appearance, media, widgets, notifications, crab, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "Genel"
        case .appearance: return "Görünüm"
        case .media: return "Medya"
        case .widgets: return "Widget'lar"
        case .notifications: return "Bildirimler"
        case .crab: return "Yengeç"
        case .about: return "Hakkında"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintpalette.fill"
        case .media: return "music.note"
        case .widgets: return "square.grid.2x2.fill"
        case .notifications: return "bell.badge.fill"
        case .crab: return "face.smiling.inverse"
        case .about: return "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: return .gray
        case .appearance: return .purple
        case .media: return .pink
        case .widgets: return .orange
        case .notifications: return .red
        case .crab: return .orange
        case .about: return .blue
        }
    }
}

// MARK: - Ortak

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Slider(value: $value, in: range)
            Text(format(value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }
}

// MARK: - Yengeç

struct CrabPane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var crab: Crab

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    CrabFigure(mood: crab.mood, accessories: crab.accessories, look: .zero,
                               seated: true, walking: crab.walking, facingLeft: crab.facingLeft)
                        .frame(width: 130, height: 130)
                        .contentShape(Rectangle())
                        .onTapGesture { crab.tickle() }
                    Text("Yengeç 🦀")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(moodText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Gıdıkla 🤭") { crab.giggle() }
                        Button("Bir şey söyle 💬") { crab.chatterNow() }
                        Button("Espri yap 😂") { crab.tellJoke() }
                        Button("Kahve ☕️") { crab.drinkCoffee() }
                        Button("Çay 🫖") { crab.drinkTea() }
                    }
                    HStack {
                        Button("Gezin 🚶") { crab.stroll() }
                        Button("Sarkıl 🙃") { crab.hangDown() }
                        Button("Düş 😱") { crab.fallDown() }
                        Button("Saklambaç 🙈") { crab.startHide() }
                            .disabled(!settings.crabNotch || crab.hiding)
                    }
                    .disabled(!settings.crabNotch)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            Section {
                Toggle("Yengeç notch'un yanında yaşasın", isOn: $settings.crabNotch)
                Picker("Konuşkanlık", selection: $settings.crabChattiness) {
                    Text("Sessiz").tag(0)
                    Text("Ara sıra").tag(1)
                    Text("Geveze").tag(2)
                }
                .pickerStyle(.segmented)
                TextField("Sana nasıl hitap etsin?", text: $settings.userName)
            } header: {
                Text("Kişilik")
            } footer: {
                Text("Gezin, sarkıl ve düş düğmeleri yalnızca ada kapalıyken çalışır, yengeç menü çubuğunda hareket eder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Sabahları günaydın der, kahvesini içer, öğleden sonra çay ister misin diye sorar", systemImage: "cup.and.saucer.fill")
                    Label("Cuma akşamı hafta sonu sevinci, pazartesi sendromu, öğle arası hatırlatması", systemImage: "calendar")
                    Label("Kopyaladığın şeyi eline kâğıt alıp okur, yorum yapar (şifreye benzeyenlere bakmaz)", systemImage: "doc.on.clipboard")
                    Label("Hangi uygulamada çalıştığını fark eder, uzun süre aynı işteysen esnemeni söyler", systemImage: "laptopcomputer")
                    Label("Çalan şarkının adını söyler, beğenip beğenmediğini söyler", systemImage: "music.note")
                    Label("Menü çubuğunda sağa doğru gezinir, aşağı sarkıp klavyeye uzanır, bazen düşer", systemImage: "figure.fall")
                    Label("Kıpırdanır: etrafa bakar, kabuğunu parlatır, esner, sıkılır, coşar", systemImage: "sparkles")
                    Label("Müzikte dans eder, işlemci zorlanınca terler, boşta kalınca uyur", systemImage: "headphones")
                    Label("Yağmurda şemsiye, soğukta atkı, güneşte gözlük takar", systemImage: "cloud.sun.rain.fill")
                    Label("Ada açılınca içinde gezinir, arada adaya saklanır: aç ve gözlerini bul 🙈", systemImage: "eyes")
                }
                .font(.callout)
            } header: {
                Text("Neler yapar?")
            }
        }
        .formStyle(.grouped)
    }

    private var moodText: String {
        if crab.hiding { return "Adanın içinde saklanıyor 🙈" }
        switch crab.mood {
        case .idle: return "Keyfi yerinde"
        case .dance: return "Müzikle dans ediyor"
        case .sweat: return "İşlemci yüzünden terliyor"
        case .tired: return "Pil azaldı, yorgun"
        case .sleep: return "Uyuyor… zzz"
        case .focus: return "Seninle birlikte odaklanıyor"
        case .pet: return "Sevilmekten mutlu"
        case .giggle: return "Kıkır kıkır gülüyor"
        case .celebrate: return "Kutlama yapıyor"
        case .wave: return "El sallıyor"
        case .flip: return "Takla atıyor"
        case .alert: return "Bir şey haber veriyor"
        case .coffee: return "Kahvesini yudumluyor ☕️"
        case .tea: return "Çayını içiyor 🫖"
        case .reading: return "Kopyaladığın şeyi okuyor 📄"
        case .bored: return "Biraz sıkıldı"
        case .excited: return "Coştu!"
        case .happy: return "Mutlu mutlu sallanıyor"
        case .groom: return "Kabuğunu parlatıyor ✨"
        case .stretch: return "Esniyor"
        case .yawn: return "Esniyor… uykusu var"
        case .lookAround: return "Etrafa bakınıyor"
        case .hang: return "Aşağı sarkmış, klavyeye uzanıyor"
        case .fall: return "Düşüyor! 😱"
        case .dizzy: return "Başı dönüyor 😵‍💫"
        case .climb: return "Yerine tırmanıyor"
        }
    }
}

// MARK: - Genel

struct GeneralPane: View {
    @ObservedObject var settings: AdaSettings

    var body: some View {
        Form {
            Section("Başlangıç") {
                Toggle("Girişte otomatik başlat", isOn: $settings.launchAtLogin)
                    .disabled(!AdaSettings.isBundled)
                if !AdaSettings.isBundled {
                    Text("Bunun için Ada'yı build-app.sh ile .app olarak derleyip çalıştır.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Picker("Açılınca gösterilecek sekme", selection: $settings.startTab) {
                    ForEach(StartTab.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Davranış") {
                LabeledSlider(title: "Açılma gecikmesi", value: $settings.openDelay, range: 0...0.6) {
                    "\(Int(($0 * 1000).rounded())) ms"
                }
                LabeledSlider(title: "Kapanma gecikmesi", value: $settings.closeDelay, range: 0...1.2) {
                    "\(Int(($0 * 1000).rounded())) ms"
                }
                Toggle("Açılırken haptik geri bildirim (trackpad)", isOn: $settings.haptics)
            }

            Section {
                Button("Ada'dan çık", role: .destructive) { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Görünüm

struct AppearancePane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var model: IslandModel

    var body: some View {
        Form {
            Section {
                IslandPreview(accent: model.accent, style: settings.animationStyle, light: model.isLight)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            Section {
                Picker("Tema", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Tema")
            } footer: {
                Text("Açık temada ada kapalıyken notch'la kaynaşmak için siyah kalır, açılırken beyaza dönüşür.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Animasyon") {
                Picker("Hareket stili", selection: $settings.animationStyle) {
                    ForEach(AnimationStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Renk") {
                HStack(spacing: 14) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            withAnimation(.snappy) { settings.accent = choice }
                        } label: {
                            Circle()
                                .fill(choice == .artwork
                                      ? AnyShapeStyle(AngularGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple, .pink], center: .center))
                                      : AnyShapeStyle(choice.color.gradient))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(settings.accent == choice ? 0.9 : 0), lineWidth: 2)
                                        .padding(-4)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(choice.title)
                    }
                }
                .padding(.vertical, 4)
                Text("\"Kapak rengi\" seçiliyken ada, çalan şarkının kapağından renk alır.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Kapak rengiyle arka plan parlaması", isOn: $settings.artworkGlow)
                Toggle("Ana sayfada hava durumuna ve saate göre canlı arka plan", isOn: $settings.dynamicBackdrop)
            }

            Section {
                LabeledSlider(title: "Widget koyuluğu", value: $settings.cardDarkness, range: 0...0.8) {
                    "%\(Int(($0 * 100).rounded()))"
                }
                LabeledSlider(title: "Buzlu cam (bulanıklık)", value: $settings.cardBlur, range: 0...1) {
                    "%\(Int(($0 * 100).rounded()))"
                }
                HStack {
                    Spacer()
                    Button("Varsayılana dön") {
                        withAnimation(.smooth) {
                            settings.cardDarkness = 0.16
                            settings.cardBlur = 0.6
                        }
                    }
                }
            } header: {
                Text("Widget kartları")
            } footer: {
                Text("Ayarlar açıkken adanın üstüne gelip değişikliği canlı görebilirsin. Açık temada koyuluk, kartın beyazlığını belirler.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Boyut ve davranış") {
                LabeledSlider(title: "Açık genişlik", value: $settings.expandedWidth, range: 580...820) {
                    "\(Int($0)) pt"
                }
                Toggle("Zamanlayıcı, kronometre ve odak notch'un yanında görünsün", isOn: $settings.showLiveActivity)
            }

            Section {
                Toggle("Şarj takıldı / çıkarıldı, pil azaldı", isOn: $settings.liveCharging)
                Toggle("AirPods ve Bluetooth ses aygıtları", isOn: $settings.liveAudio)
                Toggle("İnternet bağlantısı geldi / gitti", isOn: $settings.liveNetwork)
                Toggle("İndirilenler sekmesi (süren indirmeler ve son dosyalar)", isOn: $settings.liveDownloads)
            } header: {
                Text("Sistem canlı aktiviteleri")
            } footer: {
                Text("Şarj, ses aygıtı ve internet olayları notch'un iki yanında birkaç saniye görünür. İndirmeler notch'u genişletmez; adayı açınca İndirilenler sekmesinde görünür. macOS bir kez İndirilenler klasörü izni isteyebilir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Ayarlarda canlı küçük ada önizlemesi
struct IslandPreview: View {
    let accent: Color
    let style: AnimationStyle
    let light: Bool
    @State private var open = false

    init(accent: Color, style: AnimationStyle, light: Bool) {
        self.accent = accent
        self.style = style
        self.light = light
    }

    private var lightOpen: Bool { light && open }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: open ? 10 : 5, bottomRadius: open ? 22 : 9)
                .fill(lightOpen ? Color(white: 0.97) : Color.black)
                .shadow(color: .black.opacity(lightOpen ? 0.2 : 0), radius: 10, y: 4)
                .overlay(alignment: .bottom) {
                    if open {
                        RadialGradient(colors: [accent.opacity(0.5), .clear], center: .bottom, startRadius: 0, endRadius: 160)
                            .clipShape(NotchShape(topRadius: 10, bottomRadius: 22))
                            .transition(.opacity)
                    }
                }
                .frame(width: open ? 300 : 150, height: open ? 96 : 22)
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: open ? 10 : 4)
                    .fill(accent.gradient)
                    .frame(width: open ? 52 : 14, height: open ? 52 : 14)
                if open {
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill((lightOpen ? Color.black : Color.white).opacity(0.8)).frame(width: 110, height: 7)
                        Capsule().fill((lightOpen ? Color.black : Color.white).opacity(0.35)).frame(width: 70, height: 6)
                        Capsule().fill(accent).frame(width: 140, height: 4).padding(.top, 6)
                    }
                    .transition(.blurFade)
                }
                Spacer(minLength: 0)
                EqualizerBars(color: accent, height: open ? 18 : 10)
                    .frame(width: 20)
            }
            .padding(.horizontal, open ? 26 : 8)
            .padding(.top, open ? 26 : 4)
            .frame(width: open ? 300 : 150)
        }
        .frame(height: 110, alignment: .top)
        .animation(style.animation, value: open)
        .onHover { open = $0 }
        .onTapGesture { open.toggle() }
        .help("Önizleme: üzerine gel")
    }
}

// MARK: - Medya

struct MediaPane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var media: MediaController

    var body: some View {
        Form {
            Section("Kaynaklar") {
                Toggle(isOn: $settings.useSpotifyApp) {
                    Label("Spotify uygulaması", systemImage: "music.note")
                }
                Toggle(isOn: $settings.useMusicApp) {
                    Label("Apple Music uygulaması", systemImage: "music.quarternote.3")
                }
                Toggle(isOn: $settings.useBrowsers) {
                    Label("Tarayıcılar (Chrome, Safari, Brave, Edge, Arc)", systemImage: "globe")
                }
                Toggle(isOn: $settings.useSystemMedia) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Sistem geneli \"Şu an çalan\" (deneysel)", systemImage: "waveform")
                        Text("Diğer tüm uygulamaları yakalamaya çalışır. macOS sürümüne göre çalışmayabilir.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Tarayıcı siteleri") {
                TextField("Takip edilen siteler", text: $settings.browserSites, axis: .vertical)
                    .lineLimit(2...4)
                Text("Virgülle ayır. Ör: open.spotify.com, youtube.com, music.youtube.com")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !media.blockedBrowsers.isEmpty {
                    Label("\(media.blockedBrowsers.joined(separator: ", ")) için JavaScript izni kapalı",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                DisclosureGroup("Tarayıcıda izni nasıl açarım?") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("**Chrome / Brave / Edge:** Menü çubuğunda Görünüm › Geliştirici › \"Apple Events'ten JavaScript'e izin ver\" seçeneğini işaretle.")
                        Text("**Safari:** Ayarlar › Gelişmiş › \"Web geliştiricileri için özellikleri göster\"i aç; sonra Geliştir menüsünde \"Apple Events'ten JavaScript'e izin ver\".")
                        Text("İlk denemede macOS \"Ada, Chrome'u denetlemek istiyor\" diye soracak, izin ver.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .padding(.vertical, 4)
                }
            }

            Section("Yenileme") {
                Picker("Yenileme sıklığı", selection: $settings.pollInterval) {
                    Text("Hızlı (0.5 sn)").tag(0.5)
                    Text("Normal (1 sn)").tag(1.0)
                    Text("Tasarruflu (2 sn)").tag(2.0)
                }
            }

            Section("Şu an") {
                if let track = media.track {
                    LabeledContent("Kaynak", value: track.source)
                    LabeledContent("Parça", value: track.title)
                    LabeledContent("Sanatçı", value: track.artist.isEmpty ? "—" : track.artist)
                    LabeledContent("Durum", value: track.isPlaying ? "Çalıyor" : "Duraklatıldı")
                } else {
                    Text("Çalan bir şey yok").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Widget'lar

struct WidgetsPane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var shortcuts: ShortcutsService
    @ObservedObject var countdowns: CountdownStore

    var body: some View {
        Form {
            Section {
                if settings.widgets.isEmpty {
                    Text("Ana sayfada widget yok. Aşağıdaki kütüphaneden ekle.")
                        .foregroundStyle(.secondary)
                }
                ForEach(settings.widgets) { kind in
                    HStack(spacing: 10) {
                        WidgetIcon(kind: kind, size: 24)
                        Text(kind.title)
                        Spacer()
                        let index = settings.widgets.firstIndex(of: kind) ?? 0
                        Button { move(kind, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                        Button { move(kind, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(index == settings.widgets.count - 1)
                        Button { toggle(kind) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                            .buttonStyle(.borderless)
                            .help("Ana sayfadan kaldır")
                    }
                }
            } header: {
                Text("Ana sayfadaki widget'lar")
            } footer: {
                Text("Oklarla sıralamayı değiştir. Müzik çalarken \"Şimdi çalıyor\" kartı otomatik olarak en başa gelir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Kütüphane") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                    ForEach(WidgetKind.allCases) { kind in
                        LibraryCard(kind: kind, added: settings.widgets.contains(kind)) { toggle(kind) }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Ay takvimi ve etkinlikler") {
                switch calendar.status {
                case .ok:
                    Label("Takvim erişimi açık", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .denied:
                    Label("Takvim izni verilmemiş (ay takvimi yine çalışır, etkinlik noktaları görünmez)",
                          systemImage: "xmark.circle.fill").foregroundStyle(.orange)
                    Button("Gizlilik ayarlarını aç") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                case .unavailable:
                    Text("Etkinlikler için Ada'yı build-app.sh ile .app olarak çalıştır.")
                        .foregroundStyle(.secondary)
                case .unknown:
                    Button("Takvim izni iste") { calendar.start() }
                }
            }

            Section("Hava durumu") {
                TextField("Şehir", text: $settings.weatherCity)
                if let w = weather.current {
                    LabeledContent("Şu an") {
                        Label("\(w.city): \(Int(w.temperature.rounded()))°, \(w.summary)", systemImage: w.symbol)
                            .symbolRenderingMode(.multicolor)
                    }
                } else if weather.failed {
                    Text("Şehir bulunamadı ya da bağlantı yok").foregroundStyle(.orange)
                }
                Button("Şimdi yenile") { weather.refresh(city: settings.weatherCity) }
            }

            Section {
                Toggle("Toplantıdan 5 dakika önce adayı aç ve haber ver", isOn: $settings.meetingAlert)
            } header: {
                Text("Sıradaki toplantı")
            } footer: {
                Text("Takvimdeki etkinliğin bağlantısında, konumunda ya da notlarında Teams / Zoom / Meet / Webex linki varsa \"Katıl\" butonu çıkar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if shortcuts.all.isEmpty {
                    Text("Kestirme bulunamadı. Kestirmeler uygulamasında oluşturduktan sonra yenile.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shortcuts.all, id: \.self) { name in
                    Toggle(name, isOn: Binding(
                        get: { settings.shortcutNames.contains(name) },
                        set: { on in
                            if on { if !settings.shortcutNames.contains(name) { settings.shortcutNames.append(name) } }
                            else { settings.shortcutNames.removeAll { $0 == name } }
                        }))
                }
                Button("Listeyi yenile") { shortcuts.load(force: true) }
            } header: {
                Text("Kestirmeler")
            } footer: {
                Text("Hiçbiri seçili değilse ilk 6 kestirme gösterilir. Widget en fazla 6 tane gösterir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onAppear { shortcuts.load() }

            Section {
                TextField("RSS / Atom adresleri", text: $settings.newsFeeds, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Haber kaynakları")
            } footer: {
                Text("Virgülle ayır. Ör: https://feeds.bbci.co.uk/turkce/rss.xml")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(countdowns.sorted) { event in
                    HStack {
                        if let symbol = event.symbol {
                            Image(systemName: symbol).foregroundStyle(.orange).frame(width: 20)
                        } else {
                            Text(event.emoji)
                        }
                        VStack(alignment: .leading) {
                            Text(event.title)
                            Text(event.date.formatted(.dateTime.day().month(.wide).year().locale(TR.locale)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(CountdownEvent.remainingText(to: event.date))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Button { withAnimation(.smooth) { countdowns.remove(event.id) } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                AddCountdownForm(store: countdowns)
            } header: {
                Text("Geri sayım günleri (Zamanlayıcı sekmesi)")
            }

            Section {
                Text("Konum olarak hava durumu şehri kullanılır; 60 km yarıçap taranır. Veri: OpenSky Network (anonim kota sınırlı, 5 dakikada bir yenilenir).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Tepemdeki uçaklar")
            }

            Section {
                TextField("Saat dilimleri", text: $settings.worldClocks, axis: .vertical)
                    .lineLimit(1...3)
            } header: {
                Text("Dünya saatleri")
            } footer: {
                Text("Virgülle ayır, en fazla 4. Ör: Europe/Istanbul, Africa/Cairo, Asia/Manila, Europe/London, America/New_York")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Havalimanı ICAO kodu", text: $settings.metarStation)
            } header: {
                Text("METAR")
            } footer: {
                Text("Ör: LTFM (İstanbul), LTFJ (Sabiha Gökçen), LTBJ (İzmir), LTAI (Antalya). Veri: aviationweather.gov")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("GitHub") {
                TextField("Kullanıcı adı", text: $settings.githubUser)
            }

            Section("Su takibi") {
                Stepper("Günlük hedef: \(settings.waterGoal) bardak", value: $settings.waterGoal, in: 1...20)
                Picker("Hatırlatıcı", selection: $settings.waterReminderMinutes) {
                    Text("Kapalı").tag(0)
                    Text("30 dakikada bir").tag(30)
                    Text("45 dakikada bir").tag(45)
                    Text("Saatte bir").tag(60)
                    Text("90 dakikada bir").tag(90)
                    Text("2 saatte bir").tag(120)
                }
                Text("Hatırlatıcı yalnızca 09:00–22:00 arasında ve hedefe ulaşmadıysan çalar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Odak modu (Zamanlayıcı sekmesi)") {
                Stepper("Odak: \(settings.pomodoroWork) dk", value: $settings.pomodoroWork, in: 5...90, step: 5)
                Stepper("Kısa mola: \(settings.pomodoroShortBreak) dk", value: $settings.pomodoroShortBreak, in: 1...30)
                Stepper("Uzun mola (4 odakta bir): \(settings.pomodoroLongBreak) dk", value: $settings.pomodoroLongBreak, in: 5...60, step: 5)
            }

            Section("Uygulama başlatıcı") {
                let apps = launchApps(for: settings.launcherApps)
                ForEach(apps) { app in
                    HStack(spacing: 10) {
                        if let icon = AppIconCache.icon(for: app.id) {
                            Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                        }
                        Text(app.name)
                        Spacer()
                        Button { settings.launcherApps.removeAll { $0 == app.id } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button("Uygulama ekle…") { addApps() }
                Text("İlk 8 uygulama widget'ta görünür. Yüklü olmayanlar otomatik atlanır.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func toggle(_ kind: WidgetKind) {
        withAnimation(.smooth) {
            if settings.widgets.contains(kind) {
                settings.widgets.removeAll { $0 == kind }
            } else {
                settings.widgets.append(kind)
            }
        }
    }

    private func move(_ kind: WidgetKind, by delta: Int) {
        guard let i = settings.widgets.firstIndex(of: kind) else { return }
        let j = i + delta
        guard settings.widgets.indices.contains(j) else { return }
        withAnimation(.smooth) { settings.widgets.swapAt(i, j) }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Ekle"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.launcherApps.contains(id) {
                settings.launcherApps.append(id)
            }
        }
    }
}

struct AddCountdownForm: View {
    let store: CountdownStore
    @State private var title = ""
    @State private var emoji = "🎉"
    @State private var date = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()

    init(store: CountdownStore) {
        self.store = store
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $emoji)
                .frame(width: 36)
                .multilineTextAlignment(.center)
            TextField("Etkinlik adı (ör. Tatil)", text: $title)
            DatePicker("", selection: $date, displayedComponents: .date)
                .labelsHidden()
                .frame(width: 120)
            Button("Ekle") {
                let name = title.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                withAnimation(.smooth) { store.add(title: name, emoji: emoji, date: date) }
                title = ""
            }
            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

struct WidgetIcon: View {
    let kind: WidgetKind
    let size: CGFloat

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(kind.color.gradient))
    }
}

struct LibraryCard: View {
    let kind: WidgetKind
    let added: Bool
    let action: () -> Void
    @State private var hover = false

    init(kind: WidgetKind, added: Bool, action: @escaping () -> Void) {
        self.kind = kind
        self.added = added
        self.action = action
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WidgetIcon(kind: kind, size: 34)
                .scaleEffect(hover ? 1.08 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.title).font(.system(size: 12, weight: .semibold))
                Text(kind.summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: action) {
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(added ? Color.green : Color.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(added ? "Ana sayfadan kaldır" : "Ana sayfaya ekle")
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.08 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(added ? kind.color.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
    }
}

// MARK: - Bildirimler

struct NotificationsPane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var model: IslandModel

    private var host: String { ProcessInfo.processInfo.hostName }

    private var curlExample: String {
        var lines = ["curl -X POST http://\(host):\(settings.port) \\"]
        if !settings.token.isEmpty { lines.append("  -H \"X-Ada-Token: \(settings.token)\" \\") }
        lines.append("  -H \"Content-Type: application/json\" \\")
        lines.append("  -d '{\"title\":\"Build bitti\",\"body\":\"Her şey yeşil ✅\",\"app\":\"Pi\",\"icon\":\"checkmark.seal.fill\"}'")
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Form {
            Section("Sunucu") {
                Toggle("Bildirim sunucusu açık", isOn: $settings.serverEnabled)
                TextField("Port", value: $settings.port, format: .number.grouping(.never))
                TextField("Token (isteğe bağlı)", text: $settings.token)
                Text("Token koyarsan istekler \"X-Ada-Token\" başlığıyla gelmek zorunda. Yerel ağda önerilir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Davranış") {
                LabeledSlider(title: "Kendiliğinden açık kalma", value: $settings.peekDuration, range: 2...10) {
                    "\(Int($0.rounded())) sn"
                }
                Toggle("Bildirim sesi", isOn: $settings.notificationSound)
                Button("Test bildirimi gönder") { model.sendTestNotification() }
            }

            Section("Örnek istek") {
                Text(curlExample)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Button("Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(curlExample, forType: .string)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Hakkında

struct AboutPane: View {
    @ObservedObject var settings: AdaSettings
    @ObservedObject var updater: Updater

    private let github = URL(string: "https://github.com/aliapaydin")!
    private let project = URL(string: "https://github.com/\(Updater.repository)")!
    private let issues = URL(string: "https://github.com/\(Updater.repository)/issues")!
    private let sifirGecikme = URL(string: "https://sifirgecikme.com")!

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                hero
                developerCard
                updateCard
                credits
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Uygulama

    private var hero: some View {
        VStack(spacing: 8) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 112, height: 112)
                    .offset(y: sin(t * 1.6) * 3)
                    .rotationEffect(.degrees(sin(t * 0.9) * 1.5))
                    .shadow(color: Color.purple.opacity(0.45), radius: 22, y: 10)
            }
            .frame(height: 124)
            Text("Ada")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Sürüm \(updater.currentVersion) · MacBook notch'u için Dynamic Island")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Geliştirici

    private var developerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [.orange, .pink, .purple],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("AA")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .frame(width: 58, height: 58)
                .shadow(color: .pink.opacity(0.35), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Ali Apaydın")
                        .font(.system(size: 18, weight: .semibold))
                    Text("Oyunlar, uygulamalar ve küçük araçlar geliştiriyor.\nSıfır Gecikme'nin kurucusu.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                LinkChip(title: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", url: github)
                LinkChip(title: "Sıfır Gecikme", symbol: "bolt.fill", url: sifirGecikme)
                LinkChip(title: "Ada'nın sayfası", symbol: "shippingbox.fill", url: project)
                LinkChip(title: "Hata bildir", symbol: "ladybug.fill", url: issues)
            }

            Text("Ada'yı kendi MacBook'um için yaptım; sen de beğendiysen GitHub'da bir yıldız bırak ⭐️")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    // MARK: Güncelleme

    private var statusText: String {
        switch updater.state {
        case .idle: return "Henüz denetlenmedi"
        case .checking: return "Denetleniyor…"
        case .upToDate: return "Ada güncel 🎉"
        case .available: return "Yeni sürüm hazır: \(updater.latestVersion ?? "")"
        case .downloading: return "İndiriliyor…"
        case .installing: return "Kuruluyor, birazdan yeniden açılacak…"
        case .failed(let message): return message
        }
    }

    private var statusColor: Color {
        switch updater.state {
        case .upToDate: return .green
        case .available: return .blue
        case .failed: return .orange
        default: return .secondary
        }
    }

    private var busy: Bool {
        switch updater.state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.blue.gradient)
                    .symbolEffect(.pulse, isActive: busy)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Güncellemeler").font(.headline)
                    Text(statusText)
                        .font(.callout)
                        .foregroundStyle(statusColor)
                        .contentTransition(.opacity)
                }
                Spacer()
                if busy {
                    ProgressView().controlSize(.small)
                } else if updater.state == .available {
                    Button("Şimdi güncelle") { Task { await updater.install() } }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Denetle") { Task { await updater.check(userInitiated: true) } }
                }
            }

            if let checked = updater.lastChecked {
                Text("Son denetim: \(checked.formatted(.dateTime.hour().minute().locale(TR.locale)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("Güncellemeleri otomatik denetle (6 saatte bir)", isOn: $settings.autoCheckUpdates)
            Toggle("Yeni sürüm çıkınca otomatik kur ve yeniden başlat", isOn: $settings.autoInstallUpdates)
                .disabled(!settings.autoCheckUpdates)

            if !updater.releaseNotes.isEmpty {
                DisclosureGroup("Sürüm notları (\(updater.latestVersion ?? ""))") {
                    Text(updater.releaseNotes)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
            }

            Link("Tüm sürümler", destination: Updater.releasesPage)
                .font(.callout)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .animation(.smooth, value: updater.state)
    }

    // MARK: Teşekkürler

    private var credits: some View {
        Text("Veriler: Open-Meteo · Frankfurter (ECB) · xaus.com · aviationweather.gov · OpenSky · github-contributions-api\nSwiftUI ile, bol çay eşliğinde yapıldı ☕️")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
    }
}

struct LinkChip: View {
    let title: String
    let symbol: String
    let url: URL
    @State private var hover = false

    init(title: String, symbol: String, url: URL) {
        self.title = title
        self.symbol = symbol
        self.url = url
    }

    var body: some View {
        Link(destination: url) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.primary.opacity(hover ? 0.12 : 0.06)))
                .scaleEffect(hover ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
    }
}
