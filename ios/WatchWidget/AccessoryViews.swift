import SwiftUI
import WidgetKit

struct AccessoryViews: View {
    let entry: NextDepartWatchEntry

    var body: some View {
        VStack(spacing: 2) {
            Text("Next")
                .font(.caption2)
            Text(entry.date, style: .time)
                .font(.headline)
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}
