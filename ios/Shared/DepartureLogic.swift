import Foundation

/// Ports of the departure helpers in the Go CLI's `api.go`.
public enum DepartureLogic {
    /// Renders the line number the way a departure board would, e.g. `10` for
    /// a tram or `S3` for an S-Bahn.
    public static func lineLabel(for departure: Departure) -> String {
        var number = departure.number.trimmingCharacters(in: .whitespacesAndNewlines)
        if !number.isEmpty {
            number = String(number.drop(while: { $0 == "0" }))
        }
        let category = departure.category.trimmingCharacters(in: .whitespacesAndNewlines)

        switch (number.isEmpty, category.isEmpty) {
        case (true, true):
            return departure.name
        case (true, false):
            return category
        case (false, true):
            return number
        default:
            if category == "T" || category == "B" {
                return number
            }
            return category + number
        }
    }

    /// Returns the best available departure time, preferring real-time data,
    /// then the scheduled Unix timestamp, then the scheduled date string.
    public static func departureTime(for departure: Departure) -> Date? {
        if let prognosis = departure.stop.prognosis?.departure {
            return prognosis
        }

        if let timestamp = departure.stop.departureTimestamp {
            return Date(timeIntervalSince1970: TimeInterval(timestamp))
        }

        return departure.stop.departure
    }

    /// Formats the time until a departure the way the CLI does, except that a
    /// departure in the past reads `now` rather than the CLI's train emoji.
    public static func countdown(until departure: Date, now: Date = .now) -> String {
        let remaining = departure.timeIntervalSince(now)
        guard remaining >= 0 else {
            return "now"
        }
        return "\(Int(remaining / 60))'"
    }
}
