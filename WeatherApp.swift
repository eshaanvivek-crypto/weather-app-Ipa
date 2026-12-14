import Foundation
import SwiftUI

@main struct WeatherApp: App {
    var body: some Scene { WindowGroup { WeatherView() } }
}

private struct Place: Decodable {
    let name: String
    let admin1: String?
    let country: String?
    let latitude: Double
    let longitude: Double
    var label: String { [name, admin1, country].compactMap { $0 }.joined(separator: ", ") }
}
private struct Geocoding: Decodable { let results: [Place]? }
private struct Current: Decodable {
    let temperature2M: Double
    let apparentTemperature: Double
    let relativeHumidity2M: Int
    let weatherCode: Int
    let windSpeed10M: Double
}
private struct Hourly: Decodable {
    let time: [String]
    let temperature2M: [Double]
    let precipitationProbability: [Int]
}
private struct Daily: Decodable {
    let time: [String]
    let weatherCode: [Int]
    let temperature2MMax: [Double]
    let temperature2MMin: [Double]
}
private struct Report: Decodable {
    let current: Current
    let hourly: Hourly
    let daily: Daily
}

private enum WeatherAPI {
    static func fetch(_ city: String) async throws -> (Place, Report) {
        var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        geo.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        let places = try await get(geo.url!, Geocoding.self).results
        guard let place = places?.first else { throw WeatherError.cityNotFound }
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "7"), URLQueryItem(name: "timezone", value: "auto")
        ]
        return (place, try await get(url.url!, Report.self))
    }

    private static func get<T: Decodable>(_ url: URL, _ type: T.Type) async throws -> T {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw WeatherError.unavailable
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}

private enum WeatherError: LocalizedError {
    case cityNotFound, unavailable
    var errorDescription: String? {
        switch self {
        case .cityNotFound: return "City not found. Try another name."
        case .unavailable: return "Weather data is unavailable. Please try again."
        }
    }
}

private struct WeatherView: View {
    @State private var city = ""
    @State private var place: Place?
    @State private var report: Report?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.43, blue: 0.76), Color(red: 0.39, green: 0.66, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            if let place, let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(place.label).font(.title2.bold())
                                Text(condition(report.current.weatherCode)).opacity(0.8)
                            }
                            Spacer()
                            Image(systemName: icon(report.current.weatherCode)).font(.system(size: 42)).foregroundStyle(.yellow)
                        }
                        searchField
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Int(report.current.temperature2M.rounded()))°").font(.system(size: 82, weight: .light, design: .rounded))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 8) {
                                Text("Feels like \(Int(report.current.apparentTemperature.rounded()))°")
                                Text("Humidity  \(report.current.relativeHumidity2M)%")
                                Text("Wind  \(Int(report.current.windSpeed10M.rounded())) km/h")
                            }.font(.subheadline)
                        }
                        section("Hourly forecast") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(Array(report.hourly.time.prefix(8).enumerated()), id: \.offset) { index, time in
                                        VStack(spacing: 10) {
                                            Text(hour(time)).font(.caption)
                                            Image(systemName: "cloud.sun.fill").foregroundStyle(.yellow)
                                            Text("\(Int(report.hourly.temperature2M[index].rounded()))°").font(.headline)
                                            if index < report.hourly.precipitationProbability.count { Text("\(report.hourly.precipitationProbability[index])% rain").font(.caption2) }
                                        }.frame(width: 76).padding(.vertical, 13).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
                                    }
                                }
                            }
                        }
                        section("7-day forecast") {
                            VStack(spacing: 14) {
                                ForEach(Array(report.daily.time.prefix(7).enumerated()), id: \.offset) { index, day in
                                    HStack {
                                        Text(index == 0 ? "Today" : weekday(day)).frame(width: 54, alignment: .leading)
                                        Image(systemName: icon(report.daily.weatherCode[index])).frame(width: 28)
                                        Spacer()
                                        Text("\(Int(report.daily.temperature2MMax[index].rounded()))°").bold()
                                        Text("\(Int(report.daily.temperature2MMin[index].rounded()))°").opacity(0.7)
                                    }.font(.subheadline)
                                }
                            }.padding(16).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 18))
                        }
                        if let error { Text(error).font(.footnote) }
                        Text("Weather data by Open-Meteo").font(.caption2).opacity(0.65).frame(maxWidth: .infinity)
                    }.foregroundStyle(.white).padding(20)
                }.refreshable { await load(place.name) }
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "cloud.sun.fill").font(.system(size: 58)).foregroundStyle(.yellow)
                    Text("Weather, wherever you are").font(.title2.bold()).foregroundStyle(.white)
                    searchField
                    if let error { Text(error).foregroundStyle(.white).font(.footnote) }
                }.padding(24)
            }
        }.task { if report == nil { await load("Seattle") } }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass")
            TextField("Search a city", text: $city).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.search).onSubmit { Task { await load(city) } }
            if loading { ProgressView().tint(.white) }
            else { Button { Task { await load(city) } } label: { Image(systemName: "arrow.right.circle.fill").font(.title3) }.buttonStyle(.plain).accessibilityLabel("Search city") }
        }.foregroundStyle(.white).padding(14).background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 15))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline); content() }
    }

    @MainActor private func load(_ query: String) async {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = "Enter a city name to search."; return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await WeatherAPI.fetch(name)
            place = result.0
            report = result.1
            city = ""
        } catch { error = error.localizedDescription }
    }

    private func condition(_ code: Int) -> String {
        switch code {
        case 0: return "Clear sky"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51...67: return "Drizzle or rain"
        case 71...77, 85...86: return "Snow"
        case 80...82: return "Rain showers"
        case 95...99: return "Thunderstorm"
        default: return "Current conditions"
        }
    }

    private func icon(_ code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85...86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.sun.fill"
        }
    }

    private func hour(_ value: String) -> String {
        guard let part = value.split(separator: "T").last, let number = Int(part.prefix(2)) else { return "—" }
        return "\(number % 12 == 0 ? 12 : number % 12) \(number < 12 ? "AM" : "PM")"
    }

    private func weekday(_ value: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: value) else { return value }
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
}
