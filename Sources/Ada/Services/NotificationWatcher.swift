import AppKit
import ApplicationServices

struct CapturedNotification {
    let app: String
    let title: String
    let body: String
}

/// Hangi uygulamaların bildirimleri yakalanacak
struct AppFilter {
    let mode: NotificationFilterMode
    let apps: Set<String>   // küçük harf

    func allows(_ app: String) -> Bool {
        let key = app.lowercased()
        switch mode {
        case .all: return true
        case .only: return apps.contains(key)
        case .except: return !apps.contains(key)
        }
    }
}

/// Bildirim Merkezi'nin ekrana düşürdüğü banner'ları Erişilebilirlik API'siyle okur.
/// Apple'ın resmi bir "başka uygulamaların bildirimlerini oku" API'si yok; bu yol
/// ekranda görünen banner'ı okur. Rahatsız Etme açıkken banner çıkmadığı için yakalanmaz.
final class NotificationWatcher {
    var onNotification: (@MainActor (CapturedNotification) -> Void)?

    private let queue = DispatchQueue(label: "ada.notification-watcher", qos: .userInitiated)
    private var timer: Timer?
    private var inFlight = false          // yalnızca ana thread

    // Aşağıdakiler yalnızca `queue` üzerinde kullanılır
    private var seen: [String: Date] = [:]
    private var hideBanners = false
    private var filter = AppFilter(mode: .all, apps: [])

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func update(hideBanners: Bool, filter: AppFilter) {
        queue.async {
            self.hideBanners = hideBanners
            self.filter = filter
        }
    }

    @MainActor
    private func tick() {
        guard !inFlight, AXIsProcessTrusted(),
              let pid = NSRunningApplication
                .runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                .first?.processIdentifier else { return }
        inFlight = true
        queue.async {
            self.scan(pid: pid)
            DispatchQueue.main.async { self.inFlight = false }
        }
    }

    // MARK: - Tarama (arka plan)

    private func scan(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) else { return }

        var banners: [AXUIElement] = []
        for window in windows { collectBanners(window, depth: 0, into: &banners) }

        let now = Date()
        // Bildirim Merkezi paneli açılınca eski bildirimler tekrar gelmesin diye uzun süre hatırla
        seen = seen.filter { now.timeIntervalSince($0.value) < 900 }

        for banner in banners {
            guard let n = parse(banner), filter.allows(n.app) else { continue }
            let key = "\(n.app)|\(n.title)|\(n.body)"
            if seen[key] == nil {
                seen[key] = now
                let callback = onNotification
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { callback?(n) }
                }
            }
            if hideBanners { dismiss(banner) }
        }
    }

    private func collectBanners(_ element: AXUIElement, depth: Int, into out: inout [AXUIElement]) {
        guard depth < 14 else { return }
        if let subrole: String = attribute(element, kAXSubroleAttribute),
           subrole == "AXNotificationCenterBanner" || subrole == "AXNotificationCenterAlert" {
            out.append(element)
            return
        }
        guard let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) else { return }
        for child in children { collectBanners(child, depth: depth + 1, into: &out) }
    }

    private func parse(_ banner: AXUIElement) -> CapturedNotification? {
        var texts: [String] = []
        collectTexts(banner, depth: 0, into: &texts)
        texts = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // Art arda tekrarları at
        texts = texts.enumerated().filter { $0.offset == 0 || $0.element != texts[$0.offset - 1] }.map(\.element)

        let description: String = attribute(banner, kAXDescriptionAttribute) ?? ""
        let parts = description.components(separatedBy: ", ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // Açıklama genelde "Uygulama, Başlık, Metin" biçiminde; ilk parça metinlerde yoksa uygulama adıdır
        var app = ""
        if parts.count >= 2, let first = parts.first, !texts.contains(first) {
            app = first
        }
        if texts.isEmpty {
            texts = Array(parts.dropFirst(app.isEmpty ? 0 : 1))
        }
        guard !texts.isEmpty else { return nil }

        return CapturedNotification(app: app.isEmpty ? "Bildirim" : app,
                                    title: texts[0],
                                    body: texts.dropFirst().joined(separator: " "))
    }

    private func collectTexts(_ element: AXUIElement, depth: Int, into out: inout [String]) {
        guard depth < 10 else { return }
        let role: String = attribute(element, kAXRoleAttribute) ?? ""
        if role == (kAXButtonRole as String) { return }   // "Kapat", "Seçenekler" gibi butonları alma
        if role == (kAXStaticTextRole as String), let value: String = attribute(element, kAXValueAttribute) {
            out.append(value)
        }
        guard let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) else { return }
        for child in children { collectTexts(child, depth: depth + 1, into: &out) }
    }

    private func dismiss(_ banner: AXUIElement) {
        var names: CFArray?
        guard AXUIElementCopyActionNames(banner, &names) == .success,
              let list = names as? [String] else { return }
        // Eylem adları "Name:Close\nTarget:..." gibi; Türkçe sistemde "Kapat" olabilir
        if let close = list.first(where: {
            $0.localizedCaseInsensitiveContains("close") || $0.localizedCaseInsensitiveContains("kapat")
        }) {
            AXUIElementPerformAction(banner, close as CFString)
        }
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
