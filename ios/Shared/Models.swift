import Foundation

/// A station returned by the locations endpoint.
public struct StationMatch: Decodable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
    }
}

/// A single departure returned by the stationboard endpoint.
public struct Departure: Decodable, Equatable, Sendable {
    public let name: String
    public let category: String
    public let number: String
    public let to: String
    public let stop: Stop

    public init(
        name: String = "",
        category: String = "",
        number: String = "",
        to: String = "",
        stop: Stop = Stop()
    ) {
        self.name = name
        self.category = category
        self.number = number
        self.to = to
        self.stop = stop
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case category
        case number
        case to
        case stop
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? ""
        number = try container.decodeIfPresent(String.self, forKey: .number) ?? ""
        to = try container.decodeIfPresent(String.self, forKey: .to) ?? ""
        stop = try container.decodeIfPresent(Stop.self, forKey: .stop) ?? Stop()
    }
}

/// The stop section of a departure, carrying scheduled and real-time times.
public struct Stop: Decodable, Equatable, Sendable {
    /// The scheduled departure, decoded from the API's `+0100`-style offset.
    public let departure: Date?
    /// The scheduled departure as Unix seconds.
    public let departureTimestamp: Int64?
    /// Real-time departure data, when the operator provides it.
    public let prognosis: Prognosis?

    public init(
        departure: Date? = nil,
        departureTimestamp: Int64? = nil,
        prognosis: Prognosis? = nil
    ) {
        self.departure = departure
        self.departureTimestamp = departureTimestamp
        self.prognosis = prognosis
    }

    private enum CodingKeys: String, CodingKey {
        case departure
        case departureTimestamp
        case prognosis
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        departure = SBBDateParser.date(
            from: try container.decodeIfPresent(String.self, forKey: .departure)
        )
        departureTimestamp = try container.decodeIfPresent(Int64.self, forKey: .departureTimestamp)
        prognosis = try container.decodeIfPresent(Prognosis.self, forKey: .prognosis)
    }
}

/// Real-time departure data returned alongside the scheduled stop.
public struct Prognosis: Decodable, Equatable, Sendable {
    public let departure: Date?

    public init(departure: Date? = nil) {
        self.departure = departure
    }

    private enum CodingKeys: String, CodingKey {
        case departure
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        departure = SBBDateParser.date(
            from: try container.decodeIfPresent(String.self, forKey: .departure)
        )
    }
}

struct LocationsResponse: Decodable {
    let stations: [StationMatch]

    private enum CodingKeys: String, CodingKey {
        case stations
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stations = try container.decodeIfPresent([StationMatch].self, forKey: .stations) ?? []
    }
}

struct StationboardResponse: Decodable {
    let stationboard: [Departure]

    private enum CodingKeys: String, CodingKey {
        case stationboard
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stationboard = try container.decodeIfPresent([Departure].self, forKey: .stationboard) ?? []
    }
}

/// Parses the API's ISO timestamps, which use an offset without a colon
/// (`2026-12-04T19:45:00+0100`), the Swift twin of the Go time layout
/// `2006-01-02T15:04:05-0700`.
enum SBBDateParser {
    private static let format = "yyyy-MM-dd'T'HH:mm:ssXX"

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }()

    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else {
            return nil
        }
        return formatter.date(from: string)
    }
}
