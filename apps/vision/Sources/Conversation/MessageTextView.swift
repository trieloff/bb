import SwiftUI

/// Lays out a message's text as the app's own.
struct MessageTextView: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.colorSchemeContrast) private var contrast
    let text: MessageText
    /// Whether it's an agent's, to skim: what it says first, its headings and its bold
    /// words are bright, and the rest is softer.
    var isReport = false
    var isSmall = false
    var isQuiet = false
    /// Whether it's only as wide as its words.
    var isBubble = false

    var body: some View {
        // Others may be on a card that cuts off what stands in the margin.
        let column = isReport ? column : column.inset(by: 0)
        MessageBlocks(blocks: text.blocks, lead: isReport && contrast != .increased ? text.lead : nil)
            .font(isSmall || isQuiet ? .subheadline : column.font)
            .environment(\.inlineCode, .init(style: isSmall || isQuiet ? .footnote : .subheadline))
            .environment(\.isQuiet, isQuiet)
            .environment(\.threadColumn, column)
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
    @TextScale private var scale

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(text.blocks.enumerated()), id: \.offset) { index, block in
                        MessageBlock(block: block)
                            .padding(.top, index > 0 ? scale * block.gap(after: text.blocks[index - 1]) : 0)
                    }
                }
                .font(column.font)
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

/// What's free between the parts of a message, at the standard text size.
private enum Space {
    static let block = 11.0
    static let aboveHeading = 24.0
    static let belowHeading = 4.0
    static let item = 9.0
    /// Between the parts of one item.
    static let within = 6.0
    /// From a list's edge to its words, where its marks don't hang.
    static let indent = 19.0
    static let quote = 14.0
}

/// How much larger than usual the text is. Room grows along, but not as far: with the
/// largest text it's needed for the words.
@propertyWrapper
private struct TextScale: DynamicProperty {
    @ScaledMetric(relativeTo: .body) private var scale = 1.0
    var wrappedValue: Double { min(scale, 1.5) }
}

private struct MessageBlocks: View {
    @Environment(\.isSoft) private var isSoft
    @TextScale private var scale
    let blocks: [MessageText.Block]
    var spacing = Space.block
    /// The last one that's all bright, if those after it aren't.
    var lead: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                MessageBlock(block: block)
                    .environment(\.isSoft, lead.map { index > $0 } ?? isSoft)
                    .padding(.top, index > 0 ? scale * block.gap(after: blocks[index - 1], spacing) : 0)
            }
        }
    }
}

extension MessageText.Block {
    /// A heading is close to what it's about.
    fileprivate func gap(after previous: Self, _ spacing: Double = Space.block) -> Double {
        isHeading ? Space.aboveHeading : previous.isHeading ? Space.belowHeading : spacing
    }
}

private struct MessageBlock: View {
    @TextScale private var scale
    let block: MessageText.Block

    var body: some View {
        switch block {
        case .paragraph(let text):
            InlineText(text: text)
        case .heading(let level, let text):
            InlineText(text: text)
                .font(level == 1 ? .title3.weight(.bold) : level == 2 ? .headline.weight(.bold) : .headline)
                .environment(\.inlineCode, .init(style: level == 1 ? .title3 : .headline, isStrong: true))
                .environment(\.isSoft, false)
                .accessibilityAddTraits(.isHeader)
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        case .quote(let blocks):
            MessageBlocks(blocks: blocks)
                .environment(\.isSoft, false)
                .foregroundStyle(Aside())
                .insetColumn(by: scale * Space.quote)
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
        case .surface(.written(let text, let index)):
            SurfaceInMessage(source: text, index: index)
        case .surface(.file(let path, let title, let isInWorkspace)):
            SurfaceFileRow(path: path, title: title, isInWorkspace: isInWorkspace)
        case .unfinishedSurface:
            SurfaceBeingWritten()
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }
}

/// How code within a line is set. Its letters look larger than others of their size, so it's
/// a step smaller than the text around it, other than in a heading.
private struct InlineCode {
    var style = Font.TextStyle.subheadline
    var isStrong = false
}

extension EnvironmentValues {
    @Entry fileprivate var inlineCode = InlineCode()
    /// Whether only the bold words are bright.
    @Entry fileprivate var isSoft = false
    @Entry fileprivate var isQuiet = false
}

extension View {
    /// Without a style it keeps the one around it, which setting `.foreground` would not.
    @ViewBuilder
    fileprivate func ink(_ style: (some ShapeStyle)?) -> some View {
        if let style { foregroundStyle(style) } else { self }
    }
}

/// The colour of what goes along with the words: marks, quotes, the names of columns.
private struct Aside: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.isQuiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(Shade.softWords)
    }
}

/// Text with links, code and the names of threads in it.
private struct InlineText: View {
    @Environment(AppModel.self) private var model
    @Environment(\.inlineCode) private var inlineCode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accents) private var accents
    @Environment(\.isSoft) private var isSoft
    let text: AttributedString

    var body: some View {
        Text(drawn).textSelection(.enabled).tint(Shade.inWords).ink(isSoft ? Shade.softWords : nil)
    }

    private var drawn: AttributedString {
        var text = text
        for run in text.runs.reversed() {
            if let url = run.link, let link = MessageLink(url) {
                // What the app can't open is no link either.
                let name = name(of: link)
                let words = String(text[run.range].characters)
                guard name != nil || link == .name || MessageLink(standingFor: words) != link else {
                    text[run.range].link = nil
                    continue
                }
                var named = AttributedString(name ?? words).mentioned(
                    in: Shade.inWords.color(in: colorScheme, accents))
                if name != nil, case .thread = link { named.link = url }
                text.replaceSubrange(run.range, with: named)
            } else if let intent = run.inlinePresentationIntent {
                let isBold = intent.contains(.stronglyEmphasized)
                if intent.contains(.code) {
                    // With it, the system would set it in a font of its own.
                    text[run.range].inlinePresentationIntent = nil
                    text[run.range].font = .code(inlineCode.style, isStrong: isBold || inlineCode.isStrong)
                    text[run.range].foregroundColor = Shade.inWords.color(in: colorScheme, accents)
                    // Its colour alone wouldn't tell it from other code.
                    if run.link != nil { text[run.range].underlineStyle = .single }
                } else if isSoft, isBold, run.link == nil {
                    text[run.range].foregroundColor = Color.primary
                }
            }
        }
        return text
    }

    private func name(of link: MessageLink) -> String? {
        switch link {
        case .thread(let id, _): model.board.anyThread(id)?.title
        case .project(let id): model.board.projects.first { $0.id == id }?.name
        case .name: nil
        }
    }
}

extension AttributedString {
    /// As something mentioned stands among other words, wherever it's written.
    func mentioned(in colour: Color) -> Self {
        var text = self
        text.inlinePresentationIntent = .stronglyEmphasized
        text.foregroundColor = colour
        return text
    }
}

private struct MessageList: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.dynamicTypeSize) private var typeSize
    @TextScale private var scale
    let items: [MessageText.Item]

    /// Between a mark and its words.
    private static let gap = 5.0

    /// Whether the marks stand in the margin. Large or long ones don't fit there.
    private var hangs: Bool {
        column.hangsMarks && typeSize <= .xLarge && items.allSatisfy(\.marker.isNarrow)
    }

    var body: some View {
        let hangs = hangs
        let indent = hangs ? ThreadColumn.margin : scale * Space.indent
        VStack(alignment: .leading, spacing: scale * Space.item) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: Self.gap) {
                    marker(item.marker, hangs: hangs)
                        .foregroundStyle(Aside())
                        .frame(minWidth: indent - Self.gap, alignment: .trailing)
                    MessageBlocks(blocks: item.blocks, spacing: Space.within)
                        .environment(\.threadColumn, column.inset(by: hangs ? 0 : indent))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, hangs ? -indent : 0)
    }

    @ViewBuilder
    private func marker(_ marker: MessageText.Item.Marker, hangs: Bool) -> some View {
        switch marker {
        case .bullet: Text(verbatim: "•")
        case .number(let number): Text(verbatim: "\(number).").font(hangs ? .footnote : nil).monospacedDigit()
        case .task(let isDone):
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .accessibilityLabel(isDone ? "Done" : "To do")
        }
    }
}

extension MessageText.Item.Marker {
    fileprivate var isNarrow: Bool {
        switch self {
        case .bullet: true
        case .number(let number): number < 10
        case .task: false
        }
    }
}

private struct MessageTable: View {
    @Environment(\.isSoft) private var isSoft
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
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 5) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
                let isHeader = index == 0 && table.hasHeader
                let isBelowLine = index == 1 && table.hasHeader
                if isBelowLine { Divider().gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        InlineText(text: cell)
                            .bold(isHeader)
                            .ink(isHeader ? Aside() : nil)
                            // What a row is about is known. What it says stands out.
                            .environment(\.isSoft, isSoft && column == 0 && !isHeader)
                            .frame(maxWidth: isWhole ? nil : 320, alignment: .leading)
                            .fixedSize(horizontal: isWhole, vertical: true)
                            .gridColumnAlignment(alignment(column))
                            .padding(.top, index == 0 || isBelowLine ? 0 : 5)
                    }
                }
            }
        }
        .font(.subheadline.monospacedDigit())
        .environment(\.inlineCode, .init(style: .footnote))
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
                .font(.code(.subheadline))
                .textSelection(.enabled)
                .fixedSize()
                .padding(12)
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
            Label(isDone ? "Copied" : "Copy", systemImage: isDone ? "checkmark" : "document.on.document")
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
