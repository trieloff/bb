import SwiftUI

extension UserMessage {
    /// Whether VoiceOver can say all of it at once. Code, lists and long texts are read part by
    /// part.
    var isOneStop: Bool {
        let areWords = text.blocks.allSatisfy { if case .paragraph = $0 { true } else { false } }
        return !text.blocks.isEmpty && areWords && words.count <= 600
    }

    /// Who wrote it, and what, or how it begins.
    var spokenHeading: String {
        guard !words.isEmpty else { return "You" }
        guard !isOneStop else { return "You: \(words)" }
        let start = words.prefix(80).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "You: \(start)\(words.count > 80 ? "…" : "")"
    }

    /// Where it leads to.
    fileprivate var links: [(name: String, url: URL)] {
        var known: Set<URL> = []
        return text.blocks.flatMap { block -> [(String, URL)] in
            guard case .paragraph(let text) = block else { return [] }
            return text.runs.compactMap { run in
                guard let url = run.link, known.insert(url).inserted else { return nil }
                return (String(text[run.range].characters), url)
            }
        }
    }
}

/// What the person wrote, as the heading VoiceOver jumps to from turn to turn. It's there for
/// messages that are too far away to be made as well, or a jump would end at the last one that
/// is.
struct TurnHeading: View {
    @Environment(\.openURL) private var openURL
    let message: UserMessage

    var body: some View {
        Color.clear.allowsHitTesting(false)
            .frame(height: message.isOneStop ? nil : 24)
            .accessibilityElement()
            .accessibilityLabel(message.spokenHeading)
            .accessibilityValue(message.label ?? "")
            .accessibilityAddTraits([.isStaticText, .isHeader])
            .accessibilityHeading(.h1)
            .accessibilityActions {
                UserMessageMenuItems(message: message)
                if message.isOneStop {
                    ForEach(message.links, id: \.url) { link in
                        Button("Open \(link.name)") { openURL(link.url) }
                    }
                }
            }
            // Before its pictures and links.
            .accessibilitySortPriority(1)
            .accessibilityIdentifier("turn")
    }
}
