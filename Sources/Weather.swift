import AppKit
import SwiftUI

enum WeatherStatus: Equatable {
    case idle
    case loading
    case ready(Date)
    case failed(String)

    var isFailed: Bool { if case .failed = self { return true }; return false }
    var isLoading: Bool { if case .loading = self { return true }; return false }
}

enum WeatherClientError: LocalizedError {
    case invalidURL
    case network(String)
    case http(Int)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "That place could not be looked up."
        case .network(let message): return message
        case .http(let code): return "Weather service returned HTTP \(code)."
        case .invalidData: return "Weather service returned an unexpected response."
        }
    }
}

/// Open-Meteo needs no account or key. It only receives the coordinates of the city the user
/// chose in Settings; there is no CoreLocation permission and no device location request.
struct WeatherClient {
    private struct GeocodeResponse: Decodable {
        struct Place: Decodable {
            let name: String
            let country: String?
            let admin1: String?
            let latitude: Double
            let longitude: Double
        }
        let results: [Place]?
    }

    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let time: String
            let temperature_2m: Double
            let apparent_temperature: Double
            let relative_humidity_2m: Int
            let weather_code: Int
            let is_day: Int
            let wind_speed_10m: Double
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double]
            let weather_code: [Int]
            let precipitation_probability: [Int]?
            let is_day: [Int]
        }
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
            let precipitation_probability_max: [Int]?
        }
        let timezone: String
        let current: Current
        let hourly: Hourly
        let daily: Daily
    }

    func search(_ query: String, completion: @escaping (Result<[WeatherCity], Error>) -> Void) {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "6"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else { completion(.failure(WeatherClientError.invalidURL)); return }
        request(url) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let data):
                do {
                    let response = try JSONDecoder().decode(GeocodeResponse.self, from: data)
                    var seen = Set<String>()
                    let cities = (response.results ?? []).compactMap { place -> WeatherCity? in
                        guard !place.name.isEmpty else { return nil }
                        return WeatherCity(name: place.name, country: place.country ?? "",
                                           admin1: place.admin1, latitude: place.latitude,
                                           longitude: place.longitude)
                    }.filter { seen.insert($0.id).inserted }
                    completion(.success(cities))
                } catch {
                    completion(.failure(WeatherClientError.invalidData))
                }
            }
        }
    }

    func fetch(_ city: WeatherCity, completion: @escaping (Result<WeatherSnapshot, Error>) -> Void) {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(city.latitude)),
            URLQueryItem(name: "longitude", value: String(city.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "4")
        ]
        guard let url = components.url else { completion(.failure(WeatherClientError.invalidURL)); return }
        request(url) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let data):
                do {
                    let response = try JSONDecoder().decode(ForecastResponse.self, from: data)
                    let current = WeatherSnapshot.Current(
                        time: response.current.time,
                        temperature: response.current.temperature_2m,
                        apparent: response.current.apparent_temperature,
                        humidity: response.current.relative_humidity_2m,
                        code: response.current.weather_code,
                        isDay: response.current.is_day == 1,
                        wind: response.current.wind_speed_10m)
                    let hourly = (0..<min(response.hourly.time.count,
                                          response.hourly.temperature_2m.count,
                                          response.hourly.weather_code.count,
                                          response.hourly.is_day.count)).map { index in
                        WeatherSnapshot.Hour(
                            time: response.hourly.time[index],
                            temperature: response.hourly.temperature_2m[index],
                            code: response.hourly.weather_code[index],
                            precipitation: response.hourly.precipitation_probability.flatMap { values in
                                values.indices.contains(index) ? values[index] : nil
                            } ?? 0,
                            isDay: response.hourly.is_day[index] == 1)
                    }
                    let daily = (0..<min(response.daily.time.count,
                                         response.daily.weather_code.count,
                                         response.daily.temperature_2m_max.count,
                                         response.daily.temperature_2m_min.count)).map { index in
                        WeatherSnapshot.Day(
                            date: response.daily.time[index],
                            code: response.daily.weather_code[index],
                            high: response.daily.temperature_2m_max[index],
                            low: response.daily.temperature_2m_min[index],
                            precipitation: response.daily.precipitation_probability_max.flatMap { values in
                                values.indices.contains(index) ? values[index] : nil
                            } ?? 0)
                    }
                    guard !hourly.isEmpty, !daily.isEmpty else {
                        completion(.failure(WeatherClientError.invalidData)); return
                    }
                    completion(.success(WeatherSnapshot(city: city.displayName,
                                                        timezone: response.timezone,
                                                        current: current,
                                                        hourly: hourly,
                                                        daily: daily,
                                                        fetchedAt: Date())))
                } catch {
                    completion(.failure(WeatherClientError.invalidData))
                }
            }
        }
    }

    private func request(_ url: URL, completion: @escaping (Result<Data, Error>) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(WeatherClientError.network(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(WeatherClientError.invalidData)); return
            }
            guard (200..<300).contains(http.statusCode) else {
                completion(.failure(WeatherClientError.http(http.statusCode))); return
            }
            guard let data else {
                completion(.failure(WeatherClientError.invalidData)); return
            }
            completion(.success(data))
        }.resume()
    }
}

struct WeatherTabView: View {
    let snapshot: WeatherSnapshot?
    let status: WeatherStatus
    let unit: WeatherUnit
    let tint: Color
    let onSettings: () -> Void
    let onRefresh: () -> Void

    var body: some View {
        Group {
            if let snapshot {
                content(snapshot)
            } else if status.isLoading {
                VStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Fetching weather…").font(.system(size: 10)).foregroundStyle(.gray)
                }
            } else {
                empty
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func content(_ snapshot: WeatherSnapshot) -> some View {
        let hours = WeatherPlanner.nextHours(snapshot)
        let days = WeatherPlanner.nextDays(snapshot)
        let first = snapshot.daily.first
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: WeatherCode.symbol(snapshot.current.code, isDay: snapshot.current.isDay))
                    .font(.system(size: 30, weight: .light)).foregroundStyle(tint).frame(width: 36)
                    .accessibilityLabel(WeatherCode.condition(snapshot.current.code))
                VStack(alignment: .leading, spacing: 1) {
                    Text(WeatherPlanner.temperature(snapshot.current.temperature, unit: unit))
                        .font(.system(size: 27, weight: .light, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white)
                    Text(WeatherCode.condition(snapshot.current.code))
                        .font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(snapshot.city).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    if let first {
                        Text("H \(WeatherPlanner.temperature(first.high, unit: unit))  L \(WeatherPlanner.temperature(first.low, unit: unit))")
                            .font(.system(size: 9)).foregroundStyle(.gray).monospacedDigit()
                    }
                    if status.isFailed {
                        Text("Offline").font(.system(size: 8, weight: .medium)).foregroundStyle(.orange)
                    } else if status.isLoading {
                        Text("Updating…").font(.system(size: 8)).foregroundStyle(.gray)
                    } else {
                        Text("Feels \(WeatherPlanner.temperature(snapshot.current.apparent, unit: unit))")
                            .font(.system(size: 8)).foregroundStyle(.gray).monospacedDigit()
                    }
                }
            }.frame(height: 48)
                .help("Humidity \(snapshot.current.humidity)% · Wind \(Int(snapshot.current.wind.rounded())) km/h")

            HStack(spacing: 0) {
                ForEach(hours) { hour in
                    VStack(spacing: 2) {
                        Text(WeatherPlanner.hourLabel(hour.time)).font(.system(size: 8, weight: .medium)).foregroundStyle(.gray)
                        Image(systemName: WeatherCode.symbol(hour.code, isDay: hour.isDay)).font(.system(size: 11)).foregroundStyle(tint)
                            .accessibilityLabel(WeatherCode.condition(hour.code))
                        Text(WeatherPlanner.temperature(hour.temperature, unit: unit))
                            .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                        if hour.precipitation > 0 {
                            HStack(spacing: 1) {
                                Image(systemName: "drop.fill").font(.system(size: 6))
                                Text("\(hour.precipitation)%").font(.system(size: 7, weight: .medium)).monospacedDigit()
                            }.foregroundStyle(.gray)
                        }
                    }.frame(maxWidth: .infinity)
                        .help("\(WeatherCode.condition(hour.code)) · \(hour.precipitation)% chance")
                }
                if !hours.isEmpty && !days.isEmpty {
                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 30)
                }
                ForEach(days) { day in
                    VStack(spacing: 2) {
                        Text(WeatherPlanner.weekday(day.date, timezone: snapshot.timezone))
                            .font(.system(size: 8, weight: .medium)).foregroundStyle(.gray)
                        Image(systemName: WeatherCode.symbol(day.code, isDay: true)).font(.system(size: 11)).foregroundStyle(tint)
                            .accessibilityLabel(WeatherCode.condition(day.code))
                        HStack(spacing: 2) {
                            Text(WeatherPlanner.temperature(day.high, unit: unit)).foregroundStyle(.white)
                            Text(WeatherPlanner.temperature(day.low, unit: unit)).foregroundStyle(.gray)
                        }.font(.system(size: 9, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                        if day.precipitation > 0 {
                            HStack(spacing: 1) {
                                Image(systemName: "drop.fill").font(.system(size: 6))
                                Text("\(day.precipitation)%").font(.system(size: 7, weight: .medium)).monospacedDigit()
                            }.foregroundStyle(.gray)
                        }
                    }.frame(maxWidth: .infinity)
                        .help("\(WeatherCode.condition(day.code)) · \(day.precipitation)% chance")
                }
            }.frame(height: 46)
        }
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "cloud.sun.fill").font(.system(size: 24)).foregroundStyle(tint)
            Text(status.isFailed ? "Weather is offline" : "Your sky, at a glance.")
                .font(.system(size: 13, weight: .medium))
            Text(status.isFailed ? "The last fetch failed. Check your connection and try again." : "Choose a city in Settings, or refresh when you're online.")
                .font(.system(size: 9)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(2)
            HStack(spacing: 12) {
                Button("Choose city") { onSettings() }
                if status.isFailed { Button("Try again") { onRefresh() } }
            }.buttonStyle(.plain).font(.system(size: 10, weight: .medium)).foregroundStyle(tint)
        }.frame(maxWidth: .infinity)
    }
}

extension SettingsView {
    var weatherSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            card("CITY") {
                row("Location", detail: "Used for the weather tab and the temperature beside the notch. No location permission is requested.") {
                    HStack(spacing: 6) {
                        TextField("City or place", text: $model.weatherQuery)
                            .textFieldStyle(.roundedBorder).font(.system(size: 11)).frame(width: 160)
                            .onSubmit { model.searchWeather() }
                        Button("Search") { model.searchWeather() }
                            .disabled(model.weatherSearching || model.weatherQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if model.weatherSearching {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Looking up places…").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                ForEach(model.weatherResults) { city in
                    Button { model.selectWeatherCity(city) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(city.displayName).font(.system(size: 11, weight: .medium))
                                Text(String(format: "%.2f, %.2f", city.latitude, city.longitude))
                                    .font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            if city == prefs.weatherCity { Image(systemName: "checkmark").foregroundStyle(prefs.color) }
                        }.padding(7).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if !model.weatherError.isEmpty {
                    Text(model.weatherError).font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Text("Current: \(prefs.weatherCity.displayName)").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            card("IN THE NOTCH") {
                toggle("Temperature beside the notch", detail: "Show the current temperature and condition when the compact notch is idle. A calendar countdown takes priority.", value: $prefs.weatherCompact)
                row("Units", detail: "Used everywhere weather appears.") {
                    Picker("Units", selection: $prefs.weatherUnit) {
                        ForEach(WeatherUnit.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                    }.labelsHidden().frame(width: 100)
                }
            }
            card("DATA") {
                info("cloud.sun.fill", "Open-Meteo", "Forecasts are fetched directly from Open-Meteo using the coordinates of the city you choose. No account, API key, or device location is involved.")
                HStack(spacing: 10) {
                    Link("Weather data by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                        .font(.system(size: 10)).foregroundStyle(prefs.color)
                    Spacer()
                    Button("Refresh now") { model.refreshWeather(force: true) }
                        .buttonStyle(.plain).font(.system(size: 10, weight: .medium)).foregroundStyle(prefs.color)
                        .disabled(model.weatherStatus.isLoading)
                }
                Text(model.weatherStatusText).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
}
