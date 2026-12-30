import SwiftUI

/// How much an agent has in mind, and of what, as bb last heard of it.
struct ContextUsage: Decodable, Equatable, Sendable {
    struct Cost: Decodable, Equatable, Sendable {
        let amount: Double
        let currency: String

        var text: String {
            amount.formatted(
                .currency(code: currency).precision(.fractionLength(2...(amount < 1 ? 4 : 2))))
        }
    }

    struct Entry: Decodable, Equatable, Identifiable, Sendable {
        let id, label: String
        let tokens: Int
    }

    struct Category: Decodable, Equatable, Identifiable, Sendable {
        enum Kind: String, Decodable, Sendable {
            case used, free, reserved
            /// Only gets loaded once it's needed.
            case deferred
        }
        let id, label: String
        let kind: Kind
        let tokens: Int
        let entries: [Entry]
    }

    struct Snapshot: Decodable, Equatable, Sendable {
        let categories: [Category]
    }

    let usedTokens: Int
    let modelContextWindow: Int
    let estimated: Bool
    let cost: Cost?
    let snapshot: Snapshot?
    /// From when on it's better summed up than read again, if that's known.
    var compactionOfferAt: String?

    var offersCompacting: Date? {
        compactionOfferAt.flatMap {
            try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: $0.contains(".")))
        }
    }

    var share: Double {
        guard modelContextWindow > 0 else { return 0 }
        return min(1, max(0, Double(usedTokens) / Double(modelContextWindow)))
    }

    func categories(_ kinds: Category.Kind...) -> [Category] {
        snapshot?.categories.filter { kinds.contains($0.kind) } ?? []
    }

    /// How pressing it is. The ring and the words next to it say the same.
    static func shade(for share: Double) -> Shade {
        share > 0.85 ? .alarming : share > 0.65 ? .warning : .link
    }
}
