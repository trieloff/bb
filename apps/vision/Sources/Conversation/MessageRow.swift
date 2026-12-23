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
        case .notice(let notice): NoticeRow(notice: notice)
        case .activity(let activity): ActivityRow(activity: activity)
        case .divider: UnreadDivider()
        }
    }
}

extension TimelineRow {
    /// What the agent did stands close together, what's said apart.
    func gap(after previous: TimelineRow) -> Double {
        switch (previous, self) {
        case (.activity, .activity), (.activity, .notice), (.notice, .activity), (.notice, .notice): 0
        case (.message, _), (_, .message), (.divider, _), (_, .divider): 20
        case (.answer, .answer): 14
        default: 8
        }
    }
}

/// What the person wrote, in a bubble on their side.
private struct UserMessageRow: View {
    let message: UserMessage

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            AttachmentsView(attachments: message.attachments, alignment: .trailing)
            if !message.text.source.isEmpty {
                Folded {
                    MessageTextView(text: message.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
                .modifier(MessageMenu(text: message.text, date: message.startedAt))
            }
            if let label = message.label {
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
        }
        .opacity(message.isPending ? 0.6 : 1)
        .padding(.leading, 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("You")
    }
}

private struct AnswerRow: View {
    let answer: Answer
    let isLast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MessageTextView(text: answer.text)
            AttachmentsView(attachments: answer.attachments)
            if isLast, !answer.isLive {
                HStack(spacing: 4) {
                    CopyButton(text: answer.text.source)
                    Menu {
                        MessageMenuItems(text: answer.text, date: answer.startedAt)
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

/// What came from another agent, bb or an automation: a line that opens.
private struct NoticeRow: View {
    @Environment(Conversation.self) private var conversation
    let notice: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                conversation.setOpen(notice.id, !notice.isOpen)
            } label: {
                TitleLine(title: named, symbol: "envelope", isOpen: notice.isOpen)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(notice.isOpen ? "Expanded" : "Collapsed")
            if notice.isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    MessageTextView(text: notice.text, isQuiet: true)
                    AttachmentsView(attachments: notice.attachments)
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(.quaternary).frame(width: 2) }
            }
        }
    }

    @Environment(AppModel.self) private var model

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

private struct UnreadDivider: View {
    var body: some View {
        HStack(spacing: 10) {
            line
            Text("New").font(.caption.weight(.semibold)).foregroundStyle(.tint)
            line
        }
        .accessibilityElement(children: .combine)
    }

    private var line: some View { Rectangle().fill(.tint.opacity(0.4)).frame(height: 1) }
}

// MARK: - Menu

/// What can be done with a message.
struct MessageMenuItems: View {
    @Environment(\.selectText) private var selectText
    let text: MessageText
    let date: Double

    var body: some View {
        Section(Date(milliseconds: date).formatted(date: .abbreviated, time: .shortened)) {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text.source }
            Button("Select text…", systemImage: "text.cursor") { selectText(text.source) }
            ShareLink(item: text.source)
        }
    }
}

private struct MessageMenu: ViewModifier {
    let text: MessageText
    let date: Double

    func body(content: Content) -> some View {
        content.contextMenu { MessageMenuItems(text: text, date: date) }
    }
}

struct SelectTextAction {
    var action: ((String) -> Void)?
    func callAsFunction(_ text: String) { action?(text) }
}

extension EnvironmentValues {
    @Entry var selectText = SelectTextAction()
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
private struct Folded<Content: View>: View {
    @Environment(Conversation.self) private var conversation
    @ViewBuilder let content: Content
    @State private var height = 0.0
    @State private var isOpen = false

    private static var most: Double { 320 }

    var body: some View {
        let isLong = height > Self.most * 1.25
        VStack(alignment: .leading, spacing: 6) {
            content
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                .frame(maxHeight: isLong && !isOpen ? Self.most : nil, alignment: .top)
                .clipped()
                .mask {
                    if isLong, !isOpen {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                            startPoint: .top, endPoint: .bottom)
                    } else {
                        Rectangle()
                    }
                }
            if isLong {
                Button(isOpen ? "Show less" : "Show more") {
                    conversation.willUnfold()
                    isOpen.toggle()
                }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .frame(minHeight: 28)
            }
        }
    }
}
