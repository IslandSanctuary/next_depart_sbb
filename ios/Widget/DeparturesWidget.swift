import SharedKit
import SwiftUI
import WidgetKit

/// iOS home-screen widget. The intent, timeline entry, and provider live in
/// SharedKit so the watchOS accessory widget uses the same fetch and recovery
/// behavior.
struct DeparturesWidget: Widget {
    private let kind = "DeparturesWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: DeparturesWidgetIntent.self,
            provider: DeparturesProvider()
        ) { entry in
            DeparturesWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Departures")
        .description("See the next departures from a selected station.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
