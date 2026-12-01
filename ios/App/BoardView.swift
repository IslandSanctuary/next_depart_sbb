import SwiftUI

struct BoardView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "No stations yet",
                systemImage: "tram.fill",
                description: Text("Station search and the departure board will appear here.")
            )
            .navigationTitle("Next Depart")
        }
    }
}

#Preview {
    BoardView()
}
