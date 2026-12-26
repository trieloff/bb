#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit
    import AppIntents
    import Foundation
    import WidgetKit

    /// Where the Live Activity stands. A test has one of its own.
    @MainActor
    protocol FlockStage: AnyObject {
        /// The newest of those there are.
        var current: FlockScene? { get }
        func begin(_ attributes: FlockAttributes, _ state: FlockState) async throws
        func show(_ state: FlockState) async
        func end() async
    }

    struct FlockScene: Equatable {
        let serverID: String
        let startedAt: Date
        let state: FlockState
    }

    /// The Lock Screen's.
    @MainActor
    final class SystemStage: FlockStage {
        private typealias Shown = ActivityKit.Activity<FlockAttributes>

        private var shown: [Shown] {
            Shown.activities.filter { [.active, .stale].contains($0.activityState) }
        }

        var current: FlockScene? {
            shown.max { $0.attributes.startedAt < $1.attributes.startedAt }.map {
                FlockScene(
                    serverID: $0.attributes.serverID,
                    startedAt: Date(timeIntervalSince1970: Double($0.attributes.startedAt)),
                    state: $0.content.state)
            }
        }

        func begin(_ attributes: FlockAttributes, _ state: FlockState) async throws {
            let old = Shown.activities
            do {
                _ = try Shown.request(
                    attributes: attributes, content: state.content, pushType: .token)
            } catch {
                // A build without the right to pushes still shows one.
                _ = try Shown.request(attributes: attributes, content: state.content)
            }
            // The new one first, so that its place is never empty.
            for activity in old { await activity.end(nil, dismissalPolicy: .immediate) }
        }

        func show(_ state: FlockState) async {
            await Self.update(to: state.content)
        }

        private nonisolated static func update(
            to content: ActivityKit.ActivityContent<FlockState>
        ) async {
            for activity in Shown.activities where activity.activityState != .ended {
                await activity.update(content)
            }
        }

        func end() async {
            // Also those iOS ended after eight hours, which stay for four more.
            for activity in Shown.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    extension FlockState {
        /// How long it's believed without news.
        static let patience: TimeInterval = 15 * 60

        /// While an answer can be taken back, that runs out first. The next card then
        /// shows even if the app is gone by then.
        var staleDate: Date {
            undo.map { Date(timeIntervalSince1970: Double($0.until)) }
                ?? Date(timeIntervalSince1970: Double(asOf)) + Self.patience
        }

        func canTakeBack(at time: Date) -> Bool {
            undo.map { Double($0.until) > time.timeIntervalSince1970 } ?? false
        }

        var content: ActivityKit.ActivityContent<FlockState> {
            let relevance: Double =
                switch card.flatMap({ Attention.Entry.Kind(rawValue: $0.kind) }) {
                case .stuck, .failed: 100
                case .question, .secret, .approval, .plan: 80
                case .ready: 40
                case .loose, nil: 20
                }
            return .init(state: self, staleDate: staleDate, relevanceScore: relevance)
        }
    }

    /// Answers from the Live Activity, and what it shows next.
    @MainActor
    final class FlockDesk {
        /// The way to the server.
        struct Server: Sendable {
            var answer: @Sendable (AttentionAnswer) async throws -> AttentionReceipt
            var takeBack: @Sendable (String) async throws -> AttentionReceipt
            var attention: @Sendable () async throws -> Attention
        }

        static let shared: FlockDesk = {
            let stage = SystemStage()
            return FlockDesk(
                stage: stage, holdTime: .seconds(AttentionAnswer.holdTime), server: { try reach() })
        }()

        /// The server the app is at.
        private nonisolated static func reach() throws -> Server {
            let link = try ServerLink.current()
            return Server(
                answer: { try await link.answer($0) }, takeBack: { try await link.takeBack($0) },
                attention: { try await link.attention() })
        }

        private let stage: any FlockStage
        private let server: @Sendable () throws -> Server
        private let holdTime: Duration
        private(set) var letsGo: Task<Void, Never>?
        private var isBusy = false

        init(
            stage: any FlockStage, holdTime: Duration,
            server: @escaping @Sendable () throws -> Server
        ) {
            self.stage = stage
            self.holdTime = holdTime
            self.server = server
        }

        /// Gives the answer. For as long as it can be taken back, only that is there.
        func give(_ answer: AttentionAnswer, saying text: String) async {
            // A second tap on the same button comes after the first was dealt with.
            guard !isBusy, let before = stage.current?.state, !before.canTakeBack(at: .now)
            else { return }
            isBusy = true
            defer { isBusy = false }
            let line = before.card?.id == answer.entryID ? before.asking : nil
            do {
                let server = try server()
                let receipt = try await server.answer(answer)
                var next: FlockState
                if let attention = try? await server.attention() {
                    next = before.updated(with: attention, answered: line, at: .now)
                } else {
                    next = before
                    next.isUnsent = nil
                    next.card = nil
                    next.waiting = max(0, next.waiting - 1)
                }
                // Someone else may have been faster.
                if receipt.ok, let id = receipt.answerId {
                    let until = Date.now.timeIntervalSince1970 + AttentionAnswer.holdTime
                    next.undo = .init(answer: id, text: text, until: Int(until.rounded(.up)), line: line)
                }
                await stage.show(next)
                if next.undo != nil { letGo(of: next) }
            } catch {
                var next = before
                next.isUnsent = true
                await stage.show(next)
            }
        }

        func takeBack(_ id: String) async {
            guard var next = stage.current?.state, next.undo?.answer == id else { return }
            letsGo?.cancel()
            if let server = try? server() {
                _ = try? await server.takeBack(id)
                if let attention = try? await server.attention() {
                    next = next.updated(with: attention, at: .now)
                }
            }
            next.undo = nil
            await stage.show(next)
        }

        private func letGo(of state: FlockState) {
            letsGo = Task { [holdTime, stage] in
                // iOS would stop the app before that's over.
                let awake = StaysAwake()
                defer { awake.end() }
                try? await Task.sleep(for: holdTime)
                // The app may have shown something newer.
                guard !Task.isCancelled, stage.current?.state.undo == state.undo else { return }
                var next = state
                next.undo = nil
                await stage.show(next)
            }
        }
    }

    /// Keeps the process going for a few seconds in the background.
    private struct StaysAwake: Sendable {
        private let over = DispatchSemaphore(value: 0)

        init() {
            ProcessInfo.processInfo.performExpiringActivity(withReason: "Undo") { [over] isExpired in
                if isExpired { over.signal() } else { over.wait() }
            }
        }

        func end() { over.signal() }
    }

    // MARK: - Buttons

    /// It has the same card on the Home Screen. Without one, nothing happens.
    private func tellTheWidget() { WidgetCenter.shared.reloadTimelines(ofKind: OneCard.kind) }

    /// The suggestion, right from the Lock Screen. It runs in the app, which can
    /// change what's there.
    struct AnswerFromFlock: LiveActivityIntent {
        static let title: LocalizedStringResource = "Answer"
        static let isDiscoverable = false
        /// The person wants no Face ID for it.
        static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

        @Parameter(title: "Entry") var entryID: String
        @Parameter(title: "Action") var action: String
        @Parameter(title: "Values") var values: [String]
        @Parameter(title: "Text") var text: String?
        @Parameter(title: "Receipt") var receipt: String

        init() {}

        init(_ answer: AttentionAnswer, saying receipt: String) {
            entryID = answer.entryID
            action = answer.action.rawValue
            values = answer.values
            text = answer.text
            self.receipt = receipt
        }

        func perform() async throws -> some IntentResult {
            if let action = AttentionAnswer.Action(rawValue: action) {
                await FlockDesk.shared.give(
                    .init(entryID: entryID, action: action, values: values, text: text),
                    saying: receipt)
                tellTheWidget()
            }
            return .result()
        }
    }

    struct TakeBackFromFlock: LiveActivityIntent {
        static let title: LocalizedStringResource = "Undo"
        static let isDiscoverable = false
        static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

        @Parameter(title: "Answer") var answerID: String

        init() {}

        init(_ answerID: String) { self.answerID = answerID }

        func perform() async throws -> some IntentResult {
            await FlockDesk.shared.takeBack(answerID)
            tellTheWidget()
            return .result()
        }
    }
#endif
