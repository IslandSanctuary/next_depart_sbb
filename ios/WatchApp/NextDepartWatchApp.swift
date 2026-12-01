import SwiftUI

@main
struct NextDepartWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchBoardView()
        }
    }
}

private struct WatchBoardView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tram.fill")
                .font(.largeTitle)
            Text("Next Depart")
                .font(.headline)
        }
    }
}
