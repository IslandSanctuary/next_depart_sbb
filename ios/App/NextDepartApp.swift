import SwiftUI

@main
struct NextDepartApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            StationListView()
                .environment(model)
                .onOpenURL { url in
                    Task {
                        await model.handle(url)
                    }
                }
        }
    }
}
