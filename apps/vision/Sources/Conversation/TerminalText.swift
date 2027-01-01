import SwiftUI
import UIKit

/// Lines as a terminal shows them.
struct TerminalText: Equatable, Sendable {
    enum Ink: Equatable, Sendable {
        case plain, dim, red, green, yellow, blue, magenta, cyan, bright
        /// As in a file.
        case code(CodeRun.Kind)
        /// One the output names itself.
        case own(UInt32)
    }

    struct Style: Equatable, Sendable {
        var ink = Ink.plain
        var isBold = false
        var isItalic = false
        var isUnderlined = false
    }

    struct Piece: Equatable, Sendable {
        var text: String
        var style = Style()
    }

    struct Line: Equatable, Sendable {
        enum Mark: Sendable { case added, removed }
        var pieces: [Piece]
        var mark: Mark?

        init(_ pieces: [Piece], mark: Mark? = nil) {
            self.pieces = pieces
            self.mark = mark
        }

        init(_ text: String, _ ink: Ink = .plain, mark: Mark? = nil) {
            self.init([Piece(text: text, style: .init(ink: ink))], mark: mark)
        }
    }

    var lines: [Line] = []

    var plain: String {
        lines.map { $0.pieces.map(\.text).joined() }.joined(separator: "\n")
    }

    static func lines(of text: String, _ ink: Ink) -> [Line] {
        text.trimmingCharacters(in: .newlines).components(separatedBy: .newlines)
            .map { Line($0, ink) }
    }

    // MARK: - What a program printed

    /// Takes the colours programs write for terminals, and leaves out the rest of
    /// their codes. `most` keeps to the last lines.
    init(output: String, most: Int = .max) {
        var style = Style()
        let source = output.replacing("\r\n", with: "\n").trimmingCharacters(in: .newlines)
        guard !source.isEmpty else { return }
        for line in source.split(separator: "\n", omittingEmptySubsequences: false).suffix(most) {
            lines.append(Line(Self.pieces(Self.last(of: line), &style)))
        }
    }

    init(_ lines: [Line] = []) { self.lines = lines }

    /// With colours in its JSON, unless the program gave the line some itself.
    var colouringJSON: Self {
        let texts = lines.map { line in
            line.pieces.count == 1 && line.pieces[0].style == Style() ? line.pieces[0].text : ""
        }
        var result = self
        for (index, runs) in PrintedJSON.runs(of: texts).enumerated() where !runs.isEmpty {
            result.lines[index].pieces = texts[index].pieces(runs).map { text, kind in
                Piece(text: String(text), style: .init(ink: kind == .plain ? .plain : .code(kind)))
            }
        }
        return result
    }

    /// What's left of a line that was written over, as those that show progress are.
    private static func last(of line: Substring) -> Substring {
        guard line.contains("\r") else { return line }
        return line.split(separator: "\r").last ?? ""
    }

    private static func pieces(_ line: Substring, _ style: inout Style) -> [Piece] {
        var pieces: [Piece] = []
        var text = ""
        var rest = line.unicodeScalars[...]
        func end() {
            if !text.isEmpty { pieces.append(Piece(text: text, style: style)) }
            text = ""
        }
        while let next = rest.popFirst() {
            guard next == "\u{1B}" else {
                if next == "\t" || next.value >= 32, next.value != 127 { text.unicodeScalars.append(next) }
                continue
            }
            switch rest.popFirst() {
            case "[":
                let codes = rest.prefix { !(64...126).contains($0.value) }
                rest = rest[codes.endIndex...]
                guard rest.popFirst() == "m" else { continue }
                end()
                let numbers = codes.split(whereSeparator: { $0 == ";" || $0 == ":" }).map { Int(String($0)) ?? 0 }
                apply(numbers.isEmpty ? [0] : numbers, to: &style)
            case "]":
                // The window's title or a link's address, up to a bell or "ESC \".
                while let scalar = rest.popFirst(), scalar != "\u{07}" {
                    if scalar == "\u{1B}" { _ = rest.popFirst(); break }
                }
            default: break
            }
        }
        end()
        return pieces
    }

    private static let inks: [Ink] = [.dim, .red, .green, .yellow, .blue, .magenta, .cyan, .plain]

    private static func apply(_ codes: [Int], to style: inout Style) {
        var codes = codes[...]
        while let code = codes.popFirst() {
            switch code {
            case 0: style = Style()
            case 1: style.isBold = true
            case 2: style.ink = .dim
            case 3: style.isItalic = true
            case 4: style.isUnderlined = true
            case 22:
                style.isBold = false
                if style.ink == .dim { style.ink = .plain }
            case 23: style.isItalic = false
            case 24: style.isUnderlined = false
            case 30...37: style.ink = inks[code - 30]
            case 39: style.ink = .plain
            case 90...97: style.ink = code == 97 ? .bright : inks[code - 90]
            case 38:
                if let ink = extended(&codes) { style.ink = ink }
            // The colour behind the text isn't shown, but its numbers aren't codes.
            case 48: _ = extended(&codes)
            default: break
            }
        }
    }

    private static func extended(_ codes: inout ArraySlice<Int>) -> Ink? {
        switch codes.popFirst() {
        case 2 where codes.count >= 3:
            let parts = codes.prefix(3).map { UInt32(min(max($0, 0), 255)) }
            codes = codes.dropFirst(3)
            return .own(parts[0] << 16 | parts[1] << 8 | parts[2])
        case 5:
            guard let number = codes.popFirst() else { return nil }
            switch number {
            case 0...7: return inks[number]
            case 8...15: return number == 15 ? .bright : inks[number - 8]
            case 16...231:
                let level = { (step: Int) in UInt32(step == 0 ? 0 : 55 + step * 40) }
                let cube = number - 16
                return .own(level(cube / 36) << 16 | level(cube / 6 % 6) << 8 | level(cube % 6))
            case 232...255:
                let grey = UInt32(8 + (number - 232) * 10)
                return .own(grey << 16 | grey << 8 | grey)
            default: return nil
            }
        default: return nil
        }
    }
}

// MARK: - Drawing

extension TerminalText {
    /// The same in light and dark, as a terminal is.
    enum Paper {
        #if os(visionOS)
            static let color = Color(hex: 0x111111).opacity(0.72)
            static let bar = Color.white.opacity(0.07)
        #else
            static let color = Color(hex: 0x1C1C1E)
            static let bar = Color.white.opacity(0.05)
        #endif
        static let edge = Color.white.opacity(0.12)
    }

    /// For `Text`, in the font of its bold words.
    func attributed(strong: Font) -> AttributedString {
        lines.enumerated().reduce(into: AttributedString()) { text, line in
            if line.offset > 0 { text += AttributedString("\n") }
            for piece in line.element.pieces {
                var part = AttributedString(piece.text)
                part.foregroundColor = Color(hex: piece.style.ink.hex)
                if let mark = line.element.mark { part.backgroundColor = Color(hex: mark.hex).opacity(0.16) }
                if piece.style.isBold { part.font = strong }
                if piece.style.isUnderlined { part.underlineStyle = .single }
                text += part
            }
        }
    }

    /// For a text view, which can take a lot more.
    func attributed(size: Double) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let (font, strong) = (UIFont.code(size: size, isStrong: false), UIFont.code(size: size, isStrong: true))
        for (index, line) in lines.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            for piece in line.pieces {
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: piece.style.isBold ? strong : font,
                    .foregroundColor: UIColor(Color(hex: piece.style.ink.hex)),
                ]
                if let mark = line.mark {
                    attributes[.backgroundColor] = UIColor(Color(hex: mark.hex).opacity(0.16))
                }
                if piece.style.isUnderlined { attributes[.underlineStyle] = 1 }
                // Fira Code has no italics.
                if piece.style.isItalic { attributes[.obliqueness] = 0.16 }
                text.append(NSAttributedString(string: piece.text, attributes: attributes))
            }
        }
        return text
    }
}

extension TerminalText.Line.Mark {
    fileprivate var hex: UInt32 { self == .added ? 0x8FD694 : 0xFF8A80 }
}

extension TerminalText.Ink {
    /// Each is easy to read on the paper.
    var hex: UInt32 {
        switch self {
        case .plain: 0xD8DADF
        case .bright: 0xFFFFFF
        case .dim: 0x9A9EA8
        case .red: 0xFF8A80
        case .green: 0x8FD694
        case .yellow: 0xE6C57C
        case .blue: 0x8FB8F8
        case .magenta: 0xD5ACF5
        case .cyan: 0x82D3D3
        case .code(let kind): kind.dark ?? Self.plain.hex
        case .own(let hex): Self.readable(hex)
        }
    }

    /// Lighter if it would drown in the paper.
    private static func readable(_ hex: UInt32) -> UInt32 {
        let parts = [hex >> 16 & 255, hex >> 8 & 255, hex & 255].map(Double.init)
        let light = (0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]) / 255
        guard light < 0.45 else { return hex }
        let share = (0.45 - light) / (1 - light)
        return parts.reduce(0) { $0 << 8 | UInt32($1 + (255 - $1) * share) }
    }
}
