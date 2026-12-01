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
        StaticConfiguration(kind: kind, provider: NextDepartWatchProvider()) { entry in
            AccessoryViews(entry: entry)
        }
        .configurationDisplayName("Next Departures")
        .description("See the next departures from a selected station.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct NextDepartWatchEntry: TimelineEntry {
    let date: Date
}

struct NextDepartWatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextDepartWatchEntry {
        NextDepartWatchEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (NextDepartWatchEntry) -> Void) {
        completion(NextDepartWatchEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextDepartWatchEntry>) -> Void) {
        completion(Timeline(entries: [NextDepartWatchEntry(date: .now)], policy: .atEnd))
    }
}
