import SharedKit
import SwiftUI

struct BoardView: View {
    @State private var stationID: String?

    var body: some View {
        NavigationStack {
            Group {
                if let stationID {
                    ContentUnavailableView(
                        "Station \(stationID)",
                        systemImage: "tram.fill",
                        description: Text(
                            "The departure board for this station will appear here."
                        )
                    )
                } else {
                    ContentUnavailableView(
                        "No stations yet",
                        systemImage: "tram.fill",
                        description: Text(
                            "Station search and the departure board will appear here."
                        )
                    )
                }
            }
            .navigationTitle(stationID == nil ? "Next Depart" : "Departures")
        }
        .onOpenURL { url in
            guard let id = DeepLink.stationID(from: url) else {
                return
            }
            stationID = id
        }
    }
}

#Preview {
    BoardView()
}
