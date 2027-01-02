#if os(iOS)
    import SwiftUI

    /// The field to search in. On an iPhone it's at the bottom of the list, where a thread
    /// has its message box: the system only has a place for it at the top, and takes it along
    /// as one scrolls. In a sidebar it's at the top. The system's own would close there with
    /// any tap below it while it's empty, also with one on what it suggests.
    struct SearchBox: ViewModifier {
        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places
        @Bindable var state: SearchState
        let isFocused: FocusState<Bool>.Binding
        private let recents = RecentSearches.shared
        private static let height = 48.0
        /// As they were when the person went into the field: none comes in between later.
        @State private var rising: [Topic] = []
        @State private var leaving = Leaving()

        func body(content: Content) -> some View {
            ZStack {
                content.scrollEdgeEffectStyle(.soft, for: places.isStacked ? .bottom : .top)
                    .opacity(showsStart ? 0 : 1).accessibilityHidden(showsStart)
                if showsStart {
                    SearchStart(state: state, rising: rising, recents: recents, onChoose: finish)
                }
            }
            .onChange(of: isFocused.wrappedValue, initial: true) { _, isFocused in
                // On an iPhone the last searches are to begin above the keyboard.
                let most = places.isStacked && !recents.searches.isEmpty ? 4 : ThreadTopics.most
                if isFocused { rising = Array(model.board.topics.rising.prefix(most)) }
            }
            .safeAreaBar(edge: places.isStacked ? .bottom : .top, spacing: 0) {
                HStack(spacing: 8) {
                    field.floats(in: .capsule)
                    if isFocused.wrappedValue || state.isOn {
                        Button("Close", systemImage: "xmark", action: close)
                            .labelStyle(.iconOnly)
                            .frame(width: Self.height, height: Self.height)
                            .contentShape(.circle)
                            .floats(in: .circle, isButton: true)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .fadesWhatIsBehind()
                .animation(.unlessStill(), value: isFocused.wrappedValue)
            }
        }

        private var field: some View {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                ForEach(state.tokens) { token in
                    Button {
                        leaving.leave { state.tokens.removeAll { $0 == token } }
                    } label: {
                        SearchTokenLabel(token: token)
                            .font(.subheadline).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.tint.quaternary, in: .capsule)
                    }
                    .layoutPriority(1)
                    .transition(Leaving.fade)
                    .accessibilityLabel("Without “\(token.title)”")
                }
                // Beside a token there's no room for these words.
                TextField(state.tokens.isEmpty ? "Threads, PRs, files" : "", text: $state.text)
                    .accessibilityLabel("Threads, PRs, files")
                    .frame(minWidth: state.tokens.isEmpty ? 72 : 40)
                    .focused(isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(finish)
                    .accessibilityAddTraits(.isSearchField)
                if !state.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { state.text = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Self.height)
            .contentShape(.capsule)
            .onTapGesture { isFocused.wrappedValue = true }
        }

        private var showsStart: Bool {
            isFocused.wrappedValue && !state.isOn && !(recents.searches.isEmpty && rising.isEmpty)
        }

        private func finish() {
            state.finish()
            isFocused.wrappedValue = false
        }

        private func close() {
            state.clear()
            isFocused.wrappedValue = false
        }
    }

    /// What there's more and more about, and what the person looked for lately, as long as
    /// nothing's written.
    struct SearchStart: View {
        let state: SearchState
        let rising: [Topic]
        let recents: RecentSearches
        let onChoose: () -> Void
        @Environment(\.searchMark) private var mark

        var body: some View {
            ScrollViewReader { reader in
                list.onChange(of: mark) { _, mark in if let mark { reader.scrollTo(mark) } }
            }
        }

        private var list: some View {
            List {
                if !rising.isEmpty {
                    Section("Rising") {
                        ForEach(rising) { topic in
                            Button {
                                state.choose(topic)
                                onChoose()
                            } label: {
                                TopicRow(topic: topic, side: .line)
                            }
                            .foregroundStyle(.primary)
                            .showsMark(of: .topic(topic.id))
                        }
                    }
                }
                if !recents.searches.isEmpty { last }
            }
            #if targetEnvironment(macCatalyst)
                .listStyle(.sidebar)
            #else
                .listStyle(.insetGrouped)
                .background { Ground() }
            #endif
            // The keyboard would take the list along.
            .scrollDismissesKeyboard(.never)
            .scrollContentBackground(.hidden)
        }

        private var last: some View {
            Section("Recent") {
                ForEach(recents.searches, id: \.self) { search in
                    Button {
                        state.text = search
                        onChoose()
                    } label: {
                        Label(search, systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    }
                    .foregroundStyle(.primary)
                    .showsMark(of: .recent(search))
                }
                Button("Clear", systemImage: "xmark", role: .destructive) { recents.clear() }
            }
        }
    }
#endif
