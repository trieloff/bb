import SwiftUI

/// What the person looks for and what's there, for as long as the window is open.
@MainActor
@Observable
final class SearchState {
    var text = ""
    var tokens: [SearchToken] = []
    let searcher = Searcher()
    let archive = ThreadArchive()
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
        #if !targetEnvironment(macCatalyst)
            .task(id: places.wantsSearchField) { await focus() }
        #endif
    }

    @ViewBuilder
    private func narrowed(_ list: some View) -> some View {
        #if os(iOS)
            if places.isStacked {
                list.modifier(SearchBox(state: state, isFocused: $isFocused))
            } else {
                searchable(list)
            }
        #else
            searchable(list)
        #endif
    }

    /// Left to itself, the system shows no field in the list of such a tab on Apple Vision
    /// Pro, and elsewhere only once one pulls the list down.
    private func searchable(_ list: some View) -> some View {
        list
            .modifier(SearchField(state: state, placement: .navigationBarDrawer(displayMode: .always)))
            .searchFocused($isFocused)
    }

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
        } else {
            FindingsList(
                top: narrowing, shell: shell, searcher: state.searcher, query: query,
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
        await state.searcher.search(for: query, known: known, send: board.sending)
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

/// The field to search in, with what narrows it down.
struct SearchField: ViewModifier {
    @Bindable var state: SearchState
    let placement: SearchFieldPlacement
    private let recents = RecentSearches.shared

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
            .searchSuggestions {
                if state.text.isEmpty, state.tokens.isEmpty { RecentSearchItems(recents: recents) }
            }
            .onSubmit(of: .search) { recents.add(state.text) }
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
        (.all, "All"), (.open, "Open"), (.snoozed, "Snoozed"), (.settled, "Settled"),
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

/// What the person looked for lately, while the field is empty.
private struct RecentSearchItems: View {
    let recents: RecentSearches

    var body: some View {
        if !recents.searches.isEmpty {
            Section("Last searches") {
                ForEach(recents.searches, id: \.self) { search in
                    Label(search, systemImage: "clock.arrow.circlepath").searchCompletion(search)
                }
                Button("Clear", systemImage: "xmark", role: .destructive) { recents.clear() }
            }
        }
    }
}
