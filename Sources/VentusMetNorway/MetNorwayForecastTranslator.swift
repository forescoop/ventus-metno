import Foundation
import Ventus

public enum MetNorwayForecastTranslator {
    public static let knotsPerMeterPerSecond = 3600.0 / 1852.0

    private static let windFields: [(String, TypeOfWeather)] = [
        ("wind_speed", .WINDSPD), ("wind_speed_of_gust", .GUST),
    ]

    private static let doubleFields: [(String, TypeOfWeather)] = [
        ("wind_from_direction", .WINDDIR), ("air_temperature", .TMP), ("air_temperature", .TMPE),
        ("air_pressure_at_sea_level", .SLP),
    ]

    private static let integerFields: [(String, TypeOfWeather)] = [
        ("cloud_area_fraction", .TCDC), ("cloud_area_fraction_low", .LCDC), ("cloud_area_fraction_medium", .MCDC),
        ("cloud_area_fraction_high", .HCDC), ("relative_humidity", .RH),
    ]

    public static func forecastURL(latitude: Double, longitude: Double, altitude: Int? = nil) -> URL? {
        var components = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/complete")
        components?.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.4f", longitude)),
        ] + (altitude.map { [URLQueryItem(name: "altitude", value: String($0))] } ?? [])
        return components?.url
    }

    public static func spotForecastMap(
        forecast: [String: Any],
        spotID: String = "0",
        name: String? = nil,
        country: String? = nil,
        coordinate: (latitude: Double, longitude: Double)? = nil,
        timeZone identifier: String? = nil
    ) -> [String: Any]? {
        guard let properties = forecast["properties"] as? [String: Any],
              let series = properties["timeseries"] as? [[String: Any]] else { return nil }
        let steps = series.compactMap { item -> (Int, [String: Any])? in
            guard let text = item["time"] as? String, let date = date(text) else { return nil }
            return (Int(date.timeIntervalSince1970), item["data"] as? [String: Any] ?? [:])
        }
        guard let start = steps.first?.0, let model = MetNorwayModel.catalog.first else { return nil }
        var fields = [String: [String: Any]]()
        func set(_ type: TypeOfWeather, _ hour: Int, _ value: Any) {
            fields[type.rawValue, default: [:]][String(hour)] = value
        }
        for (time, data) in steps {
            let hour = (time - start) / 3600
            guard hour >= 0 else { continue }
            let details = ((data["instant"] as? [String: Any])?["details"] as? [String: Any]) ?? [:]
            for (key, type) in windFields {
                if let value = details[key].flatMap(number) { set(type, hour, NSNumber(value: knots(value))) }
            }
            for (key, type) in doubleFields {
                if let value = details[key].flatMap(number) { set(type, hour, NSNumber(value: value)) }
            }
            if let degrees = details["wind_from_direction"].flatMap(number) { set(.WINDIRNAME, hour, directionName(degrees)) }
            for (key, type) in integerFields {
                if let value = details[key].flatMap(number) { set(type, hour, NSNumber(value: Int(value.rounded()))) }
            }
            if amount(data["next_1_hours"]) == nil, let six = amount(data["next_6_hours"]) {
                set(.APCP1, hour + 6, NSNumber(value: six / 6))
            }
        }
        for (time, data) in steps {
            let hour = (time - start) / 3600
            guard hour >= 0, let one = amount(data["next_1_hours"]) else { continue }
            set(.APCP1, hour + 1, NSNumber(value: one))
        }
        guard let wind = fields[TypeOfWeather.WINDSPD.rawValue], !wind.isEmpty else { return nil }
        var info: [String: Any] = ["initstamp": start, "model_name": model.name]
        for (key, value) in fields { info[key] = value }
        let point = (forecast["geometry"] as? [String: Any])?["coordinates"] as? [Any] ?? []
        let latitude = coordinate?.latitude ?? (point.count > 1 ? number(point[1]) : nil) ?? 0
        let longitude = coordinate?.longitude ?? point.first.flatMap(number) ?? 0
        let zone = identifier.flatMap(TimeZone.init(identifier:))
        let startDate = Date(timeIntervalSince1970: TimeInterval(start))
        let offsetSeconds = zone?.secondsFromGMT(for: startDate) ?? Int((longitude / 15).rounded()) * 3600
        var map: [String: Any] = [
            "id_spot": spotID,
            "spotname": name ?? "",
            "country": country ?? "",
            "lat": latitude,
            "lon": longitude,
            "alt": Int(point.count > 2 ? number(point[2]) ?? 0 : 0),
            "gmt_hour_offset": offsetSeconds / 3600,
            "models": [Int(model.id)].compactMap { $0 },
            "forecast": [model.id: info],
        ]
        if zone != nil, let identifier { map["tz"] = identifier }
        if let sunrise = sunTime(rising: true, on: startDate, latitude: latitude, longitude: longitude, offsetSeconds: offsetSeconds) { map["sunrise"] = sunrise }
        if let sunset = sunTime(rising: false, on: startDate, latitude: latitude, longitude: longitude, offsetSeconds: offsetSeconds) { map["sunset"] = sunset }
        return map
    }

    public static func weatherCode(symbol: String) -> Int? {
        let base = symbol.components(separatedBy: "_").first ?? symbol
        if base.contains("thunder") { return 95 }
        switch base {
        case "clearsky": return 0
        case "fair": return 1
        case "partlycloudy": return 2
        case "cloudy": return 3
        case "fog": return 45
        case "lightrain": return 61
        case "rain": return 63
        case "heavyrain": return 65
        case "lightsleet", "lightsleetshowers": return 68
        case "sleet", "heavysleet", "sleetshowers", "heavysleetshowers": return 69
        case "lightsnow": return 71
        case "snow": return 73
        case "heavysnow": return 75
        case "lightrainshowers": return 80
        case "rainshowers": return 81
        case "heavyrainshowers": return 82
        case "lightsnowshowers", "snowshowers": return 85
        case "heavysnowshowers": return 86
        default: return nil
        }
    }

    public static func symbolCode(_ data: [String: Any]) -> String? {
        for key in ["next_1_hours", "next_6_hours", "next_12_hours"] {
            if let code = ((data[key] as? [String: Any])?["summary"] as? [String: Any])?["symbol_code"] as? String { return code }
        }
        return nil
    }

    static func knots(_ metersPerSecond: Double) -> Double {
        (metersPerSecond * knotsPerMeterPerSecond * 10).rounded() / 10
    }

    static func amount(_ period: Any?) -> Double? {
        ((period as? [String: Any])?["details"] as? [String: Any])?["precipitation_amount"].flatMap(number)
    }

    static func date(_ text: String) -> Date? {
        try? Date(text, strategy: .iso8601)
    }

    static func sunTime(rising: Bool, on date: Date, latitude: Double, longitude: Double, offsetSeconds: Int) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? .gmt
        guard let day = calendar.ordinality(of: .day, in: .year, for: date) else { return nil }
        let radians = Double.pi / 180
        let longitudeHour = longitude / 15
        let t = Double(day) + ((rising ? 6 : 18) - longitudeHour) / 24
        let anomaly = 0.9856 * t - 3.289
        var trueLongitude = anomaly + 1.916 * sin(anomaly * radians) + 0.020 * sin(2 * anomaly * radians) + 282.634
        trueLongitude = (trueLongitude.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var ascension = atan(0.91764 * tan(trueLongitude * radians)) / radians
        ascension = (ascension.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        ascension += (floor(trueLongitude / 90) - floor(ascension / 90)) * 90
        ascension /= 15
        let sinDeclination = 0.39782 * sin(trueLongitude * radians)
        let cosDeclination = cos(asin(sinDeclination))
        let cosHour = (cos(90.833 * radians) - sinDeclination * sin(latitude * radians)) / (cosDeclination * cos(latitude * radians))
        guard (-1...1).contains(cosHour) else { return nil }
        let hourAngle = (rising ? 360 - acos(cosHour) / radians : acos(cosHour) / radians) / 15
        let local = hourAngle + ascension - 0.06571 * t - 6.622
        let universal = local - longitudeHour
        let minutes = Int((universal * 60 + Double(offsetSeconds) / 60).rounded())
        let wrapped = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }

    static func directionName(_ degrees: Double) -> String {
        let compass = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        let normalized = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return compass[Int((normalized / 22.5).rounded()) % compass.count]
    }

    static func number(_ value: Any) -> Double? {
        switch value {
        case let value as Double: value.isFinite ? value : nil
        case let value as Int: Double(value)
        case let value as NSNumber: value.doubleValue
        default: nil
        }
    }
}
