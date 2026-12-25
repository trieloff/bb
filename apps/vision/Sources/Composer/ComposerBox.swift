import SwiftUI
import UniformTypeIdentifiers

/// The app's message box, and the card of the thread's agent on top of it.
struct ComposerArea: View {
    nonisolated private static let space = "composer"
    let shell: WebShell

    private var composer: PageComposer { shell.composer }

    var body: some View {
        if let state = composer.state {
            FloatingGroup {
                VStack(spacing: 8) {
                    if TalkBar.isOn(shell) { TalkBar(shell: shell) }
                    if !isCrowded(state) {
                        ThreadStrip(shell: shell).modifier(ThreadDecisionAnchor(shell: shell))
                    }
                    // With a place of their own, they're about to go there.
                    ForEach(shell.notices.state.frame == nil ? shell.notices.state.cards : []) {
                        card in
                        if card.isAlert == true || !isCrowded(state) {
                            NoticeCard(notices: shell.notices, notice: card)
                        }
                    }
                    if !isCrowded(state) {
                        WorkBar(shell: shell)
                    }
                    box(state)
                        .onGeometryChange(for: Double.self) {
                            $0.frame(in: .named(Self.space)).minY
                        } action: {
                            composer.setLead($0)
                        }
                    if let footer = composer.footer, footer.isNew, !footer.leading.isEmpty {
                        // Closer to the box than what stands on it.
                        PlaceRow(shell: shell, places: footer.leading).padding(.top, -6)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: Double.self) { $0.size.height } action: {
                composer.setHeight($0)
            }
        }
    }

    @ViewBuilder
    private func box(_ state: PageComposer.State) -> some View {
        if shell.askEntry != nil || shell.hasAnsweredAsk {
            EmptyView()
        } else if let ask = shell.ask, let conversation = shell.conversation.current {
            // Nothing of the window's environment gets here.
            AskCard(shell: shell, pending: conversation.pending, ask: ask)
                .environment(shell.model)
                .environment(conversation)
        } else {
            ComposerBox(shell: shell, state: state)
        }
    }

    /// On a phone what is being written needs the room above the keyboard.
    private func isCrowded(_ state: PageComposer.State) -> Bool {
        composer.isEditing && state.isCompact
    }
}

/// The app's own message box. At rest it's a single line. Writing opens it up, as
/// does what's already written or added, to show all there is to choose.
struct ComposerBox: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    let state: PageComposer.State

    private var composer: PageComposer { shell.composer }

    var body: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .opacity(state.voice == nil ? 1 : 0)
            .accessibilityHidden(state.voice != nil)
            .overlay {
                if let voice = state.voice { RecordingBar(composer: composer, voice: voice) }
            }
            .floats(in: .rect(cornerRadius: BoxSize.radius))
            .animation(reducesMotion ? nil : .snappy(duration: 0.2), value: isOpen)
            .onDrop(of: [.image, .movie, .pdf, .fileURL], isTargeted: nil) { providers in
                composer.attach(providers)
                return true
            }
            .disabled(state.isDisabled || state.isAway)
    }

    private var isOpen: Bool {
        composer.isEditing || composer.hasMessage || state.attachmentCount > 0
            || !composer.incoming.isEmpty || composer.problem != nil
            || composer.footer?.isNew == true
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.notices) { NoticeRow(composer: composer, notice: $0) }
            if let compact = state.controls.first(where: { $0.kind == .compact }) {
                CompactRow(composer: composer, control: compact)
            }
            ForEach(composer.quotes) { QuoteRow(composer: composer, quote: $0) }
            if !state.attachments.isEmpty || !composer.incoming.isEmpty {
                AttachmentStrip(composer: composer, attachments: state.attachments)
            }
            HStack(alignment: .bottom, spacing: 0) {
                if !isOpen { PlusButton(shell: shell) }
                ComposerText(
                    composer: composer, draft: composer.draft,
                    focusRequest: composer.focusRequest, insertion: composer.insertion,
                    placeholder: placeholder,
                    isEditable: !state.isLocked, isCollapsed: !isOpen,
                    maximumHeight: max(60, min(280, composer.room * 0.36))
                )
                .padding(.leading, isOpen ? 16 : hasPlus ? 2 : 16)
                .padding(.trailing, isOpen ? 16 : 0)
                .padding(.vertical, isOpen ? 0 : (BoxSize.target - 44) / 2)
                if !isOpen {
                    VoiceButton(composer: composer, state: state)
                    if state.submit.kind == .stop { SendButton(composer: composer, state: state) }
                }
            }
            .padding(.top, isOpen ? 2 : 3)
            .padding(.bottom, isOpen ? 0 : 3)
            .padding(.horizontal, isOpen ? 0 : 3)
            if let error = composer.problem ?? state.error, isOpen {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
            if isOpen {
                ComposerTools(shell: shell, state: state)
                    .padding(.horizontal, 3)
                    .padding(.bottom, 3)
            }
        }
    }

    private var hasPlus: Bool { composer.controls.contains { $0.kind == .add } }

    /// Whom the message goes to. The page only says more than that where something
    /// is special, as while a thread is being set up.
    private var placeholder: String {
        let words = state.placeholder
        guard Self.usual.contains(where: words.hasPrefix),
            let id = shell.thread?.threadID, let thread = shell.model.board.thread(id)
        else { return words }
        return "Message \(thread.title)"
    }

    private static let usual = ["Ask for a follow-up", "Ask a follow-up", "Send a follow-up"]
}

/// Something to know before sending, and what can be done about it.
private struct NoticeRow: View {
    let composer: PageComposer
    let notice: PageComposer.State.Notice

    var body: some View {
        HStack(spacing: 6) {
            ControlIcon(control: notice.says, side: 16).foregroundStyle(.secondary)
            Text(notice.says.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(named + others) {
                ControlButton(composer: composer, control: $0)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }

    private var named: [PageComposer.Control] { notice.controls.filter { $0.label != nil } }
    /// The one that removes it, which goes last.
    private var others: [PageComposer.Control] { notice.controls.filter { $0.label == nil } }
}

/// Offers to shorten what the agent reads again after a long pause, or says that
/// it's going to.
private struct CompactRow: View {
    let composer: PageComposer
    let control: PageComposer.Control

    var body: some View {
        AnchoredView { frame in
            Button {
                composer.press(control, at: frame())
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").imageScale(.small)
                    Text(control.title)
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
        }
    }
}

/// Words the message is about.
private struct QuoteRow: View {
    let composer: PageComposer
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
                    .font(.footnote.weight(.semibold))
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

/// One of the page's buttons that says what is chosen.
struct ControlButton: View {
    let composer: PageComposer
    let control: PageComposer.Control

    var body: some View {
        AnchoredView { frame in
            Button {
                composer.press(control, at: frame())
            } label: {
                HStack(spacing: 5) {
                    ControlIcon(control: control, side: control.label == nil ? 18 : 15)
                    if let label = control.label {
                        Text(label).lineLimit(1)
                        if control.isMenu {
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                                .imageScale(.small)
                        }
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(control.isOn ? Shade.link : Shade.softWords)
                .padding(.horizontal, control.label == nil ? 0 : 8)
                .frame(minWidth: BoxSize.target, minHeight: BoxSize.target)
                .contentShape(.rect)
                .lightsUp(in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(control.isDisabled)
            .accessibilityLabel(control.title)
            .accessibilityValue(control.label ?? "")
            .accessibilityAddTraits(control.isOn ? .isSelected : [])
        }
    }
}

struct ControlIcon: View {
    let control: PageComposer.Control
    let side: Double

    var body: some View {
        if let symbol {
            Image(systemName: symbol).font(.system(size: side))
        } else if let picture = control.picture?.image {
            Image(uiImage: picture).resizable().scaledToFit().frame(width: side)
        } else if control.label == nil {
            Image(systemName: "puzzlepiece.extension").font(.system(size: side))
        }
    }

    private var symbol: String? {
        switch control.kind {
        case .add: "plus"
        case .voice: "microphone"
        default: PageMenuIcon.symbol(for: control.icon)
        }
    }
}

/// Hands its content a way to tell where in the window it is, for a menu or
/// popover of the page's to open from it.
struct AnchoredView<Content: View>: View {
    @State private var frame = CGRect.zero
    @ViewBuilder let content: (@escaping () -> CGRect) -> Content

    var body: some View {
        content { frame }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

private struct AttachmentStrip: View {
    let composer: PageComposer
    let attachments: [PageComposer.Attachment]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(attachments) { attachment in
                    tile(attachment)
                        .overlay {
                            if attachment.isUploading { ProgressView() }
                        }
                        .overlay(alignment: .topTrailing) {
                            if !attachment.isUploading { removal(attachment) }
                        }
                        // The button reaches over the corner.
                        .padding(.top, 8)
                        .padding(.trailing, 8)
                }
                ForEach(composer.incoming) { file in
                    plate(file.name)
                        .opacity(0.4)
                        .overlay { ProgressView() }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Getting \(file.name) ready")
                        .accessibilityIdentifier("incoming")
                        .padding(.top, 8)
                        .padding(.trailing, 8)
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .padding(.top, 4)
    }

    private func tile(_ attachment: PageComposer.Attachment) -> some View {
        Button {
            composer.openAttachment(attachment)
        } label: {
            Group {
                if let image = attachment.picture?.image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 84, height: 58)
                } else {
                    plate(attachment.name)
                }
            }
            .opacity(attachment.isUploading ? 0.4 : 1)
            .clipShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(attachment.name)
    }

    private func plate(_ name: String) -> some View {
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

    private static func symbol(for name: String) -> String {
        let type = UTType(filenameExtension: URL(filePath: name).pathExtension)
        return type?.conforms(to: .movie) == true ? "video" : "doc"
    }

    private func removal(_ attachment: PageComposer.Attachment) -> some View {
        Button {
            composer.press(attachment.id)
        } label: {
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
        .accessibilityLabel("Remove \(attachment.name)")
    }
}
