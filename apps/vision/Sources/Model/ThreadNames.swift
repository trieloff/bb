import SwiftUI

extension MessageLinks {
    /// `words` as they are without links, with what threads and projects are called in the
    /// place of their IDs. One without a name is only "thread".
    static func naming(_ words: String, by name: (MessageLink) -> String?) -> String {
        var told = ""
        var end = words.startIndex
        for (link, range) in links(in: words) where isWord(range, of: words) {
            told += words[end..<range.lowerBound]
            end = range.upperBound
            if let name = name(link) {
                told += name
                continue
            }
            let kind = if case .project = link { "project" } else { "thread" }
            // "The thread thr_…" has said so already.
            let before = told.trimmingCharacters(in: .whitespaces)
            if before.lowercased().hasSuffix(kind) { told = before } else { told += kind }
        }
        return told + words[end...]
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
