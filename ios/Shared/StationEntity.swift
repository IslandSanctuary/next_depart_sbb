import AppIntents
import Foundation

/// A station that can be picked in a widget configuration or other App Intent.
public struct StationEntity: AppEntity, Hashable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Station")
    public static let defaultQuery = StationEntityQuery()
    static let unknownNamePrefix = "Unknown station ("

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

    public init() {
        self.init(api: SBBAPI(), cache: .shared)
    }

    init(api: SBBAPI, cache: StationEntityCache = .shared) {
        self.api = api
        self.cache = cache
    }

    public func entities(for identifiers: [String]) async throws -> [StationEntity] {
        var seen = Set<String>()
        var entities: [StationEntity] = []

        for id in identifiers {
            let identifier = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, seen.insert(identifier).inserted else {
                continue
            }

            if let cached = await cache.entity(for: identifier) {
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

    /// Returns every station resolved during this app's searches, sorted by
    /// name. The host app's saved-station list will become the primary source
    /// once App Group storage lands.
    public func suggestedEntities() async throws -> [StationEntity] {
        await cache.all()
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
/// without a request. It uses standard defaults for now; the host app will
/// replace this with the shared App Group container in milestone 6.
actor StationEntityCache {
    /// One cache per process so concurrent query instances merge into the same
    /// dictionary instead of overwriting each other's last write.
    static let shared = StationEntityCache()

    private static let storageKey = "StationEntityCache.stations"

    private let defaults: UserDefaults
    private var namesByID: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        namesByID = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
    }

    func store(_ matches: [StationMatch]) {
        let valid = matches.filter { !$0.id.isEmpty && !$0.name.isEmpty }
        guard !valid.isEmpty else {
            return
        }

        for match in valid {
            namesByID[match.id] = match.name
        }
        defaults.set(namesByID, forKey: Self.storageKey)
    }

    func entity(for id: String) -> StationEntity? {
        namesByID[id].map { StationEntity(id: id, name: $0) }
    }

    func all() -> [StationEntity] {
        namesByID
            .map { StationEntity(id: $0.key, name: $0.value) }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                if order == .orderedSame {
                    return $0.id < $1.id
                }
                return order == .orderedAscending
            }
    }
}
