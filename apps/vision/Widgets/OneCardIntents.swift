import AppIntents
import WidgetKit

/// Gives the answer a card offers. Unlike `GiveAnswer` it never fails, but has the
/// widget say so.
struct AnswerCard: AppIntent {
    static let title: LocalizedStringResource = "Answer"
    static let isDiscoverable = false

    @Parameter(title: "Entry") var entryID: String
    @Parameter(title: "Choice") var choiceID: String

    init() {}

    init(entryID: String, choiceID: String) {
        self.entryID = entryID
        self.choiceID = choiceID
    }

    func perform() async throws -> some IntentResult {
        await OneCardReader.shared.answer(choiceID, to: entryID)
        await tellOtherCards()
        return .result()
    }
}

struct TakeBackCard: AppIntent {
    static let title: LocalizedStringResource = "Undo"
    static let isDiscoverable = false

    @Parameter(title: "Answer") var answerID: String

    init() {}

    init(answerID: String) { self.answerID = answerID }

    func perform() async throws -> some IntentResult {
        await OneCardReader.shared.takeBack(answerID)
        await tellOtherCards()
        return .result()
    }
}

struct TickThing: AppIntent {
    static let title: LocalizedStringResource = "Tick off"
    static let isDiscoverable = false

    @Parameter(title: "Entry") var entryID: String

    init() {}

    init(entryID: String) { self.entryID = entryID }

    func perform() async throws -> some IntentResult {
        await OneCardReader.shared.tick(entryID)
        await tellOtherCards()
        return .result()
    }
}

/// Reads anew, as the system has every widget do after its button was tapped.
struct LookAgain: AppIntent {
    static let title: LocalizedStringResource = "Look again"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}

/// The system only has the widget read anew that was tapped.
private func tellOtherCards() async {
    let all = try? await WidgetCenter.shared.currentConfigurations()
    let kinds = (all ?? []).map(\.kind).filter(OneCard.kinds.contains)
    if kinds.count > 1 { Set(kinds).forEach(WidgetCenter.shared.reloadTimelines) }
}

/// Whose things a widget has.
struct OneCardChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Up next"

    @Parameter(title: "Coordinator") var coordinator: ChosenCoordinator?

    /// Nil for all.
    var coordinatorID: String? {
        coordinator.flatMap { $0.id == ChosenCoordinator.all.id ? nil : $0.id }
    }
}

struct ChosenCoordinator: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Coordinator"
    static let defaultQuery = Known()
    static let all = ChosenCoordinator(id: "all", name: "All")

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { .init(title: "\(name)") }

    struct Known: EntityQuery {
        func entities(for identifiers: [String]) async throws -> [ChosenCoordinator] {
            coordinators().filter { identifiers.contains($0.id) }
        }

        func suggestedEntities() async throws -> [ChosenCoordinator] {
            _ = await OneCardReader.shared.read()
            return coordinators()
        }

        func defaultResult() async -> ChosenCoordinator? { .all }

        private func coordinators() -> [ChosenCoordinator] {
            [.all]
                + OneCardMemory.load().coordinators
                .compactMap { one in
                    one.title.map { ChosenCoordinator(id: one.id, name: $0.withoutCoordinator) }
                }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}
