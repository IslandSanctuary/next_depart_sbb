import SharedKit
import SwiftUI

struct StationListView: View {
    @Environment(AppModel.self) private var model
    @State private var isAddingStation = false
    @State private var isShowingAbout = false

    var body: some View {
        @Bindable var model = model

        NavigationStack(path: $model.path) {
            content
                .navigationTitle("Next Depart")
                .navigationDestination(for: StationRoute.self) { route in
                    BoardView(route: route)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isShowingAbout = true
                        } label: {
                            Label("About", systemImage: "info.circle")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isAddingStation = true
                        } label: {
                            Label("Add Station", systemImage: "plus")
                        }
                    }
                }
                .sheet(isPresented: $isAddingStation) {
                    AddStationView()
                }
                .sheet(isPresented: $isShowingAbout) {
                    AboutView()
                }
                .task {
                    await model.reload()
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.stations.isEmpty {
            ProgressView("Loading Stations")
        } else if model.stations.isEmpty {
            ContentUnavailableView {
                Label("No Stations", systemImage: "tram.fill")
            } description: {
                Text(
                    "Add a station to see its next departures. Saved stations are suggested when you configure a widget."
                )
            } actions: {
                Button("Add Station") {
                    isAddingStation = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            List {
                Section {
                    ForEach(model.stations) { station in
                        NavigationLink(
                            value: StationRoute(
                                stationID: station.id,
                                stationName: station.name
                            )
                        ) {
                            StationRow(station: station)
                        }
                    }
                    .onDelete { offsets in
                        Task {
                            await model.delete(at: offsets)
                        }
                    }
                } footer: {
                    Text(
                        "These stations are suggested when you configure a widget. Each widget still needs its own station."
                    )
                }
            }
            .refreshable {
                await model.reload()
            }
        }
    }
}

private struct StationRow: View {
    let station: SavedStation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(station.name)
            Text("Station \(station.id)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    StationListView()
        .environment(AppModel())
}
