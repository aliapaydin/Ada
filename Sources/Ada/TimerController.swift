import AppKit

@MainActor
final class TimerController: ObservableObject {
    @Published private(set) var endDate: Date?
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var remaining: TimeInterval = 0

    var onFinish: (@MainActor () -> Void)?
    private var ticker: Timer?

    var isRunning: Bool { endDate != nil }
    var progress: Double { total > 0 ? remaining / total : 0 }

    var label: String {
        let s = Int(remaining.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    func start(minutes: Double) {
        total = minutes * 60
        remaining = total
        endDate = Date().addingTimeInterval(total)
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func add(minutes: Double) {
        guard let endDate else { start(minutes: minutes); return }
        self.endDate = endDate.addingTimeInterval(minutes * 60)
        total += minutes * 60
        tick()
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        remaining = 0
        total = 0
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            stop()
            NSSound(named: "Glass")?.play()
            onFinish?()
        }
    }
}
