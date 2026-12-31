import SwiftUI

@main
struct LoopwayApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Themed(look: model.look) { RootScreen() }
                .environment(model)
                .environment(\.locale, Words.locale)
        }
    }
}
