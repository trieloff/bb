import RealityKit
import SwiftUI

/// A thread's drawing as sheets of paper one behind the other, in an opening of the window. It
/// lies over the flat one, which shows until the sheets are cut and wherever there are none.
struct Papercut: View {
    @Environment(AppModel.self) private var model
    @Environment(\.boxCorners) private var corners
    let art: TextureArt
    @State private var cut: (art: TextureArt, sheets: Sheets)?
    @State private var sight = DrawingLine.Sight()

    /// As a share of its height, and the most in points.
    private static let depth = (share: 0.55, most: 170.0)
    /// How far the first one lies behind the glass, as a share of that.
    private static let first = 0.06
    /// How much a sheet goes on beyond the opening for each point it lies behind it. That's
    /// enough for all but the last bit of a look from the side.
    private static let beyond = 1.15

    var body: some View {
        ZStack {
            if let cut {
                BoxView(size: cut.art.size, corners: corners) { await fill($0, with: cut.sheets, of: cut.art) }
                    .id(cut.art)
                    .scaleEffect(x: scale(cut.art.size.width, art.size.width), y: scale(cut.art.size.height, art.size.height))
            }
        }
        .frame(width: art.size.width, height: art.size.height)
        .tells(sight, while: cut?.art != art)
        .task(id: art) {
            // The window may still change.
            if cut != nil { do { try await Task.sleep(for: .milliseconds(120)) } catch { return } }
            guard let sheets = await model.board.covers.sheets(of: art, for: sight), !Task.isCancelled else { return }
            cut = (art, sheets)
        }
    }

    /// While the window changes, the one from before will do.
    private func scale(_ from: Double, _ to: Double) -> Double { from > 0 ? to / from : 1 }

    private func fill(_ box: Box, with sheets: Sheets, of art: TextureArt) async -> Bool {
        let depth = min(Self.depth.most, art.size.height * Self.depth.share)
        let count = sheets.images.count
        for (index, image) in sheets.images.enumerated() {
            guard let sheet = await BoxSheet(image) else { return false }
            let back = Double(count - 1 - index) / Double(max(1, count - 1))
            let behind = (Self.first + (1 - Self.first) * back) * depth
            let more = 1 + Self.beyond * behind / min(art.size.width, art.size.height)
            box.add(
                sheet, size: CGSize(width: art.size.width * more, height: art.size.height * more),
                at: [0, 0, Float(-behind)], order: Int32(index))
        }
        return true
    }
}

/// The same small, for a thumbnail in a list: there the sheets stand out of the window a little.
/// The one at the back is the thumbnail itself.
struct Relief: View {
    @Environment(AppModel.self) private var model
    let art: TextureArt
    let side: Double
    @State private var cut: (art: TextureArt, sheets: Sheets)?
    @State private var sight = DrawingLine.Sight()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * TileSign.corner, style: .continuous)
        ZStack {
            if let cut {
                ForEach(Array(cut.sheets.images.enumerated()), id: \.offset) { index, image in
                    Image(decorative: image, scale: 1).resizable()
                        .frame(width: side, height: side)
                        .clipShape(shape)
                        .offset(z: Sheets.height(side) * Double(index) / Double(Sheets.most))
                }
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
        .tells(sight, while: cut?.art != art)
        .task(id: art) {
            guard let sheets = await model.board.covers.sheets(of: art, for: sight), !Task.isCancelled else { return }
            cut = (art, sheets)
        }
    }
}
