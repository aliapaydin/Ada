import SwiftUI

/// Open-Meteo (anahtarsız, ücretsiz) ile hava durumu
@MainActor
final class WeatherService: ObservableObject {
    struct Current: Equatable {
        var city: String
        var temperature: Double
        var code: Int
        var isDay: Bool
        var high: Double
        var low: Double
        var sunrise: Date?
        var sunset: Date?
        var latitude: Double
        var longitude: Double

        var symbol: String { WeatherService.symbol(for: code, isDay: isDay) }
        var summary: String { WeatherService.summary(for: code) }
    }

    @Published private(set) var current: Current?
    @Published private(set) var failed = false

    private var city = ""
    private var coordinate: (lat: Double, lon: Double, name: String)?
    private var timer: Timer?

    func start(city: String) {
        refresh(city: city)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh(city: self.city)
            }
        }
    }

    func refresh(city: String) {
        Task { await load(city: city) }
    }

    private func load(city requested: String) async {
        let name = requested.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        do {
            if name != city || coordinate == nil {
                var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
                geo.queryItems = [
                    URLQueryItem(name: "name", value: name),
                    URLQueryItem(name: "count", value: "1"),
                    URLQueryItem(name: "language", value: "tr")
                ]
                let (data, _) = try await URLSession.shared.data(from: geo.url!)
                let response = try JSONDecoder().decode(GeoResponse.self, from: data)
                guard let first = response.results?.first else { failed = true; return }
                coordinate = (first.latitude, first.longitude, first.name)
                city = name
            }
            guard let coord = coordinate else { return }

            var forecast = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            forecast.queryItems = [
                URLQueryItem(name: "latitude", value: String(coord.lat)),
                URLQueryItem(name: "longitude", value: String(coord.lon)),
                URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
                URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,sunrise,sunset"),
                URLQueryItem(name: "timezone", value: "auto"),
                URLQueryItem(name: "forecast_days", value: "1")
            ]
            let (data, _) = try await URLSession.shared.data(from: forecast.url!)
            let f = try JSONDecoder().decode(ForecastResponse.self, from: data)
            let local = DateFormatter()
            local.dateFormat = "yyyy-MM-dd'T'HH:mm"
            local.locale = Locale(identifier: "en_US_POSIX")
            local.timeZone = TimeZone(secondsFromGMT: f.utc_offset_seconds ?? 0)
            current = Current(city: coord.name,
                              temperature: f.current.temperature_2m,
                              code: f.current.weather_code,
                              isDay: f.current.is_day == 1,
                              high: f.daily.temperature_2m_max.first ?? f.current.temperature_2m,
                              low: f.daily.temperature_2m_min.first ?? f.current.temperature_2m,
                              sunrise: f.daily.sunrise?.first.flatMap { local.date(from: $0) },
                              sunset: f.daily.sunset?.first.flatMap { local.date(from: $0) },
                              latitude: coord.lat,
                              longitude: coord.lon)
            failed = false
        } catch {
            failed = true
        }
    }

    nonisolated static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    nonisolated static func summary(for code: Int) -> String {
        switch code {
        case 0: return "Açık"
        case 1, 2: return "Parçalı bulutlu"
        case 3: return "Bulutlu"
        case 45, 48: return "Sisli"
        case 51...57: return "Çiseleme"
        case 61...67, 80...82: return "Yağmurlu"
        case 71...77, 85, 86: return "Karlı"
        case 95...99: return "Fırtınalı"
        default: return "—"
        }
    }
}

private struct GeoResponse: Decodable {
    struct Result: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
    }
    let results: [Result]?
}

private struct ForecastResponse: Decodable {
    struct CurrentBlock: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int
    }
    struct DailyBlock: Decodable {
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
        let sunrise: [String]?
        let sunset: [String]?
    }
    let current: CurrentBlock
    let daily: DailyBlock
    let utc_offset_seconds: Int?
}
