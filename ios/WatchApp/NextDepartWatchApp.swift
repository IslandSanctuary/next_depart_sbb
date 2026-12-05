import SwiftUI

@main
struct NextDepartWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchWelcomeView()
        }
    }
}

/// The watch app is a minimal host for the widget extension; station
/// management lives in the iOS app. The welcome screen points at the watch
/// face, where the accessory widgets actually live.
private struct WatchWelcomeView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tram.fill")
                .font(.largeTitle)
            Text("Next Depart")
                .font(.headline)
            Text("Add a Next Depart widget to your watch face to see the next departures.")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
