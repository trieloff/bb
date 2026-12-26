import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The app's message box, with all that stands on it: what goes on around its
/// thread, and what the agent wants to know, which has the box's place.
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
    }

    @Environment(\.horizontalSizeClass) private var widthClass
    let shell: WebShell
    let place: Place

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
        VStack(spacing: 8) {
            FloatingGroup {
                VStack(spacing: 8) {
                    if isOnShow { around }
                    #if os(visionOS)
                        content
                    #else
                        content.modifier(HoldsSuggestions(composer: composer))
                    #endif
                }
            }
            #if os(visionOS)
                // Two layers above the messages would be one too many to read.
                .modifier(HoldsSuggestions(composer: composer))
            #endif
            if isOnShow, let left = shell.leftBox { Color.clear.frame(height: left.height) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .task(id: Subject(place: place, about: conversation?.about)) { await composer.readOptions() }
        .task(id: sharing) { if shell.phase == .ready { await composer.meetPage() } }
        .onChange(of: isOnShow && shell.box.state?.layers.isEmpty == false) { _, isCovered in
            composer.follow(.page, isOpen: isCovered)
        }
    }

    private var conversation: Conversation? { composer.conversation() }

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

    // MARK: - Above it

    @ViewBuilder
    private var around: some View {
        if TalkBar.isOn(shell) { TalkBar(shell: shell) }
        if place == .newThread {
            PageCards(notices: shell.notices, isCrowded: isCrowded)
        } else {
            ThreadStrip(shell: shell, isCrowded: isCrowded)
        }
    }

    /// On a phone what is being written needs the room above the keyboard.
    private var isCrowded: Bool {
        composer.isEditing && widthClass == .compact && !shell.inbox.unfolds
    }

    // MARK: - The box

    @ViewBuilder
    private var content: some View {
        if conversation?.about?.isArchived == true {
            // Nothing more can be said there.
            EmptyView()
        } else if isOnShow, shell.askEntry != nil || shell.hasAnsweredAsk || shell.isPageAsking {
            EmptyView()
        } else if isOnShow, let ask = shell.ask, let conversation {
            // Nothing of the window's environment gets here.
            AskCard(shell: shell, pending: conversation.pending, ask: ask)
                .environment(shell.model)
                .environment(conversation)
        } else {
            // The place may change below it, as from one thread to the next. The
            // system's views in it stay with the composer they were made for.
            WritingBox(shell: shell, composer: composer, placeholder: placeholder)
                .id(ObjectIdentifier(composer))
        }
    }

    private var placeholder: String {
        guard case .thread(let thread) = place else {
            return composer.start?.makesCoordinator == true ? "Add to the brief" : "Ask anything"
        }
        return shell.model.board.title(of: thread).map { "Message \($0)" } ?? "Message"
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
}

/// Where the message is written: one row, whether someone writes or not. It only
/// grows with the lines, and with what goes along above them.
private struct WritingBox: View {
    let shell: WebShell
    let composer: Composer
    let placeholder: String

    var body: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .floats(in: .rect(cornerRadius: BoxSize.radius))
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
            if !composer.attachments.isEmpty || !composer.uploads.isEmpty {
                AttachmentStrip(composer: composer)
            }
            if let problem = composer.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            HStack(alignment: .bottom, spacing: 0) {
                PlusButton(shell: shell, composer: composer)
                ComposerText(
                    composer: composer, shown: composer.shown,
                    focusRequest: composer.focusRequest, insertion: composer.insertion,
                    placeholder: placeholder, maximumHeight: shell.room * 0.36
                )
                .padding(.horizontal, 2)
                .padding(.vertical, (BoxSize.target - Reach.hand) / 2)
                SendButton(shell: shell, composer: composer)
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
                Text(
                    composer.keepsHistory
                        ? "Reads \(tokens.formatted(.number.notation(.compactName))) tokens again"
                        : "Compacts first"
                )
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 16)
            .frame(minHeight: BoxSize.target)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: BoxSize.radius))
        }
        .buttonStyle(.plain)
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

private struct AttachmentStrip: View {
    let composer: Composer
    /// The one the person looks at.
    @State private var file: URL?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(composer.attachments) { attachment in
                    tile(attachment).modifier(
                        Removable(name: attachment.name) { composer.remove(attachment) }
                    )
                    .task { await composer.loadPicture(of: attachment) }
                }
                ForEach(composer.uploads) { upload in
                    face(upload.name, upload.picture)
                        .opacity(0.4)
                        .overlay { progress(upload) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Attaching \(upload.name)")
                        .accessibilityIdentifier("incoming")
                        .modifier(Removable(name: upload.name) { composer.remove(upload) })
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .padding(.top, 4)
        .quickLookPreview($file)
    }

    private func tile(_ attachment: MessageDraft.Attachment) -> some View {
        Button {
            Task { file = await composer.file(of: attachment) }
        } label: {
            face(attachment.name, composer.pictures[attachment.path])
        }
        .buttonStyle(.plain)
        .accessibilityLabel(attachment.name)
    }

    @ViewBuilder
    private func progress(_ upload: FileUpload) -> some View {
        if let share = upload.share, share < 1 {
            ProgressView(value: share).progressViewStyle(.linear).padding(.horizontal, 14)
        } else {
            ProgressView()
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
        return type?.conforms(to: .movie) == true ? "video" : "doc"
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
