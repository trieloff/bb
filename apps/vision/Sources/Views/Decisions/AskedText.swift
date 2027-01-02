import SwiftUI

/// What a card asks: the first sentence as its headline, the rest regular below it, and the question
/// among them on a band in the thread's colour, as with a marker.
struct AskedText: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let words: AskedWords
    let band: Shade
    /// Whether it's at the message box, where there's less room.
    private let isSmall: Bool
    /// All of it, as it's read out.
    private let text: String

    init(_ text: String, _ links: CardLinks, band: Shade, isSmall: Bool = false) {
        (self.text, self.band, self.isSmall) = (text, band, isSmall)
        words = AskedWords(text, links)
    }

    /// A headline has no more lines than that, or it's smaller.
    private static let most = 3.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isSmall {
                lead.font(.title3.bold())
            } else {
                AtMost(height: height) {
                    ViewThatFits(in: .vertical) {
                        lead.font(.title.bold())
                        lead.font(.title3.bold())
                    }
                }
            }
            if let rest = words.rest {
                LinkedWords(rest.text, rest.links, marking: rest.questions, in: band)
                    .font(.body)
                    .foregroundStyle(Shade.softWords)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(text)
    }

    private var lead: some View {
        LinkedWords(words.lead.text, words.lead.links, marking: words.lead.questions, in: band)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var height: Double {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        return UIFont.preferredFont(forTextStyle: .title1, compatibleWith: traits).lineHeight * (Self.most + 0.4)
    }

    /// Offers so much height, for what's in it to choose by.
    private struct AtMost: Layout {
        let height: Double

        private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize { .init(width: proposal.width, height: height) }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(offer(proposal)) ?? .zero
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: offer(.init(width: bounds.width, height: nil)))
        }
    }
}

/// Sentences on a band, each with its number.
enum MarkIndex: AttributedStringKey {
    typealias Value = Int
    static let name = "markIndex"
}

/// The bands behind a text, line by line.
struct Bands: View {
    let text: AttributedString
    let layouts: Text.LayoutKey.Value
    let shade: Shade

    var body: some View {
        GeometryReader { proxy in
            let places = CodePlace.all(of: text, in: layouts, proxy, by: MarkIndex.self)
            ForEach(places) { place in
                let frame = place.frame.insetBy(dx: -3, dy: 0.5)
                RoundedRectangle(cornerRadius: 4).fill(shade)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
