#if !targetEnvironment(macCatalyst)
    import SwiftUI

    /// Starts the Live Activity, keeps it right while the app is open, and ends it.
    @MainActor
    final class FlockKeeper {
        /// What should be there.
        enum Wish: Equatable {
            /// Switched off, signed out, or a server without the queue.
            case nothing
            /// The server hasn't said yet.
            case unknown(server: String)
            case flock(server: String, FlockState)
        }

        static let shared = FlockKeeper(stage: SystemStage())

        /// iOS ends one after eight hours, so each time the app opens a new one takes its
        /// place, unless it has only just come.
        static let renewal: TimeInterval = 10 * 60
        /// How often it says that nothing changed, long before it would seem old.
        static let refresh: TimeInterval = 5 * 60

        private let stage: any FlockStage
        private var latest: Task<Void, Never>?
        private var isOpening = false
        /// Not to be allowed is no reason to ask every few seconds.
        private var isRefused = false

        init(stage: any FlockStage) { self.stage = stage }

        /// The app came to the front.
        func open() {
            isOpening = true
            isRefused = false
        }

        /// One after the other, in the order they come.
        @discardableResult
        func follow(_ wish: Wish, at now: Date = .now) -> Task<Void, Never> {
            let before = latest
            let task = Task {
                await before?.value
                await keep(wish, at: now)
            }
            latest = task
            return task
        }

        private func keep(_ wish: Wish, at now: Date) async {
            let current = stage.current
            switch wish {
            case .nothing:
                await stage.end()
            case .unknown(let server):
                if let current, current.serverID != server { await stage.end() }
            case .flock(let server, var state):
                state.asOf = Int(now.timeIntervalSince1970)
                let isOpening = isOpening
                self.isOpening = false
                if let current, current.serverID == server {
                    let isDue = isOpening && now.timeIntervalSince(current.startedAt) > Self.renewal
                    if isDue, state.isGoingOn, await begin(server, state, at: now) { return }
                    let isLate = Double(state.asOf - current.state.asOf) >= Self.refresh
                    if isOpening || isLate || !current.state.isSame(as: state) { await stage.show(state) }
                } else {
                    if current != nil { await stage.end() }
                    if state.isGoingOn { _ = await begin(server, state, at: now) }
                }
            }
        }

        private func begin(_ server: String, _ state: FlockState, at now: Date) async -> Bool {
            guard !isRefused else { return false }
            do {
                try await stage.begin(
                    .init(serverID: server, startedAt: Int(now.timeIntervalSince1970)), state)
                return true
            } catch {
                isRefused = true
                return false
            }
        }
    }

    extension FlockState {
        var isGoingOn: Bool { waiting > 0 || working > 0 }
    }

    /// Tells the keeper what the app read, whatever tab shows.
    struct KeepsFlock: ViewModifier {
        func body(content: Content) -> some View { content.background { FlockWatch() } }
    }

    /// A view of its own, so that a change doesn't draw the window anew.
    private struct FlockWatch: View {
        @Environment(AppModel.self) private var model
        @Environment(\.scenePhase) private var scenePhase
        @AppStorage(Preference.liveActivity) private var isOn = true

        private struct News: Equatable {
            let wish: FlockKeeper.Wish
            /// Goes on for as long as the server answers.
            let beat: Int
        }

        var body: some View {
            Color.clear
                .accessibilityHidden(true)
                .onChange(of: news, initial: true) { _, news in
                    // iOS only lets one begin while the app is in front.
                    if scenePhase == .active || news.wish == .nothing { follow(news.wish) }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    FlockKeeper.shared.open()
                    Task {
                        // What the app remembers may have been answered long ago.
                        await model.board.refreshInbox()
                        follow(news.wish)
                    }
                }
        }

        /// The Lock Screen can't load the thread's picture, so it has to be on the device before.
        private func follow(_ wish: FlockKeeper.Wish) {
            guard case .flock(_, let state) = wish, let hash = state.card?.entry?.shown.picture,
                !Thumbnails.has(hash)
            else {
                FlockKeeper.shared.follow(wish)
                return
            }
            let covers = model.board.covers
            Task {
                await Thumbnails.bring([hash]) { hash in
                    guard let file = await covers.file(of: hash) else { throw URLError(.cannotLoadFromNetwork) }
                    return try Data(contentsOf: file)
                }
                // What came meanwhile is shown already.
                if wish == news.wish { FlockKeeper.shared.follow(wish) }
            }
        }

        private var news: News {
            News(wish: wish, beat: Int(model.board.time.timeIntervalSince1970 / FlockKeeper.refresh))
        }

        private var wish: FlockKeeper.Wish {
            let board = model.board
            guard isOn, let profile = model.activeProfile, board.session?.state != .needsPairing else {
                return .nothing
            }
            guard let attention = board.desk.attention else { return .unknown(server: profile.id) }
            guard board.hasQueue else { return .nothing }
            guard board.decisions != nil else { return .unknown(server: profile.id) }
            // The keeper knows the time.
            let start = Date(timeIntervalSince1970: 0)
            return .flock(server: profile.id, FlockState(attention, water: board.water.news, at: start))
        }
    }

    /// Whether it's there at all, in the menu of the gear.
    struct LiveActivityToggle: View {
        @AppStorage(Preference.liveActivity) private var isOn = true

        var body: some View {
            Toggle("Live Activity", systemImage: "platter.filled.top.iphone", isOn: $isOn)
                .onChange(of: isOn) { PushHandover.shared.tell() }
        }
    }
#endif
