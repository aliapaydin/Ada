import AppKit
import SwiftUI
import Combine

// MARK: - Panel

final class IslandPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Menü çubuğunun üstüne yerleşebilmek için ekran sınırlamasını kapat
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - Notch ölçüsü

extension NSScreen {
    var notchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - left.width - right.width,
                      height: safeAreaInsets.top)
    }

    var menuBarHeight: CGFloat {
        max(24, frame.maxY - visibleFrame.maxY)
    }
}

// MARK: - Controller

@MainActor
final class IslandController {
    let model: IslandModel
    private var settings: AdaSettings { model.settings }

    private var panel: IslandPanel?
    private var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var server: NotificationServer?
    private let watcher = NotificationWatcher()
    private var dragPoll: Timer?
    private var dragCountAtRest = 0
    private var settingsWindow: NSWindow?

    init(model: IslandModel) {
        self.model = model
    }

    func start() {
        updateScreen()

        let panel = IslandPanel(contentRect: windowFrame())
        let model = self.model
        let root = NamespaceProvider { ns in
            IslandView(model: model, settings: model.settings, media: model.media, timer: model.timer,
                       pomodoro: model.pomodoro, stopwatch: model.stopwatch, ns: ns)
        }
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel

        model.openSettings = { [weak self] in self?.openSettings() }
        model.sendTestNotification = { [weak self] in
            self?.deliver(IslandMessage(title: "Merhaba 👋", body: "Bu bir test bildirimi, her şey yolunda.",
                                        app: "Ada", icon: "sparkles"))
        }

        // Açıkken tıklanabilir, kapalıyken alttaki menü çubuğuna tıklamalar geçsin
        model.$expanded
            .sink { [weak self] expanded in self?.panel?.ignoresMouseEvents = !expanded }
            .store(in: &bag)

        installMouseMonitors()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }

        // Ayar değişikliklerini canlı uygula
        settings.$expandedWidth
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &bag)

        // dropFirst: açılışta zaten bir kez başlatılıyor; ikinci kez başlatmak portu çakıştırıyordu
        Publishers.Merge(settings.$serverEnabled.removeDuplicates().dropFirst().map { _ in () },
                         settings.$port.removeDuplicates().dropFirst().map { _ in () })
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] in self?.restartServer() }
            .store(in: &bag)

        settings.$weatherCity
            .removeDuplicates()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] city in self?.model.weather.refresh(city: city) }
            .store(in: &bag)

        settings.$widgets
            .receive(on: RunLoop.main)
            .sink { [weak self] widgets in self?.activateWidgets(widgets) }
            .store(in: &bag)

        settings.$metarStation
            .removeDuplicates()
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] station in self?.model.metar.refresh(station: station) }
            .store(in: &bag)

        settings.$githubUser
            .removeDuplicates()
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] user in self?.model.github.refresh(user: user) }
            .store(in: &bag)

        model.pomodoro.onPhaseEnd = { [weak self] text in
            self?.deliver(IslandMessage(title: text, body: nil, app: "Pomodoro", icon: "timer.circle.fill"),
                          playSound: false)
        }
        model.water.onReminder = { [weak self] in
            guard let self else { return }
            self.deliver(IslandMessage(title: "Su içme zamanı 💧",
                                       body: "Bugün \(self.model.water.count)/\(self.settings.waterGoal) bardak",
                                       app: "Su", icon: "drop.fill"))
        }

        // Dosya sürüklenirken notch'a gelinirse adayı aç (raf widget'ına bırakmak için)
        dragCountAtRest = NSPasteboard(name: .drag).changeCount
        dragPoll = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDrag() }
        }

        model.timer.onFinish = { [weak self] in
            self?.deliver(IslandMessage(title: "Süre doldu ⏰", body: "Zamanlayıcı bitti",
                                        app: "Zamanlayıcı", icon: "timer"))
        }

        // Diğer uygulamaların bildirimleri
        watcher.onNotification = { [weak self] captured in self?.handleCaptured(captured) }
        settings.$captureNotifications
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                guard let self else { return }
                if on {
                    if !MediaKeys.isTrusted { MediaKeys.requestTrust() }
                    self.watcher.start()
                } else {
                    self.watcher.stop()
                }
            }
            .store(in: &bag)
        Publishers.CombineLatest3(settings.$hideSystemBanners, settings.$notificationFilter, settings.$notificationApps)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.watcher.update(hideBanners: self.settings.hideSystemBanners, filter: self.settings.appFilter)
            }
            .store(in: &bag)

        // Sistem teması (Açık/Koyu) takibi
        updateSystemAppearance()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // effectiveAppearance kısa bir gecikmeyle güncelleniyor
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    MainActor.assumeIsolated { self?.updateSystemAppearance() }
                }
            }
        }

        // Otomatik güncelleme (GitHub Releases)
        model.updater.onUpdateAvailable = { [weak self] version in
            self?.deliver(IslandMessage(title: "Ada \(version) çıktı 🎉",
                                        body: "Ayarlar › Hakkında'dan tek tıkla güncelleyebilirsin",
                                        app: "Ada", icon: "arrow.down.app.fill"))
        }
        model.updater.onWillInstall = { [weak self] version in
            self?.deliver(IslandMessage(title: "Ada \(version) kuruluyor…",
                                        body: "Birkaç saniye içinde yeniden açılacak",
                                        app: "Ada", icon: "arrow.triangle.2.circlepath"))
        }
        model.updater.start()

        model.media.start()
        model.stats.start()
        model.weather.start(city: settings.weatherCity)
        restartServer()
    }

    private func updateSystemAppearance() {
        let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        model.systemIsDark = match == .darkAqua
    }

    // MARK: Widget servisleri

    private func activateWidgets(_ widgets: [WidgetKind]) {
        let set = Set(widgets)
        if set.contains(.calendar) || set.contains(.month) { model.calendar.start() }
        if set.contains(.clipboard) { model.clipboard.start() } else { model.clipboard.stop() }
        if set.contains(.currency) { model.currency.start() }
        if set.contains(.metar) { model.metar.start(station: settings.metarStation) }
        if set.contains(.network) { model.network.start() } else { model.network.stop() }
        if set.contains(.water) { model.water.start() } else { model.water.stop() }
        if set.contains(.github) { model.github.start(user: settings.githubUser) }
        if !set.contains(.mirror) { model.camera.forceStop() }
    }

    private func checkDrag() {
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        let dragBoard = NSPasteboard(name: .drag)

        guard pressed else {
            // Bırakıldı: sürükleme durumlarını sıfırla
            dragCountAtRest = dragBoard.changeCount
            if model.draggingWidget != nil {
                EdgeScroller.shared.stop()
                withAnimation(.smooth(duration: 0.25)) { model.draggingWidget = nil }
            }
            if model.focusShelf { model.focusShelf = false }
            return
        }

        // Yalnızca gerçek bir DOSYA sürüklemesi (pencere sürükleme değil)
        guard settings.widgets.contains(.shelf),
              dragBoard.changeCount != dragCountAtRest,
              dragBoard.types?.contains(.fileURL) == true else { return }

        let p = NSEvent.mouseLocation
        if !model.expanded, insideCollapsed(p) {
            closeWork?.cancel(); closeWork = nil
            model.tab = .home
            model.expanded = true
            model.focusShelf = true
        } else if model.expanded, insideExpanded(p), !model.focusShelf {
            model.tab = .home
            model.focusShelf = true
        }
    }

    // MARK: Geometri

    private func updateScreen() {
        screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
        model.notchSize = screen.notchSize
            ?? CGSize(width: 185, height: screen.menuBarHeight)
    }

    private func windowFrame() -> NSRect {
        // Gölge ve parlama için ada ölçüsünden biraz büyük
        let w = model.expandedSize.width + 90
        let h = model.expandedSize.height + 60
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
    }

    private func islandRect(expanded: Bool) -> NSRect {
        let size = expanded ? model.expandedSize : model.collapsedSize
        return NSRect(x: screen.frame.midX - size.width / 2,
                      y: screen.frame.maxY - size.height,
                      width: size.width,
                      height: size.height)
    }

    private func relayout() {
        updateScreen()
        panel?.setFrame(windowFrame(), display: true)
    }

    // MARK: Fare (gecikmeli aç/kapa = titreme yok)

    private func installMouseMonitors() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMouse() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouse() }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func insideExpanded(_ p: NSPoint) -> Bool {
        islandRect(expanded: true).insetBy(dx: -10, dy: -10).contains(p)
    }

    private func insideCollapsed(_ p: NSPoint) -> Bool {
        islandRect(expanded: false).insetBy(dx: -8, dy: -4).contains(p)
    }

    private func handleMouse() {
        let p = NSEvent.mouseLocation
        if model.expanded {
            if insideExpanded(p) {
                closeWork?.cancel(); closeWork = nil
                model.peeking = false
            } else if !model.peeking, closeWork == nil, NSEvent.pressedMouseButtons == 0 {
                closeWork = schedule(after: settings.closeDelay) { [weak self] in
                    guard let self else { return }
                    self.closeWork = nil
                    // Sürükleme sürerken kapanma
                    if !self.insideExpanded(NSEvent.mouseLocation), NSEvent.pressedMouseButtons == 0 {
                        self.collapse()
                    }
                }
            }
        } else {
            if insideCollapsed(p) {
                if openWork == nil {
                    openWork = schedule(after: settings.openDelay) { [weak self] in
                        guard let self else { return }
                        self.openWork = nil
                        if self.insideCollapsed(NSEvent.mouseLocation) { self.expand() }
                    }
                }
            } else {
                openWork?.cancel(); openWork = nil
            }
        }
    }

    private func schedule(after delay: Double, _ block: @escaping @MainActor @Sendable () -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem { MainActor.assumeIsolated { block() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
        return work
    }

    private func expand() {
        switch settings.startTab {
        case .home: model.tab = .home
        case .media: model.tab = .media
        case .smart: model.tab = model.media.isPlaying ? .media : .home
        case .last: break
        }
        model.expanded = true
        if settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    private func collapse() {
        model.peeking = false
        model.expanded = false
    }

    // MARK: Bildirim & peek

    private func deliver(_ message: IslandMessage, playSound: Bool = true) {
        withAnimation(settings.animationStyle.animation) {
            model.addMessage(message)
        }
        if playSound && settings.notificationSound { NSSound(named: "Tink")?.play() }
        peek(.inbox)
    }

    private func handleCaptured(_ n: CapturedNotification) {
        model.noteSeenApp(n.app)
        guard settings.appFilter.allows(n.app) else { return }
        // Sistem zaten kendi sesini çaldığı için ikinci bir ses çalma
        deliver(IslandMessage(title: n.title,
                              body: n.body.isEmpty ? nil : n.body,
                              app: n.app,
                              icon: nil,
                              bundleID: Self.bundleID(forAppNamed: n.app)),
                playSound: false)
    }

    private static func bundleID(forAppNamed name: String) -> String? {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name }) {
            return running.bundleIdentifier
        }
        for folder in ["/Applications", "/System/Applications", "/System/Applications/Utilities"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).app")
            if let id = Bundle(url: url)?.bundleIdentifier { return id }
        }
        return nil
    }

    func peek(_ tab: IslandModel.Tab) {
        closeWork?.cancel(); closeWork = nil
        model.tab = tab
        model.peeking = true
        model.expanded = true

        peekWork?.cancel()
        peekWork = schedule(after: settings.peekDuration) { [weak self] in
            guard let self, self.model.peeking else { return }
            self.model.peeking = false
            if !self.insideExpanded(NSEvent.mouseLocation) { self.collapse() }
        }
    }

    private func restartServer() {
        server?.stop()
        server = nil
        guard settings.serverEnabled else { return }
        let s = NotificationServer(port: UInt16(clamping: settings.port))
        s.onMessage = { [weak self] message in self?.deliver(message) }
        s.start()
        server = s
    }

    // MARK: Ayarlar penceresi

    func openSettings() {
        collapse()
        if settingsWindow == nil {
            let view = SettingsView(settings: settings,
                                    model: model,
                                    media: model.media,
                                    weather: model.weather,
                                    calendar: model.calendar)
            let host = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: host)
            window.title = "Ada Ayarları"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 780, height: 560))
            window.center()
            settingsWindow = window
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) {
                        self.model.editingWidgets = false
                        self.model.draggingWidget = nil
                    }
                }
            }
        }
        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { model.editingWidgets = true }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
