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

/// Open-Meteo needs no account or key. It only receives the coordinates of the city the user
/// chose in Settings; there is no CoreLocation permission and no device location request.
struct WeatherClient {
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
                    completion(.success(try WeatherDecoding.cities(from: data)))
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
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m,uv_index"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"),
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
                    completion(.success(try WeatherDecoding.snapshot(from: data, city: city)))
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
    var currentCity: WeatherCity = .singapore
    var savedCities: [WeatherCity] = []
    var searchResults: [WeatherCity] = []
    var searching: Bool = false
    var searchError: String = ""
    let onSettings: () -> Void
    let onRefresh: () -> Void
    var onToggleUnit: (() -> Void)? = nil
    var onSelectCity: ((WeatherCity) -> Void)? = nil
    var onRemoveCity: ((WeatherCity) -> Void)? = nil
    var onSearchCity: ((String) -> Void)? = nil
    var onFocusInput: (() -> Void)? = nil
    @State private var showingDetails = false
    @State private var pickingCity = false
    @State private var cityDraft = ""
    @FocusState private var cityFieldFocused: Bool

    var body: some View {
        Group {
            if let snapshot {
                content(snapshot)
            } else if pickingCity {
                inlineCityPickerOnly
            } else if status.isLoading {
                VStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Fetching weather for \(currentCity.name)…").font(.system(size: 10)).foregroundStyle(.gray)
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
        let uvValue = snapshot.current.uvIndex ?? first?.uvIndexMax
        let sunEvent = WeatherPlanner.nextSunEvent(currentISO: snapshot.current.time,
                                                   sunriseISO: first?.sunrise,
                                                   sunsetISO: first?.sunset)
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: WeatherCode.symbol(snapshot.current.code, isDay: snapshot.current.isDay))
                    .font(.system(size: 30, weight: .light)).foregroundStyle(tint).frame(width: 36)
                    .accessibilityLabel(WeatherCode.condition(snapshot.current.code))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Button {
                            onToggleUnit?()
                        } label: {
                            Text(WeatherPlanner.temperature(snapshot.current.temperature, unit: unit))
                                .font(.system(size: 27, weight: .light, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.white)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Click to switch between °C and °F")

                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                showingDetails.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if let uvValue {
                                    HStack(spacing: 2) {
                                        Image(systemName: "sun.max.fill")
                                            .font(.system(size: 7.5, weight: .semibold))
                                            .foregroundStyle(uvColor(uvValue))
                                        Text(WeatherPlanner.uvText(uvValue))
                                            .font(.system(size: 8, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.white.opacity(0.9))
                                    }
                                }
                                if let sunEvent {
                                    if uvValue != nil {
                                        Text("·").font(.system(size: 8)).foregroundStyle(.gray)
                                    }
                                    HStack(spacing: 2) {
                                        Image(systemName: sunEvent.symbol)
                                            .font(.system(size: 7.5, weight: .semibold))
                                            .foregroundStyle(.orange)
                                        Text(sunEvent.time)
                                            .font(.system(size: 8, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.white.opacity(0.9))
                                    }
                                }
                                if uvValue == nil && sunEvent == nil {
                                    Image(systemName: showingDetails ? "clock" : "sun.and.horizon.fill")
                                        .font(.system(size: 7.5, weight: .semibold))
                                        .foregroundStyle(tint)
                                    Text(showingDetails ? "Forecast" : "Details")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(showingDetails ? tint.opacity(0.22) : Color.white.opacity(0.06), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(showingDetails ? tint.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 0.6)
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(showingDetails ? "Click to show hourly & 3-day forecast" : "Click to inspect UV Index, Sunrise/Sunset & conditions")
                    }
                    Text("\(WeatherCode.condition(snapshot.current.code)) · \(WeatherPlanner.humidityText(snapshot.current.humidity)) · \(WeatherPlanner.windText(snapshot.current.wind, unit: unit))")
                        .font(.system(size: 9.5)).foregroundStyle(.gray).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 4) {
                        if savedCities.count > 1,
                           let next = WeatherPlanner.nextCity(after: currentCity, in: savedCities),
                           let onSelectCity {
                            Button {
                                onSelectCity(next)
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(tint)
                                    .frame(width: 15, height: 15)
                                    .background(tint.opacity(0.14), in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Cycle to \(next.name)")
                            .accessibilityLabel("Switch to \(next.name)")
                        }
                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                pickingCity.toggle()
                                if pickingCity { showingDetails = false }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if status.isLoading {
                                    ProgressView().controlSize(.mini).scaleEffect(0.65)
                                }
                                Text(status.isLoading ? currentCity.displayName : snapshot.city)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(pickingCity ? tint : .white)
                                    .lineLimit(1)
                                Image(systemName: pickingCity ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(tint)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Click to switch or search city in-place · Right-click for city list")
                        .contextMenu {
                            ForEach(quickCities) { city in
                                Button {
                                    selectCityInPlace(city)
                                } label: {
                                    Text(city.id == currentCity.id ? "✓ \(city.displayName)" : city.displayName)
                                }
                            }
                            Divider()
                            Button("Search City…") {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    pickingCity = true
                                    showingDetails = false
                                }
                            }
                            Button("Weather Settings…") { onSettings() }
                        }
                    }
                    if let first {
                        Text("H \(WeatherPlanner.temperature(first.high, unit: unit))  L \(WeatherPlanner.temperature(first.low, unit: unit))")
                            .font(.system(size: 9)).foregroundStyle(.gray).monospacedDigit()
                    }
                    Button(action: onRefresh) {
                        Group {
                            if status.isFailed {
                                Text("Offline").font(.system(size: 8, weight: .medium)).foregroundStyle(.orange)
                            } else if status.isLoading {
                                Text("Updating…").font(.system(size: 8)).foregroundStyle(tint)
                            } else {
                                Text("Feels \(WeatherPlanner.temperature(snapshot.current.apparent, unit: unit))")
                                    .font(.system(size: 8)).foregroundStyle(.gray).monospacedDigit()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(status.isLoading)
                    .help("Click to refresh forecast")
                }
            }.frame(height: 48)

            if pickingCity {
                cityPickerStrip
                    .frame(height: 46)
            } else if showingDetails {
                conditionsDetailStrip(snapshot, firstDay: first)
                    .frame(height: 46)
            } else {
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
    }

    private func conditionsDetailStrip(_ snapshot: WeatherSnapshot, firstDay: WeatherSnapshot.Day?) -> some View {
        let currentUV = snapshot.current.uvIndex ?? firstDay?.uvIndexMax ?? 0
        let maxUV = firstDay?.uvIndexMax ?? currentUV
        let sunrise = WeatherPlanner.sunTimeLabel(firstDay?.sunrise) ?? "--:--"
        let sunset = WeatherPlanner.sunTimeLabel(firstDay?.sunset) ?? "--:--"
        let rainMax = firstDay?.precipitation ?? 0
        return HStack(spacing: 5) {
            weatherDetailCard(
                icon: "sun.max.fill",
                title: "UV INDEX",
                value: "\(Int(currentUV.rounded())) · \(WeatherPlanner.uvCategory(currentUV))",
                subtitle: "Peak today: \(Int(maxUV.rounded()))",
                color: uvColor(currentUV)
            )
            weatherDetailCard(
                icon: "sunrise.fill",
                title: "SUNRISE",
                value: sunrise,
                subtitle: "Sunset \(sunset)",
                color: .orange
            )
            weatherDetailCard(
                icon: "wind",
                title: "WIND & HUMIDITY",
                value: WeatherPlanner.windText(snapshot.current.wind, unit: unit),
                subtitle: "Humidity \(WeatherPlanner.humidityText(snapshot.current.humidity))",
                color: tint
            )
            weatherDetailCard(
                icon: "thermometer.medium",
                title: "FEELS LIKE",
                value: WeatherPlanner.temperature(snapshot.current.apparent, unit: unit),
                subtitle: "Rain chance \(rainMax)%",
                color: tint
            )
        }
    }

    private func weatherDetailCard(icon: String, title: String, value: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.gray)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.system(size: 7.5))
                .monospacedDigit()
                .foregroundStyle(.gray)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
        )
    }

    private func uvColor(_ uv: Double) -> Color {
        if uv < 3 { return .green }
        if uv < 6 { return .yellow }
        if uv < 8 { return .orange }
        return .red
    }

    private var quickCities: [WeatherCity] {
        var list = savedCities
        for preset in WeatherCity.presets where !list.contains(where: { $0.id == preset.id }) {
            list.append(preset)
        }
        return list
    }

    private func selectCityInPlace(_ city: WeatherCity) {
        onSelectCity?(city)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            pickingCity = false
        }
    }

    private var cityPickerStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                TextField("Search city or place…", text: $cityDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10))
                    .focused($cityFieldFocused)
                    .onSubmit {
                        let q = cityDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !q.isEmpty { onSearchCity?(q) }
                    }
                    .simultaneousGesture(TapGesture().onEnded { onFocusInput?() })
                if searching {
                    ProgressView().controlSize(.mini).scaleEffect(0.65)
                } else if !cityDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Search") {
                        onSearchCity?(cityDraft.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .frame(height: 15)
                    .background(tint, in: Capsule())
                }
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        pickingCity = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .help("Close city switcher")
            }
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    onFocusInput?()
                    cityFieldFocused = true
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    if !searchResults.isEmpty {
                        ForEach(searchResults) { city in
                            Button {
                                cityDraft = ""
                                selectCityInPlace(city)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 7.5, weight: .bold))
                                    Text(city.displayName)
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .frame(height: 19)
                                .background(tint, in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        ForEach(quickCities) { city in
                            let active = city.id == currentCity.id
                            let isSaved = savedCities.contains(where: { $0.id == city.id })
                            HStack(spacing: 3) {
                                Button {
                                    selectCityInPlace(city)
                                } label: {
                                    HStack(spacing: 3) {
                                        if active {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 7, weight: .bold))
                                        }
                                        Text(city.name)
                                            .font(.system(size: 8.5, weight: active ? .bold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(active ? .black : .white.opacity(0.9))
                                }
                                .buttonStyle(.plain)
                                if isSaved && !active && savedCities.count > 1, let onRemoveCity {
                                    Button {
                                        onRemoveCity(city)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 6.5, weight: .bold))
                                            .foregroundStyle(.gray)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Remove \(city.name)")
                                }
                            }
                            .padding(.horizontal, 7)
                            .frame(height: 19)
                            .background(active ? tint : Color.white.opacity(isSaved ? 0.10 : 0.05), in: Capsule())
                        }
                        if !searchError.isEmpty {
                            Text(searchError)
                                .font(.system(size: 8))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(height: 22)
        }
    }

    private var inlineCityPickerOnly: some View {
        VStack(spacing: 8) {
            Text("Choose a city").font(.system(size: 12, weight: .semibold))
            cityPickerStrip
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "cloud.sun.fill").font(.system(size: 24)).foregroundStyle(tint)
            Text(status.isFailed ? "Weather is offline" : "Your sky, at a glance.")
                .font(.system(size: 13, weight: .medium))
            Text(status.isFailed ? "The last fetch failed. Check your connection and try again." : "Choose a city right here, or refresh when you're online.")
                .font(.system(size: 9)).foregroundStyle(.gray).multilineTextAlignment(.center).lineLimit(2)
            HStack(spacing: 12) {
                Button("Choose city") {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        pickingCity = true
                    }
                }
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
                if prefs.savedWeatherCities.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Saved cities (click city name in Weather tab to cycle):")
                            .font(.system(size: 9.5)).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(prefs.savedWeatherCities) { city in
                                let active = city.id == prefs.weatherCity.id
                                HStack(spacing: 4) {
                                    Button {
                                        model.selectWeatherCity(city)
                                    } label: {
                                        Text(city.name)
                                            .font(.system(size: 10, weight: active ? .semibold : .medium))
                                            .foregroundStyle(active ? .black : .white)
                                    }
                                    .buttonStyle(.plain)
                                    if !active {
                                        Button {
                                            model.removeSavedWeatherCity(city)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 7.5, weight: .bold))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Remove \(city.name)")
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(active ? prefs.color : Color.white.opacity(0.06), in: Capsule())
                            }
                        }
                    }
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
