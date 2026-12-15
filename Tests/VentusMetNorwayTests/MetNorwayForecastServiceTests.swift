import XCTest
@testable import Ventus
@testable import VentusMetNorway

final class MetNorwayForecastServiceTests: XCTestCase {
    private let bariloche = ForecastLocation(latitude: -41.13, longitude: -71.31, name: "Bariloche", region: "Río Negro", country: "Argentina", timeZone: "America/Argentina/Salta")

    func testForecastUsesTheLocation() async throws {
        let recorder = URLRecorder()
        let data = try RecordedResponseTests.fixtureData()
        let service = MetNorwayForecastService { url in
            await recorder.append(url)
            return data
        }
        let forecast = try await service.forecast(at: bariloche, modelIDs: ["9101"])
        let spot = try XCTUnwrap(forecast)
        XCTAssertEqual(spot.spotname, "Bariloche")
        XCTAssertEqual(spot.country, "Argentina")
        XCTAssertEqual(spot.forecast?.windSpeed(hh: "1"), 12.1)
        let models = try await service.modelForecasts(at: bariloche, modelIDs: [])
        XCTAssertEqual(models.count, 1)
        let urls = await recorder.urls
        XCTAssertEqual(urls.first?.absoluteString, "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=-41.1300&lon=-71.3100")
    }

    func testForecastErrors() async {
        await XCTAssertThrowsAsync(try await MetNorwayForecastService { _ in Data("not json".utf8) }
            .forecast(at: self.bariloche, modelIDs: []), MetNorwayError.invalidResponse)
        await XCTAssertThrowsAsync(try await MetNorwayForecastService { _ in throw MetNorwayError.http(422) }
            .forecast(at: self.bariloche, modelIDs: []), MetNorwayError.http(422))
        let empty = try? await MetNorwayForecastService { _ in Data(#"{"properties":{"timeseries":[]}}"#.utf8) }
            .forecast(at: bariloche, modelIDs: [])
        XCTAssertNil(empty ?? nil)
    }

    func testFailureDescriptionsLeaveOutTheLocation() {
        XCTAssertEqual(MetNorwayForecastService.describe(MetNorwayError.http(403)), "http(403)")
        let timeout = URLError(.timedOut, userInfo: [NSURLErrorFailingURLStringErrorKey: "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=59.9118&lon=10.7664"])
        let described = MetNorwayForecastService.describe(timeout)
        XCTAssertTrue(described.contains("\(NSURLErrorTimedOut)"), described)
        XCTAssertFalse(described.contains("59.9118"), described)
        XCTAssertEqual(MetNorwayForecastService.preview(Data("Forbidden".utf8)), "Forbidden")
        XCTAssertEqual(MetNorwayForecastService.preview(Data(repeating: 65, count: 500)).count, 300)
    }

    func testSearchIsLeftToOtherProviders() async {
        await XCTAssertThrowsAsync(try await MetNorwayForecastService { _ in Data() }.searchPlaces("Bariloche"), MetNorwayError.searchUnavailable)
    }

    func testDescribesItsModel() {
        let provider = MetNorwayForecastService { _ in Data() }
        XCTAssertEqual(provider.providerName, "MET Norway")
        XCTAssertEqual(provider.providerShortName, "MET")
        XCTAssertEqual(provider.availableModels.map(\.id), ["9101"])
        XCTAssertEqual(provider.defaultModelIDs, ["9101"])
        XCTAssertEqual(provider.modelGroups.map(\.name), ["MET Norway"])
        XCTAssertNil(provider.model(id: "9001"))
        XCTAssertEqual(MetNorwayForecastService.attribution, "Data from MET Norway")
        XCTAssertEqual(MetNorwayForecastService.attributionURL.absoluteString, "https://creativecommons.org/licenses/by/4.0/")
        XCTAssertEqual(MetNorwayForecastService.userAgent(appVersion: "4.2"), "Ventus/4.2 https://ventus.ar/support/")
    }

#if DEBUG
    func testRegisteredAloneItIsTheCurrentProvider() {
        ForecastProviderRegistry.removeAllProviders()
        ForecastProviderRegistry.register(MetNorwayForecastService.option)
        defer { ForecastProviderRegistry.removeAllProviders() }
        XCTAssertEqual(ForecastProviderRegistry.options.map(\.id), ["metno"])
        XCTAssertTrue(ForecastProviderRegistry.current is MetNorwayForecastService)
    }
#endif

    func testEveryModelHasASummaryInEveryLanguage() {
        for language in ["en", "es", "de", "fr", "pt"] {
            for model in MetNorwayModel.catalog {
                XCTAssertNotNil(MetNorwayModel.summaries[language]?[model.id], "\(language) \(model.id)")
            }
        }
        XCTAssertEqual(MetNorwayModel.summary(id: "9101", language: "ja"), MetNorwayModel.summary(id: "9101", language: "en"))
    }
}

final class MetNorwayCacheTests: XCTestCase {
    private static let url = URL(string: "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=1.0000&lon=2.0000")!
    private static let lastModified = "Sun, 13 Dec 2026 11:42:18 GMT"
    private let url = MetNorwayCacheTests.url
    private let lastModified = MetNorwayCacheTests.lastModified

    private static func response(_ status: Int, expires: String) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Expires": expires, "Last-Modified": lastModified])!
    }

    func testReusesTheCacheUntilItExpiresThenRevalidates() async throws {
        let requests = RequestRecorder()
        let clock = Clock(Date(timeIntervalSince1970: 1_797_163_200))
        let statuses = [200, 304]
        let load = MetNorwayForecastService.cachedLoader(userAgent: "Ventus/1.0 https://ventus.ar/support/", cache: MetNorwayCache(), now: { clock.now }, delays: []) { request in
            let count = await requests.append(request)
            return (Data("body".utf8), Self.response(statuses[min(count, statuses.count) - 1], expires: "Sun, 13 Dec 2026 12:30:00 GMT"))
        }
        let first = try await load(url)
        let second = try await load(url)
        XCTAssertEqual(first, Data("body".utf8))
        XCTAssertEqual(second, first)
        var sent = await requests.requests
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent[0].value(forHTTPHeaderField: "User-Agent"), "Ventus/1.0 https://ventus.ar/support/")
        XCTAssertNil(sent[0].value(forHTTPHeaderField: "If-Modified-Since"))
        clock.now = Date(timeIntervalSince1970: 1_797_165_000 + 60)
        let third = try await load(url)
        XCTAssertEqual(third, first)
        sent = await requests.requests
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[1].value(forHTTPHeaderField: "If-Modified-Since"), lastModified)
    }

    func testRetriesServerErrorsButNotBadRequests() async throws {
        let requests = RequestRecorder()
        let load = MetNorwayForecastService.cachedLoader(userAgent: "Ventus", cache: MetNorwayCache(), delays: [.zero, .zero]) { request in
            let count = await requests.append(request)
            return (Data("ok".utf8), Self.response(count < 3 ? 503 : 200, expires: "Sun, 13 Dec 2026 12:30:00 GMT"))
        }
        let data = try await load(url)
        XCTAssertEqual(data, Data("ok".utf8))
        let count = await requests.requests.count
        XCTAssertEqual(count, 3)
        let bad = MetNorwayForecastService.cachedLoader(userAgent: "Ventus", cache: MetNorwayCache(), delays: [.zero, .zero]) { _ in
            (Data(), Self.response(403, expires: ""))
        }
        await XCTAssertThrowsAsync(try await bad(Self.url), MetNorwayError.http(403))
    }

    func testParsesHTTPDates() {
        XCTAssertEqual(MetNorwayCache.httpDate("Sun, 13 Dec 2026 12:30:00 GMT"), Date(timeIntervalSince1970: 1_797_165_000))
        XCTAssertNil(MetNorwayCache.httpDate("soon"))
        XCTAssertNil(MetNorwayCache.httpDate(nil))
    }
}

final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

actor RequestRecorder {
    private(set) var requests = [URLRequest]()
    func append(_ request: URLRequest) -> Int {
        requests.append(request)
        return requests.count
    }
}

actor URLRecorder {
    private(set) var urls = [URL]()
    func append(_ url: URL) { urls.append(url) }
}

func XCTAssertThrowsAsync<E: Error & Equatable>(_ expression: @autoclosure () async throws -> some Any, _ expected: E, file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await expression()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch let error as E {
        XCTAssertEqual(error, expected, file: file, line: line)
    } catch {
        XCTFail("Unexpected \(error)", file: file, line: line)
    }
}
