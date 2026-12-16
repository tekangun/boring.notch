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
        Defaults.publisher(.weatherCity, options: [])
            .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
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

    func refresh() async {
        guard Defaults[.weatherEnabled] else { return }
        let query = Defaults[.weatherCity].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            errorText = "Ayarlardan şehir girin"
            return
        }
        do {
            let coords = try await resolve(query)
            try await fetch(lat: coords.lat, lon: coords.lon)
            cityName = coords.name
            errorText = nil
            lastUpdate = Date()
        } catch {
            errorText = (error as? WeatherError)?.text ?? "Hava durumu alınamadı"
        }
    }

    private enum WeatherError: Error {
        case cityNotFound
        var text: String { "Şehir bulunamadı" }
    }

    private func resolve(_ query: String) async throws -> (lat: Double, lon: Double, name: String) {
        if let c = cachedCoords, c.query == query { return (c.lat, c.lon, c.name) }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [
            .init(name: "name", value: query),
            .init(name: "count", value: "1"),
            .init(name: "language", value: "tr"),
            .init(name: "format", value: "json"),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        struct Geo: Decodable {
            struct R: Decodable { let latitude: Double; let longitude: Double; let name: String }
            let results: [R]?
        }
        guard let r = try JSONDecoder().decode(Geo.self, from: data).results?.first else {
            throw WeatherError.cityNotFound
        }
        cachedCoords = (query, r.latitude, r.longitude, r.name)
        return (r.latitude, r.longitude, r.name)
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
        case 0: return "Açık"
        case 1: return "Az bulutlu"
        case 2: return "Parçalı bulutlu"
        case 3: return "Kapalı"
        case 45, 48: return "Sisli"
        case 51, 53, 55: return "Çisenti"
        case 56, 57: return "Dondurucu çisenti"
        case 61, 63: return "Yağmurlu"
        case 65: return "Kuvvetli yağmur"
        case 66, 67: return "Dondurucu yağmur"
        case 71, 73: return "Karlı"
        case 75: return "Yoğun kar"
        case 77: return "Kar taneleri"
        case 80, 81, 82: return "Sağanak"
        case 85, 86: return "Kar sağanağı"
        case 95: return "Gök gürültülü"
        case 96, 99: return "Dolu ve fırtına"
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
