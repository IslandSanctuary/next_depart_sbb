import SwiftUI
import WidgetKit

struct DeparturesWidgetView: View {
    let entry: DeparturesEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Next Depart")
                .font(.headline)
            Text(entry.date, style: .time)
                .font(.title2.monospacedDigit())
            Text("Configure a station to see departures.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}
