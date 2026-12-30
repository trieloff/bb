import Foundation
import Observation
import UIKit
import WidgetKit

/// Has the widgets read anew when what they show is no longer so.
@MainActor
final class WidgetCalls {
    /// What it goes by, apart from the app, for tests.
    struct World {
        /// Whose things each widget has; nil stands for all. Empty without a widget.
        var widgets: @MainActor () async -> [String?] = {
            let all = (try? await WidgetCenter.shared.currentConfigurations()) ?? []
            return all.filter { $0.kind == OneCard.kind }
                .map { $0.widgetConfigurationIntent(of: OneCardChoice.self)?.coordinatorID }
        }
        var memory: @MainActor () -> OneCardMemory = OneCardMemory.load
        var call: @MainActor () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: OneCard.kind) }
    }

    /// Several changes are often one, and an answer takes a moment to get to the server.
    private static let bundling: Duration = .seconds(3)
    /// How long the same news isn't told twice, in case a widget can't read it.
    private static let pause: TimeInterval = 15 * 60

    private let board: ThreadBoard
    private let world: World
    private var following: [Task<Void, Never>] = []
    private var pending: Task<Void, Never>?
    private var told: (gists: [String], at: Date)?

    init(_ board: ThreadBoard, world: World = World()) {
        self.board = board
        self.world = world
        following = [
            Task { [weak self, desk = board.desk] in
                for await _ in Observations({ desk.attention }) { self?.checkSoon() }
            },
            Task { [weak self] in
                let leaving = NotificationCenter.default.notifications(
                    named: UIApplication.didEnterBackgroundNotification
                ).map { _ in () }
                for await _ in leaving { await self?.checkWhileLeaving() }
            },
        ]
    }

    isolated deinit {
        following.forEach { $0.cancel() }
        pending?.cancel()
    }

    static func serverHasChanged() { WidgetCenter.shared.reloadTimelines(ofKind: OneCard.kind) }

    private func checkSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.bundling)
            guard !Task.isCancelled else { return }
            await self?.check()
        }
    }

    /// The Home Screen comes next.
    private func checkWhileLeaving() async {
        pending?.cancel()
        await UIApplication.finish { await self.check(isLeaving: true) }
    }

    /// - Parameter running: who's at work, if that matters now.
    func check(_ attention: Attention?, running: [String]? = nil, at now: Date = .now) async {
        guard let attention else { return }
        let widgets = Set(await world.widgets())
        guard !widgets.isEmpty else { return }
        let memory = world.memory()
        let isOld = memory.readAt.map { now.timeIntervalSince($0) > OneCardPlan.patience } ?? true
        let gists = widgets.map { ($0, OneCardPlan.gist(of: attention, only: $0)) }
        let shown = memory.next(for: nil, at: now)?.running.map(\.threadId)
        let hasOthers = widgets.contains(nil) && running != nil && shown != nil && running != shown
        let isSo = !hasOthers && gists.allSatisfy { memory.shown[OneCardPlan.key($0.0)] == $0.1 }
        guard isOld || !isSo else { return }
        let news = gists.map { "\(OneCardPlan.key($0.0)) \($0.1)" }.sorted() + (hasOthers ? running ?? [] : [])
        if let told, told.gists == news, now.timeIntervalSince(told.at) < Self.pause { return }
        told = (news, now)
        world.call()
    }

    private func check(isLeaving: Bool = false) async {
        pending = nil
        // A server without the queue has nothing for widgets.
        guard board.hasQueue else { return }
        // While the app is in front, threads begin and end too often to tell of each.
        let running = UpNext(threads: board.threads, decisions: board.decisions, agenda: [], at: .now)
            .runs.prefix(OneCardNext.most).map(\.id)
        await check(board.desk.attention, running: isLeaving ? running : nil)
    }
}
