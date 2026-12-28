import SwiftUI

/// Back and forward among the threads the window has shown, joined as in the system's own
/// apps. They're always there, so that nothing beside them moves, and faint where they
/// lead nowhere.
struct JourneyButtons: ToolbarContent {
    /// Of the bar's signs.
    let tint: Color

    var body: some ToolbarContent {
        #if !targetEnvironment(macCatalyst)
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        #endif
        ToolbarItemGroup(placement: .topBarLeading) {
            JourneyButton(turn: .back, tint: tint)
            JourneyButton(turn: .forward, tint: tint)
        }
    }
}

/// Pressing it takes a step, holding it lists where it leads.
private struct JourneyButton: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let turn: AppPlaces.Turn
    let tint: Color

    var body: some View {
        let ways = places.ways(turn)
        Menu {
            ForEach(ways, id: \.self) { index in
                let stop = places.journey.stops[index]
                Button { places.go(to: index) } label: {
                    if stop.tab == .inbox {
                        Label(title(of: stop), systemImage: AppTab.inbox.symbol)
                    } else {
                        Text(title(of: stop))
                    }
                }
            }
        } label: {
            Label(turn == .back ? "Back" : "Forward", systemImage: symbol)
        } primaryAction: {
            places.go(turn)
        }
        .menuIndicator(.hidden)
        .menuOrder(.fixed)
        .disabledInBar(ways.isEmpty)
        // A Mac's isn't disabled, so it has to look like it.
        .tint(tint.opacity(ways.isEmpty ? 0.3 : 1))
        .help(turn == .back ? "Back" : "Forward")
        .accessibilityIdentifier(turn == .back ? "go-back" : "go-forward")
    }

    private var symbol: String { turn == .back ? "chevron.backward" : "chevron.forward" }

    private func title(of stop: Journey.Stop) -> String {
        model.board.anyThread(stop.thread.threadID)?.title ?? "Thread"
    }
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
