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
            let (downloaded, response) = try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                state = .failed("İndirme başarısız (HTTP \(http.statusCode)). Sürümde Ada.zip dosyası var mı?")
                return
            }
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("ada-update-\(UUID().uuidString)")
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("Ada.zip")
            try fm.moveItem(at: downloaded, to: zip)

            let size = (try? fm.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? 0
            guard size > 100_000 else {
                state = .failed("İndirilen dosya çok küçük (\(size) bayt), bozuk ya da yanlış dosya yüklenmiş")
                return
            }

            state = .installing
            let extract = work.appendingPathComponent("x")
            try fm.createDirectory(at: extract, withIntermediateDirectories: true)
            var result = await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, extract.path])
            if result.status != 0 {
                // Yedek yol: unzip
                result = await Self.run("/usr/bin/unzip", ["-q", "-o", zip.path, "-d", extract.path])
            }
            guard result.status == 0 else {
                let detail = result.output.split(separator: "\n").first.map(String.init) ?? "kod \(result.status)"
                state = .failed("Zip açılamadı: \(detail)")
                return
            }
            guard let newApp = Self.findApp(in: extract) else {
                let items = ((try? fm.contentsOfDirectory(atPath: extract.path)) ?? [])
                    .filter { $0 != "__MACOSX" }
                    .prefix(4)
                    .joined(separator: ", ")
                state = .failed("Zip içinde Ada.app bulunamadı (içerik: \(items.isEmpty ? "boş" : items))")
                return
            }
            // Güvenlik: yalnızca aynı uygulamayla değiştir
            guard Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                let found = Bundle(url: newApp)?.bundleIdentifier ?? "kimliksiz"
                state = .failed("İndirilen paket Ada değil (\(newApp.lastPathComponent), \(found))")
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

    /// .app paketini en fazla 3 seviye derinlikte arar (__MACOSX hariç)
    private static func findApp(in dir: URL, depth: Int = 0) -> URL? {
        let fm = FileManager.default
        guard depth <= 3,
              let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        if let app = items.first(where: { $0.pathExtension == "app" && $0.lastPathComponent != "__MACOSX" }) {
            return app
        }
        for item in items where item.lastPathComponent != "__MACOSX" {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir, let app = findApp(in: item, depth: depth + 1) { return app }
        }
        return nil
    }

    private static func run(_ tool: String, _ arguments: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(status: Int32, output: String), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = arguments
                let pipe = Pipe()
                p.standardOutput = FileHandle.nullDevice
                p.standardError = pipe
                do {
                    try p.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    let text = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    continuation.resume(returning: (p.terminationStatus, text))
                } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                }
            }
        }
    }
}
