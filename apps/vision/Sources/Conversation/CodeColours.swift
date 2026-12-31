import JavaScriptCore
import SwiftUI

/// Pieces of some code that belong together.
struct CodeRun: Equatable, Sendable {
    /// What a piece is, in the order of CODE_KINDS in packages/vision-timeline.
    enum Kind: Int, CaseIterable, Sendable {
        case plain, keyword, string, comment, value, name, type, attribute, tag, added, removed
    }

    /// In UTF-16.
    var length: Int
    let kind: Kind
}

/// Reads what's in files, away from the screen: what the pieces of code are, which
/// highlight.js knows, and what a page needs to be shown.
actor CodeReader {
    static let shared = CodeReader()

    /// More takes longer than one cares to wait for some colour.
    private static let most = 400_000

    private var code: JSValue?

    /// `name` is that of the file or the language. Nothing for one that isn't known.
    func runs(of text: String, _ name: String) -> [CodeRun] {
        guard !text.isEmpty, text.utf16.count <= Self.most, let code = loaded(),
            let json = code.invokeMethod("codeRuns", withArguments: [text, name])?.toString(),
            let numbers = try? JSONDecoder().decode([Int].self, from: Data(json.utf8))
        else { return [] }
        return stride(from: 0, to: numbers.count - 1, by: 2).map {
            CodeRun(length: numbers[$0], kind: .init(rawValue: numbers[$0 + 1]) ?? .plain)
        }
    }

    func runs(ofEach lines: [String], _ name: String) -> [[CodeRun]] {
        Self.split(runs(of: lines.joined(separator: "\n"), name), at: lines.map(\.utf16.count))
    }

    /// Those of the lines of a file, or of what changed in one: what it was and what it
    /// is are each read as a whole.
    func runs(of lines: [CodeLine], _ name: String) -> [CodeLine.ID: [CodeRun]] {
        var found: [CodeLine.ID: [CodeRun]] = [:]
        for kind in [CodeLine.Kind.removed, .added] where kind == .added || lines.contains(where: { $0.kind == kind }) {
            let side = lines.filter { $0.kind == .plain || $0.kind == kind }
            for (line, runs) in zip(side, runs(ofEach: side.map(\.text), name)) { found[line.id] = runs }
        }
        return found
    }

    static func split(_ runs: [CodeRun], at lengths: [Int]) -> [[CodeRun]] {
        var rest = runs[...]
        var left = rest.popFirst()
        return lengths.map { length in
            var line: [CodeRun] = []
            // What ends the line belongs to it.
            var room = length + 1
            while room > 0, let run = left {
                let count = min(run.length, room)
                let shown = min(count, max(0, room - 1))
                if shown > 0 { line.append(.init(length: shown, kind: run.kind)) }
                room -= count
                left = count < run.length ? .init(length: run.length - count, kind: run.kind) : rest.popFirst()
            }
            return line
        }
    }

    /// A page, and what dresses it.
    struct Page: Decodable, Equatable, Sendable { let document, theme: String }

    /// One that's a file, whose own addresses start from `base`. It keeps its looks if it
    /// has any.
    func page(_ html: String, base: String, _ look: PageLook.Look) -> Page? {
        loaded()?.invokeMethod("filePage", withArguments: [html, base, look.json, PageFont.css])?.toString()
            .flatMap { try? JSONDecoder().decode(Page.self, from: Data($0.utf8)) }
    }

    /// The names of what a page needs of bb's theme.
    var pageTokens: String { loaded()?.invokeMethod("pageTokens", withArguments: [])?.toString() ?? "[]" }

    var kinds: [String] {
        loaded()?.objectForKeyedSubscript("CODE_KINDS")?.toArray() as? [String] ?? []
    }

    private func loaded() -> JSValue? {
        if let code { return code }
        guard let url = Bundle.main.url(forResource: "code", withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8), let context = JSContext()
        else { return nil }
        context.evaluateScript(source)
        code = context.objectForKeyedSubscript("BBCode").flatMap { $0.isObject ? $0 : nil }
        return code
    }
}

extension CodeRun.Kind {
    var color: Color? { Self.colors[self] }

    /// For a ground that's always dark, as a terminal's is.
    var dark: UInt32? { shades?.dark }

    /// Made once, however much code there is.
    private static let colors = Dictionary(
        uniqueKeysWithValues: allCases.compactMap { kind in kind.shades.map { (kind, color($0.light, $0.dark)) } })

    /// GitHub's, which one knows and can read on either ground.
    private var shades: (light: UInt32, dark: UInt32)? {
        switch self {
        case .plain: nil
        case .keyword: (0xCF222E, 0xFF7B72)
        case .string: (0x0A3069, 0xA5D6FF)
        case .comment:
            // The glass of Apple Vision Pro is lighter than GitHub's ground.
            #if os(visionOS)
                (0xC3C9D1, 0xC3C9D1)
            #else
                (0x59636E, 0x9198A1)
            #endif
        case .value, .attribute: (0x0550AE, 0x79C0FF)
        case .name: (0x8250DF, 0xD2A8FF)
        case .type: (0x953800, 0xFFA657)
        case .tag, .added: (0x116329, 0x7EE787)
        case .removed: (0x82071E, 0xFFA198)
        }
    }

    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        let (light, dark) = (UIColor(Color(hex: light)), UIColor(Color(hex: dark)))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

extension String {
    /// More than this in one piece is for no one to read.
    private static let mostColoured = 20_000

    /// With its pieces in their colours, as far as they're known.
    func coloured(_ runs: [CodeRun]) -> AttributedString {
        guard !runs.isEmpty, utf16.count <= Self.mostColoured else { return AttributedString(self) }
        return pieces(runs).reduce(into: AttributedString()) { result, piece in
            var part = AttributedString(piece.text)
            part.foregroundColor = piece.kind.color
            result += part
        }
    }

    /// What comes after the last run is plain.
    func pieces(_ runs: [CodeRun]) -> [(text: Substring, kind: CodeRun.Kind)] {
        var pieces: [(text: Substring, kind: CodeRun.Kind)] = []
        var start = startIndex
        for run in runs where start < endIndex {
            guard let end = utf16.index(start, offsetBy: run.length, limitedBy: endIndex) else { break }
            pieces.append((self[start..<end], run.kind))
            start = end
        }
        if start < endIndex { pieces.append((self[start...], .plain)) }
        return pieces
    }
}
