import Foundation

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

/// Turning an Open-Meteo payload into the shapes the panel draws. Kept apart
/// from the network so the awkward cases — parallel arrays of different
/// lengths, a missing optional series, an empty forecast — can be asserted
/// without a request.
enum WeatherDecoding {
    // MARK: - Response shapes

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
            let uv_index: Double?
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
            let sunrise: [String]?
            let sunset: [String]?
            let uv_index_max: [Double]?
        }
        let timezone: String
        let current: Current
        let hourly: Hourly
        let daily: Daily
    }

    // MARK: - Decoding

    static func cities(from data: Data) throws -> [WeatherCity] {
        let response: GeocodeResponse
        do {
            response = try JSONDecoder().decode(GeocodeResponse.self, from: data)
        } catch {
            throw WeatherClientError.invalidData
        }
        // A place with no name cannot be labelled; two places at the same
        // coordinates are the same city as far as the panel is concerned.
        var seen = Set<String>()
        return (response.results ?? []).compactMap { place -> WeatherCity? in
            guard !place.name.isEmpty else { return nil }
            return WeatherCity(name: place.name, country: place.country ?? "",
                               admin1: place.admin1, latitude: place.latitude,
                               longitude: place.longitude)
        }.filter { seen.insert($0.id).inserted }
    }

    static func snapshot(from data: Data, city: WeatherCity, fetchedAt: Date = Date()) throws -> WeatherSnapshot {
        let response: ForecastResponse
        do {
            response = try JSONDecoder().decode(ForecastResponse.self, from: data)
        } catch {
            throw WeatherClientError.invalidData
        }

        let current = WeatherSnapshot.Current(
            time: response.current.time,
            temperature: response.current.temperature_2m,
            apparent: response.current.apparent_temperature,
            humidity: response.current.relative_humidity_2m,
            code: response.current.weather_code,
            isDay: response.current.is_day == 1,
            wind: response.current.wind_speed_10m,
            uvIndex: response.current.uv_index)

        // Open-Meteo sends one array per series. Trusting their lengths to
        // agree would index out of bounds the first time a series is short, so
        // every row is built from the shortest of the arrays it needs and the
        // optional ones are read per index.
        let hourCount = min(response.hourly.time.count,
                            response.hourly.temperature_2m.count,
                            response.hourly.weather_code.count,
                            response.hourly.is_day.count)
        let hourly = (0..<hourCount).map { index in
            WeatherSnapshot.Hour(
                time: response.hourly.time[index],
                temperature: response.hourly.temperature_2m[index],
                code: response.hourly.weather_code[index],
                precipitation: response.hourly.precipitation_probability
                    .flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? 0,
                isDay: response.hourly.is_day[index] == 1)
        }

        let dayCount = min(response.daily.time.count,
                           response.daily.weather_code.count,
                           response.daily.temperature_2m_max.count,
                           response.daily.temperature_2m_min.count)
        let daily = (0..<dayCount).map { index in
            WeatherSnapshot.Day(
                date: response.daily.time[index],
                code: response.daily.weather_code[index],
                high: response.daily.temperature_2m_max[index],
                low: response.daily.temperature_2m_min[index],
                precipitation: response.daily.precipitation_probability_max
                    .flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? 0,
                sunrise: response.daily.sunrise
                    .flatMap { $0.indices.contains(index) ? $0[index] : nil },
                sunset: response.daily.sunset
                    .flatMap { $0.indices.contains(index) ? $0[index] : nil },
                uvIndexMax: response.daily.uv_index_max
                    .flatMap { $0.indices.contains(index) ? $0[index] : nil })
        }

        // A payload that decodes but describes no hours and no days is not a
        // forecast; showing an empty panel would look like a bug in Island.
        guard !hourly.isEmpty, !daily.isEmpty else {
            throw WeatherClientError.invalidData
        }

        return WeatherSnapshot(city: city.displayName,
                               timezone: response.timezone,
                               current: current,
                               hourly: hourly,
                               daily: daily,
                               fetchedAt: fetchedAt)
    }
}
