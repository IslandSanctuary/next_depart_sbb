import Foundation

/// URL contract shared by the widgets and the host app.
public enum DeepLink {
    public static let scheme = "nextdepart"
    static let stationHost = "station"

    public static func stationURL(id: String) -> URL? {
        let identifier = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else {
            return nil
        }

        var components = URLComponents()
        components.scheme = scheme
        components.host = stationHost
        components.path = "/\(identifier)"
        return components.url
    }

    public static func stationID(from url: URL) -> String? {
        guard url.scheme == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == stationHost else {
            return nil
        }

        let identifier = components.path
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else {
            return nil
        }
        return identifier.removingPercentEncoding ?? identifier
    }
}
