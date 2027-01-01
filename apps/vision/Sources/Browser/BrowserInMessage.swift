import SwiftUI

/// The browser an agent uses without a window, live in its message. Elsewhere, as on cards,
/// nobody could ask for it.
struct BrowserInMessage: View {
    @Environment(Conversation.self) private var conversation: Conversation?
    let session: String

    var body: some View {
        if let conversation {
            BrowserCard(
                conversation: conversation,
                place: .init(
                    server: conversation.session.profile.id, threadID: conversation.threadID, session: session)
            )
            .id(session)
        } else {
            Label("Browser", systemImage: BrowserCard.symbol).font(.subheadline).foregroundStyle(Shade.softWords)
        }
    }
}

/// What it shows in small, below its name. Until there's a picture it's only the name: most in a
/// thread are long gone, and have none.
struct BrowserCard: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.scenePhase) private var scene
    let conversation: Conversation
    @State private var feed: BrowserFeed
    @State private var isInView = false
    @State private var isOpen = false
    @Namespace private var space

    static let symbol = "globe"
    /// How high the name is at the standard text size.
    nonisolated static let bar = 44.0
    #if os(visionOS)
        /// The page takes less than all of it there.
        private static let most = 520.0
    #else
        private static let most = 420.0
    #endif
    #if !os(visionOS)
        /// Enough for a page of the usual shape to go from edge to edge.
        private static let tallest = 280.0
    #endif

    init(conversation: Conversation, place: BrowserFeed.Place) {
        self.conversation = conversation
        _feed = State(initialValue: BrowserFeeds.feed(place))
    }

    var body: some View {
        let width = min(column.width, Self.most)
        Button { isOpen = true } label: {
            VStack(spacing: 0) {
                name
                #if os(visionOS)
                    BrowserTunnel(feed: feed, width: width)
                #else
                    if let picture = feed.frame?.picture, let shape = feed.shape {
                        Divider()
                        Image(uiImage: picture).resizable().scaledToFit()
                            .accessibilityIgnoresInvertColors()
                            .opacity(feed.phase == .live ? 1 : 0.6)
                            .frame(width: width, height: min(Self.tallest, width / max(shape, 0.1)))
                    }
                #endif
            }
            .frame(width: width)
            .background(Shade.paper)
            .clipShape(GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .contentShape(GalleryCard.shape)
            .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .disabled(feed.frame == nil)
        .grows("browser", isOpen: isOpen, in: space)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(feed.phase.words)
        .accessibilityAddTraits(feed.frame == nil ? [] : .isButton)
        .accessibilityAction { if feed.frame != nil { isOpen = true } }
        .accessibilityIdentifier("browser")
        .onScrollVisibilityChange(threshold: 0.01) { isInView = $0 }
        // The large one asks for itself.
        .task(id: isWatched) {
            if isWatched { await feed.follow(.thumbnail, conversation.asksBrowser) }
        }
        .presentsCover(isPresented: $isOpen) {
            BrowserScreen(feed: feed, send: conversation.asksBrowser).grown(from: "browser", in: space)
        }
        .holdsRow(isOpen)
    }

    private var isWatched: Bool { isInView && !isOpen && scene != .background && !conversation.waits }

    private var spoken: String {
        ["Browser", feed.frame?.name, feed.frame?.host].compactMap(\.self).joined(separator: ", ")
    }

    private var name: some View {
        HStack(spacing: 8) {
            Image(systemName: Self.symbol).foregroundStyle(.secondary)
            Text(feed.frame?.name ?? feed.frame?.host ?? "Browser").lineLimit(1)
            Spacer(minLength: 8)
            Text(feed.phase.words).foregroundStyle(Shade.softWords).fixedSize()
        }
        .font(.subheadline)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 8)
        .frame(minHeight: Self.bar)
    }
}

extension BrowserFeed.Phase {
    fileprivate var words: String {
        switch self {
        case .connecting: ""
        case .live: "Live"
        case .ended: "Ended"
        case .unavailable: "Unavailable"
        }
    }
}

extension Conversation {
    fileprivate var asksBrowser: BrowserFeed.Send {
        let session = session
        return { try await ThreadBoard.send($0, session) }
    }
}

/// The same as large as the window, and sharper. Two fingers go closer.
private struct BrowserScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    let feed: BrowserFeed
    let send: BrowserFeed.Send
    @State private var isClose = false

    var body: some View {
        NavigationStack {
            ZStack {
                if let picture = feed.frame?.picture {
                    // Not in front, or it would look for words in each of them.
                    ZoomingPicture(picture: picture, isInFront: false, onZoom: { isClose = $0 })
                        .opacity(feed.phase == .live ? 1 : 0.6)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel(feed.frame?.name ?? "Browser")
                        .accessibilityIdentifier("large-browser")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(feed.frame?.name ?? "Browser")
            .navigationBarTitleDisplayMode(.inline)
            #if os(iOS)
                .navigationSubtitle(
                    [feed.frame?.host, feed.phase.words].compactMap(\.self).filter { !$0.isEmpty }
                        .joined(separator: " · "))
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("close-browser")
                }
            }
        }
        .interactiveDismissDisabled(isClose)
        .accessibilityAction(.escape) { dismiss() }
        .task(id: scene == .background) {
            if scene != .background { await feed.follow(.full, send) }
        }
    }
}
