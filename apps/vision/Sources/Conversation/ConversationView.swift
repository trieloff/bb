import QuickLook
import SwiftUI

/// A thread's conversation, drawn by the app in the place the page has for it.
struct ConversationLayer: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let shell: WebShell
    /// A file a message links to.
    @State private var file: URL?

    var body: some View {
        if let conversation = shell.conversation.current, let place = shell.conversation.place {
            GeometryReader { proxy in
                let top = max(0, place.frame.minY - Self.inset(proxy))
                ConversationView(
                    conversation: conversation, footer: Self.isOnTop ? 0 : place.footer,
                    onActivity: shell.conversation.stir
                )
                .id(ObjectIdentifier(conversation))
                .frame(width: place.frame.width)
                .padding(.top, top)
                .padding(.bottom, Self.isOnTop ? place.footer : 0)
                .frame(height: height(proxy), alignment: .top)
                .padding(.leading, place.frame.minX)
            }
            .environment(conversation)
            .dynamicTypeSize(typeSize.scaled(by: textScale))
            .quickLookPreview($file)
            .environment(\.openURL, OpenURLAction { open($0, in: conversation) })
            .onChange(of: conversation.phase) { _, phase in
                if case .failed = phase { shell.conversation.giveUp(on: conversation) }
            }
        }
    }

    #if os(visionOS)
        /// Whether it lies over the page rather than behind it. What a person
        /// looks at only lights up if nothing is in front of it.
        static let isOnTop = true
    #else
        static let isOnTop = false
    #endif

    /// The page runs under the bars, and says how far below them it starts.
    private static func inset(_ proxy: GeometryProxy) -> Double { proxy.safeAreaInsets.top }

    /// The page leaves room for a keyboard.
    private func height(_ proxy: GeometryProxy) -> Double {
        Self.isOnTop
            ? proxy.size.height
            : max(0, min(proxy.size.height, shell.composer.room - proxy.safeAreaInsets.top))
    }

    private func open(_ url: URL, in conversation: Conversation) -> OpenURLAction.Result {
        if let link = MessageLink(url) {
            switch link {
            case .thread(let id): shell.open(threadID: id)
            case .project: break
            }
            return .handled
        }
        if let path = ServerAddress.pagePath(url, of: shell.profile.serverURL) {
            shell.open(path)
            return .handled
        }
        if let scheme = url.scheme, scheme != "file" { return .systemAction }
        Task {
            // The page has a panel for files. It only knows the links it drew.
            if await shell.openLink(url.relativeString) { return }
            let path = url.path(percentEncoded: false)
            file = await conversation.file(String(path.prefix { $0 != ":" }))
        }
        return .handled
    }
}

extension DynamicTypeSize {
    /// The size the page's scale comes closest to.
    func scaled(by scale: Double) -> DynamicTypeSize {
        let sizes = Self.allCases
        let steps = Int(((scale - 1) / 0.15).rounded())
        guard let index = sizes.firstIndex(of: self) else { return self }
        return sizes[min(max(index + steps, 0), sizes.count - 1)]
    }
}

struct ConversationView: View {
    @Environment(\.selectText) private var selectText
    let conversation: Conversation
    /// How much of the bottom something else lies over.
    let footer: Double
    var onActivity: () -> Void = {}
    @State private var keeper = ScrollKeeper()
    @State private var isAtEnd = true
    @State private var selected: Selected?

    private struct Selected: Identifiable {
        let id = UUID()
        let text: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if conversation.hasOlder { OlderEntries(conversation: conversation) }
                TimelineRows(conversation: conversation)
                if let working = conversation.working {
                    WorkingView(working: working).padding(.top, 8)
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background { ScrollKeeperPlace(keeper: keeper) }
        }
        .contentMargins(.bottom, footer, for: .scrollContent)
        .contentMargins(.bottom, footer, for: .scrollIndicators)
        .modifier(HandheldScrolling())
        .mask { FadingEnd(footer: footer) }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height + geometry.contentInsets.bottom
                - ScrollKeeper.slack
        } action: { _, isAtEnd in
            self.isAtEnd = isAtEnd
            if isAtEnd { conversation.release() }
        }
        .background { ScrollKeeperPlace(keeper: keeper, isBehind: true) }
        .onScrollPhaseChange { _, phase in
            if phase.isScrolling { onActivity() }
        }
        .onChange(of: conversation.phase, initial: true) { _, phase in
            if phase == .ready { onActivity() }
        }
        .onChange(of: conversation.sentCount) { keeper.goToEnd() }
        .overlay(alignment: .bottom) {
            if !isAtEnd {
                EndButton(isRunning: conversation.working != nil, action: keeper.goToEnd)
                    .padding(.bottom, footer + 12)
                    .transition(.scale(0.6).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: isAtEnd)
        .overlay {
            if conversation.phase == .loading { ProgressView().padding(.bottom, footer) }
        }
        .environment(\.selectText, SelectTextAction { selected = Selected(text: $0) })
        .sheet(item: $selected) { TextSelectionSheet(text: $0.text) }
        .task {
            keeper.takeGrowth = conversation.takeGrowth
            await conversation.follow()
        }
        .accessibilityIdentifier("conversation")
    }
}

private struct TimelineRows: View {
    let conversation: Conversation

    var body: some View {
        let entries = conversation.entries
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            EntryView(
                entry: entry,
                isLast: isLast(entry, before: index + 1 < entries.count ? entries[index + 1] : nil)
            )
            .padding(.top, index > 0 ? entry.row.gap(after: entries[index - 1].row) : 0)
        }
    }

    /// Whether an answer ends what the agent had to say.
    private func isLast(_ entry: Conversation.Entry, before next: Conversation.Entry?) -> Bool {
        guard case .answer = entry.row else { return false }
        guard let next else { return conversation.working == nil }
        return if case .message = next.row { true } else { false }
    }
}

/// Reads its entry by itself, so that a change draws only this one again.
private struct EntryView: View {
    let entry: Conversation.Entry
    let isLast: Bool

    var body: some View { TimelineRowView(row: entry.row, isLast: isLast) }
}

/// Loads the entries before the first one while it can be seen.
private struct OlderEntries: View {
    private struct Need: Equatable {
        var isVisible: Bool
        var first: String?
    }

    let conversation: Conversation
    @State private var isVisible = false

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .opacity(conversation.isLoadingOlder ? 1 : 0)
            .frame(maxWidth: .infinity, minHeight: 32)
            .onScrollVisibilityChange(threshold: 0.1) { isVisible = $0 }
            .task(id: Need(isVisible: isVisible, first: conversation.entries.first?.id)) {
                guard isVisible else { return }
                // What just came in may still be moving this out of sight.
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { await conversation.loadOlder() }
            }
            .accessibilityLabel("Loading earlier messages")
    }
}

/// What the agent is at right now.
private struct WorkingView: View {
    @Environment(Conversation.self) private var conversation
    let working: TimelineEngine.Working
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                conversation.willUnfold()
                isOpen.toggle()
            } label: {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(working.label).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1)
                        .modifier(Pulsing(isOn: true))
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 28)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(working.details == nil)
            if isOpen, let details = working.details {
                MessageTextView(text: MessageText(details), isQuiet: true).padding(.leading, 28)
            }
        }
        .accessibilityIdentifier("working")
    }
}

/// Lets the messages fade out under the bar, and put the keyboard away.
private struct HandheldScrolling: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    TapGesture().onEnded {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    })
        #endif
    }
}

/// Has the messages fade out where something lies over them, for that to stay
/// readable.
private struct FadingEnd: View {
    let footer: Double
    private static let length = 28.0

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
            if footer > 0 {
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.length)
                Color.clear.frame(height: max(0, footer - Self.length / 2))
            }
        }
        // The footer is measured from the view's own end, above any keyboard.
        .ignoresSafeArea(.container, edges: footer > 0 ? [.top, .horizontal] : .all)
    }
}

/// Goes back to the end, and tells that there's something going on there.
private struct EndButton: View {
    let isRunning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Go to the latest message", systemImage: "arrow.down")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .modifier(Floating())
        .overlay(alignment: .topTrailing) {
            if isRunning { Circle().fill(.tint).frame(width: 10, height: 10) }
        }
    }

    private struct Floating: ViewModifier {
        func body(content: Content) -> some View {
            #if os(visionOS)
                content.glassBackgroundEffect(in: .circle).hoverEffect()
            #else
                content.glassEffect(.regular.interactive(), in: .circle)
            #endif
        }
    }
}
