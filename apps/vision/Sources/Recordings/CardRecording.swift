import SwiftUI

/// A recording on a decision card. Its file comes from the card, as those of its pictures do.
struct CardRecording: RecordingSource {
    let board: ThreadBoard
    let item: ThreadBoard.CardItem

    var recordings: Recordings { board.recordings }
    /// By its place on the card: another card may have another file at the same address.
    var recording: Recording { .init(item.name, name: item.title ?? "", seconds: item.seconds) }

    func piece(_ recording: Recording) -> RecordingPlayer.Piece {
        .init(threadID: item.threadID, itemID: item.itemID, source: recording.source)
    }

    func stillKey(_ source: String) -> Stills.Key { .init(profileID: board.session?.profile.id ?? "", name: source) }

    func fetchLarge(_ source: String, isAsked: Bool) async throws -> URL {
        try await board.largeFile(of: item, isAsked: isAsked)
    }
}

/// The recordings a question is about, above its answers.
struct QuestionRecordings: View {
    let board: ThreadBoard
    let question: QuestionPictures

    var body: some View {
        VStack(spacing: RecordingRow.gap) {
            ForEach(question.recordings, id: \.self) { index in
                if let item = ThreadBoard.item(index, of: question) {
                    let source = CardRecording(board: board, item: item)
                    RecordingRow(from: source, recording: source.recording, widest: .infinity)
                }
            }
        }
        .id(question)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("question-recordings")
    }
}

/// The options that are recordings, below each other: each plays, and is taken with a button.
struct RecordedAnswers: View {
    let board: ThreadBoard
    let entry: Attention.Entry
    var hasShortcut = true
    let take: (AttentionChoice) -> Void

    var body: some View {
        VStack(spacing: RecordingRow.gap) {
            ForEach(Array(zip(entry.options.indices, entry.choices)), id: \.0) { index, choice in
                if entry.options[index].isRecording, let item = ThreadBoard.item(index, of: entry) {
                    let source = CardRecording(board: board, item: item)
                    RecordingRow(
                        from: source, recording: source.recording, detail: choice.subtitle,
                        taking: .init(choice: choice, hasShortcut: hasShortcut) { take(choice) }, widest: .infinity)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorded-answers")
    }
}

/// Answers to look at or to listen to. If a question has both, each kind stands together, and
/// those that are only words come last.
struct ShownAnswers: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    let take: (AttentionChoice) -> Void

    var body: some View {
        if entry.hasRecordings {
            RecordedAnswers(board: model.board, entry: entry, hasShortcut: !focus.isWriting, take: take)
        }
        if entry.hasPictures { DesignGallery(focus: focus, entry: entry, take: take) }
        ForEach(entry.plainChoices) { choice in ChoiceRow(choice: choice) { take(choice) } }
    }
}

extension Attention.Entry {
    /// The answers that are neither pictures nor recordings, where there are recordings.
    var plainChoices: [AttentionChoice] {
        guard hasRecordings else { return [] }
        return zip(options, choices).filter { $0.0.image == nil }.map(\.1)
    }
}
