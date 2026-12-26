import SwiftUI

/// What other threads wrote into this one, one after the other: one quiet line,
/// to open for reading it and for going there.
struct MailRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    let mail: Mail

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                conversation.setOpen(mail.id, !mail.isOpen)
            } label: {
                TitleLine(title: .plain(label), symbol: "envelope", isOpen: mail.isOpen)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(mail.isOpen ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("mail")
            if mail.isOpen {
                VStack(spacing: 0) {
                    ForEach(mail.messages, id: \.id) { message in
                        if message.id != mail.messages.first?.id {
                            Divider().padding(.leading, 48)
                        }
                        LetterRow(message: message)
                    }
                }
                .background(.fill.quaternary, in: .rect(cornerRadius: 20))
            }
        }
    }

    private var label: String {
        let threads = mail.senders.map { model.board.thread($0) }
        let count = "\(mail.count) messages from "
        if mail.senders.count == 1, let title = threads.first??.title { return count + title }
        let areWorkers = threads.allSatisfy { $0?.familyID == conversation.threadID }
        return count + (areWorkers ? "workers" : "other threads")
    }
}

/// One of them. Its line leads to the thread it came from.
private struct LetterRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.threadColumn) private var column
    let message: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                if let url = link { openURL(url) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "envelope").foregroundStyle(.secondary).frame(width: 22)
                        .accessibilityHidden(true)
                    Text(title).fontWeight(.semibold).lineLimit(2)
                    if let did = message.from?.did { Text(did).foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    if link != nil {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
                .lightsUp(in: .rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(link == nil)
            .accessibilityHint(link == nil ? "" : "Opens the thread")
            VStack(alignment: .leading, spacing: 8) {
                Folded(most: 110) { MessageTextView(text: message.text, isQuiet: true) }
                AttachmentsView(attachments: message.attachments)
            }
            .environment(\.threadColumn, column.enclosed(by: 62))
            .padding(.leading, 34)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .padding(.bottom, 6)
    }

    private var thread: ThreadSummary? { message.from.flatMap { model.board.thread($0.threadId) } }
    private var title: String { thread?.title ?? message.from?.name ?? "Another thread" }
    /// A thread that is gone can't be opened.
    private var link: URL? { thread.flatMap { MessageLink.thread($0.id).url } }
}

extension TimelineTitle {
    static func plain(_ text: String) -> TimelineTitle {
        .init(
            segments: [.init(text: text, isStrong: false, isLive: false, accent: nil, threadId: nil)],
            notes: [], tone: .default, path: nil, plain: text)
    }
}
