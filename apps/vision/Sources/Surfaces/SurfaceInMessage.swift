import SwiftUI

extension EnvironmentValues {
    /// The message a surface stands in, for its server to remember what was sent from it.
    @Entry var surfaceMessage: String?
}

/// A surface with what there is to say about it.
struct SurfaceView: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model: AppModel?
    let surface: SurfaceModel
    /// Once there was something to say about its parts, the line stays. Else all below would
    /// jump while a slider moves.
    @State private var lastWords: String?

    private var words: String? {
        if surface.calls.isSlow { return "Calculating…" }
        return surface.text.hasMissing || surface.calls.hasFailed ? "Part of this can’t be shown." : nil
    }

    var body: some View {
        let words = words
        VStack(alignment: .leading, spacing: 8) {
            if let root = surface.root { SurfaceNode(node: root) }
            if let line = words ?? lastWords {
                SurfaceNote(words: line)
                    .modifier(Pulsing(isOn: surface.calls.isSlow))
                    .opacity(words == nil ? 0 : 1)
                    .accessibilityHidden(words == nil)
            }
            if let remark = surface.remark {
                let ending = model?.board.ending ?? .archived
                let words = remark.words(ending)
                SurfaceNote(words: words, symbol: remark == .isArchived ? ending.symbol : nil)
                    .onAppear { AccessibilityNotification.Announcement(words).post() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // All of its height, whatever there's room for. See FoldedTests.
        .fixedSize(horizontal: false, vertical: true)
        .environment(surface)
        .onChange(of: words, initial: true) { if let now = $1 { lastWords = now } }
        .onChange(of: conversation.working == nil) { _, isDone in if isDone { surface.agentIsDone() } }
        .task { await surface.restore() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("surface")
    }
}

/// Something short in the place of what can't be shown.
struct SurfaceNote: View {
    let words: String
    var symbol: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
            Text(words)
        }
        .font(.subheadline)
        .foregroundStyle(Shade.softWords)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What came of reading one.
@MainActor
@Observable
final class SurfaceReading {
    enum State {
        case made(SurfaceModel)
        case broken
    }

    private(set) var state: State?
    @ObservationIgnored private var source: String?

    /// Reads it away from the main thread, unless it's the one that's here.
    func read(
        _ source: String, most: Int = SurfaceText.Limit.message, place: SurfacePlace?, environmentID: String?,
        send: @escaping (ThreadBoard.Request) async throws -> Data
    ) async {
        guard source != self.source else { return }
        let text = await Self.text(source, most)
        guard !Task.isCancelled else { return }
        self.source = source
        if let text, let model = try? SurfaceModel(text, place: place, environmentID: environmentID, send: send) {
            // Its first values are there with it.
            if text.calls != nil { await model.calls.settle(within: .milliseconds(150)) }
            // A newer one may have come in the meantime.
            guard source == self.source else { return }
            state = .made(model)
        } else {
            state = .broken
        }
    }

    @concurrent
    private static func text(_ source: String, _ most: Int) async -> SurfaceText? {
        try? SurfaceText(source, most: most, check: SurfaceCatalog.check)
    }
}

/// How high surfaces were, for a thread that opens again to have its room right away.
struct SurfaceHeights {
    static let first = 220.0
    static let most = 200
    @MainActor static var shared = Self()

    private var known: [SurfacePlace: Double] = [:]
    /// Which came first, and is forgotten first.
    private var order: [SurfacePlace] = []

    subscript(place: SurfacePlace?) -> Double? {
        get { place.flatMap { known[$0] } }
        set {
            guard let place, let newValue else { return }
            if known.updateValue(newValue, forKey: place) == nil { order.append(place) }
            if order.count > Self.most { known[order.removeFirst()] = nil }
        }
    }
}

/// One that's written in a message. Other texts, as those on cards, have no thread around
/// them that it could be from.
struct SurfaceInMessage: View {
    @Environment(Conversation.self) private var conversation: Conversation?
    let source: String
    let index: Int

    var body: some View {
        if let conversation {
            SurfaceInThread(conversation: conversation, source: source, index: index)
        } else {
            SurfaceNote(words: "Can’t be shown.")
        }
    }
}

/// It's only made once the person comes near.
private struct SurfaceInThread: View {
    @Environment(\.surfaceMessage) private var message
    let conversation: Conversation
    let source: String
    let index: Int
    @State private var reading = SurfaceReading()
    @State private var nearness = Nearness.far

    private var place: SurfacePlace? {
        message.map { .init(threadID: conversation.threadID, messageID: $0, index: index) }
    }

    var body: some View {
        let place = place
        Group {
            switch reading.state {
            case .made(let surface):
                SurfaceView(surface: surface)
                    .id(ObjectIdentifier(surface))
                    .onChange(of: isAwake, initial: true) { surface.calls.isAwake = $1 }
                    .onDisappear { surface.calls.isAwake = false }
                    .onAppear { surface.calls.isAwake = isAwake }
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { SurfaceHeights.shared[place] = $0 }
                    // What the person put in is only here.
                    .holdsRow(surface.isTouched, hasWriting: true)
            case .broken: SurfaceNote(words: "Can’t be shown.")
            case nil: Color.clear.frame(height: SurfaceHeights.shared[place] ?? SurfaceHeights.first)
            }
        }
        .onGeometryChange(for: Nearness.self, of: Nearness.init) { nearness = $0 }
        .task(id: Need(source: source, isNear: mayBeRead)) {
            guard mayBeRead else { return }
            let session = conversation.session
            await reading.read(
                source, place: place, environmentID: conversation.about?.environmentID
            ) { try await ThreadBoard.send($0, session) }
        }
    }

    /// Whether it may calculate: not far away, nor in a thread that nobody looks at.
    private var isAwake: Bool { nearness != .far && !conversation.waits }
    private var mayBeRead: Bool { isAwake || nearness != .far && !source.contains(/"js"/) }

    private struct Need: Equatable {
        let source: String
        let isNear: Bool
    }
}

struct SurfaceBeingWritten: View {
    @Environment(\.isBeingWritten) private var isBeingWritten

    var body: some View {
        if isBeingWritten {
            SurfaceNote(words: "Drawing…").modifier(Pulsing(isOn: true))
        } else {
            SurfaceNote(words: "Can’t be shown.")
        }
    }
}

// MARK: - In a file

/// The way to a surface beside the thread, as a link.
struct SurfaceLink: Equatable {
    let path: String
    let isInWorkspace: Bool

    private static let scheme = "bb-surface"

    /// Nil for a path that leads out of its folder.
    init?(path: String, isInWorkspace: Bool) {
        guard let path = SurfacePath.read(path) else { return nil }
        (self.path, self.isInWorkspace) = (path, isInWorkspace)
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme,
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        else { return nil }
        self.init(path: path, isInWorkspace: url.host() == "workspace")
    }

    var url: URL? {
        var address = URLComponents()
        address.scheme = Self.scheme
        address.host = isInWorkspace ? "workspace" : "storage"
        // It's read as one that an agent wrote, as an agent can write such a link too.
        address.queryItems = [.init(name: "path", value: path.replacing("%", with: "%25"))]
        return address.url
    }
}

/// Names a surface that lies in a file, and opens it beside the thread.
struct SurfaceFileRow: View {
    @Environment(\.openURL) private var openURL
    let path, title: String
    let isInWorkspace: Bool

    var body: some View {
        let link = SurfaceLink(path: path, isInWorkspace: isInWorkspace)?.url
        Button { if let link { openURL(link) } } label: {
            HStack(spacing: 12) {
                Image(systemName: "inset.filled.righthalf.rectangle").foregroundStyle(Shade.softWords)
                    .accessibilityHidden(true)
                Text(title).fontWeight(.medium).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, GalleryCard.margin)
            .padding(.vertical, 12)
            .frame(minHeight: Reach.hand + 6)
            .background(Shade.paper, in: GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .contentShape(GalleryCard.shape)
            .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .disabled(link == nil)
        .accessibilityHint("Opens beside the thread")
        .accessibilityIdentifier("surface-file")
    }
}

/// One in a file, in all the room there is.
struct SurfaceDocument: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation: Conversation?
    let source: String
    let file: SideFile
    let threadID: String
    let profile: ServerProfile
    @State private var reading = SurfaceReading()
    @State private var column = ThreadColumn()
    /// For its pictures, where the thread itself isn't on show.
    @State private var own: Conversation?
    @State private var show = PictureShow()

    private var environmentID: String? {
        switch file.place {
        case .workspace(let id, _, _), .machine(let id, _, _), .storage(let id, _): id
        case .attachment: nil
        }
    }

    var body: some View {
        Group {
            switch reading.state {
            case .made(let surface):
                if let conversation = conversation ?? own {
                    ScrollView {
                        SurfaceView(surface: surface)
                            .id(ObjectIdentifier(surface))
                            .onAppear { surface.calls.isAwake = true }
                            .onDisappear { surface.calls.isAwake = false }
                            .environment(conversation)
                            .padding(.leading, column.lead)
                            .padding(.trailing, column.trail)
                            .padding(.vertical, 16)
                    }
                    #if !os(visionOS)
                        .scrollDismissesKeyboard(.interactively)
                    #endif
                }
            case .broken:
                ContentUnavailableView("Can’t be shown.", systemImage: "macwindow")
            case nil: PatientProgress().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.threadColumn, column)
        .opensPictures(in: show)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { column = ThreadColumn(in: $0) }
        .task(id: source) { await read() }
    }

    private func read() async {
        let session = model.session(for: profile)
        if conversation == nil, own == nil {
            own = Conversation(threadID: threadID, projectID: nil, session: session)
        }
        await reading.read(
            source, most: SurfaceText.Limit.file,
            place: .init(threadID: threadID, file: file.path, text: source), environmentID: environmentID
        ) { try await ThreadBoard.send($0, session) }
    }
}
