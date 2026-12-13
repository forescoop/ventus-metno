import Foundation

public actor MetNorwayCache {
    public struct Entry: Sendable, Equatable {
        public let data: Data
        public let expires: Date?
        public let lastModified: String?
    }

    public static let shared = MetNorwayCache()

    private var entries = [URL: Entry]()

    public init() {}

    public func entry(for url: URL) -> Entry? {
        entries[url]
    }

    public func store(_ data: Data, for url: URL, expires: Date?, lastModified: String?) {
        entries[url] = Entry(data: data, expires: expires, lastModified: lastModified)
    }

    public func removeAll() {
        entries.removeAll()
    }

    static func httpDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: text)
    }
}
