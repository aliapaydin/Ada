import AppKit
import Combine
import CoreAudio
import Network
import SwiftUI

/// Notch'un iki yanında kısa süre görünen sistem olayı (şarj, AirPods, Wi‑Fi, indirme…)
struct SystemActivity: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let color: Color
    var text: String? = nil
    var trailingSymbol: String? = nil
    var battery: Double? = nil          // 0…1, pil simgesi çizilir
    var charging = false
    var ongoing = false                 // indirme gibi süren işler
}

@MainActor
final class SystemActivityMonitor: ObservableObject {
    @Published private(set) var current: SystemActivity?
    /// Kısa süreli olay mı (zamanlayıcı gibi canlı aktivitelerin önüne geçer)
    var isTransient: Bool { transient != nil }

    /// Yengecin yorum yapabilmesi için
    var onEvent: ((String) -> Void)?

    private let settings: AdaSettings
    private let stats: SystemStats
    private var transient: SystemActivity? { didSet { publish() } }
    private var persistent: SystemActivity? { didSet { publish() } }
    private var hideWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()
    private var started = false

    // Ses aygıtı
    private var lastOutput: (name: String, bluetooth: Bool)?

    // Ağ
    private var pathMonitor: NWPathMonitor?
    private var lastOnline: Bool?

    // İndirmeler
    private var downloadSource: DispatchSourceFileSystemObject?
    private var downloadPoll: Timer?
    private var downloading = false

    // Pil
    private var warnedLevel = 100

    init(settings: AdaSettings, stats: SystemStats) {
        self.settings = settings
        self.stats = stats
    }

    func start() {
        guard !started else { return }
        started = true

        // Şarj takıldı / çıkarıldı
        stats.$charging
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] charging in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.chargingChanged(charging) } }
            }
            .store(in: &bag)
        stats.$battery
            .removeDuplicates()
            .sink { [weak self] level in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.batteryChanged(level) } }
            }
            .store(in: &bag)

        startAudioWatch()
        startNetworkWatch()

        settings.$liveDownloads
            .removeDuplicates()
            .sink { [weak self] on in
                DispatchQueue.main.async { MainActor.assumeIsolated { on ? self?.startDownloadWatch() : self?.stopDownloadWatch() } }
            }
            .store(in: &bag)
    }

    // MARK: Gösterim

    func show(_ activity: SystemActivity, for seconds: Double) {
        transient = activity
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if self?.transient?.id == activity.id { self?.transient = nil }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func publish() {
        let next = transient ?? persistent
        if next != current { current = next }
    }

    // MARK: Pil

    private func chargingChanged(_ charging: Bool) {
        guard settings.liveCharging, let level = stats.battery else { return }
        if charging {
            warnedLevel = 100
            show(SystemActivity(icon: "bolt.fill", color: .green, text: "%\(level)",
                                battery: Double(level) / 100, charging: true), for: 4)
        } else {
            show(SystemActivity(icon: "powerplug.fill", color: .secondary, text: "%\(level)",
                                battery: Double(level) / 100), for: 2.5)
        }
    }

    private func batteryChanged(_ level: Int?) {
        guard settings.liveCharging, let level, !stats.charging else { return }
        for threshold in [10, 20] where level <= threshold && warnedLevel > threshold {
            warnedLevel = threshold
            show(SystemActivity(icon: threshold == 10 ? "battery.0percent" : "battery.25percent",
                                color: .red, text: "%\(level)", battery: Double(level) / 100), for: 5)
            return
        }
    }

    // MARK: Ses aygıtı (AirPods vb.)

    private func startAudioWatch() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        lastOutput = Self.currentOutput()
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        }
    }

    private func outputChanged() {
        guard let output = Self.currentOutput() else { return }
        let previous = lastOutput
        lastOutput = output
        guard settings.liveAudio, output.name != previous?.name else { return }
        if output.bluetooth {
            show(SystemActivity(icon: Self.audioSymbol(for: output.name), color: .white,
                                trailingSymbol: "checkmark.circle.fill"), for: 4)
            onEvent?("\(output.name) bağlandı 🎧 müzik zamanı mı?")
        } else if let previous, previous.bluetooth {
            show(SystemActivity(icon: Self.audioSymbol(for: previous.name), color: .secondary,
                                trailingSymbol: "xmark.circle.fill"), for: 2.5)
        }
    }

    static func audioSymbol(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        if n.contains("speaker") || n.contains("hoparlör") || n.contains("boombox") { return "hifispeaker.fill" }
        return "headphones"
    }

    private static func currentOutput() -> (name: String, bluetooth: Bool)? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return nil }

        var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let nameStatus = AudioObjectGetPropertyData(device, &nameAddress, 0, nil, &nameSize, &name)
        let deviceName = nameStatus == noErr ? (name?.takeRetainedValue() as String?) ?? "Ses aygıtı" : "Ses aygıtı"

        var transportAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                          mScope: kAudioObjectPropertyScopeGlobal,
                                                          mElement: kAudioObjectPropertyElementMain)
        var transport = UInt32(0)
        var transportSize = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &transportAddress, 0, nil, &transportSize, &transport)
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        return (deviceName, bluetooth)
    }

    // MARK: Ağ

    private func startNetworkWatch() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.networkChanged(online: online, wifi: wifi) }
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        pathMonitor = monitor
    }

    private func networkChanged(online: Bool, wifi: Bool) {
        let previous = lastOnline
        lastOnline = online
        guard settings.liveNetwork, let previous, previous != online else { return }
        if online {
            show(SystemActivity(icon: wifi ? "wifi" : "network", color: .green,
                                trailingSymbol: "checkmark.circle.fill"), for: 3)
        } else {
            show(SystemActivity(icon: "wifi.slash", color: .red, text: "Yok"), for: 4)
            onEvent?("İnternet gitti 😱 kablolar mı koptu?")
        }
    }

    // MARK: İndirmeler

    private var downloadsURL: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    private func startDownloadWatch() {
        guard downloadSource == nil, let url = downloadsURL else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scanDownloads() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        downloadSource = source
        scanDownloads()
    }

    private func stopDownloadWatch() {
        downloadSource?.cancel()
        downloadSource = nil
        downloadPoll?.invalidate()
        downloadPoll = nil
        downloading = false
        persistent = nil
    }

    private func scanDownloads() {
        guard let url = downloadsURL,
              let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return }
        let partial = names.filter { name in
            [".crdownload", ".download", ".part", ".partial", ".opdownload"].contains { name.hasSuffix($0) }
        }
        if !partial.isEmpty {
            if !downloading {
                downloading = true
                // Tamamlanmayı kaçırmamak için indirme sürerken ara ara bak
                downloadPoll?.invalidate()
                downloadPoll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.scanDownloads() }
                }
            }
            persistent = SystemActivity(icon: "arrow.down.circle.fill", color: .blue,
                                        text: partial.count > 1 ? "\(partial.count)" : nil,
                                        trailingSymbol: partial.count > 1 ? nil : "ellipsis", ongoing: true)
        } else if downloading {
            downloading = false
            downloadPoll?.invalidate()
            downloadPoll = nil
            persistent = nil
            show(SystemActivity(icon: "arrow.down.circle.fill", color: .green,
                                trailingSymbol: "checkmark.circle.fill"), for: 3)
            onEvent?("İndirme bitti 📥 bakalım ne gelmiş")
        }
    }
}

/// Küçük pil simgesi (doluluk animasyonlu)
struct BatteryGlyph: View {
    let level: Double
    let charging: Bool
    let color: Color

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(color.gradient)
                    .frame(width: max(2, 19 * level))
                    .padding(1.5)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.45)).frame(width: 1.5, height: 4)
        }
    }
}
