//
//  WeatherManager.swift
//  boringNotch (kişisel çatal)
//
//  Open-Meteo (anahtarsız) ile hava durumu. Şehir adı ayarlardan gelir.
//

import Combine
import Defaults
import Foundation
import SwiftUI

struct HourlyWeather: Identifiable, Hashable {
    let id = UUID()
    let time: Date
    let temperature: Double
    let code: Int
    let isDay: Bool
}

@MainActor
final class WeatherManager: ObservableObject {
    static let shared = WeatherManager()

    @Published private(set) var cityName: String = ""
    @Published private(set) var temperature: Double?
    @Published private(set) var apparent: Double?
    @Published private(set) var code: Int = 0
    @Published private(set) var isDay: Bool = true
    @Published private(set) var humidity: Int?
    @Published private(set) var wind: Double?
    @Published private(set) var high: Double?
    @Published private(set) var low: Double?
    @Published private(set) var hourly: [HourlyWeather] = []
    @Published private(set) var lastUpdate: Date?
    @Published private(set) var errorText: String?

    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var cachedCoords: (query: String, lat: Double, lon: Double, name: String)?

    private init() {
        Defaults.publisher(.weatherManualPlace, options: [])
            .sink { [weak self] _ in Task { await self?.refresh() } }
            .store(in: &cancellables)
        Defaults.publisher(.weatherLocationMode, options: [])
            .sink { [weak self] _ in Task { await self?.refresh() } }
            .store(in: &cancellables)
        Defaults.publisher(.weatherUnit, options: [])
            .sink { [weak self] _ in Task { await self?.refresh() } }
            .store(in: &cancellables)
        Defaults.publisher(.weatherEnabled)
            .sink { [weak self] change in
                guard let self else { return }
                if change.newValue { self.start() } else { self.stop() }
            }
            .store(in: &cancellables)
    }

    func start() {
        guard timer == nil else { return }
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    var unitSymbol: String { Defaults[.weatherUnit] == .celsius ? "°" : "°F" }

    func formatted(_ value: Double?) -> String {
        guard let value else { return "–" }
        return "\(Int(value.rounded()))°"
    }

    var symbolName: String { Self.symbol(for: code, isDay: isDay) }
    var conditionText: String { Self.description(for: code) }

    @Published private(set) var usingLocation = false

    func refresh() async {
        guard Defaults[.weatherEnabled] else { return }

        // Manual city, or the Mac's location (then the last location it found).
        if Defaults[.weatherLocationMode] == .manual {
            usingLocation = false
            guard let place = Defaults[.weatherManualPlace] else {
                errorText = String(localized: "Choose a city in Settings")
                return
            }
            do {
                try await fetch(lat: place.latitude, lon: place.longitude)
                cityName = place.name
                errorText = nil
                lastUpdate = Date()
            } catch {
                errorText = String(localized: "Couldn't load weather")
            }
            return
        }

        do { // automatic
            if let loc = await LocationProvider.shared.currentLocation() {
                do {
                    try await fetch(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
                    let name = await LocationProvider.shared.placeName(for: loc) ?? String(localized: "Current location")
                    cityName = name
                    usingLocation = true
                    errorText = nil
                    lastUpdate = Date()
                    Defaults[.weatherLastLocation] = "\(loc.coordinate.latitude),\(loc.coordinate.longitude),\(Date().timeIntervalSince1970),\(name)"
                    return
                } catch {}
            }
            let parts = Defaults[.weatherLastLocation].split(separator: ",", maxSplits: 3).map(String.init)
            if parts.count == 4, let lat = Double(parts[0]), let lon = Double(parts[1]),
               let ts = Double(parts[2]), Date().timeIntervalSince1970 - ts < 30 * 86400 {
                do {
                    try await fetch(lat: lat, lon: lon)
                    cityName = parts[3]
                    usingLocation = true
                    errorText = nil
                    lastUpdate = Date()
                    return
                } catch {}
            }
        }
        usingLocation = false
        errorText = String(localized: "Location unavailable. Is Wi-Fi on? You can also choose a city in Settings.")
    }

    private enum WeatherError: Error {
        case cityNotFound
        var text: String { String(localized: "City not found") }
    }

    /// City search for the manual picker (Open-Meteo geocoding).
    func search(_ query: String) async -> [WeatherPlace] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [
            .init(name: "name", value: q),
            .init(name: "count", value: "10"),
            .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
            .init(name: "format", value: "json"),
        ]
        struct Geo: Decodable {
            struct R: Decodable {
                let latitude: Double; let longitude: Double; let name: String
                let admin1: String?; let country: String?
            }
            let results: [R]?
        }
        guard let (data, _) = try? await URLSession.shared.data(from: comps.url!),
              let geo = try? JSONDecoder().decode(Geo.self, from: data) else { return [] }
        return (geo.results ?? []).map {
            WeatherPlace(name: $0.name, region: $0.admin1 ?? "", country: $0.country ?? "",
                         latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    private func fetch(lat: Double, lon: Double) async throws {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(lat)),
            .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "2"),
            .init(name: "timezone", value: "auto"),
            .init(name: "timeformat", value: "unixtime"),
            .init(name: "temperature_unit", value: Defaults[.weatherUnit] == .celsius ? "celsius" : "fahrenheit"),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)

        struct Forecast: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double?
                let relative_humidity_2m: Int?
                let weather_code: Int
                let is_day: Int
                let wind_speed_10m: Double?
            }
            struct Hourly: Decodable {
                let time: [Double]
                let temperature_2m: [Double]
                let weather_code: [Int]
                let is_day: [Int]
            }
            struct Daily: Decodable {
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
            }
            let current: Current
            let hourly: Hourly
            let daily: Daily
        }
        let f = try JSONDecoder().decode(Forecast.self, from: data)
        temperature = f.current.temperature_2m
        apparent = f.current.apparent_temperature
        humidity = f.current.relative_humidity_2m
        wind = f.current.wind_speed_10m
        code = f.current.weather_code
        isDay = f.current.is_day == 1
        high = f.daily.temperature_2m_max.first
        low = f.daily.temperature_2m_min.first

        let now = Date().timeIntervalSince1970 - 3600
        var items: [HourlyWeather] = []
        for i in f.hourly.time.indices where f.hourly.time[i] >= now {
            items.append(HourlyWeather(
                time: Date(timeIntervalSince1970: f.hourly.time[i]),
                temperature: f.hourly.temperature_2m[i],
                code: f.hourly.weather_code[i],
                isDay: f.hourly.is_day[i] == 1
            ))
            if items.count >= 6 { break }
        }
        hourly = items
    }

    // WMO hava kodları
    static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66, 80, 81: return "cloud.rain.fill"
        case 65, 67, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func description(for code: Int) -> String {
        switch code {
        case 0: return String(localized: "Clear sky")
        case 1: return String(localized: "Mostly clear")
        case 2: return String(localized: "Partly cloudy")
        case 3: return String(localized: "Overcast")
        case 45, 48: return String(localized: "Fog")
        case 51, 53, 55: return String(localized: "Drizzle")
        case 56, 57: return String(localized: "Freezing drizzle")
        case 61, 63: return String(localized: "Rain")
        case 65: return String(localized: "Heavy rain")
        case 66, 67: return String(localized: "Freezing rain")
        case 71, 73: return String(localized: "Snow")
        case 75: return String(localized: "Heavy snow")
        case 77: return String(localized: "Snow grains")
        case 80, 81, 82: return String(localized: "Showers")
        case 85, 86: return String(localized: "Snow showers")
        case 95: return String(localized: "Thunderstorm")
        case 96, 99: return String(localized: "Thunderstorm with hail")
        default: return "—"
        }
    }

    static func symbolColors(for code: Int, isDay: Bool) -> [Color] {
        switch code {
        case 0, 1, 2: return isDay ? [.yellow, .white] : [.white, .yellow]
        case 95, 96, 99: return [.white, .yellow]
        default: return [.white, .cyan]
        }
    }
}

extension WeatherManager {
    /// Screenshots only: replaces the shown place name and returns the previous one.
    func swapCityForDemo(_ name: String) -> String {
        let old = cityName
        cityName = name
        return old
    }
}
