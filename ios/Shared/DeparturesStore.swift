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
/// in-memory station state. Snapshots live in the App Group container so the
/// app's preview board and the widget extensions share them. Each station has
/// its own key so separate widget provider instances cannot overwrite each
/// other, and every read goes through defaults so deletes in another process
/// are honored immediately.
public actor DeparturesStore {
    static let storagePrefix = "DeparturesStore.snapshot."

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = AppGroup.sharedDefaults()) {
        self.defaults = defaults
    }

    public func snapshot(for stationID: String) -> DeparturesSnapshot? {
        guard let data = defaults.data(forKey: Self.key(for: stationID)),
              let snapshot = try? JSONDecoder().decode(
                DeparturesSnapshot.self,
                from: data
              ) else {
            return nil
        }
        return snapshot
    }

    public func save(_ snapshot: DeparturesSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else {
            return
        }
        defaults.set(data, forKey: Self.key(for: snapshot.stationID))
    }

    public func removeSnapshot(for stationID: String) {
        defaults.removeObject(forKey: Self.key(for: stationID))
    }

    private static func key(for stationID: String) -> String {
        storagePrefix + stationID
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

            // The entity query labels stations it cannot resolve without a
            // request. Keep the last known real name instead of overwriting it.
            let cached = await store.snapshot(for: stationID)
            let resolvedName: String
            if StationEntity.isFallbackName(stationName),
               let cachedName = cached?.stationName {
                resolvedName = cachedName
            } else {
                resolvedName = stationName
            }

            let snapshot = DeparturesSnapshot(
                stationID: stationID,
                stationName: resolvedName,
                rows: rows,
                fetchedAt: now
            )

            // Overlapping fetches are possible on the host app's board (pull to
            // refresh, toolbar, and the 60 s loop). A slower, older request
            // must not overwrite a snapshot that a newer request already saved.
            let latest = await store.snapshot(for: stationID)
            if let latest, latest.fetchedAt > now {
                return DeparturesWidgetData(
                    stationName: latest.stationName,
                    rows: latest.rows,
                    fetchedAt: latest.fetchedAt,
                    error: nil
                )
            }
            await store.save(snapshot)

            return DeparturesWidgetData(
                stationName: resolvedName,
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
    /// `roundedCountdown` flips just after a half-minute mark: 2:30 reads
    /// `3'` and 2:29 reads `2'`. Entries at 0:29, 1:29, 2:29… before departure
    /// therefore catch each flip exactly, without adding seconds to the view.
    static let roundingFlipOffset: TimeInterval = 29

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
    /// itself. One extra entry per future departure advances the small family's
    /// "next" row, and entries at each rounded-minute flip keep the minute-only
    /// countdown accurate without another network request.
    public static func entryDates(
        now: Date,
        rows: [DepartureRow]
    ) -> [Date] {
        let horizon = nextRefreshDate(now: now, rows: rows)
        var dates = [now]
        var seen: Set<Date> = [now]

        var boundaries: [Date] = []
        for row in rows where row.date > now {
            // Rows beyond the horizon appear only after a reload, so they need
            // neither a departure-boundary entry nor minute flips here.
            guard row.date <= horizon.addingTimeInterval(roundingFlipOffset) else {
                continue
            }
            boundaries.append(row.date.addingTimeInterval(boundaryOffset))

            var offset = roundingFlipOffset
            while true {
                let boundary = row.date.addingTimeInterval(-offset)
                guard boundary > now else {
                    break
                }
                boundaries.append(boundary)
                offset += 60
            }
        }

        for boundary in boundaries.sorted() where seen.insert(boundary).inserted {
            dates.append(boundary)
        }
        return dates
    }
}
