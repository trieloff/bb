import SwiftUI

/// Lays out a message's text as the app's own.
struct MessageTextView: View {
    let text: MessageText
    var isSmall = false
    var isQuiet = false
    /// Whether it's only as wide as its words.
    var isBubble = false

    var body: some View {
        MessageBlocks(blocks: text.blocks)
            .font(isSmall || isQuiet ? .subheadline : .body)
            .environment(\.codeFont, isSmall || isQuiet ? .footnote.monospaced() : .subheadline.monospaced())
            .foregroundStyle(isQuiet ? .secondary : .primary)
            .frame(maxWidth: isBubble ? nil : .infinity, alignment: .leading)
    }
}

/// The same for a whole file, of which only what's in view is laid out.
struct MarkdownDocument: View {
    let text: MessageText
    /// The name of a heading to go to, as a link in the file has it.
    @Binding var heading: String?
    @State private var column = ThreadColumn()

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(text.blocks.enumerated()), id: \.offset) { index, block in
                        MessageBlock(block: block)
                            .padding(.top, index > 0 ? block.gap(after: text.blocks[index - 1]) : 0)
                    }
                }
                .padding(.leading, column.lead)
                .padding(.trailing, column.trail)
                .padding(.vertical, 16)
            }
            .onChange(of: heading) { _, name in
                guard let name else { return }
                heading = nil
                guard let place = text.place(of: name) else { return }
                withAnimation { scroll.scrollTo(place, anchor: .top) }
            }
        }
        .environment(\.threadColumn, column)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { column = ThreadColumn(in: $0) }
    }
}

private struct MessageBlocks: View {
    let blocks: [MessageText.Block]
    var spacing = Rhythm.part

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                MessageBlock(block: block)
                    .padding(.top, index > 0 ? block.gap(after: blocks[index - 1], spacing) : 0)
            }
        }
    }
}

extension MessageText.Block {
    /// A heading is close to what it's about.
    fileprivate func gap(after previous: Self, _ spacing: Double = Rhythm.part) -> Double {
        isHeading ? Rhythm.turn : previous.isHeading ? 6 : spacing
    }

    private var isHeading: Bool { if case .heading = self { true } else { false } }
}

private struct MessageBlock: View {
    let block: MessageText.Block

    var body: some View {
        switch block {
        case .paragraph(let text):
            InlineText(text: text)
        case .heading(let level, let text):
            InlineText(text: text)
                .font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
                .environment(\.codeFont, nil)
                .accessibilityAddTraits(.isHeader)
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        case .quote(let blocks):
            MessageBlocks(blocks: blocks)
                .foregroundStyle(.secondary)
                .insetColumn(by: 14)
                .overlay(alignment: .leading) {
                    Capsule().fill(.quaternary).frame(width: 3)
                }
        case .list(let items):
            MessageList(items: items)
        case .table(let table):
            MessageTable(table: table)
        case .pictures(let pictures):
            PictureStrip(
                pictures: pictures.enumerated().map { .init(source: $1.source, label: $1.alt, id: "\($0)") })
        case .page(let page):
            AgentPageView(page: page).id(page)
        case .unfinishedPage(let source):
            UnfinishedPage(source: source)
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }
}

extension EnvironmentValues {
    /// Of the code within a line. Its letters look larger than others of their size,
    /// so it's a step smaller than the text around it. Nil for the same size.
    @Entry fileprivate var codeFont: Font? = .subheadline.monospaced()
}

/// Text with links, code and the names of threads in it.
private struct InlineText: View {
    @Environment(AppModel.self) private var model
    @Environment(\.codeFont) private var codeFont
    @Environment(\.colorScheme) private var colorScheme
    let text: AttributedString

    var body: some View {
        Text(drawn).textSelection(.enabled).lineSpacing(2)
    }

    private var drawn: AttributedString {
        var text = text
        for run in text.runs.reversed() {
            if let url = run.link, let link = MessageLink(url) {
                // What the app can't open is no link either.
                guard let name = name(of: link) else {
                    text[run.range].link = nil
                    continue
                }
                var named = AttributedString(name)
                if case .thread = link { named.link = url }
                text.replaceSubrange(run.range, with: named)
            } else if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                text[run.range].font = intent.contains(.stronglyEmphasized) ? codeFont?.bold() : codeFont
                text[run.range].backgroundColor = .primary.opacity(colorScheme == .dark ? 0.12 : 0.07)
            }
        }
        return text
    }

    private func name(of link: MessageLink) -> String? {
        switch link {
        case .thread(let id, _): model.board.thread(id)?.title
        case .project(let id): model.board.projects.first { $0.id == id }?.name
        }
    }
}

private struct MessageList: View {
    @Environment(\.threadColumn) private var column
    @ScaledMetric(relativeTo: .body) private var indent = 24.0
    let items: [MessageText.Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    marker(item.marker)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: indent - 6, alignment: .trailing)
                    MessageBlocks(blocks: item.blocks, spacing: 6)
                        .environment(\.threadColumn, column.inset(by: indent))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func marker(_ marker: MessageText.Item.Marker) -> some View {
        switch marker {
        case .bullet: Text(verbatim: "•")
        case .number(let number): Text(verbatim: "\(number).").monospacedDigit()
        case .task(let isDone):
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .accessibilityLabel(isDone ? "Done" : "To do")
        }
    }
}

private struct MessageTable: View {
    let table: MessageText.Table

    var body: some View {
        // As wide as the text if that will do, and to be pushed aside if not.
        ViewThatFits(in: .horizontal) {
            grid(isWhole: true)
            ScrollView(.horizontal) { grid(isWhole: false) }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func grid(isWhole: Bool) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 8) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        InlineText(text: cell)
                            .bold(index == 0 && table.hasHeader)
                            .frame(maxWidth: isWhole ? nil : 320, alignment: .leading)
                            .fixedSize(horizontal: isWhole, vertical: true)
                            .gridColumnAlignment(alignment(column))
                    }
                }
            }
        }
        .font(.subheadline)
        .environment(\.codeFont, .footnote.monospaced())
        .padding(.vertical, 4)
    }

    private func alignment(_ column: Int) -> HorizontalAlignment {
        guard table.alignments.indices.contains(column) else { return .leading }
        return switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// Code as it is, to push aside where it's too wide.
struct CodeBlock: View {
    @Environment(\.isBeingWritten) private var isBeingWritten
    var language: String?
    let code: String
    @State private var known: (code: String, drawn: AttributedString)?

    /// What's new since it was read has no colours yet.
    private var drawn: AttributedString {
        guard let known, code.hasPrefix(known.code) else { return AttributedString(code) }
        return known.drawn + AttributedString(code.dropFirst(known.code.count))
    }

    var body: some View {
        ScrollView(.horizontal) {
            Text(drawn)
                .font(.subheadline.monospaced())
                .textSelection(.enabled)
                .fixedSize()
                .padding(GalleryCard.margin)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(.trailing, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: GalleryCard.shape)
        .overlay(alignment: .topTrailing) { CopyButton(text: code).padding(4) }
        .accessibilityLabel(language.map { "\($0) code" } ?? "Code")
        .task(id: code) {
            guard let language = language?.split(separator: " ").first else { return }
            if isBeingWritten, (try? await Task.sleep(for: .milliseconds(300))) == nil { return }
            let runs = await CodeReader.shared.runs(of: code, String(language))
            if !Task.isCancelled { known = (code, code.coloured(runs)) }
        }
    }
}

/// Copies, and shows for a moment that it did.
struct CopyButton: View {
    let text: String
    @State private var isDone = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            isDone = true
        } label: {
            Label(isDone ? "Copied" : "Copy", systemImage: isDone ? "checkmark" : "doc.on.doc")
                .labelStyle(.iconOnly)
                .font(.footnote)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 36, minHeight: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .hoverEffect()
        .sensoryFeedback(.success, trigger: isDone) { _, isDone in isDone }
        .task(id: isDone) {
            guard isDone, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            isDone = false
        }
    }
}
