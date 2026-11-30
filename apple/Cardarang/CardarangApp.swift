// The app's entry point: one library for the app's lifetime and one navigation stack, home
// first, then deck pages and study sessions pushed on it.

import SwiftUI

enum Route: Hashable {
    case deck(String)
    /// `nil` studies every deck.
    case study(String?)
    case trash
}

@main
struct CardarangApp: App {
    @State private var library = Library()
    @State private var path: [Route] = Debug.openStudy ? [.study(nil)] : Debug.openTrash ? [.trash] : []
    @State private var capture = CaptureRequest.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                HomeView(library: library, path: $path)
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case let .deck(id):
                            DeckPage(library: library, deckID: id, path: $path)
                        case let .study(scope):
                            StudyView(library: library, scope: scope)
                        case .trash:
                            TrashPage(library: library)
                        }
                    }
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
