import XCTest
@testable import Ventus
@testable import VentusMetNorway

final class RecordedResponseTests: XCTestCase {
    static func fixtureData(_ name: String = "locationforecast-bariloche.json") throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Fixtures/\(name)"))
    }

    private func fixture() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Self.fixtureData()) as? [String: Any])
    }

    private func translate(timeZone: String? = "America/Argentina/Salta") throws -> [String: Any] {
        try XCTUnwrap(MetNorwayForecastTranslator.spotForecastMap(forecast: try fixture(), timeZone: timeZone))
    }

    private func series(_ map: [String: Any], _ key: String) -> [String: Any] {
        (((map["forecast"] as? [String: Any])?["9101"] as? [String: Any])?[key] as? [String: Any]) ?? [:]
    }

    private func value(_ map: [String: Any], _ key: String, _ hour: Int) -> Double? {
        (series(map, key)[String(hour)] as? NSNumber)?.doubleValue
    }

    func testTimestampsBecomeHourOffsetsFromTheFirstStep() throws {
        let map = try translate()
        let info = try XCTUnwrap((map["forecast"] as? [String: Any])?["9101"] as? [String: Any])
        XCTAssertEqual(info["initstamp"] as? Int, 1_797_163_200)
        XCTAssertEqual(info["model_name"] as? String, "MET Norway")
        XCTAssertEqual(Set(series(map, "WINDSPD").keys), ["0", "1", "2", "3", "9", "15"])
        XCTAssertEqual(map["models"] as? [Int], [9101])
    }

    func testWindIsConvertedFromMetersPerSecondToKnots() throws {
        let map = try translate()
        XCTAssertEqual(value(map, "WINDSPD", 0), 9.7)
        XCTAssertEqual(value(map, "WINDSPD", 2), 19.4)
        XCTAssertEqual(value(map, "WINDSPD", 15), 0)
        XCTAssertEqual(value(map, "GUST", 0), 19.0)
        XCTAssertEqual(value(map, "GUST", 2), 33.8)
    }

    func testOtherUnitsPassThrough() throws {
        let map = try translate()
        XCTAssertEqual(value(map, "TMP", 0), 14.2)
        XCTAssertEqual(value(map, "TMPE", 9), -0.5)
        XCTAssertEqual(value(map, "SLP", 0), 1012.4)
        XCTAssertEqual(value(map, "WINDDIR", 2), 359)
        XCTAssertEqual(series(map, "WINDIRNAME")["2"] as? String, "N")
        XCTAssertEqual(series(map, "WINDIRNAME")["1"] as? String, "W")
        XCTAssertEqual(value(map, "TCDC", 0), 4)
        XCTAssertEqual(value(map, "TCDC", 1), 29)
        XCTAssertEqual(value(map, "LCDC", 2), 62)
        XCTAssertEqual(value(map, "RH", 0), 44)
    }

    func testMissingValuesStayMissing() throws {
        let map = try translate()
        XCTAssertNil(series(map, "GUST")["1"])
        XCTAssertNil(series(map, "LCDC")["1"])
        XCTAssertNil(series(map, "RH")["2"])
        XCTAssertNil(series(map, "SLP")["9"])
        XCTAssertNil(series(map, "APCP1")["0"])
        XCTAssertTrue(series(map, "FLHGT").isEmpty)
    }

    func testPrecipitationCoversThePrecedingHour() throws {
        let map = try translate()
        XCTAssertEqual(value(map, "APCP1", 1), 0)
        XCTAssertEqual(value(map, "APCP1", 2), 0.3)
        XCTAssertEqual(value(map, "APCP1", 3), 1.2)
        XCTAssertEqual(value(map, "APCP1", 9), 1.0)
        XCTAssertEqual(value(map, "APCP1", 15), 0.5)
        XCTAssertEqual(series(map, "APCP1").count, 5)
    }

    func testLocationTimeZoneAndSun() throws {
        let map = try translate()
        XCTAssertEqual(map["tz"] as? String, "America/Argentina/Salta")
        XCTAssertEqual(map["gmt_hour_offset"] as? Int, -3)
        XCTAssertEqual(map["lat"] as? Double, -41.13)
        XCTAssertEqual(map["lon"] as? Double, -71.31)
        XCTAssertEqual(map["alt"] as? Int, 795)
        XCTAssertEqual(map["sunrise"] as? String, "06:06")
        XCTAssertEqual(map["sunset"] as? String, "21:13")
    }

    func testUnknownTimeZoneFallsBackToLongitude() throws {
        let map = try translate(timeZone: nil)
        XCTAssertNil(map["tz"])
        XCTAssertEqual(map["gmt_hour_offset"] as? Int, -5)
    }

    func testTranslatesIntoASpotForecast() throws {
        let spot = try XCTUnwrap(try SpotForecast(map: try translate()))
        XCTAssertEqual(spot.forecast?.windSpeed(hh: "0"), 9.7)
        XCTAssertEqual(spot.forecast?.precipitation1(hh: "3"), 1.2)
    }

    func testEmptyOrBrokenResponses() {
        XCTAssertNil(MetNorwayForecastTranslator.spotForecastMap(forecast: [:]))
        XCTAssertNil(MetNorwayForecastTranslator.spotForecastMap(forecast: ["properties": ["timeseries": []]]))
        XCTAssertNil(MetNorwayForecastTranslator.spotForecastMap(forecast: ["properties": ["timeseries": [["time": "2026-12-13T12:00:00Z", "data": ["instant": ["details": ["air_temperature": 3.0]]]]]]]))
    }

    func testSymbolCodes() throws {
        let steps = try XCTUnwrap((try fixture()["properties"] as? [String: Any])?["timeseries"] as? [[String: Any]])
        let symbols = steps.map { MetNorwayForecastTranslator.symbolCode($0["data"] as? [String: Any] ?? [:]) }
        XCTAssertEqual(symbols, ["clearsky_day", "partlycloudy_day", "rain", "heavyrainshowers_day", "snow", nil])
        XCTAssertEqual(symbols.map { $0.flatMap(MetNorwayForecastTranslator.weatherCode) }, [0, 2, 63, 82, 73, nil])
    }

    func testSymbolMapping() {
        let expected: [String: Int] = [
            "clearsky_night": 0, "fair_polartwilight": 1, "partlycloudy_night": 2, "cloudy": 3, "fog": 45,
            "lightrain": 61, "heavyrain": 65, "lightrainshowers_day": 80, "rainshowers_night": 81,
            "lightsleet": 68, "sleetshowers_day": 69, "lightsnow": 71, "heavysnow": 75, "snowshowers_night": 85,
            "heavysnowshowers_day": 86, "rainandthunder": 95, "heavyrainshowersandthunder_day": 95,
        ]
        for (symbol, code) in expected {
            XCTAssertEqual(MetNorwayForecastTranslator.weatherCode(symbol: symbol), code, symbol)
        }
        XCTAssertNil(MetNorwayForecastTranslator.weatherCode(symbol: "unknown"))
    }

    func testForecastURL() throws {
        let url = try XCTUnwrap(MetNorwayForecastTranslator.forecastURL(latitude: -41.133_49, longitude: -71.310_04))
        XCTAssertEqual(url.absoluteString, "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=-41.1335&lon=-71.3100")
        XCTAssertEqual(MetNorwayForecastTranslator.forecastURL(latitude: 60, longitude: 10, altitude: 90)?.query, "lat=60.0000&lon=10.0000&altitude=90")
    }
}
