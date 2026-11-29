// The app's entry point: one library for the app's lifetime and one navigation stack, home
// then a study session.

import SwiftUI

@main
struct CardarangApp: App {
    @State private var library = Library()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView(library: library)
            }
            .task { await library.start() }
        }
        .onChange(of: scenePhase) { old, phase in
            if phase == .background {
                library.enterBackground()
            } else if old == .background {
                library.enterForeground()
            }
        }
    }
}
