import SwiftUI

@main
struct LoopwayApp: App {
    // Made with the first screen, and not before.
    @State private var model = AppModel()

    init() {
        #if !targetEnvironment(simulator)
            // iOS hands over the tap that started the app right after the start, and only to who is there by then.
            _ = Postman.shared
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Themed(look: model.look) { RootScreen() }
                .environment(model)
                .environment(\.locale, Words.locale)
        }
    }
}
