// "Add Draft" for Shortcuts, Siri and the Action button: asks for the front and saves it in the
// last deck used without opening the app. "New Draft" (Shared/CaptureIntent.swift) opens the
// capture sheet instead.

import AppIntents

struct AddDraftIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Draft"
    static let description = IntentDescription("Saves a word or phrase as a draft in the last deck used.")

    @Parameter(title: "Front", requestValueDialog: "Word or phrase?")
    var front: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = front.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .result(dialog: "Nothing to save.") }
        try Drafts.save(text, in: nil)
        return .result(dialog: "Saved as a draft.")
    }
}

struct DraftShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddDraftIntent(), phrases: ["Add a draft in \(.applicationName)"],
                    shortTitle: "Add Draft", systemImageName: "square.and.pencil")
        AppShortcut(intent: NewDraftIntent(), phrases: ["New draft in \(.applicationName)"],
                    shortTitle: "New Draft", systemImageName: "square.and.pencil")
    }
}
