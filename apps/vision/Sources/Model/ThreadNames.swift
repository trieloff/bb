import SwiftUI

extension MessageLinks {
    /// `words` as they are without links, with what threads and projects are called in the
    /// place of their IDs. One without a name is only "thread".
    static func naming(_ words: String, by name: (MessageLink) -> String?) -> String {
        parts(of: words, by: name).map(\.words).joined()
    }

    /// The same, with the names as they stand in a message.
    static func naming(_ words: String, in colour: Color, by name: (MessageLink) -> String?) -> AttributedString {
        parts(of: words, by: name).reduce(into: AttributedString()) { text, part in
            let words = AttributedString(part.words)
            text += part.isName ? words.mentioned(in: colour) : words
        }
    }

    private static func parts(
        of words: String, by name: (MessageLink) -> String?
    ) -> [(words: String, isName: Bool)] {
        var parts: [(words: String, isName: Bool)] = []
        var end = words.startIndex
        for (link, range) in links(in: words) where isWord(range, of: words) {
            let before = String(words[end..<range.lowerBound])
            end = range.upperBound
            if let name = name(link) {
                parts += [(before, false), (name, true)]
                continue
            }
            let kind = if case .project = link { "project" } else { "thread" }
            // "The thread thr_…" has said so already.
            let said = before.replacing(/\s+$/, with: "")
            parts.append((said.lowercased().hasSuffix(kind) ? said : before + kind, false))
        }
        return parts + [(String(words[end...]), false)]
    }

    /// The threads that `words` name by their IDs.
    static func threads(in words: String) -> [String] {
        guard words.contains("thr_") else { return [] }
        return links(in: words).compactMap { link, range in
            if case .thread(let id, _) = link, isWord(range, of: words) { id } else { nil }
        }
    }
}

extension ThreadBoard {
    /// What a line says that isn't a message, with names for IDs as in one.
    func told(_ words: String) -> String {
        guard words.contains("thr_") || words.contains("proj_") else { return words }
        return MessageLinks.naming(words, by: name)
    }
}

/// What the person wrote and isn't sent yet, with threads and projects named as they will be
/// in the message. They aren't links, as a touch is for the message itself.
struct UnsentText: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accents) private var accents
    let words: String

    var body: some View {
        let colour = Shade.inWords.color(in: colorScheme, accents)
        Text(MessageLinks.naming(words, in: colour, by: model.board.name)).learnsNames(in: words)
    }
}

extension View {
    /// Learns what the threads are called that `words` name, for `ThreadBoard.told`.
    func learnsNames(in words: String?) -> some View { modifier(LearnsNames(ids: MessageLinks.threads(in: words ?? ""))) }
}

private struct LearnsNames: ViewModifier {
    @Environment(AppModel.self) private var model: AppModel?
    let ids: [String]

    private struct Need: Equatable {
        let ids: [String]
        let isReady: Bool
    }

    func body(content: Content) -> some View {
        content.background {
            if let board = model?.board, !ids.isEmpty {
                Color.clear.task(id: Need(ids: ids, isReady: board.hasLoaded)) { board.readThreads(ids) }
            }
        }
    }
}
