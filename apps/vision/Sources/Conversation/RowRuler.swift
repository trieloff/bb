import CoreText
import SwiftUI
import UIKit

/// Says about how high an entry is before it's made, from its words as they are written, the
/// width of the column and the size of the text. Nothing is laid out for it, so all of a long
/// thread can be asked for at once.
@MainActor
final class RowRuler {
    /// What an entry's height depends on, besides what's in it.
    struct Setting: Hashable {
        let width: Double
        let size: DynamicTypeSize
        let hangsMarks, isLoose: Bool

        init(_ column: ThreadColumn, _ size: DynamicTypeSize) {
            (width, self.size) = (column.width.rounded(), size)
            hangsMarks = column.hangsMarks && size <= .xLarge
            isLoose = column.hangsMarks && column.width >= 600
        }
    }

    let setting: Setting
    /// Whether there are cards below a message for the pages it leads to.
    var hasCards: (MessageText, _ leavingOut: Set<URL>) -> Bool = { _, _ in false }
    private let fonts: Fonts

    init(_ setting: Setting) {
        self.setting = setting
        fonts = Fonts.of(setting.size)
    }

    // MARK: - Entries

    /// - Parameter repeated: the pages it leads to without a card.
    func height(of row: TimelineRow, repeated: Set<URL> = []) -> Double {
        switch row {
        case .message(let message):
            let words = height(
                of: message.text, in: setting.width - 80, fonts.body, keepsBreaks: true, isNarrow: true)
            return stack([
                attachments(message.attachments),
                message.text.source.isEmpty ? 0 : Self.folded(words, most: 320) + 22,
                cards(message.text, repeated),
                message.label == nil ? 0 : fonts.caption.line,
            ], 8)
        case .answer(let answer):
            let isLive = answer.isLive
            return stack([
                height(of: answer.text, in: setting.width, setting.isLoose ? fonts.loose : fonts.body),
                isLive || answer.text.linkedTiles.isEmpty ? 0 : PictureStrip.height,
                isLive ? 0 : players(answer.text.linkedRecordings),
                attachments(answer.attachments),
                answer.threads?.isEmpty == false ? 60 * fonts.cardScale : 0,
                isLive ? 0 : cards(answer.text, repeated),
            ], Rhythm.part)
        case .notice(let notice) where notice.isLetter:
            let width = setting.width - 2 * GalleryCard.margin
            let words = height(of: notice.text, in: width, fonts.small, isNarrow: true)
            let letter = Reach.hand + 12
                + stack([Self.folded(words, most: 170), attachments(notice.attachments)], 8)
            return stack([letter, cards(notice.text, repeated)], GalleryCard.gap)
        case .notice(let notice):
            guard notice.isOpen else { return TitleLine.height }
            return TitleLine.height + 8 + height(of: notice.text, in: setting.width - 14, fonts.small, isNarrow: true)
        case .activity(let activity):
            guard activity.isOpen else { return TitleLine.height }
            return activity.children.reduce(TitleLine.height + 100 * Double(activity.bodies.count)) {
                $0 + height(of: $1)
            }
        case .run(let run):
            return stack([
                run.calls.isEmpty ? 0 : CallCard.height(fonts.captionScale),
                run.pictures.isEmpty ? 0 : PictureStrip.height,
            ], GalleryCard.gap)
        case .mail: return LinkCard.height(fonts.smallScale)
        case .fault: return 44
        case .divider: return fonts.small.line
        }
    }

    private func stack(_ parts: [Double], _ gap: Double) -> Double {
        let parts = parts.filter { $0 > 0 }
        return parts.reduce(0, +) + gap * Double(max(0, parts.count - 1))
    }

    /// See `Folded`.
    private static func folded(_ height: Double, most: Double) -> Double {
        height > most * 1.25 ? most + 34 : height
    }

    private func cards(_ text: MessageText, _ repeated: Set<URL>) -> Double {
        !text.links.isEmpty && hasCards(text, repeated) ? LinkCard.height(fonts.smallScale) : 0
    }

    private func attachments(_ all: TimelineAttachments) -> Double {
        let hasPictures = !all.images.isEmpty || all.files.contains(where: \.isShown)
        let recordings = players(all.files.compactMap(Recording.init))
        let files = Array(repeating: 52.0, count: all.files.count(where: \.isPlain))
        return stack([hasPictures ? PictureStrip.height : 0, recordings] + files, 8)
    }

    private func players(_ all: [Recording]) -> Double {
        stack(all.map { Page.player($0.name, in: setting.width, fonts) }, RecordingRow.gap)
    }

    // MARK: - Words

    /// - Parameter isNarrow: whether it's in something with edges of its own, where the marks of a
    ///   list take from the width.
    private func height(
        of text: MessageText, in width: Double, _ body: Letters, keepsBreaks: Bool = false, isNarrow: Bool = false
    ) -> Double {
        let indent = setting.hangsMarks && !isNarrow ? 0 : 19 * fonts.scale
        var page = Page(width: max(width, 40), indent: indent, body: body, fonts: fonts, keepsBreaks: keepsBreaks)
        var source = text.source
        source.withUTF8 { page.read($0) }
        return page.height
    }

    /// How wide the letters of a font are, and how high its lines.
    fileprivate struct Letters {
        /// Those of ASCII, and what stands for all others of two, three and four bytes.
        let widths: [Double]
        let line: Double

        init(_ font: UIFont) {
            let sample = "The tide is out, and nobody asks who left the lamp on."
            var letters = (0..<128).map { UniChar($0) }
            var glyphs = [CGGlyph](repeating: 0, count: 128)
            CTFontGetGlyphsForCharacters(font, &letters, &glyphs, 128)
            var advances = [CGSize](repeating: .zero, count: 128)
            CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, 128)
            // The system sets its letters closer or wider than they are, depending on the size.
            let bare = sample.utf8.reduce(0) { $0 + advances[Int($1)].width }
            let set = NSAttributedString(string: sample, attributes: [.font: font]).size().width
            let tracking = (set - bare) / Double(sample.utf8.count)
            widths = advances.map { $0.width + tracking }
                + [widthOf("ä"), widthOf("–"), font.pointSize * 1.3]
            line = font.lineHeight

            func widthOf(_ letter: String) -> Double {
                NSAttributedString(string: letter, attributes: [.font: font]).size().width
            }
        }

        @inline(__always)
        func width(_ byte: UInt8) -> Double {
            switch byte {
            case ..<0x80: widths[Int(byte)]
            case ..<0xC0: 0
            case ..<0xE0: widths[128]
            case ..<0xF0: widths[129]
            default: widths[130]
            }
        }
    }

    @MainActor
    fileprivate final class Fonts {
        let body, loose, small, caption, code, title, headline: Letters
        /// How much larger than usual the text is, and what grows along with it.
        let scale, smallScale, captionScale: Double
        let size: DynamicTypeSize
        var cardScale: Double { min(max(smallScale, 0.9), 1.8) }

        private static var known: [DynamicTypeSize: Fonts] = [:]

        static func of(_ size: DynamicTypeSize) -> Fonts {
            if let fonts = known[size] { return fonts }
            let fonts = Fonts(size)
            known[size] = fonts
            return fonts
        }

        private init(_ size: DynamicTypeSize) {
            self.size = size
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            func font(_ style: UIFont.TextStyle, _ look: UIFontDescriptor.SymbolicTraits = []) -> UIFont {
                let font = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits)
                let descriptor = font.fontDescriptor.withSymbolicTraits(look.union(font.fontDescriptor.symbolicTraits))
                return descriptor.map { UIFont(descriptor: $0, size: 0) } ?? font
            }
            func scale(_ style: UIFont.TextStyle) -> Double {
                UIFontMetrics(forTextStyle: style).scaledValue(for: 1, compatibleWith: traits)
            }
            body = Letters(font(.body))
            loose = Letters(font(.body, .traitLooseLeading))
            small = Letters(font(.subheadline))
            caption = Letters(font(.caption1))
            title = Letters(font(.title3, .traitBold))
            headline = Letters(font(.headline, .traitBold))
            code = Letters(.code(size: CodeFont.size(.subheadline) * scale(.subheadline), isStrong: false))
            self.scale = min(scale(.body), 1.5)
            (smallScale, captionScale) = (scale(.subheadline), scale(.caption1))
        }
    }

    /// Goes through Markdown line by line, and breaks its words into lines as wide as the column.
    private struct Page {
        let width, indent: Double
        let body: Letters
        let fonts: Fonts
        let keepsBreaks: Bool
        private(set) var height = 0.0

        private enum Part { case text, heading, list, table, player, other }
        private var last: Part?
        private var isOpen = false
        /// What the open paragraph is set in, and how wide it can be.
        private var letters: Letters
        private var room = 0.0
        private var x = 0.0
        private var word = 0.0
        private var isCode = false
        private var isBold = false

        init(width: Double, indent: Double, body: Letters, fonts: Fonts, keepsBreaks: Bool) {
            (self.width, self.indent, self.body, self.fonts) = (width, indent, body, fonts)
            (self.keepsBreaks, letters) = (keepsBreaks, body)
        }

        mutating func read(_ text: UnsafeBufferPointer<UInt8>) {
            var start = 0
            /// The mark of the block of code that's open, and what's known of its height.
            var fence: UInt8?
            var isDrawn = false
            while start < text.count {
                let end = text[start...].firstIndex(of: 10) ?? text.count
                defer { start = end + 1 }
                var first = start
                while first < end, text[first] == 32 || text[first] == 9 { first += 1 }
                let depth = Double((first - start) / 2)
                let isFence = end - first >= 3 && (text[first] == 96 || text[first] == 126)
                    && text[first + 1] == text[first] && text[first + 2] == text[first]
                if let mark = fence {
                    if isFence, text[first] == mark { fence = nil } else if !isDrawn { height += fonts.code.line }
                    continue
                }
                if first == end { close(); continue }
                let line = UnsafeBufferPointer(rebasing: text[first..<end])
                if isFence {
                    begin(.other)
                    fence = line[0]
                    let language = line.dropFirst(3)
                    // A page, a surface or a diagram, of which nothing is known before it's drawn.
                    isDrawn = ["a2ui", "inline-vis", "fmc"].contains { language.starts(with: $0.utf8) }
                    height += isDrawn ? 224 : 24
                    close()
                } else if line[0] == 35, let end = line.firstIndex(where: { $0 != 35 }), end <= 6, line[end] == 32 {
                    begin(.heading, end == 1 ? fonts.title : fonts.headline)
                    feed(line[(end + 1)...])
                    close()
                } else if line[0] == 58, line.starts(with: "::browser-preview{".utf8) {
                    begin(.other)
                    height += BrowserCard.bar
                    close()
                } else if line[0] == 124 {
                    row(line)
                } else if line.count > 1, line[0] == 33, line[1] == 91 {
                    begin(.other)
                    height += PictureStrip.height
                    close()
                } else if line.count >= 3, "-*_".utf8.contains(line[0]), line.allSatisfy({ $0 == line[0] || $0 == 32 }) {
                    begin(.other)
                    height += 9
                    close()
                } else if let name = Self.recording(line[(Self.item(line) ?? 0)...]) {
                    begin(.player)
                    height += Self.player(name, in: width, fonts)
                    close()
                } else if let words = Self.item(line) {
                    begin(.list, room: width - indent - depth * 12)
                    feed(line[words...])
                } else {
                    let isQuote = line[0] == 62
                    let words = isQuote ? line.dropFirst().drop { $0 == 32 } : line[...]
                    if !isOpen {
                        begin(.text, room: width - (isQuote ? 14 : 0) - (last == .list && depth > 0 ? indent : 0))
                    } else if keepsBreaks {
                        endLine()
                        height += letters.line
                    } else {
                        space()
                    }
                    feed(words)
                }
            }
            close()
        }

        /// Where the words of a list's item begin.
        private static func item(_ line: UnsafeBufferPointer<UInt8>) -> Int? {
            var end = 0
            if "-*+".utf8.contains(line[0]) {
                end = 1
            } else {
                while end < line.count, (48...57).contains(line[end]) { end += 1 }
                guard end > 0, end < line.count, line[end] == 46 || line[end] == 41 else { return nil }
                end += 1
            }
            return end < line.count && line[end] == 32 ? end + 1 : nil
        }

        /// What a line calls the recording it leads to, if there's nothing else in it.
        private static func recording(_ line: Slice<UnsafeBufferPointer<UInt8>>) -> String? {
            guard line.first == 91, line.last == 41 else { return nil }
            let link = String(decoding: line, as: UTF8.self).wholeMatch(of: /\[([^\[\]]+)\]\(<?([^()<>]+)>?\)/)
            return link.flatMap { Recording.isOne(String($0.2)) ? String($0.1) : nil }
        }

        static func player(_ name: String, in width: Double, _ fonts: Fonts) -> Double {
            var page = Page(
                width: max(RecordingRow.room(in: width), 40), indent: 0, body: fonts.small, fonts: fonts,
                keepsBreaks: false)
            var name = name
            name.withUTF8 { page.read($0) }
            return RecordingRow.height(name: page.height, line: fonts.caption.line, fonts.size)
        }

        private mutating func begin(_ part: Part, _ letters: Letters? = nil, room: Double? = nil) {
            close()
            if let last {
                height += part == .player && last == .player ? RecordingRow.gap : fonts.scale
                    * (part == .heading ? 24 : last == .heading ? 4 : part == .list && last == .list ? 9 : 11)
            }
            last = part
            self.letters = letters ?? body
            self.room = max(room ?? width, 40)
            if part != .other, part != .player {
                isOpen = true
                height += self.letters.line
            }
        }

        private mutating func row(_ line: UnsafeBufferPointer<UInt8>) {
            // The line below the names.
            if line.allSatisfy({ "|:- ".utf8.contains($0) }) { return }
            if last == .table { close() } else { begin(.other); height += 8 - 9 * fonts.scale; last = .table }
            letters = fonts.small
            // Its cells share the width, as well as they can.
            room = width
            height += letters.line + 14 * fonts.scale
            isOpen = true
            feed(line[...])
            close()
        }

        private mutating func close() {
            guard isOpen else { return }
            endLine()
            (isOpen, isCode, isBold) = (false, false, false)
        }

        private mutating func endLine() {
            space()
            x = 0
        }

        private mutating func space() {
            if x > 0, x + word > room { height += letters.line; x = 0 }
            // What's longer than a line breaks where it can.
            while word > room { height += letters.line; word -= room }
            x += word + letters.widths[32]
            word = 0
        }

        private mutating func feed(_ words: Slice<UnsafeBufferPointer<UInt8>>) {
            var index = words.startIndex
            while index < words.endIndex {
                let byte = words[index]
                index += 1
                switch byte {
                case 32: space()
                case 96: isCode.toggle()
                case 42 where !isCode:
                    guard index < words.endIndex, words[index] == 42 else { continue }
                    index += 1
                    isBold.toggle()
                case 91, 92: if isCode { word += fonts.code.widths[Int(byte)] }
                case 93 where !isCode:
                    // Where a link leads isn't shown.
                    guard index < words.endIndex, words[index] == 40 else { continue }
                    index = words[index...].firstIndex(of: 41).map { $0 + 1 } ?? words.endIndex
                default: word += (isCode ? fonts.code : letters).width(byte) * (isBold && !isCode ? 1.05 : 1)
                }
            }
        }
    }
}

/// How high entries turned out to be, for as long as the app runs. Whoever comes back to a
/// thread finds it as long as it was.
@MainActor
enum RowHeights {
    struct Key: Hashable {
        let thread: String
        let entry: String
        let setting: RowRuler.Setting
    }

    /// With what it was guessed to be, which changes with what's in it.
    private static var known: [Key: (guess: Double, height: Double)] = [:]
    private static let most = 20_000

    static func height(_ key: Key, guess: Double) -> Double? {
        known[key].flatMap { $0.guess == guess ? $0.height : nil }
    }

    static func remember(_ height: Double, _ key: Key, guess: Double) {
        if known.count >= most { known = [:] }
        known[key] = (guess, height)
    }
}
