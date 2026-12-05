import Observation
import SharedKit
import SwiftUI

/// A station to show on the board. The name stays optional because a widget
/// deep link carries only the station ID.
struct StationRoute: Hashable {
    let stationID: String
    var stationName: String?
}

/// App-wide state: the saved station list and the navigation path. Persistence
/// lives in SharedKit so the widgets read the same App Group container.
@MainActor
@Observable
final class AppModel {
    private(set) var stations: [SavedStation] = []
    private(set) var isLoading = true
    var path: [StationRoute] = []

    private let stationStore: SavedStationsStore
    private let departuresStore: DeparturesStore

    init(
        stationStore: SavedStationsStore = SavedStationsStore(),
        departuresStore: DeparturesStore = DeparturesStore()
    ) {
        self.stationStore = stationStore
        self.departuresStore = departuresStore
    }

    func reload() async {
        isLoading = stations.isEmpty
        stations = await stationStore.all()
        isLoading = false
    }

    func add(_ match: StationMatch) async {
        let station = SavedStation(id: match.id, name: match.name)
        stations = await stationStore.add(station)
    }

    func isSaved(_ stationID: String) -> Bool {
        stations.contains { $0.id == stationID }
    }

    func delete(at offsets: IndexSet) async {
        let removed = offsets.compactMap { index in
            stations.indices.contains(index) ? stations[index] : nil
        }

        for station in removed {
            stations = await stationStore.remove(id: station.id)
            await departuresStore.removeSnapshot(for: station.id)
        }
    }

    /// Handles a `nextdepart://station/<id>` link from a widget.
    func handle(_ url: URL) async {
        guard let stationID = DeepLink.stationID(from: url) else {
            return
        }
        if stations.isEmpty {
            await reload()
        }
        open(
            stationID: stationID,
            stationName: stations.first { $0.id == stationID }?.name
        )
    }

    func open(stationID: String, stationName: String?) {
        // Tapping a widget for a station already in the stack returns to its
        // board instead of stacking a second copy.
        if let existing = path.firstIndex(where: { $0.stationID == stationID }) {
            path.removeSubrange(path.index(after: existing)...)
            if let stationName {
                path[existing].stationName = stationName
            }
            return
        }
        path.append(StationRoute(stationID: stationID, stationName: stationName))
    }
}
