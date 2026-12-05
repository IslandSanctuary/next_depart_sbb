import Foundation

/// A station the user saved in the host app. Widgets suggest these and use
/// them to resolve station names without a request.
public struct SavedStation: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// Returns a station with trimmed fields, or nil when it cannot be saved.
    static func validated(id: String, name: String) -> SavedStation? {
        let identifier = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, !label.isEmpty else {
            return nil
        }
        return SavedStation(id: identifier, name: label)
    }
}

/// The user's saved stations, persisted in the shared App Group container.
///
/// Every read decodes from defaults instead of caching in memory, so the host
/// app and the widget extension (and separate actor instances in one process)
/// always see each other's writes. The list is small, so the cost is trivial.
public actor SavedStationsStore {
    static let storageKey = "SavedStations.stations"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = AppGroup.sharedDefaults()) {
        self.defaults = defaults
    }

    /// Saved stations sorted by name, with duplicates collapsed. A malformed
    /// record is skipped instead of discarding the whole list.
    public func all() -> [SavedStation] {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([LossyStation].self, from: data) else {
            return []
        }
        return Self.normalized(decoded.compactMap(\.station))
    }

    public func contains(id: String) -> Bool {
        all().contains { $0.id == id }
    }

    /// Adds a station or updates the name of one that is already saved. Returns
    /// the saved list after the change.
    @discardableResult
    public func add(_ station: SavedStation) -> [SavedStation] {
        guard let valid = SavedStation.validated(id: station.id, name: station.name) else {
            return all()
        }

        var stations = all()
        if let index = stations.firstIndex(where: { $0.id == valid.id }) {
            stations[index] = valid
        } else {
            stations.append(valid)
        }
        return persist(stations)
    }

    /// Forgets one station. Returns the saved list after the change.
    @discardableResult
    public func remove(id: String) -> [SavedStation] {
        persist(all().filter { $0.id != id })
    }

    @discardableResult
    private func persist(_ stations: [SavedStation]) -> [SavedStation] {
        let normalized = Self.normalized(stations)
        guard let data = try? JSONEncoder().encode(normalized) else {
            return normalized
        }
        defaults.set(data, forKey: Self.storageKey)
        return normalized
    }

    private static func normalized(_ stations: [SavedStation]) -> [SavedStation] {
        var seen = Set<String>()
        var normalized: [SavedStation] = []

        for station in stations {
            guard let valid = SavedStation.validated(id: station.id, name: station.name),
                  seen.insert(valid.id).inserted else {
                continue
            }
            normalized.append(valid)
        }

        return normalized.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            if order == .orderedSame {
                return $0.id < $1.id
            }
            return order == .orderedAscending
        }
    }
}

/// Decodes one element of the persisted array without letting a bad record
/// poison its neighbours.
private struct LossyStation: Decodable {
    let station: SavedStation?

    init(from decoder: Decoder) throws {
        station = try? SavedStation(from: decoder)
    }
}
