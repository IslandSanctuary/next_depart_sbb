import SharedKit
import SwiftUI
import WidgetKit

@main
struct NextDepartWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDepartWatchWidget()
    }
}

struct NextDepartWatchWidget: Widget {
    private let kind = "NextDepartWatchWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: DeparturesWidgetIntent.self,
            provider: DeparturesProvider()
        ) { entry in
            AccessoryDeparturesView(entry: entry)
        }
        .configurationDisplayName("Next Departures")
        .description("See the next departures from a selected station.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .accessoryCorner,
        ])
    }
}
