import SharedKit
import SwiftUI

/// Preview of one station's board. It shares the widget's fetch, cache, and
/// stale-data recovery, and re-renders the countdown locally every second.
struct BoardView: View {
    let route: StationRoute

    @State private var data: DeparturesWidgetData?
    @State private var isLoading = true
    @State private var loadGeneration = 0

    private let service = DeparturesService(limit: 10)

    private var stationName: String {
        if let name = route.stationName {
            return name
        }
        if let name = data?.stationName, !StationEntity.isFallbackName(name) {
            return name
        }
        return "Station \(route.stationID)"
    }

    var body: some View {
        List {
            if let error = data?.error {
                Section {
                    ErrorBanner(error: error, fetchedAt: data?.fetchedAt)
                }
                .listRowBackground(Color.orange.opacity(0.12))
            }

            Section {
                if isLoading && data == nil {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                } else if rows.isEmpty {
                    Text(data?.error == nil ? "No departures" : "Departures unavailable")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        DepartureBoardRow(row: row)
                    }
                }
            } footer: {
                if let fetchedAt = data?.fetchedAt {
                    Text("Updated \(fetchedAt.formatted(date: .omitted, time: .shortened))")
                }
            }
        }
        .navigationTitle(stationName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await load()
        }
        .task {
            await refreshLoop()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        await load()
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    private var rows: [DepartureRow] {
        data?.rows ?? []
    }

    /// Refresh on appearance, then every 60 seconds like the TUI. The loop ends
    /// when the view disappears and SwiftUI cancels its task.
    private func refreshLoop() async {
        await load()
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                return
            }
            await load()
        }
    }

    private func load() async {
        // Pull-to-refresh, the toolbar button, and the 60 s loop can overlap.
        // Only the newest fetch may update the board.
        loadGeneration += 1
        let generation = loadGeneration

        let stationName = await resolvedStationName()
        let result = await service.load(
            stationID: route.stationID,
            stationName: stationName,
            now: .now
        )
        guard !Task.isCancelled, generation == loadGeneration else {
            return
        }
        data = result
        isLoading = false
    }

    /// A deep link only carries the ID. Resolve a readable name from the saved
    /// stations or the widget's shared cache before the fetch, so the service
    /// never replaces a known name with a fallback.
    private func resolvedStationName() async -> String {
        if let name = route.stationName {
            return name
        }
        if let name = data?.stationName, !StationEntity.isFallbackName(name) {
            return name
        }

        let entities = try? await StationEntityQuery().entities(for: [route.stationID])
        return entities?.first?.name ?? "Station \(route.stationID)"
    }
}

private struct DepartureBoardRow: View {
    let row: DepartureRow

    var body: some View {
        HStack(spacing: 12) {
            Text(row.line)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.tint)
                .frame(minWidth: 44, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.direction)
                    .lineLimit(2)
                Text(row.date, style: .time)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(DepartureLogic.roundedCountdown(until: row.date, now: context.date))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(row.date <= context.date ? Color.secondary : Color.green)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct ErrorBanner: View {
    let error: String
    let fetchedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
            if let fetchedAt {
                Text(
                    "Showing the last good board from \(fetchedAt.formatted(date: .omitted, time: .shortened))."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.orange)
    }
}

#Preview {
    NavigationStack {
        BoardView(
            route: StationRoute(stationID: "8500010", stationName: "Basel SBB")
        )
    }
}
