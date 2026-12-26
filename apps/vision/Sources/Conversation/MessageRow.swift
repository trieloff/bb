import SwiftUI

/// One entry of a conversation.
struct TimelineRowView: View {
    let row: TimelineRow
    /// Whether it ends what the agent had to say.
    var isLast = false

    var body: some View {
        switch row {
        case .message(let message): UserMessageRow(message: message)
        case .answer(let answer): AnswerRow(answer: answer, isLast: isLast)
        case .notice(let notice):
            if notice.isLetter { LetterRow(letter: notice) } else { NoticeRow(notice: notice) }
        case .activity(let activity): ActivityRow(activity: activity)
        case .run(let run): RunRow(run: run)
        case .mail(let mail): LinkStrip(letters: mail.messages).padding(.vertical, 4)
        case .divider(_, let since): NewSince(since: since)
        }
    }
}

extension TimelineRow {
    /// What the agent did stands close together, what's said apart.
    func gap(after previous: TimelineRow) -> Double {
        if previous.isLine, isLine { return 0 }
        switch (previous, self) {
        case (.message, _), (_, .message), (.divider, _), (_, .divider): return 20
        case (.answer, .answer): return 14
        default: return 8
        }
    }

    private var isLine: Bool {
        switch self {
        case .activity: true
        case .notice(let notice): !notice.isLetter
        default: false
        }
    }
}

/// What the person wrote, in a bubble on their side.
private struct UserMessageRow: View {
    @Environment(\.threadColumn) private var column
    let message: UserMessage

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            AttachmentsView(attachments: message.attachments, alignment: .trailing)
            if !message.text.source.isEmpty {
                Folded {
                    MessageTextView(text: message.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .environment(\.threadColumn, column.enclosed(by: 80))
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Shade.paper, in: .rect(cornerRadius: 20))
                .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
                .contextMenu { UserMessageMenuItems(message: message) }
                .padding(.leading, 48)
            }
            LinkStrip(text: message.text, alignment: .trailing)
            if let label = message.label {
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
        }
        .opacity(message.isPending ? 0.6 : 1)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("You")
    }
}

/// What the person just sent, before the server says that it has it.
struct EchoRow: View {
    @Environment(Conversation.self) private var conversation
    let echo: Conversation.Echo

    var body: some View {
        SentRow(text: echo.text, waits: conversation.working != nil) {
            Text("Sending…").foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("echo")
    }
}

/// What the person sent to a thread that can't go on right now, and why it can't.
struct HeldRow: View {
    @Environment(Conversation.self) private var conversation
    let message: QueuedMessage

    var body: some View {
        SentRow(text: message.text ?? message.title, waits: true) {
            HStack(spacing: 12) {
                Label(conversation.pending.cause ?? message.caption(), systemImage: "clock")
                    .labelIconToTitleSpacing(5)
                    .foregroundStyle(.secondary)
                if message.canSend {
                    Button("Send now") { Task { await conversation.pending.sendNow(message) } }
                        .buttonStyle(RoomyButtonStyle(height: 44))
                        .padding(.vertical, -12)
                        .fontWeight(.medium)
                        .foregroundStyle(Shade.link)
                }
            }
            .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("held")
    }
}

/// A message on its way: fainter than those that arrived, and with a dashed line around
/// it if it has to wait.
private struct SentRow<Caption: View>: View {
    let text: String
    let waits: Bool
    @ViewBuilder let caption: Caption

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        VStack(alignment: .trailing, spacing: 6) {
            Text(text)
                .lineLimit(12)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background { if !waits { shape.fill(Shade.paper) } }
                .overlay {
                    if waits {
                        shape.strokeBorder(
                            .tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
                .opacity(0.7)
            caption.font(.subheadline)
        }
        .padding(.leading, 48)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct AnswerRow: View {
    let answer: Answer
    let isLast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MessageTextView(text: answer.text)
                .environment(\.isBeingWritten, answer.isLive)
                .contentShape(.rect)
                .contextMenu { AnswerMenuItems(answer: answer) } preview: { AnswerPreview(answer: answer) }
            AttachmentsView(attachments: answer.attachments)
            // Its links are only certain once it's written.
            if !answer.isLive { LinkStrip(text: answer.text) }
            if isLast, !answer.isLive {
                HStack(spacing: 4) {
                    CopyButton(text: answer.text.source)
                    Menu {
                        AnswerMenuItems(answer: answer)
                    } label: {
                        Label("Message actions", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                            .font(.footnote)
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .hoverEffect()
                }
                .padding(.leading, -10)
            }
        }
    }
}

/// Lifts only the start of an answer. All of it may be longer than the screen.
private struct AnswerPreview: View {
    let answer: Answer

    var body: some View {
        Text(answer.text.source)
            .lineLimit(8)
            .padding(16)
            .frame(maxWidth: 420, alignment: .leading)
    }
}

/// What bb tells the agent, or the agent another one: a line that opens.
private struct NoticeRow: View {
    @Environment(Conversation.self) private var conversation
    let notice: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                conversation.setOpen(notice.id, !notice.isOpen)
            } label: {
                TitleLine(title: named, symbol: notice.symbol, isOpen: notice.isOpen)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(notice.isOpen ? "Expanded" : "Collapsed")
            if notice.isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    MessageTextView(text: notice.text, isQuiet: true)
                    AttachmentsView(attachments: notice.attachments)
                    if let link {
                        Button("Open thread", systemImage: "arrow.up.forward") { openURL(link) }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(RoomyButtonStyle(height: 44))
                            .foregroundStyle(Shade.link)
                    }
                }
                .insetColumn(by: 14)
                .overlay(alignment: .leading) { Capsule().fill(.quaternary).frame(width: 2) }
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    private var link: URL? {
        notice.from.flatMap { model.board.thread($0.threadId) }
            .flatMap { MessageLink.thread($0.id).url }
    }

    /// The server only gives the agent's id.
    private var named: TimelineTitle {
        let segments = notice.title.segments.map { segment in
            guard let id = segment.threadId, segment.text == "Agent",
                let title = model.board.thread(id)?.title
            else { return segment }
            return segment.saying(title)
        }
        return notice.title.with(segments)
    }
}

/// A message's source, to take only a part of it.
struct TextSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let text: String

    var body: some View {
        NavigationStack {
            SelectableText(text: text)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Select text")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", role: .close) { dismiss() }
                    }
                }
        }
    }

    private struct SelectableText: UIViewRepresentable {
        let text: String

        func makeUIView(context: Context) -> UITextView {
            let view = UITextView()
            view.isEditable = false
            view.font = .preferredFont(forTextStyle: .body)
            view.adjustsFontForContentSizeCategory = true
            view.backgroundColor = .clear
            view.textContainerInset = .init(top: 16, left: 16, bottom: 32, right: 16)
            view.text = text
            return view
        }

        func updateUIView(_ view: UITextView, context: Context) {}
    }
}

/// Shows the beginning of something long, and the rest on demand.
struct Folded<Content: View>: View {
    @Environment(Conversation.self) private var conversation
    /// How much of it shows.
    var most = 320.0
    @ViewBuilder let content: Content
    @State private var height = 0.0
    @State private var isOpen = false

    var body: some View {
        let isLong = height > most * 1.25
        VStack(alignment: .leading, spacing: 6) {
            content
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                .frame(maxHeight: isLong && !isOpen ? most : nil, alignment: .top)
                .clipped()
                .fadesOut(isLong && !isOpen)
            if isLong {
                Button(isOpen ? "Show less" : "Show more") {
                    conversation.willUnfold()
                    isOpen.toggle()
                }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(RoomyButtonStyle(height: 28))
                    .foregroundStyle(.tint)
            }
        }
    }
}

extension View {
    /// Shows that there's more below.
    func fadesOut(_ isCut: Bool = true) -> some View {
        mask {
            if isCut {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom)
            } else {
                Rectangle()
            }
        }
    }
}
