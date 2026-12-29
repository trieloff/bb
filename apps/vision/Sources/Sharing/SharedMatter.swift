import Foundation

/// The words someone passes on to a thread: those of another app, or a message from
/// another thread.
struct SharedMatter: Equatable, Sendable {
    /// Where a message is from.
    struct Origin: Equatable, Sendable {
        let threadID: String
        /// Its number, if it has one yet.
        var message: Int?

        /// What bb makes a link to it.
        var mention: String { "@thread:\(threadID)" + (message.map { "#msg=\($0)" } ?? "") }
    }

    var text = ""
    var links: [URL] = []
    /// Nil for what comes from another app.
    var origin: Origin?

    /// All of it as one message, below what the person writes with it.
    func words(under note: String) -> String {
        let links = links.map(\.absoluteString).filter { !text.contains($0) }.joined(separator: "\n")
        let source = origin.map { "From \($0.mention):" }
        let own = origin == nil ? text.trimmed : text.trimmed?.quoted
        return [note.trimmed, source, own, links.trimmed].compactMap(\.self).joined(separator: "\n\n")
    }
}

extension String {
    /// As a quote in Markdown.
    var quoted: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")
    }
}
