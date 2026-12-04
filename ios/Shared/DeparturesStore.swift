import Foundation

/// The part of a departure the widget needs to draw a row. It is persisted so
/// a failed refresh can keep showing the last good board.
public struct DepartureRow: Codable, Equatable, Sendable {
    public let line: String
    public let direction: String
    public let date: Date

    public init(line: String, direction: String, date: Date) {
        self.line = line
        self.direction = direction
        self.date = date
    }

    init(_ departure: TimedDeparture) {
        self.init(
            line: DepartureLogic.lineLabel(for: departure.departure),
            direction: departure.departure.to,
            date: departure.date
        )
    }
}

/// The last successful board for one station.
public struct DeparturesSnapshot: Codable, Equatable, Sendable {
    public let stationID: String
    public let stationName: String
    public let rows: [DepartureRow]
    public let fetchedAt: Date

    public init(
        stationID: String,
        stationName: String,
        rows: [DepartureRow],
        fetchedAt: Date
    ) {
        self.stationID = stationID
        self.stationName = stationName
        self.rows = rows
        self.fetchedAt = fetchedAt
    }
}

/// Per-station last-good-data cache, the widget equivalent of the TUI's
/// in-memory station state. Standard defaults are used until the host app's
/// shared App Group container lands in milestone 6.
public actor DeparturesStore {
    static let storageKey = "DeparturesStore.snapshots"

    private let defaults: UserDefaults
    private var snapshots: [String: DeparturesSnapshot]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        snapshots = Self.load(from: defaults)
    }

    public func snapshot(for stationID: String) -> DeparturesSnapshot? {
        if let snapshot = snapshots[stationID] {
            return snapshot
        }

        // Another provider/store in the same extension process may have saved
        // this station after this actor was created.
        let persisted = Self.load(from: defaults)
        for (id, snapshot) in persisted where snapshots[id] == nil {
            snapshots[id] = snapshot
        }
        return snapshots[stationID]
    }

    public func save(_ snapshot: DeparturesSnapshot) {
        snapshots[snapshot.stationID] = snapshot
        persist()
    }

    public func removeSnapshot(for stationID: String) {
        guard snapshots.removeValue(forKey: stationID) != nil else {
            return
        }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(snapshots) else {
            return
        }
        defaults.set(data, forKey: Self.storageKey)
    }

    private static func load(from defaults: UserDefaults) -> [String: DeparturesSnapshot] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(
                [String: DeparturesSnapshot].self,
                from: data
              ) else {
            return [:]
        }
        return decoded
    }
}

/// The state the timeline provider hands to the widget views.
public struct DeparturesWidgetData: Equatable, Sendable {
    public let stationName: String
    public let rows: [DepartureRow]
    public let fetchedAt: Date?
    public let error: String?

    public init(
        stationName: String,
        rows: [DepartureRow],
        fetchedAt: Date?,
        error: String?
    ) {
        self.stationName = stationName
        self.rows = rows
        self.fetchedAt = fetchedAt
        self.error = error
    }
}

/// Fetches one station's board and falls back to the last good rows when the
/// network fails, mirroring the TUI's recovery contract.
public struct DeparturesService: Sendable {
    public static let defaultLimit = 10

    private let api: SBBAPI
    private let store: DeparturesStore
    private let limit: Int

    public init(
        api: SBBAPI = SBBAPI(),
        store: DeparturesStore = DeparturesStore(),
        limit: Int = DeparturesService.defaultLimit
    ) {
        self.api = api
        self.store = store
        self.limit = limit
    }

    public func load(
        stationID: String,
        stationName: String,
        now: Date = .now
    ) async -> DeparturesWidgetData {
        do {
            let departures = try await api.departures(stationID: stationID, limit: limit)
            let rows = DepartureLogic.timedDepartures(departures)
                .prefix(limit)
                .map(DepartureRow.init)
            let snapshot = DeparturesSnapshot(
                stationID: stationID,
                stationName: stationName,
                rows: rows,
                fetchedAt: now
            )
            await store.save(snapshot)

            return DeparturesWidgetData(
                stationName: stationName,
                rows: rows,
                fetchedAt: now,
                error: nil
            )
        } catch is CancellationError {
            // WidgetKit cancelled this reload; there is no failure to surface.
            let cached = await store.snapshot(for: stationID)
            return DeparturesWidgetData(
                stationName: cached?.stationName ?? stationName,
                rows: cached?.rows ?? [],
                fetchedAt: cached?.fetchedAt,
                error: nil
            )
        } catch {
            let cached = await store.snapshot(for: stationID)
            return DeparturesWidgetData(
                stationName: cached?.stationName ?? stationName,
                rows: cached?.rows ?? [],
                fetchedAt: cached?.fetchedAt,
                error: error.localizedDescription
            )
        }
    }
}

/// Re-arms the widget when the last listed departure has passed, but never
/// more than 30 minutes out so delays and cancelled services are picked up.
public enum DeparturesRefreshSchedule {
    public static let maximumInterval: TimeInterval = 30 * 60
    public static let departureGrace: TimeInterval = 60
    static let boundaryOffset: TimeInterval = 1

    public static func nextRefreshDate(
        now: Date,
        rows: [DepartureRow]
    ) -> Date {
        let cap = now.addingTimeInterval(maximumInterval)
        guard let last = rows.map(\.date).filter({ $0 > now }).max() else {
            return cap
        }
        return min(last.addingTimeInterval(departureGrace), cap)
    }

    /// Entry dates for one fetched timeline. The first entry is the fetch
    /// itself; one extra entry per future departure advances the small family's
    /// "next" row without another network request.
    public static func entryDates(
        now: Date,
        rows: [DepartureRow]
    ) -> [Date] {
        var dates = [now]
        var seen: Set<Date> = [now]

        let boundaries = rows.map(\.date)
            .filter { $0 > now }
            .map { $0.addingTimeInterval(boundaryOffset) }
            .sorted()

        for boundary in boundaries where seen.insert(boundary).inserted {
            dates.append(boundary)
        }
        return dates
    }
}
