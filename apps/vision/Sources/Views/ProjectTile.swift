import SwiftUI

/// What a project looks like in a list: its picture, or else its letters, in the place
/// that a thread's picture has.
struct ProjectTile: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .headline) private var scale = 1.0
    let id: String
    let name: String
    /// Behind its letters, or for an icon it shares. Without any it's the colour that the
    /// name gives.
    var colours: SkyColours?
    /// How large it is beside a single line; nil in a row of a list.
    var side: Double?

    /// What a tile in a list has.
    private static let usual = 44.0

    var body: some View {
        let colours = colours ?? SkyColours(hue: Cover.hue(of: name))
        let look = model.board.projectPictures.look(of: id, hue: colours.hue)
        let tile = ThreadTile(image: look?.tile, place: name, colours: colours)
            .animation(.easeOut(duration: 0.15), value: look == nil)
        if let side {
            tile.scaleEffect(side / Self.usual).frame(width: side * scale, height: side * scale)
        } else {
            tile
        }
    }
}

/// Puts a project's picture in front of a row's words, with which its line begins.
struct BesideProjectTile: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String
    let name: String
    var colours: SkyColours?

    func body(content: Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Large words need all the room.
            if !typeSize.isAccessibilitySize {
                ProjectTile(id: id, name: name, colours: colours).padding(.top, 2)
            }
            content.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }
}
