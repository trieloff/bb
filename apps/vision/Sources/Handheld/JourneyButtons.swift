import SwiftUI

/// Back and forward among the threads the window has shown, joined as in the system's own
/// apps. They're always there, so that nothing beside them moves, and faint where they
/// lead nowhere.
struct JourneyButtons: ToolbarContent {
    let isOnPicture: () -> Bool

    var body: some ToolbarContent {
        #if targetEnvironment(macCatalyst)
            ToolbarItem(placement: .topBarLeading) { ControlGroup { buttons } }
        #else
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItemGroup(placement: .topBarLeading) { buttons }
        #endif
    }

    @ViewBuilder
    private var buttons: some View {
        JourneyButton(turn: .back, isOnPicture: isOnPicture)
        JourneyButton(turn: .forward, isOnPicture: isOnPicture)
    }
}

/// Where a turn leads, the nearest first.
struct JourneyWays: View {
    let model: AppModel
    let places: AppPlaces
    let turn: AppPlaces.Turn

    var body: some View {
        ForEach(places.ways(turn), id: \.self) { index in
            let stop = places.journey.stops[index]
            let title = model.board.anyThread(stop.thread.threadID)?.title ?? "Thread"
            Button { places.go(to: index) } label: {
                if stop.tab == .inbox {
                    Label(title, systemImage: AppTab.inbox.symbol)
                } else {
                    Text(title)
                }
            }
        }
    }
}

/// Pressing it takes a step, holding it lists where it leads. A Mac's toolbar would give
/// each an arrow for its list, so there the menu bar has the lists.
private struct JourneyButton: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.colorScheme) private var colorScheme
    let turn: AppPlaces.Turn
    let isOnPicture: () -> Bool

    private var isBack: Bool { turn == .back }

    var body: some View {
        let leadsNowhere = places.ways(turn).isEmpty
        button(leadsNowhere)
            .help(title)
            .accessibilityIdentifier(isBack ? "go-back" : "go-forward")
    }

    #if targetEnvironment(macCatalyst)
        /// It can't be disabled, so it has to look like it. The picture has the colour: a tint
        /// would give each button a ground of its own.
        private func button(_ leadsNowhere: Bool) -> some View {
            let colour = UIColor(
                .signs(isOnPicture: isOnPicture(), in: colorScheme).opacity(leadsNowhere ? 0.3 : 1))
            let picture = UIImage(systemName: symbol)?.withTintColor(colour, renderingMode: .alwaysOriginal)
            return Button(action: go) {
                Label { Text(title) } icon: { Image(uiImage: picture ?? UIImage()) }
            }
        }
    #else
        private func button(_ leadsNowhere: Bool) -> some View {
            Menu {
                JourneyWays(model: model, places: places, turn: turn)
            } label: {
                Label(title, systemImage: symbol)
            } primaryAction: {
                go()
            }
            .menuIndicator(.hidden)
            .menuOrder(.fixed)
            .disabled(leadsNowhere)
            .signInBar(isOnPicture: isOnPicture)
        }
    #endif

    private var title: String { isBack ? "Back" : "Forward" }
    private var symbol: String { isBack ? "chevron.backward" : "chevron.forward" }

    private func go() { places.go(turn) }
}

/// Keeps the way through the window's threads as they come and go.
struct JourneyKeeper: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let search: SearchState

    var body: some View {
        Color.clear
            .task(id: places.stop) {
                // The Inbox shows what it had before it goes to the thread asked for.
                try? await Task.sleep(for: .milliseconds(60))
                if !Task.isCancelled { places.noteStop() }
            }
            .onChange(of: known, initial: true) { _, known in if let known { places.note(known) } }
            .onChange(of: ObjectIdentifier(shell), initial: true) {
                places.chooseInInbox = { [weak shell] thread in
                    guard let focus = shell?.inbox,
                        let waiting = focus.stops.first(where: {
                            if case .one(let entry) = $0 { entry.threadID == thread.threadID } else { false }
                        })
                    else { return false }
                    focus.go(to: waiting.id)
                    return true
                }
                places.looksFor = { [weak places, search] words in
                    places?.scope = .all
                    search.tokens = []
                    search.text = words
                    places?.askForSearch()
                }
            }
    }

    /// Nil as long as the server hasn't said.
    private var known: Set<String>? {
        model.board.hasLoaded ? Set(model.board.threads.map(\.id)) : nil
    }
}
