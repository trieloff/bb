import SwiftUI

/// What the front of a piece shows. Two that compare the same look the same, so that a
/// face is only drawn again for a change.
struct SlabFace: View, @MainActor Equatable {
    enum Content: Equatable {
        case thread(title: String, line: String, picture: UIImage?)
        case picture(UIImage)
        case pull(PullRequest)
        case page(title: String, symbol: String)
        /// One in hand, live.
        case livePage(AgentPage, threadID: String, projectID: String, ServerSession)
        case waiting

        static func == (one: Self, other: Self) -> Bool {
            switch (one, other) {
            case (.thread(let a, let b, let c), .thread(let d, let e, let f)):
                a == d && b == e && c === f
            case (.picture(let a), .picture(let b)): a === b
            case (.pull(let a), .pull(let b)): a == b
            case (.page(let a, let b), .page(let c, let d)): a == c && b == d
            case (.livePage(let a, let b, _, let c), .livePage(let d, let e, _, let f)):
                a == d && b == e && c === f
            case (.waiting, .waiting): true
            default: false
            }
        }
    }

    /// An answer to give right on it.
    struct Choice: Equatable, Identifiable {
        let id, title: String
        let isMain: Bool
    }

    var content: Content
    var isBright = false
    /// Whether the app's eye looks out of it.
    var asks = false
    var choices: [Choice] = []
    /// How much larger the piece is than it's made.
    var magnification: Float = 1
    /// Not compared: it does the same for the same choice.
    var onChoose: (Choice.ID) -> Void = { _ in }

    static func == (one: Self, other: Self) -> Bool {
        one.content == other.content && one.isBright == other.isBright && one.asks == other.asks
            && one.choices == other.choices && one.magnification == other.magnification
    }

    /// Points to a meter, as the system draws what's attached.
    static let points: CGFloat = 1360

    var body: some View {
        switch content {
        case .thread(let title, let line, let picture): thread(title, line, picture)
        case .picture(let image):
            sheet {
                Image(uiImage: image).resizable().scaledToFit()
            }
        case .pull(let pull): sheet { PullFace(pull: pull, scale: scale) }
        case .page(let title, let symbol):
            sheet {
                VStack(spacing: 8 * scale) {
                    Image(systemName: symbol).font(.system(size: 30 * scale)).foregroundStyle(.gray)
                    Text(title).font(.system(size: 12 * scale, weight: .medium)).lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.black)
                .padding(10 * scale)
            }
        case .livePage(let page, let threadID, let projectID, let session):
            sheet(isLive: true) {
                HeldPage(page: page, threadID: threadID, projectID: projectID, session: session)
            }
        case .waiting: sheet { ProgressView().tint(.gray) }
        }
    }

    private var scale: CGFloat { CGFloat(magnification) }

    private func thread(_ title: String, _ line: String, _ picture: UIImage?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(2)
                .padding(.trailing, asks ? 26 : 0)
            Text(line)
                .font(.system(size: 12))
                // Paler, it can't be read on a bright one.
                .opacity(isBright ? 1 : 0.85)
                .lineLimit(choices.isEmpty && picture == nil ? 7 : 4)
            Spacer(minLength: 0)
            if !choices.isEmpty {
                ForEach(choices) { choice in
                    Button { onChoose(choice.id) } label: {
                        Text(choice.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .foregroundStyle(choice.isMain ? .white : Self.ink)
                            .background(Self.ink.opacity(choice.isMain ? 0.9 : 0.14), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .buttonBorderShape(.capsule)
                    .hoverEffect()
                }
            } else if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
                    .frame(width: Self.width(of: Shelf.slab) - 20, height: 78)
                    .clipShape(.rect(cornerRadius: 6))
            }
        }
        .foregroundStyle(isBright ? Self.ink : .white)
        .padding(10)
        .frame(
            width: Self.width(of: Shelf.slab), height: CGFloat(Shelf.slab.y) * Self.points,
            alignment: .topLeading)
        // The solid behind it takes the tap, unless there's something to press.
        .allowsHitTesting(!choices.isEmpty)
        .accessibilityHidden(choices.isEmpty)
    }

    private func sheet(isLive: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(
                width: (Self.width(of: Shelf.sheet) - 8) * scale,
                height: (CGFloat(Shelf.sheet.y) * Self.points - 8) * scale
            )
            .background(.white)
            .clipShape(.rect(cornerRadius: 6 * scale))
            .environment(\.colorScheme, .light)
            .allowsHitTesting(isLive)
            .accessibilityHidden(!isLive)
    }

    private static func width(of size: SIMD3<Float>) -> CGFloat { CGFloat(size.x) * points }
    fileprivate static let ink = Color(red: 0.09, green: 0.16, blue: 0.18)
}

/// A pull request on a sheet.
private struct PullFace: View {
    let pull: PullRequest
    let scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 5 * scale) {
            Label {
                Text(verbatim: "#\(pull.number)")
            } icon: {
                Image(systemName: "arrow.triangle.pull").foregroundStyle(color)
            }
            .font(.system(size: 13 * scale, weight: .semibold))
            Text(pull.title).font(.system(size: 12 * scale, weight: .medium)).lineLimit(3)
            Spacer(minLength: 0)
            Text(pull.standing).font(.system(size: 11 * scale)).foregroundStyle(color).lineLimit(1)
        }
        .foregroundStyle(.black)
        .padding(10 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Dark enough for white paper.
    private var color: Color {
        switch pull.status?.tone {
        case .problem: Color(red: 0.7, green: 0.15, blue: 0.12)
        case .ready: Color(red: 0.1, green: 0.45, blue: 0.27)
        case .waiting, nil: Color(white: 0.38)
        }
    }
}

/// A coordinator's name along the edge, as on a book.
struct SpineText: View, @MainActor Equatable {
    let title: String
    let length: Float
    let isBright: Bool

    var body: some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(isBright ? SlabFace.ink : .white)
            .lineLimit(1)
            .frame(width: CGFloat(length) * SlabFace.points - 16, height: 14, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A page an agent made, running.
private struct HeldPage: View {
    let page: AgentPage
    let threadID, projectID: String
    let session: ServerSession
    @State private var shown: Shown?

    private enum Shown {
        case page(document: String, theme: String)
        case text(MessageText)
        case failure(String)
    }

    var body: some View {
        ZStack {
            switch shown {
            case .page(let document, let theme):
                ScrollView { AgentPageFrame(document: document, theme: theme) { height = $0 }
                    .frame(height: height) }
            case .text(let text):
                ScrollView { MessageTextView(text: text).padding(20) }
                    .environment(conversation)
            case .failure(let reason):
                Text(reason).foregroundStyle(.secondary).padding(20)
            case nil: ProgressView().tint(.gray)
            }
        }
        .task { await load() }
    }

    @State private var height = 400.0
    @State private var conversation: Conversation

    init(page: AgentPage, threadID: String, projectID: String, session: ServerSession) {
        self.page = page
        self.threadID = threadID
        self.projectID = projectID
        self.session = session
        _conversation = State(
            initialValue: Conversation(threadID: threadID, projectID: projectID, session: session))
    }

    private func load() async {
        switch await conversation.content(of: page) {
        case .failure(let reason): shown = .failure(reason)
        case .text(let text): shown = .text(text)
        case .page(let html, let base):
            // The sheet it lies on is white.
            let look = PageLook.Look(isDark: false).json
            do {
                let engine = try TimelineEngine()
                let document = try await engine.pageDocument(html, base: base, look: look)
                shown = .page(document: document, theme: try await engine.pageTheme(look))
            } catch {
                shown = .failure(error.localizedDescription)
            }
        }
    }
}
