// The app's entry point: one library for the app's lifetime and one navigation stack from home,
// laid out as Reminders: search and Progress at the top, the study button in the corner.

import SwiftUI

enum Route: Hashable {
    /// A deck's page; with a card, scrolled to that card.
    case deck(String, card: String? = nil)
    case progress
    /// `nil` studies every deck.
    case study(String?)
    case trash
    case measure(Measure)
}

/// What a route shows, the same in every tab's stack.
struct RouteDestination: View {
    let route: Route
    let library: Library
    @Binding var path: [Route]

    var body: some View {
        switch route {
        case let .deck(id, card):
            DeckPage(library: library, deckID: id, card: card, path: $path)
        case .progress:
            ProgressPage(library: library)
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
    @State private var path: [Route] = Debug.openStudy ? [.study(nil)] : Debug.openPath
    @State private var capture = CaptureRequest.shared
    @Environment(\.scenePhase) private var scenePhase

    /// The iPhone's stack from home; the Mac's sidebar and pages (ADR 0012).
    @ViewBuilder
    private var root: some View {
        #if os(macOS)
        MacRoot(library: library)
        #else
        NavigationStack(path: $path) {
            HomeView(library: library, path: $path)
                .navigationDestination(for: Route.self) {
                    RouteDestination(route: $0, library: library, path: $path)
                }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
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
        #if os(macOS)
        .defaultSize(width: 1100, height: 760)
        .commands { PasteCommands() }
        #endif
        .onChange(of: scenePhase) { old, phase in
            if phase == .background {
                library.enterBackground()
            } else if old == .background {
                library.enterForeground()
            }
        }
    }
}
