import AppIntents

/// "Start DoubbleVision": opens the app with a talk. In a car, opening it is enough.
struct StartTalk: AppIntent {
    static let title: LocalizedStringResource = "Start talking"
    static let description = IntentDescription("Opens DoubbleVision and talks with bb.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            if CarScreen.isOpen { return .result() }
        #endif
        TalkWish.shared.ask()
        return .result()
    }
}

struct OpenInbox: AppIntent {
    static let title: LocalizedStringResource = "Open the Inbox"
    static let supportedModes: IntentModes = .foreground

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(AppLink.inbox))
    }
}

/// Says what waits, without opening the app.
struct WhatWaits: AppIntent {
    static let title: LocalizedStringResource = "What’s waiting"
    static let description = IntentDescription("Says what needs you in bb.")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let attention = try await ServerLink.current().attention()
        return .result(
            value: attention.entries.count, dialog: "\(SiriWords.waiting(attention.stops.flatMap(\.entries)))")
    }
}

/// Reads the first question aloud and takes the answer.
struct AnswerNext: AppIntent {
    static let title: LocalizedStringResource = "Answer the next question"
    static let description = IntentDescription("Reads what waits first in bb, and takes your answer.")

    @Parameter(title: "Answer") var answer: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let link = try ServerLink.current()
        let entries = try await link.attention().stops.flatMap(\.entries)
        guard let (entry, choices) = SiriWords.next(in: entries) else {
            return .result(dialog: "Nothing I can answer for you here.")
        }
        let picked = try await $answer.requestDisambiguation(
            among: choices.map(\.title), dialog: "\(entry.headline): \(entry.text)")
        guard let choice = choices.first(where: { $0.title == picked }),
            case .answer(let answer) = choice.effect
        else { return .result(dialog: "That’s not one of the answers.") }
        let receipt = try await link.answer(answer)
        return .result(
            dialog: receipt.ok
                ? "\(choice.receipt)." : "\(receipt.reason ?? "The server didn’t accept that.")")
    }
}

/// The phrases Siri knows from the start. `INAlternativeAppNames` has how the name is said.
struct SiriPhrases: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTalk(),
            phrases: [
                "Start \(.applicationName)", "Talk to \(.applicationName)",
                "Talk with \(.applicationName)", "Start a talk in \(.applicationName)",
            ], shortTitle: "Talk", systemImageName: "waveform")
        AppShortcut(
            intent: WhatWaits(),
            phrases: [
                "What’s waiting in \(.applicationName)", "What needs me in \(.applicationName)",
                "What’s new in \(.applicationName)",
            ], shortTitle: "What’s waiting", systemImageName: "tray.full")
        AppShortcut(
            intent: AnswerNext(),
            phrases: [
                "Answer the next question in \(.applicationName)", "Next question in \(.applicationName)",
            ], shortTitle: "Answer", systemImageName: "checkmark.bubble")
        AppShortcut(
            intent: OpenInbox(),
            phrases: ["Open the Inbox in \(.applicationName)", "Show my \(.applicationName) Inbox"],
            shortTitle: "Inbox", systemImageName: "tray")
    }
}
