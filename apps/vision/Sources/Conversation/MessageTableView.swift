import SwiftUI

/// A table in a message. Its columns are as wide as what's in them asks for, and share the
/// room if that isn't enough. If their words don't fit side by side, it's pushed aside, and
/// what its rows are about stays.
struct MessageTable: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadColumn) private var column
    @Environment(\.isBubble) private var isBubble
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.legibilityWeight) private var weight
    @Environment(\.sky) private var sky
    @Environment(\.openURL) private var openURL
    let table: MessageText.Table
    @State private var cells = TableCells()
    /// What it's given, where that's less than the column around it says.
    @State private var given: Double?
    @State private var isLarge = false
    @State private var isSelecting = false
    @Namespace private var space
    /// The row VoiceOver is at.
    @State private var heard = 0

    /// More would hold up the scrolling of all that's around it.
    private static let most = 40
    /// More are easier to read by themselves, with the names of the columns in view.
    private static let few = 15

    var body: some View {
        let fit = cells.fit(
            table, rows: Self.most, in: min(column.width, given ?? .infinity),
            .init(size: size, isBold: weight == .bold, names: model.board.names(in: table)), breaks: TableCells.breaks)
        let look = TableLook(table, fit.widths, model.board.names(in: table), isSelectable: !TableCells.breaks)
        VStack(alignment: .leading, spacing: 0) {
            if !isBubble {
                Color.clear.frame(height: 0).onGeometryChange(for: Double.self) { $0.size.width } action: { given = $0 }
            }
            Group {
                if look.isPushed {
                    ScrollView(.horizontal) { rows(fit, look) }
                        .scrollIndicators(.hidden)
                        .contentMargins(.leading, column.lead, for: .scrollContent)
                        .contentMargins(.trailing, column.trail, for: .scrollContent)
                        .padding(.leading, -column.lead)
                        .padding(.trailing, -column.trail)
                } else {
                    rows(fit, look)
                }
            }
            .contentShape(.rect)
            .contextMenu {
                TableMenuItems(table: table, names: look.names, select: { isSelecting = true })
            } preview: {
                lifted(fit, look)
            }
            .grows("table", isOpen: isLarge, in: space, corner: nil)
            if look.isPushed || table.body.count > Self.few { enlarge }
        }
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
        .isOneStop(spoken(row: heard, look.names), place: place)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Table, \(table.body.count) \(table.body.count == 1 ? "row" : "rows")")
        .accessibilityIdentifier("table")
        .presentsSheet(isPresented: $isLarge) {
            LargeTable(table: table)
                .environment(\.openURL, OpenURLAction(handler: open))
                .colours(of: sky)
                .grown(from: "table", in: space)
        }
        .presentsSheet(isPresented: $isSelecting) {
            TextSelectionSheet(text: TableCopy(table, names: model.board.names(in: table)).markdown)
        }
        .holdsRow(isLarge || isSelecting)
    }

    // MARK: - For who can't see it

    private var place: SpokenPlace? {
        table.body.isEmpty
            ? nil
            : SpokenPlace(index: min(heard, table.body.count - 1), count: table.body.count) { heard += $0 }
    }

    /// A row at a time, each cell with the name of its column. By themselves the cells are in the
    /// large one.
    private func spoken(row: Int, _ names: [URL: String]) -> SpokenCard {
        let cells = table.body.isEmpty ? table.rows.first ?? [] : Array(table.body)[min(row, table.body.count - 1)]
        let links = cells.flatMap(\.addresses)
        return SpokenCard(
            label: table.spoken(cells, names), traits: [], open: { isLarge = true },
            others: links.map { url in
                .init(name: "Open \(names[url] ?? url.host() ?? "link")") { openURL(url) }
            } + [
                .init(name: "Open large") { isLarge = true },
                .init(name: "Copy table") { TableCopy(table, names: names).copy() },
            ])
    }

    private func rows(_ fit: TableCells.Fit, _ look: TableLook) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(fit.rows.enumerated()), id: \.offset) { index, row in
                TableRow(cells: row, look: look, isName: index == 0 && table.hasHeader, isLast: index == fit.rows.count - 1)
                    .equatable()
            }
        }
    }

    /// What's shown of it beside its menu: it has no ground of its own.
    private func lifted(_ fit: TableCells.Fit, _ look: TableLook) -> some View {
        rows(.init(widths: fit.widths, rows: Array(fit.rows.prefix(8))), look.still)
            .padding(16)
            .frame(maxWidth: column.width + 32, alignment: .leading)
            .fixedSize(horizontal: !look.isPushed, vertical: true)
            .background { Rectangle().fill(sky.map { AnyShapeStyle($0.ground) } ?? AnyShapeStyle(.background)) }
            .environment(model)
            .colours(of: sky)
    }

    private var enlarge: some View {
        Button { isLarge = true } label: {
            Group {
                if table.rows.count > Self.most {
                    Text("All \(table.body.count) rows").font(.subheadline).foregroundStyle(Shade.link)
                } else {
                    Label("Open large", systemImage: "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly)
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: ButtonSize.side + 8, minHeight: ButtonSize.side)
            .contentShape(.rect.inset(by: -4))
            .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("open-large-table")
    }

    /// The large one would only be in the way of another place in the app.
    private func open(_ url: URL) -> OpenURLAction.Result {
        if !["http", "https", "mailto"].contains(url.scheme?.lowercased()) { isLarge = false }
        openURL(url)
        return .handled
    }
}

extension MessageText.Table {
    /// "Way, Courier; Cost, 5".
    func spoken(_ cells: [AttributedString], _ names: [URL: String]) -> String {
        let headings = hasHeader && !body.isEmpty ? rows[0].map { $0.spoken(names) } : []
        return cells.enumerated().map { column, cell in
            let words = cell.spoken(names)
            guard headings.indices.contains(column), !headings[column].isEmpty else { return words }
            return "\(headings[column]), \(words.isEmpty ? "empty" : words)"
        }.joined(separator: "; ")
    }
}

extension ThreadBoard {
    /// What the threads and projects in a table are called.
    fileprivate func names(in table: MessageText.Table) -> [URL: String] {
        table.mentions.reduce(into: [:]) { names, url in names[url] = MessageLink(url).flatMap(name) }
    }
}

extension TableCells {
    /// Not where someone selects parts of a cell with a pointer.
    #if targetEnvironment(macCatalyst)
        fileprivate static let breaks = false
    #else
        fileprivate static let breaks = true
    #endif
}

/// What all rows of a table have in common.
private struct TableLook: Equatable {
    let widths: [Double]
    let gap: Double
    let sides: [MessageText.Table.Alignment]
    let headings: [String]
    let names: [URL: String]
    private(set) var isPushed: Bool
    /// How many columns stay as it's pushed aside, and where they stop.
    let kept: Int
    /// How far from the edge they stay, where the rows have a margin of their own.
    let lead: Double
    /// Whether someone can select what's in a cell. Where there's a menu, that takes the hold.
    let isSelectable: Bool

    @MainActor
    init(
        _ table: MessageText.Table, _ widths: TableWidths, _ names: [URL: String], lead: Double = 0, isSelectable: Bool
    ) {
        (self.widths, gap, isPushed) = (widths.widths, widths.gap, widths.isPushed)
        sides = (0..<table.columns).map(table.side)
        headings = table.hasHeader ? table.rows[0].map { $0.spoken(names) } : []
        (self.names, self.lead, self.isSelectable) = (names, lead, isSelectable)
        kept = widths.kept
    }

    /// Where nothing can be pushed.
    var still: Self {
        var look = self
        look.isPushed = false
        return look
    }
}

private struct TableRow: View, Equatable {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @TextScale private var scale
    let cells: [AttributedString]
    let look: TableLook
    let isName: Bool
    var isLast = false

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.cells == right.cells && left.look == right.look && left.isName == right.isName
            && left.isLast == right.isLast
    }

    /// Between a row's words and its line.
    private static let margin = 7.0
    /// How far what's pushed aside fades before it's gone.
    nonisolated private static let fade = 10.0

    var body: some View {
        // Names of two lines stand on the line, as those of one do.
        HStack(alignment: isName ? .lastTextBaseline : .firstTextBaseline, spacing: look.gap) {
            if look.isPushed {
                HStack(alignment: isName ? .lastTextBaseline : .firstTextBaseline, spacing: look.gap) {
                    ForEach(0..<look.kept, id: \.self) { cell($0) }
                }
                .visualEffect { [lead = look.lead] content, proxy in
                    content.offset(x: max(0, lead - proxy.frame(in: .scrollView(axis: .horizontal)).minX))
                }
                HStack(alignment: isName ? .lastTextBaseline : .firstTextBaseline, spacing: look.gap) {
                    ForEach(look.kept..<cells.count, id: \.self) { cell($0) }
                }
                .mask(alignment: .leading) { window }
            } else {
                ForEach(cells.indices, id: \.self) { cell($0) }
            }
        }
        .padding(.top, isName ? 0 : scale * Self.margin)
        .padding(.bottom, scale * (isName ? 5 : Self.margin))
        .overlay(alignment: .bottom) {
            if isName || !isLast {
                Rectangle()
                    .fill(isName ? Shade.softWords.opacity(0.5) : line)
                    .frame(height: isName ? 1 : 1 / displayScale)
            }
        }
        .font(isName ? .footnote.weight(.semibold).monospacedDigit() : .subheadline.monospacedDigit())
        .environment(\.inlineCode, .init(style: isName ? .caption : .footnote, isStrong: isName))
        .environment(\.isSoft, false)
        .ink(isName ? Shade.softWords : nil)
        .accessibilityElement(children: .contain)
    }

    private var line: Shade { contrast == .increased ? .softWords : .hairline }

    /// Leaves out what would be under the columns that stay.
    private var window: some View {
        let start = look.widths.prefix(look.kept).reduce(0, +) + look.gap * Double(look.kept)
        return HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.fade)
            Rectangle()
        }
        .padding(.leading, -Self.fade)
        .padding(.vertical, -20)
        .visualEffect { [lead = look.lead] content, proxy in
            content.offset(x: max(0, lead + start - proxy.frame(in: .scrollView(axis: .horizontal)).minX))
        }
    }

    @ViewBuilder
    private func cell(_ column: Int) -> some View {
        let text = cells[column]
        let words = text.spoken(look.names)
        let addresses = text.addresses
        let drawn = InlineText(text: text, isSelectable: look.isSelectable)
            .multilineTextAlignment(look.sides[column].text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: look.widths[column], alignment: look.sides[column].frame)
            .accessibilityLabel(
                isName || look.headings.isEmpty || look.headings[column].isEmpty
                    ? words : "\(look.headings[column]), \(words.isEmpty ? "empty" : words)")
            .accessibilityAddTraits(isName ? .isHeader : [])
        if addresses.isEmpty {
            drawn
        } else {
            drawn.accessibilityActions {
                ForEach(addresses, id: \.self) { url in
                    Button("Open \(look.names[url] ?? url.host() ?? "link")") { openURL(url) }
                }
            }
        }
    }
}

extension AttributedString {
    /// With the names of threads and projects, and without the signs that nobody sees.
    fileprivate func spoken(_ names: [URL: String]) -> String {
        runs.map { run in run.link.flatMap { names[$0] } ?? String(self[run.range].characters) }
            .joined().replacing("\u{200B}", with: "")
    }

    /// Where its links lead that can be opened.
    fileprivate var addresses: [URL] {
        var known: Set<URL> = []
        return runs.compactMap(\.link).filter {
            if case .name = MessageLink($0) { return false }
            return known.insert($0).inserted
        }
    }
}

extension MessageText.Table.Alignment {
    fileprivate var text: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    fileprivate var frame: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// What can be done with a table, before what can be done with the message it's in.
private struct TableMenuItems: View {
    @Environment(\.messageMenu) private var message
    let table: MessageText.Table
    let names: [URL: String]
    let select: () -> Void

    var body: some View {
        Section {
            Button("Copy table", systemImage: "tablecells") { TableCopy(table, names: names).copy() }
            if message == nil {
                Button("Select text…", systemImage: "character.cursor.ibeam", action: select)
            }
        }
        message
    }
}

/// All of a table in all the room there is. The names of its columns stay as it scrolls.
private struct LargeTable: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.legibilityWeight) private var weight
    @Environment(\.sky) private var sky
    let table: MessageText.Table
    @State private var cells = TableCells()
    @State private var width: Double?
    @State private var isCopied = false

    var body: some View {
        NavigationStack {
            Color.clear
                .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
                .overlay { if let width { rows(in: width) } }
                .background { Rectangle().fill(ground).ignoresSafeArea() }
                .navigationTitle("Table")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(isCopied ? "Copied" : "Copy table", systemImage: isCopied ? "checkmark" : "document.on.document") {
                            TableCopy(table, names: model.board.names(in: table)).copy()
                            isCopied = true
                        }
                    }
                }
        }
        #if os(visionOS)
            .frame(minWidth: 1000, minHeight: 760)
        #else
            .presentationSizing(.page)
        #endif
        .accessibilityIdentifier("large-table")
    }

    private var ground: AnyShapeStyle {
        #if os(visionOS)
            AnyShapeStyle(.clear)
        #else
            sky.map { AnyShapeStyle($0.ground) } ?? AnyShapeStyle(Color(uiColor: .systemBackground))
        #endif
    }

    /// Behind the names of the columns, for the rows not to show through.
    private var cover: AnyShapeStyle {
        #if os(visionOS)
            AnyShapeStyle(.regularMaterial)
        #else
            ground
        #endif
    }

    private func rows(in width: Double) -> some View {
        let names = model.board.names(in: table)
        // Here someone may hold a cell to copy it.
        let fit = cells.fit(
            table, rows: .max, in: width - 2 * ThreadColumn.margin,
            .init(size: size, isBold: weight == .bold, names: names), breaks: false)
        let look = TableLook(table, fit.widths, names, lead: ThreadColumn.margin, isSelectable: true)
        let body = fit.rows.dropFirst(table.hasHeader ? 1 : 0)
        return ScrollView(look.isPushed ? [.horizontal, .vertical] : .vertical) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(Array(body.enumerated()), id: \.offset) { index, row in
                        TableRow(cells: row, look: look, isName: false, isLast: index == body.count - 1).equatable()
                    }
                } header: {
                    if table.hasHeader, let first = fit.rows.first {
                        TableRow(cells: first, look: look, isName: true).equatable()
                            .padding(.top, 12)
                            // Up to the bar, too.
                            .background {
                                Rectangle().fill(cover).padding(.horizontal, -ThreadColumn.margin).padding(.top, -200)
                            }
                    }
                }
            }
            .frame(width: fit.widths.whole, alignment: .leading)
            .padding(.horizontal, ThreadColumn.margin)
            .padding(.bottom, 24)
            .frame(minWidth: width, alignment: .leading)
        }
        .defaultScrollAnchor(.topLeading)
    }
}
