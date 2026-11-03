import Foundation

/// What Open-Meteo's payload becomes once Island reads it: the fields the panel
/// draws, and the awkward shapes that would otherwise crash or misalign.
@main
struct WeatherTests {
    static let singapore = WeatherCity.singapore

    static func main() {
        fullPayload()
        raggedArrays()
        optionalSeries()
        brokenPayloads()
        geocoding()
        print("PASS: weather payloads — fields, ragged arrays, optional series, empty and malformed data, geocoding")
    }

    // MARK: - A payload shaped like the real one

    static let full = """
    {
      "timezone": "Asia/Singapore",
      "current": {"time": "2026-11-03T14:30", "temperature_2m": 30.4, "apparent_temperature": 35.1,
                  "relative_humidity_2m": 74, "weather_code": 80, "is_day": 1, "wind_speed_10m": 8.6},
      "hourly": {"time": ["2026-11-03T13:00", "2026-11-03T14:00", "2026-11-03T15:00"],
                 "temperature_2m": [29.8, 30.4, 30.9],
                 "weather_code": [3, 80, 61],
                 "precipitation_probability": [10, 65, 40],
                 "is_day": [1, 1, 0]},
      "daily": {"time": ["2026-11-03", "2026-11-04"],
                "weather_code": [80, 3],
                "temperature_2m_max": [31.2, 32.0],
                "temperature_2m_min": [25.1, 25.6],
                "precipitation_probability_max": [65, 20]}
    }
    """

    static func fullPayload() {
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        guard let snapshot = try? WeatherDecoding.snapshot(from: Data(full.utf8), city: singapore, fetchedAt: when) else {
            return assert(false, "A real payload must decode")
        }
        assert(snapshot.city == "Singapore", "The snapshot carries the chosen city, not whatever the API echoes")
        assert(snapshot.timezone == "Asia/Singapore", "The timezone the API used comes through for labels")
        assert(snapshot.fetchedAt == when, "The fetch time is the one that was passed in, for 'updated 5m ago'")

        assert(snapshot.current.time == "2026-11-03T14:30")
        assert(snapshot.current.temperature == 30.4 && snapshot.current.apparent == 35.1)
        assert(snapshot.current.humidity == 74 && snapshot.current.code == 80 && snapshot.current.wind == 8.6)
        assert(snapshot.current.isDay, "is_day 1 is daytime")

        assert(snapshot.hourly.count == 3, "Every hour with a full set of series is kept")
        assert(snapshot.hourly.map(\.time) == ["2026-11-03T13:00", "2026-11-03T14:00", "2026-11-03T15:00"],
               "Hours stay in the order the API sent them")
        assert(snapshot.hourly.map(\.precipitation) == [10, 65, 40])
        assert(!snapshot.hourly[2].isDay, "is_day 0 is night")

        assert(snapshot.daily.count == 2)
        assert(snapshot.daily[0].high == 31.2 && snapshot.daily[0].low == 25.1)
        assert(snapshot.daily[1].precipitation == 20)
        print("PASS: a full payload becomes the snapshot the panel draws")
    }

    // MARK: - Arrays of different lengths

    static func raggedArrays() {
        // A truncated temperature series must shorten the list, not index past
        // its end: the panel would crash on the first missing hour.
        let hourlyShort = payload(hourTimes: ["2026-11-03T13:00", "2026-11-03T14:00", "2026-11-03T15:00"],
                                  hourlyTemps: [29.8, 30.4],
                                  hourlyCodes: [3, 80, 61],
                                  hourlyIsDay: [1, 1, 0])
        guard let shortHours = try? WeatherDecoding.snapshot(from: hourlyShort, city: singapore) else {
            return assert(false, "Ragged hourly series must still decode")
        }
        assert(shortHours.hourly.count == 2, "The hour list stops at the shortest series")

        let dailyShort = payload(dailyDates: ["2026-11-03", "2026-11-04"],
                                 dailyCodes: [80],
                                 dailyHighs: [31.2, 32.0],
                                 dailyLows: [25.1, 25.6])
        guard let shortDays = try? WeatherDecoding.snapshot(from: dailyShort, city: singapore) else {
            return assert(false, "Ragged daily series must still decode")
        }
        assert(shortDays.daily.count == 1, "The day list stops at the shortest series")
        print("PASS: ragged series are trimmed to the shortest array instead of overrunning it")
    }

    // MARK: - Optional series

    static func optionalSeries() {
        let absent = payload(precipitation: false, dailyPrecipitation: false)
        guard let snapshot = try? WeatherDecoding.snapshot(from: absent, city: singapore) else {
            return assert(false, "A payload without the optional series must decode")
        }
        assert(snapshot.hourly.allSatisfy { $0.precipitation == 0 },
               "With no chance-of-rain series every hour reads zero, not a crash")
        assert(snapshot.daily.allSatisfy { $0.precipitation == 0 })

        // Present but shorter than the hour list: the missing tail reads zero.
        let short = payload(precipitation: true, precipitationValues: [65])
        guard let partial = try? WeatherDecoding.snapshot(from: short, city: singapore) else {
            return assert(false, "A short optional series must decode")
        }
        assert(partial.hourly.map(\.precipitation) == [65, 0, 0],
               "Indices past the end of the optional series read zero")
        print("PASS: a missing or short chance-of-rain series reads zero rather than crashing")
    }

    // MARK: - Payloads that cannot be a forecast

    static func brokenPayloads() {
        let noHours = payload(hourTimes: [], hourlyTemps: [], hourlyCodes: [], hourlyIsDay: [])
        assert((try? WeatherDecoding.snapshot(from: noHours, city: singapore)) == nil,
               "A payload with no hours is not a forecast")

        let noDays = payload(dailyDates: [], dailyCodes: [], dailyHighs: [], dailyLows: [])
        assert((try? WeatherDecoding.snapshot(from: noDays, city: singapore)) == nil,
               "A payload with no days is not a forecast")

        assert((try? WeatherDecoding.snapshot(from: Data("{not json}".utf8), city: singapore)) == nil)
        assert((try? WeatherDecoding.snapshot(from: Data("{}".utf8), city: singapore)) == nil,
               "An empty object is missing every required field")

        // A wrong type in one field is a malformed payload, not a default.
        let wrongType = Data("""
        {"timezone": "UTC", "current": {"time": "2026-11-03T14:30", "temperature_2m": "warm",
         "apparent_temperature": 1, "relative_humidity_2m": 1, "weather_code": 0, "is_day": 1,
         "wind_speed_10m": 0},
         "hourly": {"time": [], "temperature_2m": [], "weather_code": [], "is_day": []},
         "daily": {"time": [], "weather_code": [], "temperature_2m_max": [], "temperature_2m_min": []}}
        """.utf8)
        assert((try? WeatherDecoding.snapshot(from: wrongType, city: singapore)) == nil)
        print("PASS: empty, malformed and mistyped payloads are rejected instead of half-drawn")
    }

    // MARK: - Geocoding

    static func geocoding() {
        let payload = """
        {"results": [
          {"name": "Singapore", "country": "Singapore", "latitude": 1.28967, "longitude": 103.85007},
          {"name": "Singapore", "country": "Singapore", "latitude": 1.28967, "longitude": 103.85007},
          {"name": "", "country": "Nowhere", "latitude": 0, "longitude": 0},
          {"name": "Queenstown", "admin1": "Otago", "latitude": -45.03, "longitude": 168.66}
        ]}
        """
        guard let cities = try? WeatherDecoding.cities(from: Data(payload.utf8)) else {
            return assert(false, "A geocoding response must decode")
        }
        assert(cities.count == 2, "A nameless place is dropped and the same coordinates collapse to one")
        assert(cities[0].displayName == "Singapore")
        assert(cities[1].country == "", "A missing country reads as empty rather than failing the search")
        assert(cities[1].displayName == "Queenstown, Otago", "Admin area labels a place that needs one")

        assert((try? WeatherDecoding.cities(from: Data("{\"results\": null}".utf8)))?.isEmpty == true,
               "No results is an empty list, not an error")
        assert((try? WeatherDecoding.cities(from: Data("{}".utf8)))?.isEmpty == true,
               "A response with no results key is also empty")
        assert((try? WeatherDecoding.cities(from: Data("nope".utf8))) == nil)
        print("PASS: geocoding drops nameless and duplicate places, and treats no results as an empty list")
    }

    // MARK: - Fixture builder

    /// Builds a payload shaped like the real one, with only the series under
    /// test varied.
    static func payload(hourTimes: [String] = ["2026-11-03T13:00", "2026-11-03T14:00", "2026-11-03T15:00"],
                        hourlyTemps: [Double] = [29.8, 30.4, 30.9],
                        hourlyCodes: [Int] = [3, 80, 61],
                        hourlyIsDay: [Int] = [1, 1, 0],
                        precipitation: Bool = true,
                        precipitationValues: [Int] = [10, 65, 40],
                        dailyDates: [String] = ["2026-11-03", "2026-11-04"],
                        dailyCodes: [Int] = [80, 3],
                        dailyHighs: [Double] = [31.2, 32.0],
                        dailyLows: [Double] = [25.1, 25.6],
                        dailyPrecipitation: Bool = true,
                        dailyPrecipitationValues: [Int] = [65, 20]) -> Data {
        func list<T: CustomStringConvertible>(_ values: [T]) -> String {
            "[" + values.map(\.description).joined(separator: ", ") + "]"
        }
        func strings(_ values: [String]) -> String {
            "[" + values.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
        }
        let precipitationKey = precipitation ? ",\n      \"precipitation_probability\": \(list(precipitationValues))" : ""
        let dailyKey = dailyPrecipitation ? ",\n      \"precipitation_probability_max\": \(list(dailyPrecipitationValues))" : ""
        let json = """
        {
          "timezone": "Asia/Singapore",
          "current": {"time": "2026-11-03T14:30", "temperature_2m": 30.4, "apparent_temperature": 35.1,
                      "relative_humidity_2m": 74, "weather_code": 80, "is_day": 1, "wind_speed_10m": 8.6},
          "hourly": {"time": \(strings(hourTimes)),
                     "temperature_2m": \(list(hourlyTemps)),
                     "weather_code": \(list(hourlyCodes)),
                     "is_day": \(list(hourlyIsDay))\(precipitationKey)},
          "daily": {"time": \(strings(dailyDates)),
                    "weather_code": \(list(dailyCodes)),
                    "temperature_2m_max": \(list(dailyHighs)),
                    "temperature_2m_min": \(list(dailyLows))\(dailyKey)}
        }
        """
        return Data(json.utf8)
    }
}
