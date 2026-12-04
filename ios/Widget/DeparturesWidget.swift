import AppIntents
import SharedKit
import SwiftUI
import WidgetKit

/// Configuration picked in the widget gallery. The station parameter uses the
/// shared App Intent entity, so typing searches the live locations endpoint.
struct DeparturesWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Departures"
    static var description = IntentDescription(
        "Show the next departures from a selected station."
    )

    @Parameter(title: "Station")
    var station: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Departures from \(\.$station)")
    }
}

struct DeparturesEntry: TimelineEntry {
    let date: Date
    let stationID: String?
    let stationName: String?
    let rows: [DepartureRow]
    let fetchedAt: Date?
    let error: String?
    let isPlaceholder: Bool

    var isConfigured: Bool {
        stationID != nil
    }

    var deepLinkURL: URL? {
        stationID.flatMap(DeepLink.stationURL(id:))
    }

    /// The next departure still ahead of the entry, falling back to the first
    /// row so a delayed reload shows `now` instead of an empty board.
    var nextRow: DepartureRow? {
        rows.first(where: { $0.date >= date }) ?? rows.first
    }

    func replacingDate(_ date: Date) -> DeparturesEntry {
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
    static func unconfigured(date: Date = .now) -> DeparturesEntry {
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

    static func sample(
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

struct DeparturesProvider: AppIntentTimelineProvider {
    private let service: DeparturesService

    init(service: DeparturesService = DeparturesService()) {
        self.service = service
    }

    func placeholder(in context: Context) -> DeparturesEntry {
        .sample()
    }

    func snapshot(
        for configuration: DeparturesWidgetIntent,
        in context: Context
    ) async -> DeparturesEntry {
        if context.isPreview {
            let station = configuration.station
            return .sample(
                stationID: station?.id ?? "8500010",
                stationName: station?.name ?? "Basel SBB"
            )
        }
        return await entry(for: configuration)
    }

    func timeline(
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

struct DeparturesWidget: Widget {
    private let kind = "DeparturesWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: DeparturesWidgetIntent.self,
            provider: DeparturesProvider()
        ) { entry in
            DeparturesWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Departures")
        .description("See the next departures from a selected station.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
