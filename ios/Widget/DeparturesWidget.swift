import SwiftUI
import WidgetKit

struct DeparturesEntry: TimelineEntry {
    let date: Date
}

struct DeparturesProvider: TimelineProvider {
    func placeholder(in context: Context) -> DeparturesEntry {
        DeparturesEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (DeparturesEntry) -> Void) {
        completion(DeparturesEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeparturesEntry>) -> Void) {
        completion(Timeline(entries: [DeparturesEntry(date: .now)], policy: .atEnd))
    }
}

struct DeparturesWidget: Widget {
    private let kind = "DeparturesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DeparturesProvider()) { entry in
            DeparturesWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Departures")
        .description("See the next departures from a selected station.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
