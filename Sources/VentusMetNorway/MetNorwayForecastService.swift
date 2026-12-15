import Foundation
import OSLog
import Ventus

public enum MetNorwayError: Error, Equatable {
    case invalidRequest
    case http(Int)
    case invalidResponse
    case searchUnavailable
}

public struct MetNorwayForecastService: ForecastProviding {
    public typealias DataLoader = @Sendable (URL) async throws -> Data
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private let load: DataLoader

    /// MET Norway failures are otherwise invisible: when other providers
    /// succeed, the combined provider drops this provider's error and the app
    /// only says the model has no forecast. Log why, in every build, so it
    /// shows in Xcode and Console.app (subsystem org.forescoop.ventus,
    /// category MetNorway).
    static let logger = Logger(subsystem: "org.forescoop.ventus", category: "MetNorway")

    public init(appVersion: String = MetNorwayForecastService.appVersion, load: DataLoader? = nil) {
        self.load = load ?? Self.cachedLoader(userAgent: Self.userAgent(appVersion: appVersion))
    }

    public static let providerID = "metno"
    public static let option = ForecastProviderOption(id: providerID, name: "MET Norway") { MetNorwayForecastService() }
    public static let attribution = "Data from MET Norway"
    public static let attributionURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    public static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    public static func userAgent(appVersion: String) -> String {
        "Ventus/\(appVersion) https://ventus.ar/support/"
    }

    public var providerName: String { "MET Norway" }
    public var providerShortName: String { "MET" }
    public var availableModels: [ForecastModelInfo] {
        MetNorwayModel.catalog.map { ForecastModelInfo(id: $0.id, name: $0.name, provider: $0.provider, summary: $0.summary) }
    }
    public var defaultModelIDs: [String] { MetNorwayModel.defaultModels }

    public func forecast(at location: ForecastLocation, modelIDs: [String]) async throws -> SpotForecast? {
        guard let map = try await forecastMap(at: location) else { return nil }
        return try SpotForecast(map: map)
    }

    public func modelForecasts(at location: ForecastLocation, modelIDs: [String]) async throws -> [SpotForecast] {
        guard let map = try await forecastMap(at: location) else { return [] }
        return [try SpotForecast(map: map)].compactMap { $0 }
    }

    public func searchPlaces(_ query: String) async throws -> [ForecastLocation] {
        throw MetNorwayError.searchUnavailable
    }

    private func forecastMap(at location: ForecastLocation) async throws -> [String: Any]? {
        guard let url = MetNorwayForecastTranslator.forecastURL(latitude: location.latitude, longitude: location.longitude) else {
            Self.logger.error("No request URL for \(location.latitude, privacy: .private), \(location.longitude, privacy: .private)")
            throw MetNorwayError.invalidRequest
        }
        let data: Data
        do {
            data = try await load(url)
        } catch {
            Self.logger.error("Request failed: \(Self.describe(error), privacy: .public) for \(url.absoluteString, privacy: .private)")
            throw error
        }
        let object: [String: Any]
        do {
            object = try Self.object(from: data)
        } catch {
            Self.logger.error("Response is not JSON (\(data.count, privacy: .public) bytes): \(Self.preview(data), privacy: .public) for \(url.absoluteString, privacy: .private)")
            throw error
        }
        let map = MetNorwayForecastTranslator.spotForecastMap(
            forecast: object,
            spotID: location.spotID ?? "0",
            name: location.name,
            country: location.country,
            coordinate: (location.latitude, location.longitude),
            timeZone: location.timeZone
        )
        if map == nil {
            Self.logger.error("No usable forecast steps (\(data.count, privacy: .public) bytes): \(Self.preview(data), privacy: .private) for \(url.absoluteString, privacy: .private)")
        }
        return map
    }

    static func preview(_ data: Data, limit: Int = 300) -> String {
        String(decoding: data.prefix(limit), as: UTF8.self)
    }

    /// The error's kind and code, without its user info, which can repeat the
    /// request URL and so the user's location.
    static func describe(_ error: Error) -> String {
        if let error = error as? MetNorwayError { return "\(error)" }
        let nsError = error as NSError
        return "\(type(of: error)) \(nsError.domain) \(nsError.code)"
    }

    public static let urlSessionTransport: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MetNorwayError.invalidResponse }
        return (data, http)
    }

    public static func cachedLoader(
        userAgent: String,
        cache: MetNorwayCache = .shared,
        now: @escaping @Sendable () -> Date = { Date() },
        delays: [Duration] = [.seconds(1), .seconds(3)],
        transport: @escaping Transport = urlSessionTransport
    ) -> DataLoader {
        { url in
            let cached = await cache.entry(for: url)
            if let cached, let expires = cached.expires, expires > now() { return cached.data }
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let lastModified = cached?.lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
            let (data, response) = try await retrying(delays: delays) {
                let (data, response) = try await transport(request)
                guard response.statusCode == 304 || (200..<300).contains(response.statusCode) else {
                    Self.logger.error("HTTP \(response.statusCode, privacy: .public): \(Self.preview(data), privacy: .public) for \(url.absoluteString, privacy: .private)")
                    throw MetNorwayError.http(response.statusCode)
                }
                return (data, response)
            }
            let expires = MetNorwayCache.httpDate(response.value(forHTTPHeaderField: "Expires"))
            if response.statusCode == 304 {
                guard let cached else { throw MetNorwayError.http(304) }
                await cache.store(cached.data, for: url, expires: expires, lastModified: response.value(forHTTPHeaderField: "Last-Modified") ?? cached.lastModified)
                return cached.data
            }
            await cache.store(data, for: url, expires: expires, lastModified: response.value(forHTTPHeaderField: "Last-Modified"))
            return data
        }
    }

    static func isRetryable(_ error: Error) -> Bool {
        if case MetNorwayError.http(let code) = error { return code == 429 || (500..<600).contains(code) }
        return (error as? URLError)?.code == .timedOut
    }

    static func retrying<T>(delays: [Duration] = [.seconds(1), .seconds(3)], _ operation: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await operation()
            } catch {
                guard isRetryable(error), attempt < delays.count else { throw error }
                try await Task.sleep(for: delays[attempt])
                attempt += 1
            }
        }
    }

    static func object(from data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MetNorwayError.invalidResponse
        }
        return object
    }
}
