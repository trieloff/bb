import Foundation

/// A message's Markdown, taken apart into what the app lays out.
struct MessageText: Equatable, Sendable {
    indirect enum Block: Equatable, Sendable {
        case paragraph(AttributedString)
        case heading(Int, AttributedString)
        case code(language: String?, String)
        case quote([Block])
        case list([Item])
        case table(Table)
        /// One, or several next to each other.
        case pictures([Picture])
        /// One that stands alone, or several below each other.
        case recordings([Recording])
        /// One to show live.
        case page(AgentPage)
        /// The start of one that isn't all there.
        case unfinishedPage(String)
        /// An interface described in A2UI.
        case surface(MessageSurface)
        case unfinishedSurface
        /// A diagram's source, in Graphviz's language as bb's plugin fmc has it.
        case diagram(String)
        case unfinishedDiagram(String)
        /// The browser an agent uses without a window, by its session.
        case browser(String)
        case rule
    }

    struct Picture: Equatable, Sendable { let source, alt: String }

    struct Item: Equatable, Sendable {
        enum Marker: Equatable, Sendable {
            case bullet
            case number(Int)
            case task(isDone: Bool)
        }
        let marker: Marker
        let blocks: [Block]
    }

    let source: String
    let blocks: [Block]
    private(set) var links: [Link] = []
    /// Those among other words, whose players are below it.
    private(set) var linkedRecordings: [Recording] = []

    /// `keepsBreaks` is for what a person wrote, where a new line means one.
    init(_ source: String, keepsBreaks: Bool = false) {
        self.source = source
        let parser = MessageTextParser(keepsBreaks: keepsBreaks, hasPlayers: true)
        blocks = parser.parse(source)
        if source.contains("://") { links = Self.links(in: blocks) }
        if source.contains("](") || source.contains("://") {
            linkedRecordings = Self.linkedRecordings(in: blocks)
        }
    }

    /// A whole file, where `picture` says what the address of a picture means.
    init(file source: String, picture: (String) -> String) {
        self.source = source
        blocks = MessageTextParser(keepsBreaks: false).parse(Self.showingHead(source))
            .map { $0.pictures(picture) }
    }

    /// What a surface says somewhere. It has pictures and pages by other means.
    init(surface source: String) {
        self.source = source
        blocks = MessageTextParser(keepsBreaks: false, isInSurface: true).parse(source)
    }

    /// Only a table.
    init(_ table: Table, of source: String) {
        self.source = source
        blocks = [.table(table)]
    }

    /// What shows of one an agent is still writing. The rows of a table come one by one, each
    /// when all of it is there, and a table once its columns are known.
    var written: [Block] {
        guard let last = blocks.last else { return blocks }
        if case .paragraph = last { return isHeadOfTable ? blocks.dropLast() : blocks }
        return source.last?.isNewline == true ? blocks : Block.withoutLastRow(blocks)
    }

    /// Whether it ends with the names of what will be columns, by all that's there.
    private var isHeadOfTable: Bool {
        let end = source.split(separator: "\n", omittingEmptySubsequences: false).suffix(4)
        let lines = (end.last?.isEmpty == true ? end.dropLast() : end)
            .map { $0.drop { $0 == " " } }.reversed().prefix { !$0.isEmpty }.map(String.init)
        return switch lines.count {
        case 1: lines[0].first == "|"
        case 2: lines[1].first == "|" && lines[0].allSatisfy { "|:- ".contains($0) }
        default: false
        }
    }

    /// Its words, without anything around them.
    var plain: String {
        func words(_ blocks: [Block]) -> [String] {
            blocks.flatMap { block -> [String] in
                switch block {
                case .paragraph(let text), .heading(_, let text): [String(text.characters)]
                case .code(_, let code): [code]
                case .quote(let blocks): words(blocks)
                case .list(let items): items.flatMap { words($0.blocks) }
                case .recordings(let recordings): recordings.map(\.name)
                default: []
                }
            }
        }
        return words(blocks).joined(separator: " ")
    }

    /// What's between two lines of dashes at the start isn't meant as Markdown.
    private static func showingHead(_ source: String) -> String {
        guard source.hasPrefix("---") else { return source }
        let lines = source.split(maxSplits: 200, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---"),
            lines[1].contains(":")
        else { return source }
        let head = ["~~~yaml"] + lines[1..<end] + ["~~~", ""]
        return (head + lines[(end + 1)...]).joined(separator: "\n")
    }

    /// Which block a heading is, by the name that GitHub gives it for links.
    func place(of name: String) -> Int? {
        var known: [String: Int] = [:]
        return blocks.firstIndex { block in
            guard case .heading(_, let text) = block else { return false }
            let base = String(text.characters).lowercased()
                .filter { $0.isLetter || $0.isNumber || " -_".contains($0) }
                .replacing(" ", with: "-")
            let count = known[base, default: 0]
            known[base] = count + 1
            return name.lowercased() == (count == 0 ? base : "\(base)-\(count)")
        }
    }

    /// Where it says the first thing, after any headings: in a report mostly the answer.
    var lead: Int { blocks.firstIndex { !$0.isHeading } ?? 0 }

    static func == (left: MessageText, right: MessageText) -> Bool { left.source == right.source }
}

extension MessageText.Block {
    var isHeading: Bool { if case .heading = self { true } else { false } }

    fileprivate func withoutLastRow() -> Self {
        switch self {
        // The line below the names is no row of its own.
        case .table(let table) where table.rows.count > (table.hasHeader ? 1 : 0):
            .table(table.dropLast())
        case .quote(let blocks): .quote(Self.withoutLastRow(blocks))
        case .list(let items):
            .list(
                items.enumerated().map { index, item in
                    guard index == items.count - 1 else { return item }
                    return .init(marker: item.marker, blocks: Self.withoutLastRow(item.blocks))
                })
        default: self
        }
    }

    fileprivate static func withoutLastRow(_ blocks: [Self]) -> [Self] {
        guard let last = blocks.last else { return blocks }
        return blocks.dropLast() + [last.withoutLastRow()]
    }

    /// With its pictures where `source` says they are.
    fileprivate func pictures(_ source: (String) -> String) -> Self {
        switch self {
        case .pictures(let pictures):
            .pictures(pictures.map { .init(source: source($0.source), alt: $0.alt) })
        case .quote(let blocks): .quote(blocks.map { $0.pictures(source) })
        case .list(let items):
            .list(items.map { .init(marker: $0.marker, blocks: $0.blocks.map { $0.pictures(source) }) })
        default: self
        }
    }
}

extension MessageText: Decodable {
    init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }
}

/// Where a link in a message leads, if not to an address.
enum MessageLink: Equatable {
    /// With the number of a message in it, if it's about one.
    case thread(String, message: Int? = nil)
    case project(String)
    /// Nowhere, as a file or a command that a message only names.
    case name

    static let scheme = "bb-mention"

    init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        let id = url.lastPathComponent
        switch url.host() {
        case "project": self = .project(id)
        case "name": self = .name
        default: self = .thread(id, message: Self.message(url.fragment()))
        }
    }

    /// What `words` in a message stand for, such as "@thread:thr_…".
    init(standingFor words: String) {
        self = MessageLinks.links(in: words).first?.link ?? .name
    }

    /// Reads the end of an address, "msg=42".
    static func message(_ fragment: String?) -> Int? {
        fragment.flatMap { $0.hasPrefix("msg=") ? Int($0.dropFirst(4)) : nil }
    }

    var url: URL? {
        switch self {
        case .thread(let id, let message):
            URL(string: "\(Self.scheme)://thread/\(id)" + (message.map { "#msg=\($0)" } ?? ""))
        case .project(let id): URL(string: "\(Self.scheme)://project/\(id)")
        case .name: URL(string: "\(Self.scheme)://name/")
        }
    }
}

/// A surface in a message.
enum MessageSurface: Hashable, Sendable {
    /// Written in the message, and which of its surfaces it is.
    case written(String, index: Int)
    /// In a file, which opens beside the thread.
    case file(String, title: String, isInWorkspace: Bool)
}

/// The ways an agent puts something of its own in a message, those of bb's plugins
/// inline-vis and a2ui: a code block of that language, or a line that names a file. The one
/// of browser-automation is a line that names a session.
enum AgentPageMarks {
    static let page: String? = "inline-vis"
    /// Such a line is made a code block as well, for the Markdown to keep it.
    static let file: String? = "inline-vis-file"
    private static let line = "::inline-vis{"

    static let diagram: String? = "fmc"

    static let surfaceFile: String? = "a2ui-file"
    private static let surfaceLine = "::a2ui{"

    static let browser: String? = "browser-preview-session"
    private static let browserLine = "::browser-preview{"

    /// What the language of a surface is made, with its number after it.
    private static let surface = "a2ui-"

    /// Which surface of the message the code block with this language is.
    static func surface(_ language: String?) -> Int? {
        guard let language, language.hasPrefix(surface) else { return nil }
        return Int(language.dropFirst(surface.count))
    }

    /// Also answers whether the last page or surface has no end.
    static func prepare(_ source: String) -> (source: String, isUnfinished: Bool) {
        guard source.contains("inline-vis") || source.localizedCaseInsensitiveContains("a2ui")
            || source.localizedCaseInsensitiveContains("fmc") || source.contains(browserLine)
        else {
            return (source, false)
        }
        var fence: (mark: Character, count: Int, isPage: Bool)?
        var surfaces = 0
        var lines: [Substring] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.drop { $0 == " " || $0 == "\t" }
            let mark = text.first.flatMap { "`~".contains($0) ? $0 : nil }
            let count = mark.map { mark in text.prefix { $0 == mark }.count } ?? 0
            if let open = fence {
                let isEnd = mark == open.mark && count >= open.count
                    && text.dropFirst(count).allSatisfy(\.isWhitespace)
                if isEnd { fence = nil }
            } else if let mark, count >= 3 {
                let language = text.dropFirst(count).trimmingCharacters(in: .whitespaces)
                let name = language.prefix { !$0.isWhitespace }.lowercased()
                let isSurface = name == "a2ui"
                fence = (mark, count, language == page || isSurface || name == diagram)
                if name == diagram {
                    // Whatever comes after it there.
                    lines.append("\(line.prefix(line.count - text.count + count))fmc")
                    continue
                }
                if isSurface {
                    let start = line.prefix(line.count - text.count + count)
                    lines.append("\(start)\(Self.surface)\(surfaces)")
                    surfaces += 1
                    continue
                }
            } else if let file = [Self.line: file, surfaceLine: surfaceFile, browserLine: browser]
                .first(where: { text.hasPrefix($0.key) })?.value
            {
                let indent = line.prefix(line.count - text.count)
                // One without an end isn't written out yet.
                guard text.contains("}") else { continue }
                lines += ["", "\(indent)```\(file)", line, "\(indent)```", ""]
                continue
            }
            lines.append(line)
        }
        return (lines.joined(separator: "\n"), fence?.isPage == true)
    }

    private static func values(_ line: String) -> [String: String] {
        var values: [String: String] = [:]
        for match in line.matches(of: /(\w+)=(?:"([^"]*)"|'([^']*)'|([^\s"'}]+))/) {
            values[String(match.1)] = String(match.2 ?? match.3 ?? match.4 ?? "")
        }
        return values
    }

    static func surfaceFile(_ line: String) -> MessageSurface? {
        let values = values(line)
        guard let file = values["file"]?.trimmingCharacters(in: .whitespaces), !file.isEmpty else { return nil }
        let title = values["title"]?.trimmingCharacters(in: .whitespaces) ?? ""
        return .file(
            file, title: title.isEmpty ? SurfaceText.name(of: file) : title,
            isInWorkspace: values["source"] == "workspace")
    }

    static func browser(_ line: String) -> String? {
        values(line)["session"].flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
    }

    static func file(_ line: String) -> AgentPage? {
        let values = values(line)
        guard let file = values["file"], !file.isEmpty else { return nil }
        let height = values["height"].flatMap(Double.init).flatMap { (80...2000).contains($0) ? $0 : nil }
        return .file(file, source: values["source"], height: height)
    }
}

/// Builds the blocks from Foundation's Markdown, which tells for each piece of
/// text what it stands in, from the innermost to the outermost.
private struct MessageTextParser {
    typealias Block = MessageText.Block
    private typealias Kind = PresentationIntent.Kind

    let keepsBreaks: Bool
    /// Whether it's only words, with nothing of its own in them.
    var isInSurface = false
    /// Whether a link to a recording that stands alone is one to play. Elsewhere it's a link.
    var hasPlayers = false
    /// What Foundation doesn't tell of the tables.
    private var marks: TableMarks?

    init(keepsBreaks: Bool, isInSurface: Bool = false, hasPlayers: Bool = false) {
        (self.keepsBreaks, self.isInSurface, self.hasPlayers) = (keepsBreaks, isInSurface, hasPlayers)
    }

    private struct Run {
        let text: AttributedString
        /// From the outermost to the innermost.
        let path: [PresentationIntent.IntentType]
    }

    func parse(_ source: String) -> [Block] {
        guard !isInSurface else { return blocks(of: source) }
        let (source, isUnfinished) = AgentPageMarks.prepare(source)
        var blocks = blocks(of: source)
        if isUnfinished, let last = blocks.last {
            switch last {
            case .page(.source(let start)): blocks[blocks.count - 1] = .unfinishedPage(start)
            case .surface: blocks[blocks.count - 1] = .unfinishedSurface
            case .diagram(let start): blocks[blocks.count - 1] = .unfinishedDiagram(start)
            default: break
            }
        }
        return blocks
    }

    private func blocks(of source: String) -> [Block] {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard let text = try? AttributedString(markdown: source, options: options) else {
            return [.paragraph(AttributedString(source))]
        }
        let runs = text.runs.flatMap { run in
            let path = run.presentationIntent?.components.reversed() ?? []
            return Self.showingPictures(AttributedString(text[run.range])).map { Run(text: $0, path: path) }
        }
        var parser = self
        parser.marks = TableMarks(source)
        return parser.blocks(runs[...], depth: 0)
    }

    /// Those that HTML has among the text are ones like any other.
    private static func showingPictures(_ run: AttributedString) -> [AttributedString] {
        let intent = run.runs.first?.inlinePresentationIntent ?? []
        guard intent.contains(.inlineHTML) || intent.contains(.blockHTML) else { return [run] }
        let source = String(run.characters)
        var parts: [AttributedString] = []
        var start = source.startIndex
        for match in source.matches(of: /<img\s[^>]*>/.ignoresCase()) {
            func value(_ name: String) -> String? {
                let pattern = "\\s\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))"
                guard let found = try? Regex(pattern).ignoresCase().firstMatch(in: match.output) else { return nil }
                let value = found[1].substring ?? found[2].substring ?? found[3].substring
                return value.map { $0.replacingOccurrences(of: "&amp;", with: "&") }
            }
            guard let url = value("src").flatMap({ URL(string: $0) }) else { continue }
            parts.append(AttributedString(source[start..<match.range.lowerBound], attributes: run.runs.first!.attributes))
            var picture = AttributedString(value("alt") ?? "")
            // Without a letter there'd be nothing to have the address.
            if picture.characters.isEmpty { picture = AttributedString(" ") }
            picture.imageURL = url
            parts.append(picture)
            start = match.range.upperBound
        }
        guard !parts.isEmpty else { return [run] }
        parts.append(AttributedString(source[start...], attributes: run.runs.first!.attributes))
        return parts.filter { !$0.characters.isEmpty }
    }

    /// The runs that share what they stand in at a depth.
    private func groups(_ runs: ArraySlice<Run>, depth: Int) -> [ArraySlice<Run>] {
        var groups: [ArraySlice<Run>] = []
        var start = runs.startIndex
        while start < runs.endIndex {
            let identity = identity(runs[start], depth)
            let end = runs[start...].firstIndex { self.identity($0, depth) != identity }
            groups.append(runs[start..<(end ?? runs.endIndex)])
            start = end ?? runs.endIndex
        }
        return groups
    }

    private func identity(_ run: Run, _ depth: Int) -> Int? {
        run.path.indices.contains(depth) ? run.path[depth].identity : nil
    }

    private func kind(_ runs: ArraySlice<Run>, _ depth: Int) -> Kind? {
        runs.first.flatMap { $0.path.indices.contains(depth) ? $0.path[depth].kind : nil }
    }

    private func blocks(_ runs: ArraySlice<Run>, depth: Int) -> [Block] {
        joined(groups(runs, depth: depth).flatMap { group -> [Block] in
            switch kind(group, depth) {
            case .header(let level): [.heading(level, inline(group))]
            case .codeBlock(let language) where isInSurface: [.code(language: language, code(group))]
            case .codeBlock(AgentPageMarks.page): [.page(.source(code(group)))]
            case .codeBlock(AgentPageMarks.diagram): [.diagram(code(group))]
            case .codeBlock(AgentPageMarks.surfaceFile):
                [AgentPageMarks.surfaceFile(code(group)).map(Block.surface) ?? .paragraph(.init(code(group)))]
            case .codeBlock(AgentPageMarks.file):
                [AgentPageMarks.file(code(group)).map(Block.page) ?? .paragraph(.init(code(group)))]
            case .codeBlock(AgentPageMarks.browser):
                [AgentPageMarks.browser(code(group)).map(Block.browser) ?? .paragraph(.init(code(group)))]
            case .codeBlock(let language):
                [
                    AgentPageMarks.surface(language).map { .surface(.written(code(group), index: $0)) }
                        ?? .code(language: language, code(group))
                ]
            case .thematicBreak: [.rule]
            case .blockQuote: [.quote(blocks(group, depth: depth + 1))]
            case .orderedList: [.list(items(group, depth: depth + 1, isOrdered: true))]
            case .unorderedList: [Self.players(items(group, depth: depth + 1, isOrdered: false))]
            case .table(let columns): [.table(table(group, depth: depth + 1, columns))]
            default: paragraph(group)
            }
        })
    }

    /// A list of nothing but recordings needs no marks.
    private static func players(_ items: [MessageText.Item]) -> Block {
        let recordings = items.compactMap { item -> [Recording]? in
            guard item.marker == .bullet, item.blocks.count == 1, case .recordings(let all) = item.blocks[0]
            else { return nil }
            return all
        }
        return recordings.count == items.count ? .recordings(recordings.flatMap(\.self)) : .list(items)
    }

    /// Has pictures that follow one another stand side by side, and recordings close together.
    private func joined(_ blocks: [Block]) -> [Block] {
        blocks.reduce(into: []) { blocks, block in
            if case .pictures(let more) = block, case .pictures(let known) = blocks.last {
                blocks[blocks.count - 1] = .pictures(known + more)
            } else if case .recordings(let more) = block, case .recordings(let known) = blocks.last {
                blocks[blocks.count - 1] = .recordings(known + more)
            } else {
                blocks.append(block)
            }
        }
    }

    private func code(_ runs: ArraySlice<Run>) -> String {
        let text = runs.map { String($0.text.characters) }.joined()
        return text.hasSuffix("\n") ? String(text.dropLast()) : text
    }

    // MARK: - Lists and tables

    private func items(_ runs: ArraySlice<Run>, depth: Int, isOrdered: Bool) -> [MessageText.Item] {
        groups(runs, depth: depth).map { group in
            var blocks = blocks(group, depth: depth + 1)
            if let isDone = Self.takeTask(&blocks) {
                return .init(marker: .task(isDone: isDone), blocks: blocks)
            }
            guard isOrdered, case .listItem(let ordinal) = kind(group, depth) else {
                return .init(marker: .bullet, blocks: blocks)
            }
            return .init(marker: .number(ordinal), blocks: blocks)
        }
    }

    /// The box of a task is plain text to Foundation.
    private static func takeTask(_ blocks: inout [Block]) -> Bool? {
        guard case .paragraph(var text) = blocks.first else { return nil }
        let start = String(text.characters.prefix(4)).lowercased()
        guard start == "[ ] " || start == "[x] " else { return nil }
        text.characters.removeFirst(4)
        blocks[0] = .paragraph(text)
        return start == "[x] "
    }

    private func table(
        _ runs: ArraySlice<Run>, depth: Int, _ columns: [PresentationIntent.TableColumn]
    ) -> MessageText.Table {
        var hasHeader = false
        let rows = groups(runs, depth: depth).map { row in
            if kind(row, depth) == .tableHeaderRow { hasHeader = true }
            var cells = [AttributedString](repeating: AttributedString(), count: columns.count)
            for cell in groups(row, depth: depth + 1) {
                guard case .tableCell(let column) = kind(cell, depth + 1), column < cells.count
                else { continue }
                cells[column] = inline(cell)
            }
            return cells
        }
        return .init(alignments: marks?.next(columns) ?? [], rows: rows, hasHeader: hasHeader)
    }

    // MARK: - Text

    /// Pictures stand on their own; the text around them is split there.
    private func paragraph(_ runs: ArraySlice<Run>) -> [Block] {
        runs.split(omittingEmptySubsequences: false) { $0.text.runs.first?.imageURL != nil }
            .enumerated()
            .reduce(into: []) { blocks, part in
                if part.offset > 0 {
                    let picture = runs[runs.index(before: part.element.startIndex)].text
                    if !isInSurface, let url = picture.runs.first?.imageURL {
                        blocks.append(
                            .pictures([
                                .init(
                                    source: url.relativeString.removingPercentEncoding
                                        ?? url.relativeString,
                                    alt: String(picture.characters).trimmingCharacters(in: .whitespaces))
                            ]))
                    }
                }
                let text = inline(part.element)
                if hasPlayers, let recording = Recording(alone: text) {
                    blocks.append(.recordings([recording]))
                } else if text.characters.contains(where: { !$0.isWhitespace }) {
                    blocks.append(.paragraph(text))
                }
            }
    }

    private func inline(_ runs: ArraySlice<Run>) -> AttributedString {
        var text = runs.reduce(into: AttributedString()) { text, run in
            text += styled(run.text)
        }
        MessageLinks.find(in: &text)
        return text
    }

    private func styled(_ run: AttributedString) -> AttributedString {
        var text = run
        text.presentationIntent = nil
        let intent = run.runs.first?.inlinePresentationIntent ?? []
        if intent.contains(.softBreak) { return AttributedString(keepsBreaks ? "\n" : " ") }
        if intent.contains(.lineBreak) { return AttributedString("\n") }
        guard intent.contains(.inlineHTML) || intent.contains(.blockHTML) else { return text }
        // The page draws a few tags. Without them the text still reads.
        let source = String(run.characters)
        let isBreak = source.range(of: "^<br\\s*/?>$", options: [.regularExpression, .caseInsensitive])
        if isBreak != nil { return AttributedString("\n") }
        return AttributedString(
            source.replacingOccurrences(
                of: "</?[A-Za-z][^>]*>|<!--.*?-->", with: "", options: .regularExpression))
    }
}

/// Finds what's a link without being marked as one: addresses, and the ids of
/// threads and projects.
enum MessageLinks {
    private nonisolated(unsafe) static let address = /https?:\/\/[^\s<>"'`]+/
    private nonisolated(unsafe) static let mention =
        /@?(?:thread:)?(thr_[a-z0-9]{10,})(?:#msg=(\d+))?|@?(?:project:)?(proj_[a-z0-9]{10})/

    static func find(in text: inout AttributedString) {
        let plain = String(text.characters)
        guard plain.contains("://") || plain.contains("thr_") || plain.contains("proj_") else {
            return
        }
        for match in plain.matches(of: address) {
            let found = trimmed(plain[match.range])
            guard let url = URL(string: String(found)) else { continue }
            mark(found.startIndex..<found.endIndex, of: plain, as: url, in: &text)
        }
        for (link, range) in links(in: plain) where isWord(range, of: plain) {
            guard let url = link.url else { continue }
            mark(range, of: plain, as: url, in: &text)
        }
    }

    static func links(in plain: String) -> [(link: MessageLink, range: Range<String.Index>)] {
        plain.matches(of: mention).compactMap { match in
            let link: MessageLink? =
                match.1.map { .thread(String($0), message: match.2.flatMap { Int($0) }) }
                ?? match.3.map { .project(String($0)) }
            return link.map { ($0, match.range) }
        }
    }

    private static func mark(
        _ range: Range<String.Index>, of plain: String, as url: URL,
        in text: inout AttributedString
    ) {
        let start = plain.distance(from: plain.startIndex, to: range.lowerBound)
        let count = plain.distance(from: range.lowerBound, to: range.upperBound)
        let from = text.characters.index(text.startIndex, offsetBy: start)
        let to = text.characters.index(from, offsetBy: count)
        let isPlain = text[from..<to].runs.allSatisfy { run in
            let isCode = run.inlinePresentationIntent?.contains(.code) ?? false
            // A mention is one in code as well, an address there is an example.
            return run.link == nil && (!isCode || url.scheme == MessageLink.scheme)
        }
        guard isPlain else { return }
        text[from..<to].link = url
    }

    /// A sentence's end isn't the address's.
    private static func trimmed(_ address: Substring) -> Substring {
        var address = address
        while let last = address.last {
            let closes = last == ")" || last == "]"
            let isOpened = address.contains(last == ")" ? "(" : "[")
            guard ".,;:!?*_~".contains(last) || (closes && !isOpened) else { break }
            address.removeLast()
        }
        return address
    }

    static func isWord(_ range: Range<String.Index>, of text: String) -> Bool {
        let isInside = { (character: Character) in
            character.isLetter || character.isNumber || "_-/".contains(character)
        }
        if range.lowerBound > text.startIndex,
            isInside(text[text.index(before: range.lowerBound)])
        {
            return false
        }
        return range.upperBound == text.endIndex || !isInside(text[range.upperBound])
    }
}
