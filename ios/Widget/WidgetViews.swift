import SharedKit
import SwiftUI
import WidgetKit

struct DeparturesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeparturesEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallDeparturesView(entry: entry)
            case .systemMedium:
                DeparturesListView(entry: entry, rowLimit: 4)
            default:
                DeparturesListView(entry: entry, rowLimit: 8)
            }
        }
        .foregroundStyle(.white)
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
        .widgetURL(entry.deepLinkURL)
        .containerBackground(for: .widget) {
            WidgetBackground()
        }
    }
}

private struct SmallDeparturesView: View {
    let entry: DeparturesEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            StationHeader(entry: entry, compact: true)

            if !entry.isConfigured {
                Spacer(minLength: 0)
                Text("Choose a station")
                    .font(.subheadline.weight(.semibold))
                Text("Edit this widget to pick a station.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                Spacer(minLength: 0)
            } else if let next = entry.nextRow {
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(next.line)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(WidgetColors.accent)
                    Text(next.direction)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                CountdownText(departure: next.date, reference: entry.date)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(next.date, style: .time)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Spacer(minLength: 0)
                Text(entry.error == nil ? "No departures" : "Unavailable")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }

            if let error = entry.error {
                ErrorLine(
                    error: error,
                    fetchedAt: entry.fetchedAt,
                    lineLimit: 1,
                    showsTimestamp: false
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct DeparturesListView: View {
    let entry: DeparturesEntry
    let rowLimit: Int

    private var rows: [DepartureRow] {
        Array(entry.upcomingRows.prefix(rowLimit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            StationHeader(entry: entry, compact: false)

            if !entry.isConfigured {
                Spacer(minLength: 0)
                Text("Choose a station")
                    .font(.subheadline.weight(.semibold))
                Text("Edit this widget to pick a station.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else if rows.isEmpty {
                Spacer(minLength: 0)
                Text(entry.error == nil ? "No departures" : "Unavailable")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        DepartureRowView(row: row, reference: entry.date)
                        if index < rows.count - 1 {
                            Divider()
                                .overlay(.white.opacity(0.12))
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            if let error = entry.error {
                ErrorLine(
                    error: error,
                    fetchedAt: entry.fetchedAt,
                    lineLimit: 2,
                    showsTimestamp: true
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct StationHeader: View {
    let entry: DeparturesEntry
    let compact: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(entry.stationName ?? "No station")
                .font(compact ? .caption.weight(.semibold) : .headline)
                .lineLimit(1)
            if entry.error != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct DepartureRowView: View {
    let row: DepartureRow
    let reference: Date

    var body: some View {
        HStack(spacing: 8) {
            Text(row.line)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(WidgetColors.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 34, alignment: .leading)

            Text(row.direction)
                .font(.subheadline)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(row.date, style: .time)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.65))

            CountdownText(departure: row.date, reference: reference)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(WidgetColors.countdown)
                .frame(width: 30, alignment: .trailing)
        }
        .frame(minHeight: 18)
    }
}

private struct CountdownText: View {
    let departure: Date
    let reference: Date

    var body: some View {
        // WidgetKit renders a new snapshot at each timeline entry; the provider
        // adds one at every minute flip so this stays accurate without seconds.
        Text(DepartureLogic.roundedCountdown(until: departure, now: reference))
    }
}

private struct ErrorLine: View {
    let error: String
    let fetchedAt: Date?
    let lineLimit: Int
    let showsTimestamp: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(error)
                .lineLimit(lineLimit)
            if showsTimestamp, let fetchedAt {
                Text(
                    "Last updated \(fetchedAt.formatted(date: .omitted, time: .shortened))"
                )
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .font(.caption2)
        .foregroundStyle(.yellow.opacity(0.95))
    }
}

private enum WidgetColors {
    static let accent = Color(red: 0.95, green: 0.28, blue: 0.25)
    static let countdown = Color(red: 0.55, green: 0.92, blue: 0.58)
}

private struct WidgetBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.10, green: 0.13, blue: 0.18),
                Color(red: 0.04, green: 0.05, blue: 0.08),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
