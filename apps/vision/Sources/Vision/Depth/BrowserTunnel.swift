import RealityKit
import SwiftUI

/// An agent's browser in an opening of the window. The page it's on stands before the glass, and
/// those before it go back into the room, one behind the other.
struct BrowserTunnel: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let feed: BrowserFeed
    let width: Double
    @State private var pages = PageStack()

    /// How wide the page is in it, and how high at most.
    private static let most = (share: 0.8, height: 280.0)
    private static let corners = RectangleCornerRadii(
        bottomLeading: GalleryCard.corner, bottomTrailing: GalleryCard.corner)

    private struct Showing: Equatable {
        let sequence: Int?
        let isLive: Bool
    }

    var body: some View {
        if let frame = feed.frame, let shape = feed.shape {
            let room = PageRoom(width: width, shape: shape, most: Self.most.height, share: Self.most.share)
            Rectangle().fill(Color(white: 0.09))
                .overlay {
                    // Until the room is there, and where there's none.
                    Image(uiImage: frame.picture).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: PageRoom.corner))
                        .opacity(feed.phase == .live ? 1 : 0.6)
                        .frame(width: room.page.width, height: room.page.height)
                        .offset(y: -room.y(0))
                }
                .overlay {
                    BoxView(size: room.size, corners: Self.corners) { box in
                        await pages.begin(in: box, room, feed)
                    }
                    .id(room)
                }
                .frame(width: room.size.width, height: room.size.height)
                .accessibilityIgnoresInvertColors()
                .task(id: Showing(sequence: frame.sequence, isLive: feed.phase == .live)) {
                    await pages.show(feed, isStill: reducesMotion)
                }
        }
    }
}

/// Where the pages stand, in points from the middle of the opening.
struct PageRoom: Hashable {
    let size, page: CGSize

    static let corner = 8.0
    private static let (above, below) = (86.0, 24.0)

    init(width: Double, shape: Double, most: Double, share: Double) {
        let wide = width * share
        let high = min(most, wide / max(shape, 0.1))
        page = CGSize(width: min(wide, high * shape), height: high)
        size = CGSize(width: width, height: high + (Self.above + Self.below) * wide / 496)
        scale = wide / 496
    }

    private let scale: Double

    var depth: Double { 300 * scale }

    /// - Parameter ago: how many pages the agent has been to since.
    func y(_ ago: Int) -> Double { ((Self.below - Self.above) / 2 + Double(ago) * 26) * scale }
    func z(_ ago: Int) -> Double { (44 - Double(ago) * 92) * scale }
    /// Where a new one comes from.
    var start: Double { z(0) + 70 * scale }

    /// What's further back gets less light.
    static func light(_ ago: Int) -> Double { 1 - Double(ago) * 0.26 }

    /// As large as a picture can be there.
    func fit(_ picture: CGSize) -> CGSize {
        let scale = min(page.width / max(1, picture.width), page.height / max(1, picture.height))
        return CGSize(width: picture.width * scale, height: picture.height * scale)
    }
}

@MainActor
private final class PageStack {
    private struct Sheet {
        let page: String
        let entity: ModelEntity
        let texture: TextureResource
    }

    private var box: Box?
    private var room: PageRoom?
    /// The one that's live first.
    private var sheets: [Sheet] = []
    private var shown: Int?

    func begin(in box: Box, _ room: PageRoom, _ feed: BrowserFeed) async -> Bool {
        guard let live = feed.frame, let dark = Self.dark, let back = await BoxSheet(dark) else { return false }
        if let walls = BoxWalls(dark, 1.6) { await box.addWalls(walls, depth: room.depth) }
        box.add(back, size: room.size, at: [0, 0, Float(-room.depth)])
        (self.box, self.room, sheets) = (box, room, [])
        for (ago, frame) in ([live] + feed.earlier).enumerated() {
            guard let sheet = await sheet(of: frame) else { continue }
            sheets.append(sheet)
            sheet.entity.transform = place(ago)
            light(sheet, ago, isLive: feed.phase == .live)
        }
        shown = live.sequence
        return true
    }

    func show(_ feed: BrowserFeed, isStill: Bool) async {
        guard box != nil, let live = feed.frame else { return }
        let isLive = feed.phase == .live
        guard live.sequence != shown else {
            if let first = sheets.first { light(first, 0, isLive: isLive) }
            return
        }
        guard let new = await sheet(of: live) else { return }
        // A newer one is on its way.
        guard !Task.isCancelled else { return new.entity.removeFromParent() }
        shown = live.sequence
        if sheets.first?.page == new.page {
            // The same page a moment later takes the place of the one before.
            sheets.removeFirst().entity.removeFromParent()
            new.entity.transform = place(0)
            light(new, 0, isLive: isLive)
            sheets.insert(new, at: 0)
            return
        }
        // Back on one it was on before, that isn't there twice.
        for (index, sheet) in sheets.enumerated().reversed() where sheet.page == new.page {
            sheets.remove(at: index)
            leave(sheet)
        }
        sheets.insert(new, at: 0)
        while sheets.count > 1 + BrowserFeed.mostEarlier { leave(sheets.removeLast()) }
        new.entity.transform = place(0)
        if !isStill { new.entity.position.z = Float(room?.start ?? 0) }
        fade(new.entity, to: 1)
        for (ago, sheet) in sheets.enumerated() {
            light(sheet, ago, isLive: isLive || ago > 0)
            if isStill {
                sheet.entity.transform = place(ago)
            } else {
                sheet.entity.move(
                    to: place(ago), relativeTo: sheet.entity.parent, duration: Tempo.large, timingFunction: .easeOut)
            }
        }
    }

    private func sheet(of frame: BrowserFeed.Frame) async -> Sheet? {
        guard let room, let box, let picture = frame.picture.cgImage,
            let texture = try? await TextureResource(
                image: picture, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        let entity = box.add(
            BoxSheet(texture), size: room.fit(frame.picture.size), corner: PageRoom.corner, at: .zero, crosses: true)
        return Sheet(page: frame.page, entity: entity, texture: texture)
    }

    private func place(_ ago: Int) -> Transform {
        guard let room else { return .identity }
        return Transform(translation: [0, Float(room.y(ago)), Float(room.z(ago))])
    }

    private func light(_ sheet: Sheet, _ ago: Int, isLive: Bool) {
        var material = BoxSheet(sheet.texture).material
        material.color.tint = UIColor(white: PageRoom.light(ago) * (isLive || ago > 0 ? 1 : 0.6), alpha: 1)
        sheet.entity.model?.materials = [material]
    }

    private func leave(_ sheet: Sheet) {
        fade(sheet.entity, to: 0)
        Task {
            try? await Task.sleep(for: .seconds(Tempo.swap))
            sheet.entity.removeFromParent()
        }
    }

    private func fade(_ entity: Entity, to end: Float) {
        entity.components.set(OpacityComponent(opacity: 1 - end))
        let fade = FromToByAnimation<Float>(
            from: 1 - end, to: end, duration: Tempo.swap, timing: .easeOut, bindTarget: .opacity, fillMode: .forwards)
        guard let fade = try? AnimationResource.generate(with: fade) else {
            return entity.components.set(OpacityComponent(opacity: end))
        }
        entity.playAnimation(fade)
    }

    private static let dark = Pixels(width: 8, height: 8, hasAlpha: false) { _, y in
        let light = Float(y) * 3.5
        return SIMD4(26 + light, 33 + light, 48 + light * 1.3, 1)
    }.image
}
