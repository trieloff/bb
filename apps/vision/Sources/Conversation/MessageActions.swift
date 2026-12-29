import SwiftUI

/// What can be done with a message besides reading it. Nil for what this
/// thread, its server or its agent can't do.
struct MessageActions {
    /// Quotes it in the message box, to write below it.
    var reply: ((_ text: String) -> Void)?
    var sideChat: ((Answer) -> Void)?
    /// Has the person choose another thread for it.
    var passOn: ((_ text: String, _ message: Int?) -> Void)?
    /// Goes on from there in a thread of its own.
    var fork: ((Answer) -> Void)?
    var edit: ((UserMessage) -> Void)?
    /// Shows all that waits to be sent, from there in the window.
    var queue: ((CGRect) -> Void)?
    /// Shows the card the thread has up for the person.
    var card: (() -> Void)?
    /// The address of a message, by its number.
    var link: ((_ message: Int) -> URL?)?
}

extension EnvironmentValues {
    @Entry var messageActions = MessageActions()
}

/// The menu of what an agent said.
struct AnswerMenuItems: View {
    @Environment(\.messageActions) private var actions
    let answer: Answer

    var body: some View {
        MessageMenuSection(date: answer.startedAt) {
            ReplyItem(text: answer.text.source)
            CopyItems(text: answer.text.source, message: answer.messageSeq)
        }
        if !answer.isLive, actions.sideChat != nil || actions.fork != nil {
            Section {
                if let sideChat = actions.sideChat {
                    Button("Side chat", systemImage: "bubble.left.and.text.bubble.right") {
                        sideChat(answer)
                    }
                }
                if let fork = actions.fork {
                    Button("New thread from here", systemImage: "arrow.trianglehead.branch") {
                        fork(answer)
                    }
                }
            }
        }
        if !answer.isLive { PassOnItem(text: answer.text.source, message: answer.messageSeq) }
        ShareLink(item: answer.text.source)
    }
}

/// The menu of what the person wrote.
struct UserMessageMenuItems: View {
    @Environment(\.messageActions) private var actions
    let message: UserMessage

    var body: some View {
        MessageMenuSection(date: message.startedAt) {
            ReplyItem(text: message.words)
            if message.isEditable, !message.isPending, let edit = actions.edit {
                Button("Edit…", systemImage: "pencil") { edit(message) }
            }
            CopyItems(text: message.words, message: message.messageSeq)
        }
        if !message.isPending { PassOnItem(text: message.words, message: message.messageSeq) }
        ShareLink(item: message.words)
    }
}

/// The menu of what another thread, an automation or a pull request wrote.
struct LetterMenuItems: View {
    let letter: Notice

    var body: some View {
        MessageMenuSection(date: letter.startedAt) {
            ReplyItem(text: letter.text.source)
            CopyItems(text: letter.text.source, message: letter.messageSeq)
        }
        PassOnItem(text: letter.text.source, message: letter.messageSeq)
        ShareLink(item: letter.text.source)
    }
}

/// The menu of the message something is in, for what has one of its own to have both.
enum MessageMenu: View {
    case answer(Answer), user(UserMessage), letter(Notice)

    var body: some View {
        switch self {
        case .answer(let answer): AnswerMenuItems(answer: answer)
        case .user(let message): UserMessageMenuItems(message: message)
        case .letter(let letter): LetterMenuItems(letter: letter)
        }
    }
}

extension EnvironmentValues {
    @Entry var messageMenu: MessageMenu?
}

private struct ReplyItem: View {
    @Environment(\.messageActions) private var actions
    let text: String

    var body: some View {
        if let reply = actions.reply {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(text) }
        }
    }
}

private struct PassOnItem: View {
    @Environment(\.messageActions) private var actions
    let text: String
    let message: Int?

    var body: some View {
        if let passOn = actions.passOn, text.trimmed != nil {
            Button("Send to thread…", systemImage: "paperplane") { passOn(text, message) }
        }
    }
}

private struct CopyItems: View {
    @Environment(\.messageActions) private var actions
    @Environment(\.selectText) private var selectText
    let text: String
    let message: Int?

    var body: some View {
        Button("Copy", systemImage: "document.on.document") { UIPasteboard.general.string = text }
        Button("Select text…", systemImage: "character.cursor.ibeam") { selectText(text) }
        if let message, let url = actions.link?(message) {
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = url }
        }
    }
}

/// Says when it was written.
private struct MessageMenuSection<Content: View>: View {
    let date: Double
    @ViewBuilder let content: Content

    var body: some View {
        Section(Date(milliseconds: date).formatted(date: .abbreviated, time: .shortened)) { content }
    }
}

struct SelectTextAction {
    var action: ((String) -> Void)?
    func callAsFunction(_ text: String) { action?(text) }
}

extension EnvironmentValues {
    @Entry var selectText = SelectTextAction()
}
