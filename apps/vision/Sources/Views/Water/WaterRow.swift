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
        GeometryReader { place in
            let top = place.size.height - height
            let crossing = words.filter { $0.maxY > top }
            Group {
                // A finished picture costs a list nothing on its way through.
                if crossing.isEmpty {
                    Image(decorative: image, scale: 1).resizable()
                } else {
                    cleared(of: crossing.map { $0.offsetBy(dx: 0, dy: -top) })
                }
            }
            .frame(height: height)
            .offset(y: top)
        }
        .modifier(LowerCorners(radius: corner))
    }

    private func cleared(of words: [CGRect]) -> some View {
        Canvas { context, size in
            context.draw(Image(decorative: image, scale: 1), in: CGRect(origin: .zero, size: size))
            context.blendMode = .destinationOut
            for line in words {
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

private struct LowerCorners: ViewModifier {
    let radius: Double

    func body(content: Content) -> some View {
        if radius > 0 {
            content.clipShape(
                UnevenRoundedRectangle(
                    bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous))
        } else {
            content
        }
    }
}
