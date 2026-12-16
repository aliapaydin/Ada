import SwiftUI
import EventKit

/// Yaklaşan takvim etkinlikleri (bugün + yarın)
@MainActor
final class CalendarService: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let color: Color
        let allDay: Bool
        var joinURL: URL? = nil
        var location: String? = nil
    }

    enum Status { case unknown, ok, denied, unavailable }

    @Published private(set) var events: [Item] = []
    @Published private(set) var status: Status = .unknown

    // Ay takvimi widget'ının durumu (tek widget olduğu için burada tutuluyor)
    @Published var monthOffset = 0
    @Published var monthForward = true
    @Published var monthHover = false
    @Published var hoveredDay: Int?
    private var monthCache: [String: [Int: [Item]]] = [:]

    private let store = EKEventStore()
    private var started = false
    private var timer: Timer?

    func start() {
        guard !started else { return }
        // swift run ile (Info.plist olmadan) takvim izni istemek uygulamayı çökertebilir
        guard AdaSettings.isBundled else {
            status = .unavailable
            return
        }
        started = true

        Task {
            do {
                let granted = try await store.requestFullAccessToEvents()
                status = granted ? .ok : .denied
                if granted { reload() }
            } catch {
                status = .denied
            }
        }

        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Bir sonraki (tüm gün olmayan) toplantı: sürüyorsa o, yoksa 24 saat içindeki ilk
    var nextMeeting: Item? {
        let now = Date()
        return events.first { !$0.allDay && $0.end > now && $0.start < now.addingTimeInterval(24 * 3600) }
    }

    static func item(from ev: EKEvent) -> Item {
        var item = Item(id: ev.eventIdentifier ?? UUID().uuidString,
                        title: ev.title ?? "Etkinlik",
                        start: ev.startDate,
                        end: ev.endDate,
                        color: Color(nsColor: ev.calendar?.color ?? .systemBlue),
                        allDay: ev.isAllDay)
        item.location = ev.location
        item.joinURL = joinURL(in: [ev.url?.absoluteString, ev.location, ev.notes].compactMap { $0 })
        return item
    }

    /// Teams / Zoom / Meet / Webex bağlantısını metinlerde bul
    static func joinURL(in texts: [String]) -> URL? {
        let hosts = ["teams.microsoft.com", "teams.live.com", "zoom.us", "meet.google.com", "webex.com", "whereby.com"]
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                if let url = match.url, let host = url.host?.lowercased(),
                   hosts.contains(where: { host.hasSuffix($0) }) {
                    return url
                }
            }
        }
        return nil
    }

    func shiftMonth(_ delta: Int) {
        monthForward = delta > 0
        hoveredDay = nil
        monthOffset += delta
    }

    func goToToday() {
        guard monthOffset != 0 else { return }
        monthForward = monthOffset < 0
        hoveredDay = nil
        monthOffset = 0
    }

    /// Ayın günlerine göre etkinlikler (gün numarası -> etkinlikler)
    func eventsByDay(inMonthOf date: Date) -> [Int: [Item]] {
        guard status == .ok else { return [:] }
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: date) else { return [:] }
        let key = "\(cal.component(.year, from: date))-\(cal.component(.month, from: date))"
        if let cached = monthCache[key] { return cached }

        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        var result: [Int: [Item]] = [:]
        for ev in store.events(matching: predicate).sorted(by: { $0.startDate < $1.startDate }) {
            let day = cal.component(.day, from: max(ev.startDate, interval.start))
            result[day, default: []].append(
                Self.item(from: ev))
        }
        monthCache[key] = result
        return result
    }

    func reload() {
        monthCache.removeAll()
        guard status == .ok else { return }
        let now = Date()
        let cal = Calendar.current
        guard let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map { ev in
                Self.item(from: ev)
            }
    }
}
