import Foundation
import IOKit.ps

/// CPU, RAM ve pil bilgisi
@MainActor
final class SystemStats: ObservableObject {
    @Published private(set) var cpu: Double = 0          // 0...1
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memUsed: Double = 0      // byte
    let memTotal = Double(ProcessInfo.processInfo.physicalMemory)

    @Published private(set) var battery: Int?            // yüzde, masaüstü Mac'te nil
    @Published private(set) var charging = false
    @Published private(set) var onAC = false
    @Published private(set) var minutesRemaining: Int?

    private var timer: Timer?
    private var previousTicks: (UInt32, UInt32, UInt32, UInt32)?
    private let host = mach_host_self()

    func start() {
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    private func update() {
        if let value = readCPU() {
            cpu = value
            cpuHistory.append(value)
            if cpuHistory.count > 40 { cpuHistory.removeFirst(cpuHistory.count - 40) }
        }
        readMemory()
        readBattery()
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = info.cpu_ticks   // user, system, idle, nice
        defer { previousTicks = ticks }
        guard let prev = previousTicks else { return nil }

        let user = Double(ticks.0 &- prev.0)
        let system = Double(ticks.1 &- prev.1)
        let idle = Double(ticks.2 &- prev.2)
        let nice = Double(ticks.3 &- prev.3)
        let total = user + system + idle + nice
        return total > 0 ? (user + system + nice) / total : nil
    }

    private func readMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(getpagesize())
        memUsed = (Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private func readBattery() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            battery = nil
            return
        }
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }

            if let current = desc[kIOPSCurrentCapacityKey] as? Int,
               let maximum = desc[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
                battery = Int((Double(current) / Double(maximum) * 100).rounded())
            }
            charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let minutes = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
            minutesRemaining = minutes > 0 ? minutes : nil
            return
        }
        battery = nil
    }
}
