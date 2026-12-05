import AppIntents
import Foundation

/// A station that can be picked in a widget configuration or other App Intent.
public struct StationEntity: AppEntity, Hashable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Station")
    public static let defaultQuery = StationEntityQuery()
    static let unknownNamePrefix = "Unknown station ("

    /// True for the placeholder label assigned when a station's real name is
    /// not cached. The board uses it to keep a previously resolved name.
    public static func isFallbackName(_ name: String) -> Bool {
        name.hasPrefix(unknownNamePrefix)
    }

    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ match: StationMatch) {
        self.init(id: match.id, name: match.name)
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    public static func == (lhs: StationEntity, rhs: StationEntity) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// App Intents query behind the station parameter. Free-text searches hit the
/// live locations endpoint; every resolved station is remembered locally so
/// identifiers can be restored without another request, even after a restart.
public struct StationEntityQuery: EntityStringQuery, Sendable {
    private let api: SBBAPI
    private let cache: StationEntityCache
    private let savedStations: SavedStationsStore

    public init() {
        self.init(api: SBBAPI(), cache: .shared, savedStations: SavedStationsStore())
    }

    init(
        api: SBBAPI,
        cache: StationEntityCache = .shared,
        savedStations: SavedStationsStore = SavedStationsStore()
    ) {
        self.api = api
        self.cache = cache
        self.savedStations = savedStations
    }

    public func entities(for identifiers: [String]) async throws -> [StationEntity] {
        let saved = await savedStations.all()
        var seen = Set<String>()
        var entities: [StationEntity] = []

        for id in identifiers {
            let identifier = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, seen.insert(identifier).inserted else {
                continue
            }

            if let station = saved.first(where: { $0.id == identifier }) {
                entities.append(StationEntity(id: station.id, name: station.name))
            } else if let cached = await cache.entity(for: identifier) {
                entities.append(cached)
            } else {
                // Never block configuration on the network. A name can be
                // filled in by the next successful search; until then the
                // label makes the missing metadata obvious.
                entities.append(
                    StationEntity(
                        id: identifier,
                        name: "\(StationEntity.unknownNamePrefix)\(identifier))"
                    )
                )
            }
        }

        return entities
    }

    /// The stations saved in the host app, sorted by name. These are the
    /// configuration suggestions; searching in the picker still hits the live
    /// locations endpoint for any other station. The watch app is standalone
    /// and cannot read the phone's container, so on watchOS the names this
    /// widget resolved during earlier searches stand in for the saved list.
    public func suggestedEntities() async throws -> [StationEntity] {
        let saved = await savedStations.all().map {
            StationEntity(id: $0.id, name: $0.name)
        }
        #if os(watchOS)
        guard saved.isEmpty else {
            return saved
        }
        return await cache.all()
        #else
        return saved
        #endif
    }

    public func entities(matching string: String) async throws -> [StationEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return []
        }

        let matches = try await api.stations(matching: query)
        await cache.store(matches)

        var seen = Set<String>()
        return matches.compactMap { match in
            guard seen.insert(match.id).inserted else {
                return nil
            }
            return StationEntity(match)
        }
    }
}

/// A small persistent station directory used to resolve entity identifiers
/// without a request. It lives in the same App Group container as the saved
/// station list, so names resolved in the widgets are available to the host
/// app too. Reads go to defaults rather than an in-memory copy so another
/// process's writes are visible without a relaunch.
actor StationEntityCache {
    /// One instance per process so concurrent query instances serialize their
    /// read-merge-write of the persisted directory.
    static let shared = StationEntityCache()

    private static let storageKey = "StationEntityCache.stations"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppGroup.sharedDefaults()) {
        self.defaults = defaults
    }

    func store(_ matches: [StationMatch]) {
        let valid = matches.filter { !$0.id.isEmpty && !$0.name.isEmpty }
        guard !valid.isEmpty else {
            return
        }

        var names = storedNames()
        for match in valid {
            names[match.id] = match.name
        }
        defaults.set(names, forKey: Self.storageKey)
    }

    func entity(for id: String) -> StationEntity? {
        storedNames()[id].map { StationEntity(id: id, name: $0) }
    }

    func all() -> [StationEntity] {
        storedNames()
            .map { StationEntity(id: $0.key, name: $0.value) }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                if order == .orderedSame {
                    return $0.id < $1.id
                }
                return order == .orderedAscending
            }
    }

    private func storedNames() -> [String: String] {
        defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
    }
}
