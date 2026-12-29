import SwiftUI

/// Measures the cells of a table before any of it is laid out, and keeps what it found. So
/// each cell is laid out once, in the width it has then, and a row is as high as its
/// highest cell from the start.
@MainActor
final class TableCells {
    /// What a cell looks like depends on this, besides its text.
    struct Style: Equatable {
        var size = DynamicTypeSize.large
        var isBold = false
        /// What the threads and projects are called.
        var names: [URL: String] = [:]
    }

    struct Fit: Equatable {
        let widths: TableWidths
        /// The rows, with the places where something too long for its column may break.
        let rows: [[AttributedString]]
    }

    private struct Cell {
        let text: AttributedString
        let isName: Bool
        let measured: Measured
    }

    struct Measured: Equatable {
        /// On one line.
        var width = 0.0
        /// Its widest word, but of what may break no more than a good part.
        var word = 0.0
        /// The widest without a place to break.
        var longest = 0.0
    }

    private var style = Style()
    private var cells: [[Cell]] = []
    private var fit: Fit?
    private var room = 0.0
    private var source: MessageText.Table?

    /// `breaks` is whether what's too long may get a sign that nobody sees where it can
    /// break. It would come along if someone copied that part.
    func fit(_ table: MessageText.Table, rows count: Int, in room: Double, _ style: Style, breaks: Bool) -> Fit {
        let isSame = style == self.style && room == self.room
        if isSame, let fit, fit.rows.count == min(count, table.rows.count), source == table { return fit }
        let fonts = Fonts(style)
        if style != self.style { cells = [] }
        cells = table.rows.prefix(count).enumerated().map { row, texts in
            texts.enumerated().map { column, text in
                let isName = row == 0 && table.hasHeader
                if cells.indices.contains(row), cells[row].indices.contains(column) {
                    let known = cells[row][column]
                    if known.isName == isName, known.text == text { return known }
                }
                return Cell(text: text, isName: isName, measured: fonts.measure(text, isName: isName, style.names))
            }
        }
        let body = cells.dropFirst(table.hasHeader ? 1 : 0)
        let columns = (0..<table.columns).map { column in
            let name = table.hasHeader ? cells[0][column].measured : Measured()
            return TableWidths.Column(
                name: name.width, nameWord: name.word, cells: body.map { $0[column].measured.width },
                word: body.map { $0[column].measured.word }.max() ?? 0, isNumeric: table.numeric[column])
        }
        let widths = TableWidths(columns, room: room, scale: fonts.scale, keeping: isSame ? fit?.widths : nil)
        let rows = cells.map { row in
            row.enumerated().map { column, cell in
                breaks && cell.measured.longest > widths.widths[column] ? cell.text.breaking : cell.text
            }
        }
        let new = Fit(widths: widths, rows: rows)
        (self.style, self.room, source, fit) = (style, room, table, new)
        return new
    }

    /// Those the cells are drawn in, for UIKit to measure.
    @MainActor
    struct Fonts {
        private let plain, strong, code, strongCode: UIFont
        private let name, nameCode: UIFont
        let scale: Double

        init(_ style: Style) {
            let traits = UITraitCollection {
                $0.preferredContentSizeCategory = UIContentSizeCategory(style.size)
                $0.legibilityWeight = style.isBold ? .bold : .regular
            }
            func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight?) -> UIFont {
                let digits: [UIFontDescriptor.FeatureKey: Int] = [
                    .type: kNumberSpacingType, .selector: kMonospacedNumbersSelector,
                ]
                var look = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).fontDescriptor
                    .addingAttributes([.featureSettings: [digits]])
                if let weight {
                    look = look.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
                }
                return UIFont(descriptor: look, size: 0)
            }
            func code(_ style: Font.TextStyle, _ base: UIFont.TextStyle, isStrong: Bool) -> UIFont {
                let size = UIFontMetrics(forTextStyle: base).scaledValue(for: CodeFont.size(style), compatibleWith: traits)
                return .code(size: size, isStrong: isStrong || traits.legibilityWeight == .bold)
            }
            (plain, strong) = (font(.subheadline, nil), font(.subheadline, .semibold))
            name = font(.footnote, .semibold)
            self.code = code(.footnote, .footnote, isStrong: false)
            strongCode = code(.footnote, .footnote, isStrong: true)
            nameCode = code(.caption, .caption1, isStrong: true)
            scale = plain.pointSize / CodeFont.size(.subheadline)
        }

        private static let mayBreak = NSAttributedString.Key("mayBreak")
        /// A word of so many letters isn't one of a language.
        private static let longWord = 24
        /// What can break has this much at least.
        private static let part = 96.0

        func measure(_ text: AttributedString, isName: Bool, _ names: [URL: String]) -> Measured {
            var measured = Measured()
            guard !text.characters.isEmpty else { return measured }
            let words = NSMutableAttributedString()
            for run in text.runs {
                let intent = run.inlinePresentationIntent ?? []
                let mention = run.link.flatMap { MessageLink($0) == nil ? nil : $0 }
                let part = mention.flatMap { names[$0] } ?? String(text[run.range].characters)
                let isStrong = mention != nil || intent.contains(.stronglyEmphasized)
                let isCode = mention == nil && intent.contains(.code)
                let font =
                    switch (isName, isCode) {
                    case (true, false): name
                    case (true, true): nameCode
                    case (false, true): isStrong ? strongCode : code
                    case (false, false): isStrong ? strong : plain
                    }
                words.append(
                    NSAttributedString(
                        string: part, attributes: [.font: font, Self.mayBreak: isCode || run.link != nil && mention == nil]))
            }
            let string = words.string as NSString
            string.enumerateSubstrings(
                in: NSRange(location: 0, length: string.length), options: [.byLines, .substringNotRequired]
            ) { _, range, _, _ in
                let line = CTLineCreateWithAttributedString(words.attributedSubstring(from: range))
                func place(_ index: Int) -> Double { CTLineGetOffsetForStringIndex(line, index, nil) }
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                measured.width = max(measured.width, width.rounded(.up) + 1)
                var start = 0
                for end in 1...max(range.length, 1) where end <= range.length {
                    let last = string.character(at: range.location + end - 1)
                    let isSpace = last == 32 || last == 9
                    let next = end < range.length ? string.character(at: range.location + end) : nil
                    guard isSpace || next == nil || Self.breaks(after: last, before: next!) else { continue }
                    let stop = isSpace ? end - 1 : end
                    if stop > start {
                        let word = (place(stop) - place(start)).rounded(.up) + 1
                        let isLoose = stop - start > Self.longWord
                            || words.attribute(Self.mayBreak, at: range.location + start, effectiveRange: nil) as? Bool == true
                        measured.longest = max(measured.longest, word)
                        measured.word = max(measured.word, isLoose ? min(word, Self.part * scale) : word)
                    }
                    start = end
                }
            }
            return measured
        }

        /// Where a line can end within a word, as the system has it.
        private static func breaks(after last: UInt16, before next: UInt16) -> Bool {
            let isLetter = Unicode.Scalar(next)?.properties.isAlphabetic == true
            // In Chinese and Japanese everywhere.
            if (0x3040...0x9FFF).contains(last) || (0x3040...0x9FFF).contains(next) { return true }
            return [0x2D, 0x2F, 0x2013, 0x2014].contains(last) && isLetter
        }
    }
}

extension AttributedString {
    /// With signs that nobody sees where code, a path or an address can break.
    var breaking: Self {
        runs.reduce(into: AttributedString()) { text, run in
            let isCode = run.inlinePresentationIntent?.contains(.code) == true
            guard isCode || run.link.map({ MessageLink($0) == nil }) == true else {
                return text += self[run.range]
            }
            var words = ""
            for letter in self[run.range].characters {
                if let last = words.last {
                    let isAfterSign = "/_.:=&?,@-".contains(last) && (letter.isLetter || letter.isNumber)
                    if isAfterSign || last.isLowercase && letter.isUppercase { words.append("\u{200B}") }
                }
                words.append(letter)
            }
            text += AttributedString(words, attributes: run.attributes)
        }
    }
}
