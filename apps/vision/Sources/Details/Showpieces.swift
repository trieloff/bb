import Foundation

/// A page, surface or picture an agent put in the thread.
struct Showpiece: Identifiable, Equatable {
    let id: String
    /// The message it's in.
    let entryID: String
    let title: String
    let symbol: String

    var isPicture: Bool { symbol == "photo" }
}

extension Conversation {
    /// Those in the messages that are here, the latest first.
    var showpieces: [Showpiece] {
        entries.reversed().flatMap { entry -> [Showpiece] in
            guard case .answer(let answer) = entry.row else { return [] }
            return answer.text.showpieces.enumerated().map { index, piece in
                Showpiece(
                    id: "\(entry.id)#\(index)", entryID: entry.id, title: piece.title,
                    symbol: piece.symbol)
            }
        }
    }
}

extension MessageText {
    fileprivate var showpieces: [(title: String, symbol: String)] {
        // Most messages have none, and needn't be gone through.
        ["inline-vis", "a2ui", "!["].contains(where: source.contains) ? Self.showpieces(in: blocks) : []
    }

    private static func showpieces(in blocks: [Block]) -> [(title: String, symbol: String)] {
        blocks.flatMap { block -> [(title: String, symbol: String)] in
            switch block {
            case .page(let page): [(page.name, "macwindow")]
            case .surface(.file(_, let title, _)): [(title, "macwindow")]
            case .surface(.written(let text, _)): SurfaceText.title(of: text).map { [($0, "macwindow")] } ?? []
            case .pictures(let pictures): pictures.map { ($0.alt.isEmpty ? "Picture" : $0.alt, "photo") }
            case .quote(let blocks): showpieces(in: blocks)
            case .list(let items): items.flatMap { showpieces(in: $0.blocks) }
            default: []
            }
        }
    }
}
