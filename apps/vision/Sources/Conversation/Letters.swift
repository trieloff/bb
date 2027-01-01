import SwiftUI

extension Notice {
    /// Whether it says something of its own, rather than only that something happened.
    var isLetter: Bool { [.letter, .automation, .pull].contains(sort) }

    var symbol: String {
        switch sort {
        case .letter: "envelope"
        case .automation: Agenda.symbol
        case .pull: GitHubSign.pull.symbol
        case .sent: "paperplane"
        case .snooze: "moon.zzz"
        case .system: "info.circle"
        }
    }
}

/// What another thread wrote is on paper in the colours of that thread, with all that's on
/// it in them as well. If that one isn't known, or it's from something else, the paper is
/// like any other's, and the colours are those around it.
struct Stationery: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.sky) private var around
    let letter: Notice?
    var radius = GalleryCard.corner

    func body(content: Content) -> some View {
        let own = letter?.colours(on: model.board)
        content
            .background(own?.letter ?? .paper, in: .rect(cornerRadius: radius))
            .colours(of: own ?? around)
    }
}

/// What another thread, an automation or a pull request wrote into this one.
struct LetterRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.threadColumn) private var column
    @Environment(\.repeatedPages) private var repeated
    let letter: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: GalleryCard.gap) {
            VStack(alignment: .leading, spacing: 0) {
                LetterHead(letter: letter, leads: true)
                VStack(alignment: .leading, spacing: 8) {
                    let words = letter.words(in: conversation, without: repeated)
                    if !words.source.isEmpty {
                        Folded(most: 170) { MessageTextView(text: words, isSmall: true) }
                            .environment(\.messageMenu, .letter(letter))
                    }
                    AttachmentsView(attachments: letter.attachments)
                }
                .padding(.bottom, 12)
            }
            .environment(\.threadColumn, column.enclosed(by: 2 * GalleryCard.margin))
            .padding(.horizontal, GalleryCard.margin)
            .modifier(Stationery(letter: letter))
            .contentShape(.contextMenuPreview, GalleryCard.shape)
            .contextMenu { LetterMenuItems(letter: letter) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("letter")
            LinkStrip(text: letter.text)
        }
    }
}

/// What sent it, and what became of that.
struct LetterName: View {
    @Environment(AppModel.self) private var model
    let letter: Notice
    /// Its paper stands for the thread then, and the name is all it takes besides.
    var isOnItsPaper = false

    /// A snooze that's over is a full ring.
    @ViewBuilder private var sign: some View {
        if letter.sort == .snooze {
            ProgressRing(sign: .snooze(since: .distantPast, until: .now))
        } else {
            EventDisc(sign: .init(symbol: letter.symbol), side: 24)
        }
    }

    var body: some View {
        let colours = letter.colours(on: model.board)
        let ink = isOnItsPaper ? colours?.ink : nil
        HStack(spacing: 7) {
            Group {
                if let id = letter.from?.threadId {
                    ThreadTile(
                        id: id, name: letter.name(on: model.board), side: 24, sign: .init(symbol: letter.symbol)
                    )
                    .padding(.trailing, 2)
                } else {
                    sign.font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
            Text(letter.name(on: model.board)).bold().foregroundStyle(ink ?? .words)
            if let did = letter.from?.did {
                Text(did).foregroundStyle(did == "failed" ? AnyShapeStyle(Shade.alarming) : AnyShapeStyle(Shade.softWords)).layoutPriority(1)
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
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
        } else {
            line(isLink: false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
        }
    }

    private func line(isLink: Bool) -> some View {
        HStack(spacing: 7) {
            LetterName(letter: letter, isOnItsPaper: true)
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

    /// Without what the card of its page says, if it has one.
    @MainActor
    func words(in conversation: Conversation, without repeated: Set<URL> = []) -> MessageText {
        guard let beside else { return text }
        let links = conversation.session.links
        let hasCard = links.cards(for: text, on: conversation.session.profile.serverURL)
            .contains { !repeated.contains($0) && links.tellsTitle($0) }
        return hasCard ? beside : text
    }

    /// Those of the thread that sent it.
    @MainActor
    func colours(on board: ThreadBoard) -> SkyColours? { from.flatMap { board.colours(of: $0.threadId) } }
}

/// The beginning of one among several, always of the same size.
struct LetterCard: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    @Environment(\.threadColumn) private var column
    @Environment(\.repeatedPages) private var repeated
    @Environment(\.sky) private var around
    let letter: Notice
    let scale: Double
    let open: () -> Void

    var body: some View {
        let colours = letter.colours(on: model.board)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                LetterHead(letter: letter)
                Color.clear.overlay(alignment: .topLeading) {
                    MessageTextView(text: letter.words(in: conversation, without: repeated), isSmall: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
                .fadesOut()
            }
            .allowsHitTesting(false)
            .padding(.horizontal, GalleryCard.margin)
            .environment(\.threadColumn, column.enclosed(by: 2 * GalleryCard.margin))
            .frame(width: LinkCard.width(scale, in: column), height: LinkCard.height(scale))
            .modifier(PaperCard(paper: colours?.letter ?? .paper))
            .colours(of: colours ?? around)
        }
        .buttonStyle(.plain)
        .contextMenu { LetterMenuItems(letter: letter) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(name)
        .accessibilityValue(String(letter.text.source.prefix(300)))
        .accessibilityIdentifier("letter-card")
        // Also instead of what a letter has in it.
        .speaks(SpokenCard(label: name, value: String(letter.text.source.prefix(300)), open: open))
    }

    private var name: String {
        [letter.name(on: model.board), letter.from?.did].compactMap(\.self).joined(separator: ", ")
    }
}

/// All of one, with the pages it leads to.
struct LetterSheet: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.sky) private var around
    let letter: Notice
    @State private var column = ThreadColumn()

    private var thread: ThreadSummary? { letter.from.flatMap { model.board.thread($0.threadId) } }

    var body: some View {
        let colours = letter.colours(on: model.board)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MessageTextView(text: letter.words(in: conversation), isReport: true)
                    AttachmentsView(attachments: letter.attachments)
                    // All of its pages, whatever shows in the thread behind.
                    LinkStrip(text: letter.text).environment(\.repeatedPages, [])
                }
                .padding(.leading, column.lead)
                .padding(.trailing, column.trail)
                .padding(.vertical, 16)
            }
            .environment(\.threadColumn, column)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { column = ThreadColumn(in: $0) }
            .background { if let colours { Rectangle().fill(colours.ground).ignoresSafeArea() } }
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
        .colours(of: colours ?? around)
        .accessibilityIdentifier("letter-sheet")
        #if os(visionOS)
            .frame(minWidth: 700, minHeight: 560)
        #endif
    }
}
