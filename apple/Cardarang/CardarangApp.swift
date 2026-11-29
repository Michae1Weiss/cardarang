// The app's entry point and its one navigation stack: home, then a study session.

import SwiftUI

@main
struct CardarangApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView()
            }
        }
    }
}
