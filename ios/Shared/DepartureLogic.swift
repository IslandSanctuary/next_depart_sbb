import Foundation

/// A departure paired with its resolved departure time.
public struct TimedDeparture: Equatable, Sendable {
    public let departure: Departure
    public let date: Date

    public init(departure: Departure, date: Date) {
        self.departure = departure
        self.date = date
    }
}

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

    /// Keeps departures with a usable time and sorts them soonest first,
    /// preserving the API order when two departures share a time.
    public static func timedDepartures(_ departures: [Departure]) -> [TimedDeparture] {
        let indexed = departures.enumerated().compactMap {
            index, departure -> (index: Int, timed: TimedDeparture)? in
            guard let date = departureTime(for: departure) else {
                return nil
            }
            return (index, TimedDeparture(departure: departure, date: date))
        }

        return indexed
            .sorted { lhs, rhs in
                if lhs.timed.date == rhs.timed.date {
                    return lhs.index < rhs.index
                }
                return lhs.timed.date < rhs.timed.date
            }
            .map(\.timed)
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

    /// Widget countdown: whole minutes rounded to the nearest minute, so
    /// `2:14` renders as `2'` and `2:33` as `3'`. A departure in the past
    /// reads `now`, matching the widget convention. The widget timeline adds
    /// an entry at every rounding flip, so the label changes without showing
    /// seconds.
    public static func roundedCountdown(until departure: Date, now: Date = .now) -> String {
        let remaining = departure.timeIntervalSince(now)
        guard remaining > 0 else {
            return "now"
        }
        return "\(Int((remaining / 60).rounded()))'"
    }
}
