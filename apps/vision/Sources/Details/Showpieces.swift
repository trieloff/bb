import Foundation

/// A page, surface, picture, film or model an agent put in the thread.
struct Showpiece: Identifiable, Equatable {
    let id: String
    /// The message it's in.
    let entryID: String
    let title: String
    let symbol: String

    var isPicture: Bool { symbol == "photo" }

    static func all(in row: TimelineRow) -> [Self] {
        guard case .answer(let answer) = row else { return [] }
        return answer.text.showpieces.enumerated().map { index, piece in
            Self(id: "\(row.id)#\(index)", entryID: row.id, title: piece.title, symbol: piece.symbol)
        }
    }
}

extension MessageText {
    fileprivate var showpieces: [(title: String, symbol: String)] {
        // Most messages have none, and needn't be gone through.
        ["inline-vis", "a2ui", "fmc", "!["].contains(where: source.contains) ? Self.showpieces(in: blocks) : []
    }

    private static func showpieces(in blocks: [Block]) -> [(title: String, symbol: String)] {
        blocks.flatMap { block -> [(title: String, symbol: String)] in
            switch block {
            case .page(let page): [(page.name, "macwindow")]
            case .surface(.file(_, let title, _)): [(title, "macwindow")]
            case .surface(.written(let text, _)): SurfaceText.title(of: text).map { [($0, "macwindow")] } ?? []
            case .pictures(let pictures): pictures.map { (Showing($0.source).title($0.alt), Showing($0.source).symbol) }
            case .diagram: [("Diagram", "flowchart")]
            case .quote(let blocks): showpieces(in: blocks)
            case .list(let items): items.flatMap { showpieces(in: $0.blocks) }
            default: []
            }
        }
    }
}
