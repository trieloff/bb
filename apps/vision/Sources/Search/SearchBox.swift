#if os(iOS)
    import SwiftUI

    /// The field to search in on an iPhone: at the bottom of the list, where a thread has
    /// its message box. The system only has a place for it at the top, and takes it along
    /// as one scrolls.
    struct SearchBox: ViewModifier {
        @Bindable var state: SearchState
        let isFocused: FocusState<Bool>.Binding
        private let recents = RecentSearches.shared
        private static let height = 48.0

        func body(content: Content) -> some View {
            ZStack {
                content.scrollEdgeEffectStyle(.soft, for: .bottom)
                    .opacity(showsRecents ? 0 : 1).accessibilityHidden(showsRecents)
                if showsRecents { RecentSearchList(state: state, recents: recents, onChoose: finish) }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                HStack(spacing: 8) {
                    field.floats(in: .capsule)
                    if isFocused.wrappedValue || !isEmpty {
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
                .animation(.snappy(duration: 0.25), value: isFocused.wrappedValue)
            }
        }

        private var field: some View {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                ForEach(state.tokens) { token in
                    Button {
                        state.tokens.removeAll { $0 == token }
                    } label: {
                        Label(token.title, systemImage: token.symbol)
                            .font(.subheadline).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.tint.quaternary, in: .capsule)
                    }
                    .accessibilityLabel("Without “\(token.title)”")
                }
                TextField("Threads, PRs, files", text: $state.text)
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

        private var isEmpty: Bool { state.text.isEmpty && state.tokens.isEmpty }
        private var showsRecents: Bool { isFocused.wrappedValue && isEmpty && !recents.searches.isEmpty }

        private func finish() {
            recents.add(state.text)
            isFocused.wrappedValue = false
        }

        private func close() {
            (state.text, state.tokens) = ("", [])
            isFocused.wrappedValue = false
        }
    }

    /// What the person looked for lately, as long as nothing's written.
    private struct RecentSearchList: View {
        let state: SearchState
        let recents: RecentSearches
        let onChoose: () -> Void

        var body: some View {
            List {
                Section("Last searches") {
                    ForEach(recents.searches, id: \.self) { search in
                        Button {
                            state.text = search
                            onChoose()
                        } label: {
                            Label(search, systemImage: "clock.arrow.circlepath")
                        }
                        .foregroundStyle(.primary)
                    }
                    Button("Clear", systemImage: "xmark", role: .destructive) { recents.clear() }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background { Ground() }
        }
    }
#endif
