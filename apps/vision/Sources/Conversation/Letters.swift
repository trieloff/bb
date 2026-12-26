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
            .environment(\.threadColumn, column.enclosed(by: 32))
            .padding(.horizontal, 16)
            .background(Shade.paper, in: GalleryCard.shape)
            .contentShape(.contextMenuPreview, GalleryCard.shape)
            .contextMenu { LetterMenuItems(letter: letter) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("letter")
            LinkStrip(text: letter.text)
        }
        .padding(.vertical, 4)
    }
}

private struct LetterMenuItems: View {
    let letter: Notice

    var body: some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = letter.text.source }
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
            Image(systemName: letter.symbol)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(letter.title(from: thread)).fontWeight(.semibold)
            if let did = letter.from?.did {
                Text(did).foregroundStyle(did == "failed" ? AnyShapeStyle(Shade.alarming) : AnyShapeStyle(.secondary)).layoutPriority(1)
            }
            Spacer(minLength: 0)
            if isLink {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

extension Notice {
    fileprivate func title(from thread: ThreadSummary?) -> String {
        from.map { thread?.title ?? $0.name ?? "Another thread" } ?? title.plain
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
            .padding(.horizontal, 14)
            .environment(\.threadColumn, column.enclosed(by: 28))
            .frame(width: LinkCard.width(scale, in: column), height: LinkCard.height(scale))
            .modifier(PaperCard())
        }
        .buttonStyle(.plain)
        .contextMenu { LetterMenuItems(letter: letter) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            [letter.title(from: letter.from.flatMap { model.board.thread($0.threadId) }), letter.from?.did]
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
                    MessageTextView(text: letter.text)
                    AttachmentsView(attachments: letter.attachments)
                    LinkStrip(text: letter.text)
                }
                .padding(.leading, column.lead)
                .padding(.trailing, column.trail)
                .padding(.vertical, 16)
            }
            .environment(\.threadColumn, column)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { column = ThreadColumn(in: $0) }
            .navigationTitle(letter.title(from: thread))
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
