import AppIntents

/// "Add a word" for Shortcuts, Siri, the Action button, Back Tap and Control Center: asks for the word and saves it.
struct AddWordIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a word"
    static let description = IntentDescription("Saves a word or phrase to your Learn this collection.")

    @Parameter(title: "Word or phrase", requestValueDialog: "Which word or phrase?")
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let clean = Api.clean(text) else { return .result(dialog: "Nothing to save.") }
        try await Api.add(clean, source: "shortcut")
        return .result(dialog: "Saved “\(clean)”")
    }
}

struct LearnThisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddWordIntent(), phrases: ["Add a word to \(.applicationName)"],
                    shortTitle: "Add a word", systemImageName: "text.badge.plus")
    }
}
