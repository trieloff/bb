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
                    if let card = shell.card, card.isOpen, !isCrowded(state) {
                        DecisionBar(card: card) {
                            composer.requestFocus(false)
                            shell.isShowingCard = true
                        }
                        .modifier(ThreadDecisionAnchor(shell: shell))
                    }
                    // With a place of their own, they're about to go there.
                    ForEach(shell.notices.state.frame == nil ? shell.notices.state.cards : []) {
                        card in
                        if card.isAlert == true || !isCrowded(state) {
                            NoticeCard(notices: shell.notices, notice: card)
                        }
                    }
                    if !isCrowded(state) {
                        WorkBar(shell: shell, conversation: shell.conversation.current)
                    }
                    TalkBar(talk: shell.talk) { composer.requestFocus(false) }
                    box(state)
                        .onGeometryChange(for: Double.self) {
                            $0.frame(in: .named(Self.space)).minY
                        } action: {
                            composer.setLead($0)
                        }
                    if let footer = state.footer, shell.ask == nil {
                        // Closer to the box than what stands on it.
                        ComposerFooter(shell: shell, footer: footer).padding(.top, -6)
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
        if let ask = shell.ask, let conversation = shell.conversation.current {
            // Nothing of the window's environment gets here.
            AskCard(shell: shell, pending: conversation.pending, ask: ask)
                .environment(shell.model)
                .environment(conversation)
        } else {
            ComposerBox(composer: composer, state: state)
        }
    }

    /// On a phone what is being written needs the room above the keyboard.
    private func isCrowded(_ state: PageComposer.State) -> Bool {
        composer.isEditing && state.isCompact
    }
}

/// The app's own message box. While it's idle on a narrow page it's a single
/// line; writing, or a wider page, opens it up to show the page's other buttons.
struct ComposerBox: View {
    @ScaledMetric(relativeTo: .body) private var side = ButtonSize.side
    let composer: PageComposer
    let state: PageComposer.State

    var body: some View {
        content(state)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(state.voice == nil ? 1 : 0)
            .accessibilityHidden(state.voice != nil)
            .overlay {
                if let voice = state.voice {
                    RecordingBar(composer: composer, voice: voice, side: side)
                }
            }
            .floats(in: .rect(cornerRadius: side / 2 + (isOpen(state) ? 8 : 7)))
            .onDrop(of: [.image, .pdf, .fileURL], isTargeted: nil) { providers in
                composer.attach(providers)
                return true
            }
            .disabled(state.isDisabled)
    }

    private func isOpen(_ state: PageComposer.State) -> Bool {
        composer.isEditing || !state.isCollapsed
    }

    private func content(_ state: PageComposer.State) -> some View {
        let isOpen = isOpen(state)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(state.notices) { NoticeRow(composer: composer, notice: $0) }
            if isOpen, !state.attachments.isEmpty {
                AttachmentStrip(composer: composer, attachments: state.attachments)
            }
            HStack(alignment: .bottom, spacing: 4) {
                if !isOpen, state.attachmentCount > 0 {
                    Label("\(state.attachmentCount)", systemImage: "paperclip")
                        .labelIconToTitleSpacing(2)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(height: side)
                        .padding(.vertical, 3)
                        .accessibilityLabel("\(state.attachmentCount) attachments")
                }
                ComposerText(
                    composer: composer, draft: composer.draft,
                    focusRequest: composer.focusRequest, placeholder: state.placeholder,
                    isEditable: !state.isLocked, isCollapsed: !isOpen,
                    maximumHeight: max(60, min(280, composer.room * 0.36)))
                if !isOpen { SendButtons(composer: composer, state: state, side: side) }
            }
            .padding(.leading, 18)
            .padding(.trailing, isOpen ? 18 : 6)
            .padding(.vertical, isOpen ? 2 : 4)
            if let error = state.error, isOpen {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 4)
            }
            if isOpen {
                HStack(spacing: ButtonSize.gap) {
                    ForEach(composer.controls.filter { $0.kind != .voice }) { control in
                        if control.id == firstOnTheRight { Spacer(minLength: 4) }
                        ControlButton(composer: composer, control: control, side: side)
                    }
                    if firstOnTheRight == nil { Spacer(minLength: 4) }
                    SendButtons(composer: composer, state: state, side: side)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
        }
    }

    /// What names a choice, such as the model, stays beside the plus button.
    /// The rest, which plugins add, goes to the buttons that send.
    private var firstOnTheRight: String? {
        composer.controls.first { $0.kind == .other && $0.label == nil }?.id
    }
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
                ControlButton(composer: composer, control: $0, side: ButtonSize.side)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }

    private var named: [PageComposer.Control] { notice.controls.filter { $0.label != nil } }
    /// The one that removes it, which goes last.
    private var others: [PageComposer.Control] { notice.controls.filter { $0.label == nil } }
}

/// The microphone, and the button that sends or stops.
private struct SendButtons: View {
    let composer: PageComposer
    let state: PageComposer.State
    let side: Double

    var body: some View {
        HStack(spacing: ButtonSize.gap) {
            if let voice = state.controls.first(where: { $0.kind == .voice }) {
                ControlButton(composer: composer, control: voice, side: side)
            }
            AnchoredView { frame in
                Button {
                    composer.submit()
                } label: {
                    Group {
                        if submit.isBusy == true {
                            ProgressView().tint(Color.onLabel)
                        } else {
                            Image(systemName: symbol)
                                .font(.system(size: side * 0.46, weight: .semibold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .foregroundStyle(Color.onLabel)
                    .frame(width: side, height: side)
                    .background(Color(uiColor: .label).opacity(isEnabled ? 1 : 0.3), in: .circle)
                    .lightsUp(in: .circle)
                    .padding(ButtonSize.margin)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    LongPressGesture().onEnded { _ in
                        if submit.hasOptions == true { composer.openOptions(at: frame()) }
                    }
                )
                .disabled(!isEnabled)
                .accessibilityLabel(submit.title)
                .accessibilityIdentifier("send-message")
                .accessibilityAction(named: "Send options") {
                    if submit.hasOptions == true { composer.openOptions(at: frame()) }
                }
            }
        }
    }

    private var submit: PageComposer.Control { state.submit }

    private var isEnabled: Bool {
        submit.isBusy != true && (!submit.isDisabled || composer.hasText)
    }

    private var symbol: String {
        if composer.hasText { return "arrow.up" }
        return switch submit.kind {
        case .voice: "microphone"
        case .stop: "stop.fill"
        default: "arrow.up"
        }
    }
}

/// One of the page's buttons.
struct ControlButton: View {
    let composer: PageComposer
    let control: PageComposer.Control
    let side: Double
    var font = Font.subheadline

    var body: some View {
        AnchoredView { frame in
            Button {
                composer.press(control, at: frame())
            } label: {
                HStack(spacing: 5) {
                    ControlIcon(control: control, side: control.label == nil ? side * 0.5 : iconSide)
                    if let label = control.label {
                        Text(label).font(font).lineLimit(1)
                        if control.isMenu {
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .foregroundStyle(control.isOn ? Color.accentColor : Color(uiColor: .secondaryLabel))
                .padding(.horizontal, control.label == nil ? 0 : 8)
                .frame(minWidth: side, minHeight: side)
                .lightsUp(in: .capsule)
                .padding(ButtonSize.margin)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(control.isDisabled)
            .accessibilityLabel(control.title)
            .accessibilityValue(control.label ?? "")
            .accessibilityAddTraits(control.isOn ? .isSelected : [])
        }
    }

    /// Beside smaller text it is smaller as well.
    private var iconSide: Double { side * (font == .subheadline ? 0.5 : 0.44) }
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
            HStack(spacing: 8) {
                ForEach(attachments) { attachment in
                    tile(attachment)
                        .overlay {
                            if attachment.isUploading { ProgressView() }
                        }
                        .overlay(alignment: .topTrailing) {
                            if !attachment.isUploading { removal(attachment) }
                        }
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .padding(.top, 12)
    }

    private func tile(_ attachment: PageComposer.Attachment) -> some View {
        Button {
            composer.openAttachment(attachment)
        } label: {
            Group {
                if let image = attachment.picture?.image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 60)
                } else {
                    Label(attachment.name, systemImage: "doc")
                        .font(.subheadline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.leading, 12)
                        .padding(.trailing, 30)
                        .frame(maxWidth: 220)
                        .frame(height: 60)
                        .background(.quaternary)
                }
            }
            .opacity(attachment.isUploading ? 0.4 : 1)
            .clipShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(attachment.name)
    }

    private func removal(_ attachment: PageComposer.Attachment) -> some View {
        Button {
            composer.press(attachment.id)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.6))
                .font(.system(size: 18))
                .padding(5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(attachment.name)")
    }
}

/// Takes the box's place while the page records.
private struct RecordingBar: View {
    let composer: PageComposer
    let voice: PageComposer.Voice
    let side: Double

    var body: some View {
        HStack(spacing: 6) {
            button("Cancel recording", "xmark", .quaternary, .primary) {
                composer.press(voice.cancel)
            }
            if voice.isTranscribing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Transcribing…").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            } else {
                Waveform(levels: composer.levels)
                    .frame(maxWidth: .infinity, maxHeight: 28)
                    .accessibilityLabel("Recording")
                button("Stop and add to draft", "checkmark", .quaternary, .primary) {
                    composer.press(voice.insert)
                }
                button(
                    "Send voice input", "arrow.up", Color(uiColor: .label), Color.onLabel
                ) { composer.press(voice.send) }
            }
        }
        .padding(.horizontal, 6)
    }

    private func button(
        _ title: String, _ symbol: String, _ fill: some ShapeStyle, _ colour: some ShapeStyle,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: side * 0.42, weight: .semibold))
                .foregroundStyle(colour)
                .frame(width: side, height: side)
                .background(fill, in: .circle)
                .lightsUp(in: .circle)
                .padding(ButtonSize.margin)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private struct Waveform: View {
    let levels: [Double]

    var body: some View {
        Canvas { context, size in
            let step = 5.0
            let count = Int(size.width / step)
            for (index, level) in levels.suffix(count).reversed().enumerated() {
                let height = max(3, size.height * min(1, level * 2.5))
                let bar = CGRect(
                    x: size.width - Double(index + 1) * step, y: (size.height - height) / 2,
                    width: 3, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .foreground)
            }
        }
    }
}
