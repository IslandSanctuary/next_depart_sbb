import AppIntents
import Foundation
import WidgetKit

/// Configuration picked in the widget gallery on iOS and watchOS. The station
/// parameter uses the shared App Intent entity, so typing searches the live
/// locations endpoint.
public struct DeparturesWidgetIntent: WidgetConfigurationIntent {
    public static var title: LocalizedStringResource = "Departures"
    public static var description = IntentDescription(
        "Show the next departures from a selected station."
    )

    @Parameter(title: "Station")
    public var station: StationEntity?

    public init() {}
}

/// One timeline entry: the board as it was fetched, re-dated for each
/// departure boundary so the "next" row advances without another request.
public struct DeparturesEntry: TimelineEntry {
    public let date: Date
    public let stationID: String?
    public let stationName: String?
    public let rows: [DepartureRow]
    public let fetchedAt: Date?
    public let error: String?
    public let isPlaceholder: Bool

    public init(
        date: Date,
        stationID: String?,
        stationName: String?,
        rows: [DepartureRow],
        fetchedAt: Date?,
        error: String?,
        isPlaceholder: Bool
    ) {
        self.date = date
        self.stationID = stationID
        self.stationName = stationName
        self.rows = rows
        self.fetchedAt = fetchedAt
        self.error = error
        self.isPlaceholder = isPlaceholder
    }

    public var isConfigured: Bool {
        stationID != nil
    }

    public var deepLinkURL: URL? {
        stationID.flatMap(DeepLink.stationURL(id:))
    }

    /// Rows still ahead of the entry. Once every fetched departure has passed
    /// it falls back to the full list so a delayed reload shows `now` instead
    /// of an empty board.
    public var upcomingRows: [DepartureRow] {
        let upcoming = rows.filter { $0.date >= date }
        return upcoming.isEmpty ? rows : upcoming
    }

    /// The next departure still ahead of the entry, falling back to the first
    /// row so a delayed reload shows `now` instead of an empty board.
    public var nextRow: DepartureRow? {
        upcomingRows.first
    }

    public func replacingDate(_ date: Date) -> DeparturesEntry {
        DeparturesEntry(
            date: date,
            stationID: stationID,
            stationName: stationName,
            rows: rows,
            fetchedAt: fetchedAt,
            error: error,
            isPlaceholder: isPlaceholder
        )
    }
}

extension DeparturesEntry {
    public static func unconfigured(date: Date = .now) -> DeparturesEntry {
        DeparturesEntry(
            date: date,
            stationID: nil,
            stationName: nil,
            rows: [],
            fetchedAt: nil,
            error: nil,
            isPlaceholder: false
        )
    }

    public static func sample(
        stationID: String = "8500010",
        stationName: String = "Basel SBB",
        date: Date = .now,
        isPlaceholder: Bool = true
    ) -> DeparturesEntry {
        let services: [(line: String, direction: String, offset: TimeInterval)] = [
            ("S3", "Olten", 4 * 60),
            ("10", "Dornach, Bahnhof", 7 * 60),
            ("50", "Allschwil, Dorf", 9 * 60),
            ("IC 3", "Zürich HB", 12 * 60),
            ("S1", "Laufenburg", 15 * 60),
            ("10", "Rodersdorf, Station", 18 * 60),
            ("S3", "Pratteln", 21 * 60),
            ("50", "Basel, Bahnhof SBB", 24 * 60),
        ]

        return DeparturesEntry(
            date: date,
            stationID: stationID,
            stationName: stationName,
            rows: services.map {
                DepartureRow(
                    line: $0.line,
                    direction: $0.direction,
                    date: date.addingTimeInterval($0.offset)
                )
            },
            fetchedAt: date,
            error: nil,
            isPlaceholder: isPlaceholder
        )
    }
}

/// Shared timeline provider for both widget extensions. One fetch per reload,
/// then one entry per future departure from that same fetch; a failed fetch
/// keeps the last good rows plus an error, mirroring the TUI.
public struct DeparturesProvider: AppIntentTimelineProvider {
    private let service: DeparturesService

    public init(service: DeparturesService = DeparturesService()) {
        self.service = service
    }

    public func placeholder(in context: Context) -> DeparturesEntry {
        .sample()
    }

    public func recommendations() -> [AppIntentRecommendation<DeparturesWidgetIntent>] {
        []
    }

    public func snapshot(
        for configuration: DeparturesWidgetIntent,
        in context: Context
    ) async -> DeparturesEntry {
        if context.isPreview {
            let station = configuration.station
            return .sample(
                stationID: station?.id ?? "8500010",
                stationName: station?.name ?? "Basel SBB",
                isPlaceholder: false
            )
        }
        return await entry(for: configuration)
    }

    public func timeline(
        for configuration: DeparturesWidgetIntent,
        in context: Context
    ) async -> Timeline<DeparturesEntry> {
        let entry = await entry(for: configuration)
        let refresh = DeparturesRefreshSchedule.nextRefreshDate(
            now: entry.date,
            rows: entry.rows
        )
        let entries = DeparturesRefreshSchedule.entryDates(
            now: entry.date,
            rows: entry.rows
        ).map(entry.replacingDate)
        return Timeline(entries: entries, policy: .after(refresh))
    }

    private func entry(for configuration: DeparturesWidgetIntent) async -> DeparturesEntry {
        guard let station = configuration.station, !station.id.isEmpty else {
            return .unconfigured()
        }

        let fetchStarted = Date.now
        let data = await service.load(
            stationID: station.id,
            stationName: station.name,
            now: fetchStarted
        )
        let entryDate = Date.now
        return DeparturesEntry(
            date: entryDate,
            stationID: station.id,
            stationName: data.stationName,
            rows: data.rows,
            fetchedAt: data.fetchedAt,
            error: data.error,
            isPlaceholder: false
        )
    }
}
