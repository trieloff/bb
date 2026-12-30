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
                    detail: list.next.map { "Next \($0.wakeTime(from: board.time))" } ?? "Paused",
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
        /// Only a coordinator's are looked for among all there are, which takes longer.
        let time: Date?
    }

    func body(content: Content) -> some View {
        let board = model.board
        let isCoordinator = thread.map { board.decisions?.coordinators[$0.id] != nil } ?? false
        let news = thread.map { news(of: $0) } ?? [:]
        content
            .task(id: Need(threadID: thread?.id, time: isCoordinator ? board.time : nil)) {
                guard let thread else { return }
                if isCoordinator {
                    await board.agenda.read()
                } else {
                    await board.agenda.read(writingTo: thread.id)
                }
            }
            .task(id: news) {
                let before = heard
                guard let thread, let before, before != news else {
                    heard = news
                    return
                }
                // Several come at once.
                guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                heard = news
                if isCoordinator {
                    await board.agenda.read(projects: Set(news.keys.filter { news[$0] != before[$0] }))
                } else {
                    await board.agenda.read(writingTo: thread.id)
                }
            }
    }

    /// What was told of the projects its automations may be in.
    private func news(of thread: ThreadSummary) -> [String: Int] {
        let board = model.board
        let scope = board.automationScope(of: thread)
        let projects = (scope.projectIDs ?? [thread.projectID])
            .union(board.agenda.all.filter(scope.has).map(\.projectID))
        return board.agenda.news.filter { projects.contains($0.key) }
    }
}
