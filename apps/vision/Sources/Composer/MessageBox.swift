import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The app's message box. Nothing else floats at the end of a thread: what goes on
/// around it is in the box, and what the agent wants to know has the place of the
/// message there.
struct MessageBox: View {
    /// What's written there goes to a thread, or begins one.
    enum Place: Hashable, Sendable {
        case thread(ThreadReference)
        case newThread

        var id: String {
            switch self {
            case .thread(let thread): thread.threadID
            case .newThread: "new"
            }
        }

        /// Nil for one yet to begin.
        var thread: ThreadReference? { if case .thread(let thread) = self { thread } else { nil } }
    }

    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    let place: Place
    /// Where the arrow is if it's not in the box.
    var outside: SendPlace?
    @State private var known = BoxNews.Known()
    /// What the person wants to read of what the page says.
    @State private var lifted: PageNotices.Notice.ID?
    /// Where it was at the last update. Another thread has its box as it is, at once.
    @State private var settled: Scene?

    /// What has the box take another height by one step.
    private struct Shape: Equatable {
        let head: BoxNews.Subject.ID?
        let ask: String?
        let isWriting, hasAttached, hasProblem: Bool
    }

    private struct Scene: Equatable {
        let place: Place
        let isOnShow: Bool
    }

    private var composer: Composer { shell.composer(at: place) }

    /// Whether the window's page and the app's conversation are at this place.
    private var isOnShow: Bool {
        switch place {
        case .thread(let thread):
            shell.showsThread && shell.thread?.threadID == thread.threadID
        case .newThread: shell.beginsThread
        }
    }

    var body: some View {
        let content = content
        let news = isOnShow
            ? BoxNews(
                shell, at: place, isCrowded: isCrowded, isAsking: content.isAsk, hasWords: composer.hasText,
                known: known.entries(at: place), lifted: lifted) : nil
        let scene = Scene(place: place, isOnShow: isOnShow)
        let isHere = scene == settled
        VStack(spacing: 8) {
            if news?.isEmpty == false || content.isThere {
                VStack(spacing: 0) {
                    if let news, let head = news.head {
                        BoxHead(news: news, subject: head)
                        if content.isThere || !news.signs.isEmpty { hairline }
                    }
                    switch content {
                    case .nothing: EmptyView()
                    case .ask(let ask, let conversation):
                        // Nothing of the window's environment gets here.
                        AskCard(shell: shell, pending: conversation.pending, ask: ask)
                            .environment(shell.model)
                            .environment(conversation)
                            .modifier(TapsOnceSettled(for: ask.id, isNew: isHere))
                            .modifier(ComesIn(isNew: isHere))
                            .transition(.identity)
                    case .writing:
                        // The place may change below it, as from one thread to the next. The
                        // system's views in it stay with the composer they were made for.
                        WritingBox(
                            shell: shell, composer: composer, isHere: isHere, placeholder: placeholder, spoken: spoken,
                            hasArrow: outside == nil,
                            signs: news.flatMap { news in
                                news.signs.isEmpty ? nil : BoxSigns(news: news) { lifted = $0 }
                            }
                        )
                        .modifier(ComesIn(isNew: isHere))
                        .id(ObjectIdentifier(composer))
                        .transition(.identity)
                    }
                    if !content.isWriting, let news, !news.signs.isEmpty {
                        if content.isThere { hairline }
                        BoxSigns(news: news) { lifted = $0 }
                            // Another thread has its own numbers, at once.
                            .id(place)
                            .padding(3)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .modifier(BoxGround(isSolid: news?.head?.isPanel == true || content.isAsk))
                .background { BoxMark() }
                .animation(
                    isHere && !reducesMotion && !comesForward ? .place : nil,
                    value: Shape(
                        head: news?.head?.id, ask: content.askID, isWriting: content.isWriting,
                        hasAttached: composer.showsAttached, hasProblem: composer.problem != nil))
                .standsBeforeNext(of: shell, isUnfolded: news?.head?.isUnfolded == true)
                .modifier(HoldsSuggestions(composer: composer))
                .anchorPreference(key: OutsideArrow.self, value: .bounds) { box in
                    guard let outside, content.isWriting else { return nil }
                    return OutsideArrow(composer: composer, place: outside, box: box)
                }
            }
            if isOnShow, let left = shell.leftBox { Color.clear.frame(height: left.height) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: scene, initial: true) { _, scene in settled = scene }
        .onChange(of: Waiting(place: place, entries: news?.entries ?? []), initial: true) { _, waiting in
            known.note(waiting.entries, at: waiting.place)
        }
        .task(id: Subject(place: place, about: conversation?.about)) { await composer.readOptions() }
        .task(id: sharing) { if shell.phase == .ready { await composer.meetPage() } }
        .onChange(of: isOnShow && shell.box.state?.layers.isEmpty == false) { _, isCovered in
            composer.follow(.page, isOpen: isCovered)
        }
    }

    /// Whether all of it moves, as what waits next comes up. What's in it is there at once.
    private var comesForward: Bool {
        #if os(visionOS)
            shell.inbox.bringsNext
        #else
            false
        #endif
    }

    private var conversation: Conversation? { composer.conversation() }

    private struct Waiting: Equatable {
        let place: Place
        let entries: [Attention.Entry.ID]
    }

    /// Threads of one project may have all that's known about them in common.
    private struct Subject: Equatable {
        let place: Place
        let about: Conversation.About?
    }

    private struct Sharing: Equatable {
        let isReady: Bool
        let subject: Subject
    }

    private var sharing: Sharing {
        Sharing(
            isReady: shell.phase == .ready,
            subject: Subject(place: place, about: conversation?.about))
    }

    // MARK: - What's in it

    /// On a phone what is being written needs the room above the keyboard, for as long as
    /// there's a place to write.
    private var isCrowded: Bool {
        content.isWriting && composer.isEditing && widthClass == .compact && !shell.inbox.unfolds
    }

    private var hairline: some View {
        Rectangle().fill(Shade.hairline).frame(height: 0.5).accessibilityHidden(true)
    }

    private enum Content {
        /// Nothing can be said there, or something else has the place for it.
        case nothing
        case ask(ThreadAsk, Conversation)
        case writing

        var isThere: Bool { if case .nothing = self { false } else { true } }
        var isAsk: Bool { askID != nil }
        var askID: String? { if case .ask(let ask, _) = self { ask.id } else { nil } }
        var isWriting: Bool { if case .writing = self { true } else { false } }
    }

    private var content: Content {
        if conversation?.about?.isClosed == true || conversation?.phase == .gone {
            return .nothing
        }
        guard isOnShow else { return .writing }
        if shell.askEntry != nil || shell.hasAnsweredAsk || shell.isPageAsking { return .nothing }
        if let ask = shell.ask, let conversation { return .ask(ask, conversation) }
        return .writing
    }

    private var placeholder: String {
        guard case .thread = place else {
            return composer.start?.makesCoordinator == true ? "Add to the brief" : "Ask anything"
        }
        return "Message"
    }

    /// Names the thread, too, whose title is at the top for those who see it.
    private var spoken: String {
        guard case .thread(let thread) = place, let title = shell.model.board.title(of: thread)
        else { return placeholder }
        return "Message \(title)"
    }
}

/// Where the box is, for tests. As an accessibility container it would at times keep the size it
/// had with the message once a question comes, and a finger that looks for the answers below
/// that with VoiceOver finds nothing.
private struct BoxMark: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityIdentifier = "box"
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

/// The glass all of it stands on. With buttons and more to read in it, which glass isn't
/// good for, it's filled.
private struct BoxGround: ViewModifier {
    let isSolid: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: BoxSize.radius, style: .continuous)
        content
            .fixedSize(horizontal: false, vertical: true)
            // While it still grows, what's new in it would stand out over its edge.
            .clipShape(shape)
            #if !os(visionOS)
                .background(isSolid ? Color.raised : .clear, in: shape)
            #endif
            .floats(in: shape)
    }
}

extension Composer {
    /// Whether the box has a row for what goes along.
    fileprivate var showsAttached: Bool {
        (!attachments.isEmpty || !uploads.isEmpty) && !(tray.isOpen && tray.hidesAttached)
    }
}

extension WebShell {
    /// Where the page has what only it can show at its own box, if there is any.
    fileprivate var leftBox: CGRect? {
        box.state?.left?.scaled(by: webView.scrollView.zoomScale)
    }

    /// Whether the agent's question can only be answered in the page.
    fileprivate var isPageAsking: Bool { boxRole.showsAsks && box.state?.isAsking == true }

    /// What of the page lies over what the app shows, in the page's coordinates.
    var covers: [CGRect] {
        guard showsThread || beginsThread else { return [] }
        let scale = webView.scrollView.zoomScale
        let own = [box.state?.left].compactMap(\.self) + (box.state?.layers ?? [])
        return conversation.covers + own.map { $0.scaled(by: scale) }
    }
    /// Whether something of it is where the bar and the picture behind it are.
    var coversBar: Bool { covers.contains { $0.minY < 100 } }
}

/// Beside the message box, in the column of the system's bar.
struct SendPlace: Equatable {
    let edge: HorizontalEdge
    /// How far it is from the box.
    let distance: Double
}

/// The arrow of a box that has it outside. The system gives the box no touch from beyond the
/// page's edges, so what's around the page and its bars draws it.
struct OutsideArrow: PreferenceKey {
    let composer: Composer
    let place: SendPlace
    let box: Anchor<CGRect>

    static var defaultValue: OutsideArrow? { nil }

    static func reduce(value: inout OutsideArrow?, nextValue: () -> OutsideArrow?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Draws it at the height of the box's last line.
    func hasOutsideArrow(of shell: WebShell, in sky: SkyColours?, isHidden: Bool) -> some View {
        overlayPreferenceValue(OutsideArrow.self) { arrow in
            if let arrow, !isHidden {
                GeometryReader { proxy in
                    let box = proxy[arrow.box]
                    let distance = arrow.place.distance + BarColumn.button / 2
                    SendButton(shell: shell, composer: arrow.composer, isOutside: true)
                        .floats(in: .circle, isButton: true)
                        .id(ObjectIdentifier(arrow.composer))
                        .position(
                            x: arrow.place.edge == .leading ? box.minX - distance : box.maxX + distance,
                            y: box.maxY - BoxSize.radius)
                }
                .ignoresSafeArea()
                .colours(of: sky)
            }
        }
    }
}

/// Where the message is written: one row, whether someone writes or not. It only
/// grows with the lines, and with what goes along above them.
private struct WritingBox: View {
    let shell: WebShell
    let composer: Composer
    /// Whether the person was here before, so that what's new comes in.
    let isHere: Bool
    let placeholder: String
    /// What the box is called for VoiceOver.
    let spoken: String
    /// Whether the arrow is in the row.
    let hasArrow: Bool
    /// What goes on around the thread, before the arrow.
    let signs: BoxSigns?

    var body: some View {
        content
            .contentShape(.rect)
            .onDrop(of: [.image, .movie, .pdf, .fileURL], isTargeted: nil) { providers in
                composer.attach(providers)
                return true
            }
            .disabled(composer.isStarting)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let tokens = composer.tokensToCompact { CompactRow(composer: composer, tokens: tokens) }
            ForEach(composer.quotes) { QuoteRow(composer: composer, quote: $0) }
            if composer.showsAttached {
                AttachmentStrip(composer: composer).modifier(ComesIn(isNew: isHere)).transition(.identity)
            }
            if let problem = composer.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .modifier(FadesIn(isNew: isHere))
                    .transition(.identity)
            }
            HStack(alignment: .bottom, spacing: 0) {
                PlusButton(shell: shell, composer: composer)
                ComposerText(
                    composer: composer, shown: composer.shown,
                    focusRequest: composer.focusRequest, insertion: composer.insertion,
                    placeholder: placeholder, spoken: spoken, maximumHeight: shell.room * 0.36
                )
                .frame(minWidth: BoxSize.words)
                .padding(.leading, 2)
                .padding(.trailing, hasArrow || signs != nil ? 2 : 13)
                .padding(.vertical, (BoxSize.target - Reach.hand) / 2)
                // It takes what the words leave it.
                signs?.layoutPriority(1)
                if hasArrow { SendButton(shell: shell, composer: composer) }
            }
            .padding(3)
        }
    }
}

/// Says that what the agent has read is summed up before it goes on, after a long
/// pause, and lets the person choose.
private struct CompactRow: View {
    @Bindable var composer: Composer
    let tokens: Int

    var body: some View {
        Menu {
            Picker("History", selection: $composer.keepsHistory) {
                Text("Compact first").tag(false)
                Text("Keep full history").tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.right.and.arrow.up.left").imageScale(.small)
                    .accessibilityHidden(true)
                Text(
                    composer.keepsHistory
                        ? "Reads \(tokens.formatted(.number.notation(.compactName))) tokens again"
                        : "Compacts first"
                )
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 16)
            .frame(minHeight: BoxSize.target)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: BoxSize.radius))
        }
        .buttonStyle(.plain)
        // Apple Vision Pro takes no name from a menu's own label.
        .accessibilityLabel(
            composer.keepsHistory
                ? "Reads \(tokens.formatted(.number.notation(.compactName))) tokens again" : "Compacts first")
        .accessibilityIdentifier("compact-first")
    }
}

/// Words the message is about.
private struct QuoteRow: View {
    let composer: Composer
    let quote: Quote

    var body: some View {
        HStack(spacing: 0) {
            Capsule().fill(Shade.link).frame(width: 3).padding(.vertical, 10)
            Text(quote.text.replacing("\n", with: " "))
                .font(.subheadline)
                .foregroundStyle(Shade.softWords)
                .lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Quote: \(quote.text)")
            Button {
                composer.remove(quote)
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.bold())
                    .foregroundStyle(Shade.softWords)
                    .frame(width: BoxSize.target, height: BoxSize.target)
                    .contentShape(.rect)
                    .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove quote")
        }
        .padding(.leading, 16)
        .frame(minHeight: BoxSize.target)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
    }
}

/// How far something is on its way to the server.
struct UploadProgress: View {
    let upload: FileUpload

    var body: some View {
        if let share = upload.share, share < 1 {
            ProgressView(value: share).progressViewStyle(.linear).padding(.horizontal, 14)
        } else {
            ProgressView()
        }
    }
}

private struct AttachmentStrip: View {
    let composer: Composer
    /// The one the person looks at.
    @State private var file: URL?
    @State private var show = PictureShow()
    @State private var leaving = Leaving()

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(composer.attachments) { attachment in
                    tile(attachment).modifier(
                        Removable(name: attachment.name) { leaving.leave { composer.remove(attachment) } }
                    )
                    .task { await composer.loadPicture(of: attachment) }
                    .transition(Leaving.fade)
                }
                ForEach(composer.uploads) { upload in
                    face(upload.name, upload.picture)
                        .opacity(0.4)
                        .overlay { UploadProgress(upload: upload) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Attaching \(upload.name)")
                        .accessibilityIdentifier("incoming")
                        .modifier(Removable(name: upload.name) { leaving.leave { composer.remove(upload) } })
                        .transition(Leaving.fade)
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .padding(.top, 4)
        .quickLookPreview($file)
        .opensPictures(in: show)
    }

    private func tile(_ attachment: MessageDraft.Attachment) -> some View {
        Button {
            if attachment.isPicture {
                open(attachment)
            } else {
                Task { file = await composer.file(of: attachment) }
            }
        } label: {
            face(attachment.name, composer.pictures[attachment.path])
        }
        .grows(slide(attachment).id)
        .buttonStyle(.plain)
        .accessibilityLabel(attachment.name)
    }

    private func slide(_ attachment: MessageDraft.Attachment) -> PictureShow.Slide {
        .init(place: "box", source: attachment.path, label: attachment.name)
    }

    private func open(_ attachment: MessageDraft.Attachment) {
        let pictures = composer.attachments.filter(\.isPicture)
        show.open(
            slide(attachment).id, among: pictures.map(slide), look: composer.pictures[attachment.path]
        ) { [composer] source, _ in
            guard let picture = pictures.first(where: { $0.path == source }),
                let file = await composer.file(of: picture)
            else { return .unreachable }
            return .there(file, shape: 1)
        }
    }

    @ViewBuilder
    private func face(_ name: String, _ picture: UIImage?) -> some View {
        if let picture {
            Image(uiImage: picture).resizable().scaledToFill().frame(width: 84, height: 58)
                .clipShape(.rect(cornerRadius: 12))
        } else {
            Label(name, systemImage: Self.symbol(for: name))
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, 12)
                .padding(.trailing, 30)
                .frame(maxWidth: 220)
                .frame(height: 58)
                .background(.quaternary)
                .clipShape(.rect(cornerRadius: 12))
        }
    }

    private static func symbol(for name: String) -> String {
        let type = UTType(filenameExtension: URL(filePath: name).pathExtension)
        return type?.conforms(to: .movie) == true ? "video" : "document"
    }
}

/// Puts a button on the corner that takes it out of the message.
private struct Removable: ViewModifier {
    let name: String
    let remove: () -> Void

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .font(.system(size: 20))
                        .frame(width: BoxSize.target, height: BoxSize.target)
                        .contentShape(.rect)
                        .lightsUp(in: .circle)
                }
                .buttonStyle(.plain)
                .offset(x: BoxSize.target / 2 - 12, y: 12 - BoxSize.target / 2)
                .accessibilityLabel("Remove \(name)")
            }
            // The button reaches over the corner.
            .padding(.top, 8)
            .padding(.trailing, 8)
    }
}
