import SwiftUI

extension Notice {
    /// Whether it says something of its own, rather than only that something happened.
    var isLetter: Bool { [.letter, .automation, .pull].contains(sort) }

    var symbol: String {
        switch sort {
        case .letter: "envelope"
        case .automation: "clock"
        case .pull: "arrow.triangle.pull"
        case .sent: "paperplane"
        case .snooze: "moon.zzz"
        case .system: "info.circle"
        }
    }
}

/// What another thread, an automation or a pull request wrote into this one.
struct LetterRow: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.isWaiting) private var isWaiting
    let letter: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: GalleryCard.gap) {
            VStack(alignment: .leading, spacing: 0) {
                LetterHead(letter: letter, leads: true)
                VStack(alignment: .leading, spacing: 8) {
                    if !letter.text.source.isEmpty {
                        Folded(most: 170) { MessageTextView(text: letter.text, isSmall: true) }
                    }
                    AttachmentsView(attachments: letter.attachments)
                }
                .padding(.bottom, 12)
            }
            .environment(\.threadColumn, column.enclosed(by: 2 * GalleryCard.margin))
            .padding(.horizontal, GalleryCard.margin)
            .background {
                if isWaiting {
                    WaitingOutline(shape: GalleryCard.shape)
                } else {
                    GalleryCard.shape.fill(Shade.paper)
                }
            }
            .contentShape(.contextMenuPreview, GalleryCard.shape)
            .contextMenu { LetterMenuItems(letter: letter) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("letter")
            if !isWaiting { LinkStrip(text: letter.text) }
        }
    }
}

/// Those that wait to be sent, as they'll look once they are.
struct HeldLetters: View {
    let messages: [QueuedMessage]
    let tellsWhy: Bool

    var body: some View {
        let letters = messages.compactMap(\.notice)
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let letter = letters.first, letters.count == 1 {
                    LetterRow(letter: letter)
                } else {
                    LinkStrip(letters: letters)
                }
            }
            .environment(\.isWaiting, true)
            .opacity(0.7)
            HeldCaption(message: messages[0], tellsWhy: tellsWhy, isWide: true).font(.subheadline)
        }
        .padding(.top, Rhythm.step)
    }
}

/// What sent it, and what became of that.
struct LetterName: View {
    @Environment(AppModel.self) private var model
    let letter: Notice

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: letter.symbol)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(letter.name(on: model.board)).bold()
            if let did = letter.from?.did {
                Text(did).foregroundStyle(did == "failed" ? AnyShapeStyle(Shade.alarming) : AnyShapeStyle(.secondary)).layoutPriority(1)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
    }
}

/// Who it's from. It can lead there.
private struct LetterHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let letter: Notice
    var leads = false

    private var thread: ThreadSummary? { letter.from.flatMap { model.board.thread($0.threadId) } }

    var body: some View {
        // A thread that is gone can't be opened.
        if leads, let url = thread.flatMap({ MessageLink.thread($0.id).url }) {
            Button { openURL(url) } label: { line(isLink: true) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the thread")
        } else {
            line(isLink: false)
        }
    }

    private func line(isLink: Bool) -> some View {
        HStack(spacing: 7) {
            LetterName(letter: letter)
            Spacer(minLength: 0)
            if isLink {
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Reach.hand)
        .contentShape(.rect)
    }
}

extension Notice {
    /// What the one that sent it is called.
    @MainActor
    func name(on board: ThreadBoard) -> String {
        if let from { return board.thread(from.threadId)?.title ?? from.name ?? "Another thread" }
        return automationId.flatMap { board.news.automations[$0] } ?? title.plain
    }
}

/// The beginning of one among several, always of the same size.
struct LetterCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadColumn) private var column
    let letter: Notice
    let scale: Double
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                LetterHead(letter: letter)
                Color.clear.overlay(alignment: .topLeading) {
                    MessageTextView(text: letter.text, isSmall: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
                .fadesOut()
            }
            .allowsHitTesting(false)
            .padding(.horizontal, GalleryCard.margin)
            .environment(\.threadColumn, column.enclosed(by: 2 * GalleryCard.margin))
            .frame(width: LinkCard.width(scale, in: column), height: LinkCard.height(scale))
            .modifier(PaperCard())
        }
        .buttonStyle(.plain)
        .contextMenu { LetterMenuItems(letter: letter) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            [letter.name(on: model.board), letter.from?.did]
                .compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(String(letter.text.source.prefix(300)))
        .accessibilityIdentifier("letter-card")
    }
}

/// All of one, with the pages it leads to.
struct LetterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let letter: Notice
    @State private var column = ThreadColumn()

    private var thread: ThreadSummary? { letter.from.flatMap { model.board.thread($0.threadId) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MessageTextView(text: letter.text, isReport: true)
                    AttachmentsView(attachments: letter.attachments)
                    LinkStrip(text: letter.text)
                }
                .padding(.leading, column.lead)
                .padding(.trailing, column.trail)
                .padding(.vertical, 16)
            }
            .environment(\.threadColumn, column)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { column = ThreadColumn(in: $0) }
            .navigationTitle(letter.name(on: model.board))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                }
                if let url = thread.flatMap({ MessageLink.thread($0.id).url }) {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Open thread") {
                            dismiss()
                            openURL(url)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("letter-sheet")
        #if os(visionOS)
            .frame(minWidth: 700, minHeight: 560)
        #endif
    }
}
