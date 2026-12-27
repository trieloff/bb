import SwiftUI

/// A project's own water at the foot of its row, from one edge to the other. It stays
/// clear of the words, and is drawn once.
struct WaterRow: ViewModifier {
    let row: WaterPictures.Row?
    /// What's between the words and the row's edges.
    let insets: EdgeInsets
    /// How round the row's lower corners are.
    var corner = 0.0

    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
            if let row, let image = row.image {
                GeometryReader { place in
                    let words = layouts.flatMap { text in
                        let origin = place[text.origin]
                        return text.layout.map {
                            $0.typographicBounds.rect
                                .offsetBy(dx: origin.x + insets.leading, dy: origin.y + insets.top)
                        }
                    }
                    WaterGround(image: image, height: row.height, words: words, corner: corner)
                        .padding(.leading, -insets.leading)
                        .padding(.trailing, -insets.trailing)
                        .padding(.top, -insets.top)
                        .padding(.bottom, -insets.bottom)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

private struct WaterGround: View {
    let image: CGImage
    let height: Double
    /// Each line of the text above it.
    let words: [CGRect]
    let corner: Double

    var body: some View {
        Canvas { context, size in
            if corner > 0 {
                context.clip(
                    to: UnevenRoundedRectangle(
                        bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous
                    ).path(in: CGRect(origin: .zero, size: size)))
            }
            let water = CGRect(x: 0, y: size.height - height, width: size.width, height: height)
            context.draw(Image(decorative: image, scale: 1), in: water)
            context.blendMode = .destinationOut
            for line in words where line.maxY > water.minY {
                let solid = line.maxX + 4
                let faded = Gradient(stops: [
                    .init(color: .black, location: solid / (solid + 24)),
                    .init(color: .clear, location: 1),
                ])
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: solid + 24, height: line.maxY)),
                    with: .linearGradient(
                        faded, startPoint: .zero, endPoint: CGPoint(x: solid + 24, y: 0)))
            }
        }
    }
}
