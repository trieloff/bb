import SwiftUI

/// What the person looks for and what's there, for as long as the window is open.
@MainActor
@Observable
final class SearchState {
    var text = ""
    var tokens: [SearchToken] = []
    let searcher = Searcher()
    let archive = ThreadArchive()
    /// What was sent off or suggested. There's nothing more to suggest for it.
    private var chosen: String?

    /// Where the arrow keys are in what's offered, on a Mac.
    var mark: SearchPick?

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// For as long as the person writes.
    var suggestions: [Suggestion] { isWriting ? searcher.suggestions : [] }
    var isWriting: Bool { chosen != words }

    func choose(_ suggestion: Suggestion) {
        if let topic = suggestion.topic {
            choose(topic)
        } else {
            text = suggestion.text
            finish()
        }
    }

    /// Lists its threads.
    func choose(_ topic: Topic) {
        text = ""
        tokens = [SearchToken(topic)]
    }

    /// Whether there's anything to look for.
    var isOn: Bool { !text.isEmpty || !tokens.isEmpty }

    func clear() { (text, tokens) = ("", []) }

    func finish() {
        chosen = words
        RecentSearches.shared.add(text)
    }

    /// Once there are other letters, the ones from before are new again.
    func writeOn() { if isWriting { chosen = nil } }
}

/// All threads by day, and whatever the person looks for in bb.
struct SearchTab: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @Bindable var state: SearchState
    @FocusState private var isFocused: Bool
    private let recents = RecentSearches.shared

    var body: some View {
        TabFrame(shell: shell, tab: .search) { isDesk in
            #if targetEnvironment(macCatalyst)
                // Its sidebar always has the field.
                list
            #else
                // On the flat half of an iPhone Duo a field would only take room.
                if isDesk {
                    list
                } else {
                    narrowed(list)
                }
            #endif
        }
        .task(id: query) { await search() }
        .onChange(of: places.scope, initial: true) { _, scope in take(scope) }
        // It has open and settled threads, whichever were listed before.
        .onChange(of: topic) { _, topic in
            guard topic != nil else { return }
            places.scope = .all
            isFocused = false
        }
        #if !targetEnvironment(macCatalyst)
            .task(id: places.wantsSearchField) { await focus() }
        #endif
    }

    @ViewBuilder
    private func narrowed(_ list: some View) -> some View {
        #if os(iOS)
            list.modifier(SearchBox(state: state, isFocused: $isFocused))
        #else
            // Left to itself, the system shows no field in the list of such a tab.
            list
                .modifier(SearchField(state: state, placement: .navigationBarDrawer(displayMode: .always)))
                .searchFocused($isFocused)
        #endif
    }

    private var topic: SearchToken? { state.tokens.first { $0.kind == SearchToken.topicKind } }

    private var query: Searcher.Query {
        .init(state.text, tokens: state.tokens, scope: model.board.decisions == nil ? .all : places.scope)
    }

    /// A tab opened just now has no field yet, and forgets that it should focus it.
    private func focus() async {
        guard places.wantsSearchField else { return }
        for _ in 0..<20 where !isFocused {
            isFocused = true
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        places.wantsSearchField = false
    }

    @ViewBuilder
    private var list: some View {
        if query.isEmpty {
            AllThreadsList(top: narrowing, archive: state.archive, tokens: state.tokens)
                // A topic begins at its top, however far down one was among all.
                .id(topic)
        } else {
            FindingsList(
                top: narrowing, shell: shell, searcher: state.searcher, query: query,
                suggestions: state.suggestions,
                onChoose: { suggestion in
                    state.choose(suggestion)
                    isFocused = false
                },
                onOpen: { recents.add(state.text) },
                onWiden: {
                    state.tokens = []
                    places.scope = .all
                },
                onRefresh: {
                    state.searcher.forget()
                    await search()
                })
        }
    }

    private func search() async {
        let board = model.board
        let threads = board.threads + (board.decisions?.settled ?? [])
        let known = Searcher.Known(
            threads: threads,
            names: Dictionary(board.projects.map { ($0.id, $0.name) }) { first, _ in first },
            pulls: threads.flatMap { thread in
                board.pullRequests(of: thread).map { (thread, $0) }
            },
            decisions: board.decisions, time: .now)
        state.writeOn()
        let suggest: Searcher.Suggest = { await board.topics.suggestions(for: $0) }
        await state.searcher.search(
            for: query, known: known, suggest: state.isWriting ? suggest : nil,
            projects: { [shell] words in
                await shell.findProjects(words).map {
                    .project($0.id, title: $0.marked, coordinatorID: board.coordinator(ofProject: $0.id)?.id)
                }
            }, send: board.sending)
    }

    // MARK: - Narrowing it down

    private var narrowing: Narrowing {
        Narrowing(offers: query.isEmpty ? [] : offers) { state.tokens.append($0) }
    }

    private var offers: [SearchToken] {
        let board = model.board
        let found = [FindingKind.threads, .messages].flatMap { state.searcher.parts[$0]?.found?.items ?? [] }
        return SearchToken.offers(
            for: query.text, besides: state.tokens, found: found.compactMap(\.thread),
            projects: board.projects,
            coordinators: board.threads.filter { board.decisions?.coordinators[$0.id] != nil },
            at: board.time)
    }

    /// A link may ask for a project's threads, or the unread ones.
    private func take(_ scope: AppPlaces.Scope) {
        let token: SearchToken? =
            switch scope {
            case .project(let id, let name): .project(id: id, name: name)
            case .unread: .unread
            case .all, .open, .snoozed, .settled: nil
            }
        guard let token else { return }
        state.text = ""
        state.tokens = [token]
        places.scope = .all
    }
}

/// The system's field to search in, with what narrows it down: on Apple Vision Pro and a Mac.
struct SearchField: ViewModifier {
    #if os(visionOS)
        @Environment(AppModel.self) private var model
        private let recents = RecentSearches.shared
    #endif
    @Bindable var state: SearchState
    let placement: SearchFieldPlacement

    init(state: SearchState, placement: SearchFieldPlacement) {
        self.state = state
        self.placement = placement
    }

    func body(content: Content) -> some View {
        content
            .searchable(
                text: $state.text, tokens: $state.tokens, placement: placement,
                prompt: "Threads, PRs, files"
            ) { Label($0.title, systemImage: $0.symbol) }
            #if os(visionOS)
                // On a Mac, UIKit has them in a menu, and once more in place of all that's in the
                // sidebar. There they'd stay for good if that was hidden meanwhile.
                .searchSuggestions {
                    if !state.isOn {
                        RisingTopicItems(state: state, topics: model.board.topics.rising)
                        RecentSearchItems(recents: recents)
                    }
                }
            #endif
            .onSubmit(of: .search) { state.finish() }
    }
}

/// What narrows a list down. It's the first row of it, and scrolls away with the rest.
struct Narrowing: View {
    @Environment(AppModel.self) private var model
    fileprivate let offers: [SearchToken]
    fileprivate let onChoose: (SearchToken) -> Void

    var body: some View {
        // Only the plugin puts threads away.
        let hasScopes = model.board.decisions != nil
        if hasScopes || !offers.isEmpty {
            Section {
                VStack(spacing: 8) {
                    if hasScopes { ScopePicker() }
                    if !offers.isEmpty { TokenChips(offers: offers, onChoose: onChoose) }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
            }
            .listSectionMargins(.top, 0)
        }
    }
}

/// Which threads to list or to search.
private struct ScopePicker: View {
    @Environment(AppPlaces.self) private var places

    private static let scopes: [(AppPlaces.Scope, String)] = [
        (.all, "All"), (.open, "Open"), (.snoozed, "Snoozed"), (.settled, Ending.settled.word),
    ]

    #if os(visionOS)
        /// Four of one width would cut "Snoozed" short.
        init() { UISegmentedControl.appearance().apportionsSegmentWidthsByContent = true }
    #endif

    var body: some View {
        @Bindable var places = places
        Picker("Show", selection: $places.scope) {
            ForEach(Self.scopes, id: \.0) { Text($1).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("scope")
    }
}

/// What narrows the search down, to be put into its field.
private struct TokenChips: View {
    let offers: [SearchToken]
    let onChoose: (SearchToken) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(offers) { token in
                    Button { onChoose(token) } label: { SearchTokenLabel(token: token) }
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        #if os(iOS)
                            .tint(.accentColor)
                            .frame(minHeight: Reach.hand)
                        #else
                            .frame(minHeight: 60)
                        #endif
                        .accessibilityHint("Narrows the search down")
                }
            }
            .lineLimit(1)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("narrow")
    }
}

#if os(visionOS)
    /// What there's more and more about, while the field is empty.
    private struct RisingTopicItems: View {
        let state: SearchState
        let topics: [Topic]

        var body: some View {
            if !topics.isEmpty {
                Section("Rising") {
                    ForEach(topics.prefix(ThreadTopics.most)) { topic in
                        Button {
                            state.choose(topic)
                        } label: {
                            TopicRow(topic: topic, side: .line)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    /// What the person looked for lately, while the field is empty.
    private struct RecentSearchItems: View {
        let recents: RecentSearches

        var body: some View {
            if !recents.searches.isEmpty {
                Section("Recent") {
                    ForEach(recents.searches, id: \.self) { search in
                        Label(search, systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90").searchCompletion(search)
                    }
                    Button("Clear", systemImage: "xmark", role: .destructive) { recents.clear() }
                }
            }
        }
    }
#endif
