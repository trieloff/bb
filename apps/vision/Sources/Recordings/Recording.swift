import Foundation

/// A sound file that came with a message, or that one leads to.
struct Recording: Hashable, Sendable {
    /// An address, or a path on the server.
    let source: String
    let name: String
    /// How it stands in the text, for where nothing can play it.
    var link = AttributedString()

    /// What every device of the app plays.
    private static let endings: Set = ["wav", "mp3", "m4a", "aac", "caf", "aif", "aiff", "flac"]

    static func isOne(_ source: String) -> Bool { endings.contains(Showing.ending(of: source)) }

    /// Nil for a link to anything else.
    init?(_ url: URL, words: AttributedString) {
        let address = url.relativeString
        if ["http", "https"].contains(url.scheme?.lowercased()) {
            source = address
        } else if let file = FileLink(address), file.lines == nil, file.path.hasPrefix("/") {
            source = file.path
        } else {
            return nil
        }
        guard Self.isOne(source) else { return nil }
        let said = String(words.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        name = Self.name(said == source || said.contains("://") ? "" : said, of: source)
        link = words
    }

    /// Nil for any other file.
    init?(_ file: TimelineAttachments.File) {
        guard Self.isOne(file.path) else { return nil }
        (source, name) = (file.path, Self.name(file.name, of: file.path))
    }

    /// The one that `text` leads to, if there's nothing else in it.
    init?(alone text: AttributedString) {
        let runs = text.runs.filter { text[$0.range].characters.contains { !$0.isWhitespace } }
        guard let url = runs.first?.link, runs.allSatisfy({ $0.link == url }) else { return nil }
        self.init(url, words: text)
    }

    /// What it's called, or else its file, and that without its ending.
    private static func name(_ words: String, of source: String) -> String {
        let file = source.contains("://") ? URL(string: source)?.lastPathComponent : nil
        let name = words.isEmpty ? file ?? (source as NSString).lastPathComponent : words
        return isOne(name) ? (name as NSString).deletingPathExtension : name
    }

    /// "Recording, Plain answer, 12 seconds"
    func spoken(seconds: Double?) -> String {
        ["Recording", name, seconds.map(Self.spokenLength)].compactMap(\.self).joined(separator: ", ")
    }

    static func spokenLength(_ seconds: Double) -> String {
        Duration.seconds(Self.whole(seconds)).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    /// How long it is in seconds. The shortest has one, too.
    static func whole(_ seconds: Double) -> Int { max(1, Int(seconds.rounded())) }
}

extension MessageText {
    /// Those that only have a link among other words or in a table, each once. Their players are
    /// below the text.
    static func linkedRecordings(in blocks: [Block]) -> [Recording] {
        var known: Set<String> = []
        var found: [Recording] = []
        func look(at text: AttributedString) {
            for run in text.runs {
                guard let url = run.link else { continue }
                Recording(url, words: AttributedString(text[run.range])).map { found.append($0) }
            }
        }
        func walk(_ blocks: [Block]) {
            for block in blocks {
                switch block {
                case .recordings(let shown): known.formUnion(shown.map(\.source))
                case .paragraph(let text), .heading(_, let text): look(at: text)
                case .quote(let blocks): walk(blocks)
                case .list(let items): items.forEach { walk($0.blocks) }
                case .table(let table): table.rows.joined().forEach(look)
                default: break
                }
            }
        }
        walk(blocks)
        return found.filter { known.insert($0.source).inserted }
    }
}
