import SharedKit
import SwiftUI
import WidgetKit

/// Accessory-family widget surface shown on the watch face. Every family draws
/// from the same entry as the iOS widget, so last-good-data recovery, refresh
/// cadence, and the live countdown behave identically.
struct AccessoryDeparturesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeparturesEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                AccessoryCircularView(entry: entry)
            case .accessoryInline:
                AccessoryInlineView(entry: entry)
            case .accessoryCorner:
                AccessoryCornerView(entry: entry)
            default:
                AccessoryRectangularView(entry: entry)
            }
        }
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
        .containerBackground(for: .widget) {
            AccessoryWidgetBackground()
        }
    }
}

// MARK: - Circular

private struct AccessoryCircularView: View {
    /// The countdown gauge fills over half an hour, matching the longest
    /// timeline refresh interval.
    private static let gaugeWindowMinutes = 30.0

    let entry: DeparturesEntry

    var body: some View {
        if let next = entry.nextRow {
            Gauge(
                value: gaugeValue(for: next.date),
                in: 0...Self.gaugeWindowMinutes
            ) {
                Text(next.line)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            } currentValueLabel: {
                AccessoryCountdown(departure: next.date, reference: entry.date)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .overlay(alignment: .topTrailing) {
                if entry.error != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                }
            }
        } else {
            AccessoryEmptyView(entry: entry)
        }
    }

    private func gaugeValue(for departure: Date) -> Double {
        let minutes = departure.timeIntervalSince(entry.date) / 60
        return min(max(minutes, 0), Self.gaugeWindowMinutes)
    }
}

// MARK: - Rectangular

private struct AccessoryRectangularView: View {
    let entry: DeparturesEntry

    private var rows: [DepartureRow] {
        Array(entry.upcomingRows.prefix(entry.error == nil ? 3 : 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(entry.stationName ?? "Next Depart")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                if entry.error != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                }
                Spacer(minLength: 0)
            }

            if !entry.isConfigured {
                Text("Pick a station")
                    .font(.caption)
            } else if rows.isEmpty {
                Text(emptyMessage(for: entry))
                    .font(.caption)
                if let error = entry.error {
                    Text(error)
                        .font(.caption2)
                        .lineLimit(1)
                }
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    AccessoryRow(row: row, reference: entry.date)
                }
                if let error = entry.error {
                    Text(error)
                        .font(.caption2)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct AccessoryRow: View {
    let row: DepartureRow
    let reference: Date

    var body: some View {
        HStack(spacing: 4) {
            Text(row.line)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()

            Text(row.direction)
                .font(.caption)
                .lineLimit(1)

            Spacer(minLength: 2)

            AccessoryCountdown(departure: row.date, reference: reference)
                .font(.caption2.monospacedDigit().weight(.semibold))
                .lineLimit(1)
        }
    }
}

// MARK: - Inline

private struct AccessoryInlineView: View {
    let entry: DeparturesEntry

    var body: some View {
        if !entry.isConfigured {
            Text("Next Depart: pick a station")
        } else if let next = entry.nextRow {
            Text("\(warningPrefix)\(next.line) ")
                + directionText(for: next)
                + countdownText(for: next)
        } else {
            Text(
                "Next Depart: \(warningPrefix)"
                    + "\(emptyMessage(for: entry).lowercased())"
            )
        }
    }

    private var warningPrefix: String {
        entry.error == nil ? "" : "⚠ "
    }

    private func directionText(for row: DepartureRow) -> Text {
        Text("\(row.direction) ")
    }

    private func countdownText(for row: DepartureRow) -> Text {
        if row.date <= entry.date {
            return Text("now")
        }
        return Text(
            timerInterval: entry.date...row.date,
            countsDown: true,
            showsHours: false
        )
    }
}

// MARK: - Corner

private struct AccessoryCornerView: View {
    let entry: DeparturesEntry

    private var warningPrefix: String {
        entry.error == nil ? "" : "⚠ "
    }

    var body: some View {
        if let next = entry.nextRow {
            AccessoryCountdown(departure: next.date, reference: entry.date)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .widgetLabel {
                    Text("\(warningPrefix)\(next.line) \(next.direction)")
                        .lineLimit(1)
                }
        } else {
            Text("\(warningPrefix)\(emptyMessage(for: entry))")
                .font(.caption2)
                .lineLimit(1)
                .widgetLabel {
                    Text("Next Depart")
                }
        }
    }
}

// MARK: - Shared pieces

private struct AccessoryCountdown: View {
    let departure: Date
    let reference: Date

    var body: some View {
        if departure <= reference {
            Text("now")
        } else {
            Text(
                timerInterval: reference...departure,
                countsDown: true,
                showsHours: false
            )
        }
    }
}

private struct AccessoryEmptyView: View {
    let entry: DeparturesEntry

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: emptySymbol)
                .font(.caption)
            Text(emptyMessage(for: entry))
                .font(.system(size: 9, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
        }
    }

    private var emptySymbol: String {
        if entry.error != nil {
            return "exclamationmark.triangle.fill"
        }
        return entry.isConfigured ? "tram.fill" : "plus.circle.fill"
    }
}

private func emptyMessage(for entry: DeparturesEntry) -> String {
    if !entry.isConfigured {
        return "Pick a station"
    }
    if entry.error != nil {
        return "Unavailable"
    }
    return "No departures"
}
