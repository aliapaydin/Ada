import AppKit

/// GitHub Releases üzerinden kendi kendini güncelleme.
/// Yeni sürüm: github.com/aliapaydin/Ada/releases (etiket "v0.6" gibi, ekinde Ada.zip).
@MainActor
final class Updater: ObservableObject {
    static let repository = "aliapaydin/Ada"

    enum State: Equatable {
        case idle, checking, upToDate, available, downloading, installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var latestVersion: String?
    @Published private(set) var releaseNotes = ""
    @Published private(set) var lastChecked: Date?

    var onUpdateAvailable: (@MainActor (String) -> Void)?
    var onWillInstall: (@MainActor (String) -> Void)?

    private var downloadURL: URL?
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
    }

    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases")! }

    func start() {
        guard timer == nil else { return }
        // Açılıştan biraz sonra, sonra 6 saatte bir
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            MainActor.assumeIsolated {
                guard AdaSettings.shared.autoCheckUpdates else { return }
                Task { await self?.check() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard AdaSettings.shared.autoCheckUpdates else { return }
                Task { await self?.check() }
            }
        }
    }

    // MARK: - Denetleme

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let body: String?
        let assets: [Asset]
    }

    func check(userInitiated: Bool = false) async {
        switch state {
        case .checking, .downloading, .installing: return
        default: break
        }
        state = .checking
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Ada-Updater", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 {
                state = .failed("Henüz yayınlanmış bir sürüm yok")
                return
            }
            guard status == 200 else {
                state = .failed("GitHub yanıt vermedi (\(status))")
                return
            }

            let release = try JSONDecoder().decode(Release.self, from: data)
            let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            latestVersion = version
            releaseNotes = release.body ?? ""
            lastChecked = Date()
            downloadURL = release.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })?.browser_download_url

            guard Self.isNewer(version, than: currentVersion), downloadURL != nil else {
                state = .upToDate
                return
            }
            state = .available
            if AdaSettings.shared.autoInstallUpdates && !userInitiated && AdaSettings.isBundled {
                await install()
            } else {
                onUpdateAvailable?(version)
            }
        } catch {
            state = .failed("Bağlantı hatası: \(error.localizedDescription)")
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: - Kurulum

    func install() async {
        guard let url = downloadURL, let version = latestVersion else { return }
        guard AdaSettings.isBundled else {
            state = .failed("Güncelleme yalnızca Ada.app olarak çalışırken kurulabilir")
            return
        }
        state = .downloading
        do {
            let (downloaded, _) = try await URLSession.shared.download(from: url)
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("ada-update-\(UUID().uuidString)")
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("Ada.zip")
            try fm.moveItem(at: downloaded, to: zip)

            state = .installing
            guard await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) == 0,
                  let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
                    .first(where: { $0.pathExtension == "app" }) else {
                state = .failed("İndirilen paket açılamadı")
                return
            }
            // Güvenlik: yalnızca aynı uygulamayla değiştir
            guard Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                state = .failed("İndirilen paket Ada değil")
                return
            }

            onWillInstall?(version)
            try? await Task.sleep(nanoseconds: 3_000_000_000)

            let current = Bundle.main.bundleURL.path
            let pid = ProcessInfo.processInfo.processIdentifier
            // Ada kapanınca eskisini yenisiyle değiştir ve yeniden aç
            let script = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf "\(current)"
            mv "\(newApp.path)" "\(current)"
            xattr -dr com.apple.quarantine "\(current)" 2>/dev/null
            open "\(current)"
            rm -rf "\(work.path)"
            """
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", script]
            try process.run()
            NSApp.terminate(nil)
        } catch {
            state = .failed("Güncelleme kurulamadı: \(error.localizedDescription)")
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) async -> Int32 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = arguments
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    continuation.resume(returning: p.terminationStatus)
                } catch {
                    continuation.resume(returning: -1)
                }
            }
        }
    }
}
