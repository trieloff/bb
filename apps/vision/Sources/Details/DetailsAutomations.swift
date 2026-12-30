import SwiftUI

/// The way from a thread's details to its automations, if it has any.
struct DetailsAutomations: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    let room: SideRoom

    var body: some View {
        let board = model.board
        let list = board.automations(of: thread)
        if !list.isEmpty {
            DetailsGroup {
                DetailsRow(
                    symbol: Agenda.symbol, title: "Automations",
                    detail: list.next.map { "Next \($0.when(from: board.time, in: .sentence))" } ?? (list.broken.isEmpty ? "Paused" : "Failed"),
                    action: { room.stops = [.automations] }
                ) {
                    HStack(spacing: 8) {
                        Text(list.count == 0 ? list.older.count : list.count, format: .number)
                            .monospacedDigit().foregroundStyle(Shade.softWords)
                        DetailsChevron()
                    }
                }
                .accessibilityIdentifier("details-automations")
            }
        }
    }
}

extension ThreadBoard {
    func automations(of thread: ThreadSummary) -> AutomationList {
        let scope = automationScope(of: thread)
        return AutomationList(agenda.all.filter(scope.has), at: time)
    }
}

extension View {
    /// Keeps up with a thread's automations for as long as it shows.
    func followsAutomations(of thread: ThreadSummary?) -> some View {
        modifier(FollowsAutomations(thread: thread))
    }
}

private struct FollowsAutomations: ViewModifier {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary?
    @State private var heard: [String: Int]?

    private struct Need: Equatable {
        let threadID: String?
        let places: Set<String>
        let news: [String: Int]
        let gaps: Int
    }

    func body(content: Content) -> some View {
        let agenda = model.board.agenda
        let scope = thread.map(model.board.automationScope)
        let news = scope.map { news(of: $0) } ?? [:]
        content.task(
            id: Need(threadID: thread?.id, places: scope?.places ?? [], news: news, gaps: agenda.gaps)
        ) {
            guard let scope else { return }
            // Several come at once.
            if let heard, heard != news,
                (try? await Task.sleep(for: .milliseconds(300))) == nil
            {
                return
            }
            heard = news
            await agenda.read(scope)
        }
    }

    /// What was told of the projects its automations may be in.
    private func news(of scope: AutomationScope) -> [String: Int] {
        let agenda = model.board.agenda
        let projects = scope.places.union([thread?.projectID].compactMap(\.self))
            .union(agenda.all.filter(scope.has).map(\.projectID))
        return agenda.news.filter { projects.contains($0.key) }
    }
}
