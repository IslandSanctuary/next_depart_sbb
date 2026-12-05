import AppIntents
import SharedKit
import SwiftUI
import WidgetKit

@main
struct DeparturesWidgetBundle: WidgetBundle {
    var body: some Widget {
        DeparturesWidget()
    }
}

/// Re-exports SharedKit's App Intents into this extension's metadata, so iOS
/// knows the widget is configurable and offers "Edit Widget".
extension DeparturesWidgetBundle: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [SharedKitAppIntentsPackage.self]
    }
}
