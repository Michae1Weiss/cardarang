// "New Draft" for the lock screen, Control Center and the Action button: it opens the app on the
// capture sheet. Compiled into the app, where it runs, and into the controls extension, which
// only names it.

import AppIntents

struct NewDraftIntent: AppIntent {
    static let title: LocalizedStringResource = "New Draft"
    static let description = IntentDescription("Write the front of a new card and add the back later.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureRequest.shared.pending = true
        return .result()
    }
}

/// Set when the app should show the capture sheet.
@MainActor
@Observable
final class CaptureRequest {
    static let shared = CaptureRequest()
    var pending = false
}
