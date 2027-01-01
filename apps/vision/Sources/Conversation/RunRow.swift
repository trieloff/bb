import SwiftUI

/// What an agent did between two things it said: its calls as little cards, and the
/// pictures it looked at.
struct RunRow: View {
    @ScaledMetric(relativeTo: .caption) private var scale = 1.0
    @Environment(\.threadColumn) private var column
    @Environment(Conversation.self) private var conversation
    let run: AgentRun
    @State private var place = Nearness.far
    @State private var opened: Opened?
    @Namespace private var space

    private struct Opened: Identifiable { let id: AgentCall.ID }

    var body: some View {
        VStack(alignment: .leading, spacing: GalleryCard.gap) {
            if !run.calls.isEmpty {
                NearGate(height: CallCard.height(scale), place: $place) {
                    GalleryStrip(
                        items: run.calls, isLive: run.isLive, beginsAtEnd: run.endsWithLook, isOneStop: true
                    ) { call in
                        CallCard.width(call, scale, in: column)
                    } card: { call in
                        CallCard(call: call, scale: scale) { opened = Opened(id: call.id) }
                            .grows(call.id, isOpen: opened?.id == call.id, in: space)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(run.calls.count == 1 ? "1 step" : "\(run.calls.count) steps")
                .accessibilityIdentifier("run")
            }
            PictureStrip(pictures: run.pictures.map { .init(source: $0.path, id: $0.id) })
        }
        .presentsSheet(item: $opened) { opened in
            if let call = run.calls.first(where: { $0.id == opened.id }) {
                CallSheet(call: call).grown(from: call.id, in: space)
            }
        }
        .holdsRow(opened != nil)
    }
}

/// A call in small, always of the same size: as what it did if that's known, or else as
/// a terminal.
struct CallCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.threadColumn) private var column
    let call: AgentCall
    let scale: Double
    let open: () -> Void
    @Environment(\.rowPlace) private var place
    @State private var latest: CallContent?
    @State private var isRead = false

    #if os(visionOS)
        private static let size = CGSize(width: 400, height: 220)
        static let bar = 44.0
    #else
        private static let size = CGSize(width: 312, height: 184)
        static let bar = 34.0
    #endif

    /// Along with the text in it, up to where there'd be nothing else to see.
    static func height(_ scale: Double) -> Double { size.height * min(max(scale, 0.9), 1.8) }

    var body: some View {
        Group {
            if look != nil || (content == nil && !isRead && call.hasLook == true && call.hasContent) {
                LookCard(call: call, look: look, scale: scale, open: open)
            } else {
                terminal
            }
        }
        .frame(width: Self.width(call, scale, in: column), height: Self.height(scale), alignment: .top)
        .task(id: Need(version: call.version, card: cardOnShow, latest: latestRow)) {
            guard call.hasContent else { return }
            if let content = await conversation.content(of: call), !Task.isCancelled {
                latest = content
            }
            isRead = true
        }
        .accessibilityIdentifier("call")
    }

    private var content: CallContent? {
        // To lay out its text takes a part of a frame, which a scroll would wait for.
        latest ?? (place?.isHurried == true ? nil : conversation.known(of: call))
    }

    /// To look at something of which only the number is known says less than the output.
    private var look: CallLook? {
        if case .github(let github) = content?.look, github.did == .seen,
            !model.board.knows(github, in: conversation.projectID)
        {
            return nil
        }
        return content?.look
    }

    private struct Need: Equatable {
        let version: String
        let card: Date?
        let latest: String?
    }

    /// What comes next wakes the thread up, which only the rows after it tell.
    private var latestRow: String? {
        guard case .snooze(let snooze) = content?.look, snooze.woke == nil else { return nil }
        return conversation.entries.last?.id
    }

    /// Once its card is gone, only the thread has what the person said to it.
    private var cardOnShow: Date? {
        guard case .decision = content?.look else { return nil }
        return model.board.card(of: conversation.threadID)?.subject.date
    }

    private var terminal: some View {
        Button(action: open) {
            VStack(spacing: 0) {
                CallTitle(call: call)
                    .padding(.horizontal, GalleryCard.margin)
                    .frame(minHeight: Self.bar)
                    .background(TerminalText.Paper.bar)
                screen
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(TerminalText.Paper.color)
            .clipShape(GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(TerminalText.Paper.edge, lineWidth: 0.5) }
            .contentShape(GalleryCard.shape)
            .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(call.title)
        .accessibilityValue(call.spokenState)
        .speaks(SpokenCard(label: call.title, value: call.spokenState, open: open))
    }

    static func width(_ call: AgentCall, _ scale: Double, in column: ThreadColumn) -> Double {
        let full = size.width * min(max(scale, 1), 1.4)
        return min(call.hasContent ? full : full * 0.7, column.width)
    }

    private var screen: some View {
        let (text, isEnd) = TerminalText.excerpt(of: call, content)
        let isMissing = isRead && content?.body == nil && call.hasContent
        return Text(
            isMissing
                ? AttributedString("Couldn’t load this")
                : text.attributed(strong: .code(.caption, isStrong: true))
        )
        .font(.code(.caption))
            .foregroundStyle(Shade.softWords)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(Screenful(isEnd: isEnd))
            .padding(.horizontal, GalleryCard.margin)
            .padding(.vertical, 8)
    }
}

/// Shows the end of what doesn't fit, or its beginning.
private struct Screenful: ViewModifier {
    let isEnd: Bool

    func body(content: Content) -> some View {
        ViewThatFits(in: .vertical) {
            content.frame(maxHeight: .infinity, alignment: .top)
            Color.clear.overlay(alignment: isEnd ? .bottomLeading : .topLeading) { content }.clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// What was called, and how it goes or went.
struct CallTitle: View {
    let call: AgentCall

    var body: some View {
        HStack(spacing: 7) {
            sign
                .font(.caption)
                .frame(minWidth: 16)
            Text(call.title)
                .font(call.isCommand ? .code(.caption) : .caption)
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                if let note = call.note { Text(note).foregroundStyle(noteShade) }
                if call.added > 0 { Text(verbatim: "+\(call.added)").foregroundStyle(ink(.green)) }
                if call.removed > 0 { Text(verbatim: "−\(call.removed)").foregroundStyle(ink(.red)) }
                if call.state == .running {
                    Text(Date(milliseconds: call.startedAt), style: .timer).foregroundStyle(Shade.softWords)
                        .accessibilityHidden(true)
                } else if let length = call.length {
                    Text(length, format: .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
                        .foregroundStyle(Shade.softWords)
                }
            }
            .font(.caption)
            .monospacedDigit()
            .fixedSize()
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private var sign: some View {
        switch call.state {
        case .running: ProgressView().controlSize(.mini)
        case .waiting: Image(systemName: Attention.Entry.Kind.approval.symbol).signed(in: .asking)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(ink(.red))
        case .stopped: Image(systemName: "stop.circle").foregroundStyle(.secondary)
        case .done:
            Image(sign: call.symbol)
                .foregroundStyle(call.tint?.color ?? .secondary)
        }
    }

    private var noteShade: Shade {
        switch call.state {
        case .failed: Shade(ink(.red))
        case .waiting: Shade(ink(.yellow))
        default: .softWords
        }
    }

    private func ink(_ ink: TerminalText.Ink) -> Color { Color(hex: ink.hex) }
}

extension AgentCall {
    var spokenState: String {
        var parts: [String] = []
        switch state {
        case .running: parts.append("Running")
        case .failed: parts.append(note == "Failed" ? "Failed" : "Failed, \(note ?? "")")
        case .waiting, .stopped: parts.append(note ?? "")
        case .done: break
        }
        if added > 0 { parts.append("\(added) added") }
        if removed > 0 { parts.append("\(removed) removed") }
        return parts.joined(separator: ", ")
    }
}

/// All of a call, to read and to copy from.
struct CallSheet: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .footnote) private var size = CodeFont.size(.footnote)
    let call: AgentCall
    @State private var text = TerminalText()
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            TerminalScreen(text: text, size: size, isEnd: call.state == .running)
                .ignoresSafeArea(edges: .bottom)
                .overlay { if isLoading { PatientProgress() } }
                .background { TerminalText.Paper.color.ignoresSafeArea() }
                .navigationTitle(call.title)
                .navigationBarTitleDisplayMode(.inline)
                // Its own alone: with a scheme for all of the sheet, what's behind it turns dark, too.
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .principal) { CallTitle(call: call) }
                    ToolbarItem(placement: .primaryAction) { CopyButton(text: text.plain).disabled(isLoading) }
                }
        }
        .environment(\.colorScheme, .dark)
        #if os(visionOS)
            .frame(minWidth: 900, minHeight: 680)
        #else
            .presentationSizing(.page)
        #endif
        .task(id: call.version) {
            let content = await conversation.content(of: call, isWhole: true)
            guard !Task.isCancelled else { return }
            text = .whole(of: call, content)
            isLoading = false
        }
    }
}

/// Takes more lines than a `Text` can, and lets one select some of them.
private struct TerminalScreen: UIViewRepresentable {
    let text: TerminalText
    let size: Double
    /// Whether to begin at the end, where the latest is.
    let isEnd: Bool

    final class Coordinator {
        var text: TerminalText?
        var size = 0.0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.textContainerInset = .init(top: 16, left: 14, bottom: 40, right: 14)
        view.alwaysBounceVertical = true
        view.accessibilityIdentifier = "large-call"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let shown = context.coordinator
        guard text != shown.text || size != shown.size else { return }
        let isFirst = shown.text?.lines.isEmpty != false
        let isAtEnd = view.contentOffset.y >= view.contentSize.height - view.bounds.height - 40
        (shown.text, shown.size) = (text, size)
        view.attributedText = text.attributed(size: size)
        if isEnd, isFirst || isAtEnd, !text.lines.isEmpty {
            view.scrollRangeToVisible(NSRange(location: view.textStorage.length - 1, length: 1))
        }
    }
}
