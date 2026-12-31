import SwiftUI

/// One entry of a conversation.
struct TimelineRowView: View {
    let row: TimelineRow

    var body: some View {
        switch row {
        case .message(let message): UserMessageRow(message: message)
        case .answer(let answer): AnswerRow(answer: answer)
        case .notice(let notice):
            if notice.isLetter { LetterRow(letter: notice) } else { NoticeRow(notice: notice) }
        case .activity(let activity): ActivityRow(activity: activity)
        case .run(let run): RunRow(run: run)
        case .mail(let mail): LinkStrip(letters: mail.messages)
        case .fault(let fault): FaultRow(fault: fault)
        case .divider(_, let since): NewSince(since: since)
        }
    }
}

/// How far apart things in a conversation are: closest what belongs to one message,
/// furthest what the person and the agent say.
enum Rhythm {
    static let part = 12.0
    static let step = 16.0
    static let turn = 24.0
}

extension TimelineRow {
    func gap(after previous: TimelineRow) -> Double {
        previous.isLine && isLine ? 0 : previous.gap(before: slack, isTurn: isTurn)
    }

    /// The room below it, down to something with `slack` of its own above its words.
    func gap(before slack: Double, isTurn: Bool = false) -> Double {
        max(0, (isTurn || self.isTurn ? Rhythm.turn : Rhythm.step) - slack - self.slack)
    }

    private var slack: Double { isLine ? TitleLine.slack : 0 }

    private var isTurn: Bool {
        switch self {
        case .message, .divider: true
        default: false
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
    @Environment(\.sky) private var sky
    @Environment(\.groupsForVoiceOver) private var groups
    @Environment(Conversation.self) private var conversation
    let message: UserMessage

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            AttachmentsView(attachments: message.attachments, alignment: .trailing)
            if !message.text.source.isEmpty {
                Folded { MessageTextView(text: message.text, isBubble: true) }
                    .environment(\.messageMenu, .user(message))
                    .environment(\.threadColumn, column.enclosed(by: 80))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(sky?.bubble ?? .paper, in: .rect(cornerRadius: 20))
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
                    .contextMenu { UserMessageMenuItems(message: message) }
                    // `TurnHeading` says it.
                    .isSilent(groups && message.isOneStop)
                    .padding(.leading, 48)
            }
            LinkStrip(text: message.text, alignment: .trailing)
            if let label = message.label {
                Text(label).font(.caption).foregroundStyle(Shade.softWords).accessibilityHidden(groups)
            }
        }
        .animation(.place) { $0.opacity(message.isPending ? 0.6 : 1) }
        .modifier(Faint(asWas: !message.isPending && conversation.hasJustLanded(message.id)))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("You")
    }
}

/// What arrived begins as faint as it was on its way, and firms up.
private struct Faint: ViewModifier {
    static let share = 0.7
    @State private var isFaint: Bool

    init(asWas isFaint: Bool) { _isFaint = State(initialValue: isFaint) }

    func body(content: Content) -> some View {
        content.opacity(isFaint ? Self.share : 1)
            .onAppear { if isFaint { withAnimation(.place) { isFaint = false } } }
    }
}

/// What the person just sent, before the server says that it has it: fainter than
/// what arrived.
struct EchoRow: View {
    @Environment(\.sky) private var sky
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accents) private var accents
    let echo: Conversation.Echo
    @State private var isLong = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(echo.text(links: Shade.inWords.color(in: colorScheme, accents)))
                .lineLimit(12)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(sky?.bubble ?? .paper, in: .rect(cornerRadius: 20))
                .opacity(Faint.share)
            // It has its room from the start, or the thread would move up for it.
            Text("\(Word.sending)…").font(.subheadline).foregroundStyle(Shade.softWords)
                .opacity(isLong ? 1 : 0).animation(.swap, value: isLong)
        }
        .task(id: echo.id) {
            isLong = false
            if (try? await Task.sleep(for: echo.patience())) != nil { isLong = true }
        }
        // The end of a long thread glides up with it, but a short one has nowhere to go.
        .modifier(ComesIn(from: CGSize(width: 0, height: 24), isNew: echo.isFresh))
        .padding(.leading, 48)
        .padding(.top, Rhythm.turn)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("You: \(String(echo.text(links: .primary).characters))")
        .accessibilityValue(Word.sending)
        .accessibilityIdentifier("echo")
    }
}

extension Conversation.Echo {
    /// With what's mentioned as it will stand there.
    func text(links: Color) -> AttributedString {
        var text = parts.reduce(into: AttributedString()) { text, part in
            switch part {
            case .text(let words): text += AttributedString(words)
            case .mention(_, _, let label): text += AttributedString(label).mentioned(in: links)
            }
        }
        while text.characters.last?.isWhitespace == true { text.characters.removeLast() }
        while text.characters.first?.isWhitespace == true { text.characters.removeFirst() }
        return text
    }
}

private struct AnswerRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.groupsForVoiceOver) private var groups
    let answer: Answer

    var body: some View {
        VStack(alignment: .leading, spacing: Rhythm.part) {
            MessageTextView(text: answer.text, isReport: true)
                .environment(\.isBeingWritten, answer.isLive)
                .environment(\.surfaceMessage, answer.id)
                .environment(\.messageMenu, .answer(answer))
                // Behind it, as VoiceOver would take a shape of its own for the place of the only
                // sentence, which then lies over a surface or a page below it.
                .background { Color.clear.contentShape(.rect) }
                .contextMenu { AnswerMenuItems(answer: answer) } preview: { AnswerPreview(answer: answer) }
            if !answer.isLive {
                PictureStrip(
                    pictures: answer.text.linkedTiles.map { .init(source: $0.source, label: $0.alt, id: $0.source) })
                RecordingRows(recordings: answer.text.linkedRecordings)
            }
            AttachmentsView(attachments: answer.attachments)
            if let threads = answer.threads, !threads.isEmpty { MentionStrip(ids: threads) }
            // Its links are only certain once it's written.
            if !answer.isLive { LinkStrip(text: answer.text) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(conversation.agentName ?? "Agent")
        .accessibilityActions { if groups { AnswerMenuItems(answer: answer) } }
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
                        Button("Open thread", systemImage: "arrow.up.right") { openURL(link) }
                            .font(.subheadline)
                            .buttonStyle(RoomyButtonStyle(height: Reach.hand))
                            .foregroundStyle(Shade.link)
                    }
                }
                .insetColumn(by: 14)
                .overlay(alignment: .leading) { Capsule().fill(.quaternary).frame(width: 2) }
            }
        }
        .comesIntoView(notice.isOpen)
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
                // All of its height, whatever shows of it. Text would shorten itself to
                // what's there, no longer be long, unfold, and so on without end.
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                .frame(maxHeight: isLong && !isOpen ? most : nil, alignment: .top)
                .fadesOut(isLong && !isOpen)
            if isLong {
                Button(isOpen ? "Less" : "More") {
                    conversation.willUnfold()
                    isOpen.toggle()
                }
                    .font(.footnote)
                    .buttonStyle(RoomyButtonStyle(height: 28))
                    .foregroundStyle(Shade.link)
                    .accessibilityLabel(isOpen ? "Show less" : "Show more")
            }
        }
        .comesIntoView(isOpen)
        .holdsRow(isOpen)
    }
}

extension View {
    /// Shows that there's more below.
    func fadesOut(_ isCut: Bool = true) -> some View {
        // What stands above its first line shows as well.
        let above = 60.0
        return mask {
            if isCut {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
                .overlay(alignment: .top) { Rectangle().frame(height: above).offset(y: -above) }
            } else {
                Rectangle().padding(-above)
            }
        }
    }
}
