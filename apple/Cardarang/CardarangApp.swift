// The app's entry point: one library for the app's lifetime and a tab bar as in Photos: Decks,
// Progress and Search, each with its own navigation stack of deck pages and study sessions.

import SwiftUI

enum Route: Hashable {
    case deck(String)
    /// `nil` studies every deck.
    case study(String?)
    case trash
    case measure(Measure)
}

enum AppTab: Hashable {
    case decks, progress, search
}

/// What a route shows, the same in every tab's stack.
struct RouteDestination: View {
    let route: Route
    let library: Library
    @Binding var path: [Route]

    var body: some View {
        switch route {
        case let .deck(id):
            DeckPage(library: library, deckID: id, path: $path)
        case let .study(scope):
            StudyView(library: library, scope: scope)
        case .trash:
            TrashPage(library: library)
        case let .measure(measure):
            MeasurePage(measure: measure, library: library)
        }
    }
}

@main
struct CardarangApp: App {
    @State private var library = Library()
    @State private var tab: AppTab = Debug.openTrash || Debug.openProgressTab ? .progress : .decks
    @State private var path: [Route] = Debug.openStudy ? [.study(nil)] : []
    @State private var progressPath: [Route] = Debug.openTrash ? [.trash] : Debug.openProgress.map { [$0] } ?? []
    @State private var searchPath: [Route] = []
    /// The tab to return to when search is closed.
    @State private var lastTab: AppTab = .decks
    @State private var capture = CaptureRequest.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Tab("Decks", systemImage: "rectangle.stack", value: AppTab.decks) {
                    NavigationStack(path: $path) {
                        HomeView(library: library, path: $path)
                            .navigationDestination(for: Route.self) {
                                RouteDestination(route: $0, library: library, path: $path)
                            }
                    }
                }
                Tab("Progress", systemImage: "chart.bar.xaxis", value: AppTab.progress) {
                    NavigationStack(path: $progressPath) {
                        ProgressPage(library: library)
                            .navigationDestination(for: Route.self) {
                                RouteDestination(route: $0, library: library, path: $progressPath)
                            }
                    }
                }
                Tab(value: AppTab.search, role: .search) {
                    NavigationStack(path: $searchPath) {
                        SearchPage(library: library) {
                            searchPath = []
                            tab = lastTab
                        }
                            .navigationDestination(for: Route.self) {
                                RouteDestination(route: $0, library: library, path: $searchPath)
                            }
                    }
                }
            }
            .onChange(of: tab) { _, now in
                if now != .search { lastTab = now }
            }
            .environment(library)
            .sheet(isPresented: $capture.pending) {
                CaptureForm(decks: DeckChoice.all(library.decks), save: { front, deck in
                    let saved = await library.addDraft(front, in: deck)
                    if saved { capture.pending = false }
                    return saved
                }, cancel: { capture.pending = false })
                .presentationDetents([.medium, .large])
            }
            .task {
                await library.start()
                if Debug.openCapture { capture.pending = true }
                if let name = Debug.openDeck, let deck = library.decks.first(where: { $0.name == name }) {
                    tab = .decks
                    path = [.deck(deck.id)]
                }
            }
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
