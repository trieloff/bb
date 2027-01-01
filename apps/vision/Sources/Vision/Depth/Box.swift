import RealityKit
import SwiftUI

/// A room behind an opening in the window. What's in it lies behind the glass, for both eyes and
/// from every angle, and is only seen through the opening. All sizes are in points, y goes up,
/// and 0 is the middle of the opening.
@MainActor
struct Box {
    let size: CGSize
    /// Holds all of it, and makes points of its metres.
    let root = Entity()
    /// What's in the room.
    let inside = Entity()
    private let opening = Entity()
    /// Behind the glass it couldn't be seen, and in it, it would flicker.
    static let glass: Float = 0.8

    init(size: CGSize, corners: RectangleCornerRadii) {
        self.size = size
        let world = Entity()
        world.components.set(WorldComponent())
        world.addChild(inside)
        cut(corners)
        opening.components.set(
            PortalComponent(target: world, clippingMode: .plane(.positiveZ), crossingMode: .plane(.positiveZ)))
        opening.position.z = Self.glass
        root.addChild(world)
        root.addChild(opening)
    }

    /// Gives the opening its shape.
    func cut(_ corners: RectangleCornerRadii) {
        guard let mesh = try? MeshResource.opening(size, corners: corners) else { return }
        opening.components.set(ModelComponent(mesh: mesh, materials: [PortalMaterial()]))
    }

    /// - Parameters:
    ///   - order: what's drawn later lies in front.
    ///   - crosses: whether it may stand before the glass.
    @discardableResult
    func add(
        _ sheet: BoxSheet, size: CGSize, corner: Double = 0, at place: SIMD3<Float>, order: Int32 = 0,
        crosses: Bool = false
    ) -> ModelEntity {
        let entity = ModelEntity(
            mesh: .generatePlane(width: Float(size.width), height: Float(size.height), cornerRadius: Float(corner)),
            materials: [sheet.material])
        if sheet.isClear { entity.components.set(ModelSortGroupComponent(group: Self.group, order: order)) }
        if crosses { entity.components.set(PortalCrossingComponent()) }
        entity.position = place
        inside.addChild(entity)
        return entity
    }
    private static let group = ModelSortGroup(depthPass: nil)
}

/// A picture that shows as it is, whatever light there is in the room.
@MainActor
struct BoxSheet {
    let material: UnlitMaterial
    let isClear: Bool

    init?(_ image: CGImage) async {
        guard
            let texture = try? await TextureResource(
                image: image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        self.init(texture, isClear: ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo))
    }

    init(_ texture: TextureResource, isClear: Bool = false) {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(texture: .init(texture))
        if isClear { material.blending = .transparent(opacity: .init(scale: 1)) }
        (self.material, self.isClear) = (material, isClear)
    }
}

/// An opening in the window with a room behind it, while it's in view or close to that. It takes
/// no touches: what it lies on does.
struct BoxView: View {
    @Environment(\.boxDepth) private var depth
    @Environment(\.boxShare) private var part
    @Environment(\.layoutDirection) private var direction
    @PhysicalMetric(from: .meters) private var metre = 1.0
    let size: CGSize
    var corners = RectangleCornerRadii()
    /// Brings what's in it. Until then, what's below the opening shows.
    let fill: @MainActor (Box) async -> Bool
    @State private var box: Box?
    @State private var isNear = false

    var body: some View {
        ZStack {
            if isNear, depth > 0, size.width >= 1, size.height >= 1 {
                RealityView { content in
                    let box = Box(size: size, corners: cornersHere)
                    guard await fill(box) else { return }
                    box.cut(cornersHere)
                    set(box)
                    content.add(box.root)
                    self.box = box
                } update: { _ in
                    if let box { set(box) }
                }
                .frame(depth: 0)
                .transition(.identity)
                if box != nil { rim }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // A window's edge may come close as its columns go.
        .onChange(of: cornersHere) { box?.cut($1) }
        .onGeometryChange(for: Bool.self) { proxy in
            let place = CGRect(origin: .zero, size: proxy.size).insetBy(dx: -Self.beside, dy: -Self.beside)
            return [Axis.horizontal, .vertical].allSatisfy {
                proxy.bounds(of: .scrollView(axis: $0))?.intersects(place) ?? true
            }
        } action: {
            isNear = $0
        }
    }

    private var share: Double { depth * part }

    private var cornersHere: RectangleCornerRadii { direction == .leftToRight ? corners : corners.mirrored }

    nonisolated static func shape(_ corners: RectangleCornerRadii) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: corners, style: .continuous)
    }

    /// Where the glass was cut, its lower edge has the light from above.
    private var rim: some View {
        Self.shape(corners)
            .strokeBorder(
                LinearGradient(colors: [.black.opacity(0.4), .white.opacity(0.3)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
            .opacity(share)
            .inFront(1.5)
    }

    /// How far out of view it's made, for it to be there in time.
    nonisolated private static let beside = 300.0

    /// A window that's moved away gets larger, and with it a point.
    private func set(_ box: Box) {
        box.root.scale = SIMD3(repeating: 1 / Float(metre))
        box.root.isEnabled = share > 0
        box.inside.scale.z = max(0.02, Float(share))
    }
}

extension RectangleCornerRadii {
    fileprivate var mirrored: Self {
        .init(topLeading: topTrailing, bottomLeading: bottomTrailing, bottomTrailing: bottomLeading, topTrailing: topLeading)
    }
}

extension MeshResource {
    /// A flat sheet with a radius of its own for each corner, which looks to the front.
    fileprivate static func opening(_ size: CGSize, corners: RectangleCornerRadii) throws -> MeshResource {
        var places: [SIMD3<Float>] = [.zero]
        let middle = (x: size.width / 2, y: size.height / 2)
        BoxView.shape(corners).path(in: CGRect(origin: .zero, size: size)).cgPath.flattened(threshold: 0.1)
            .applyWithBlock { step in
                guard [.moveToPoint, .addLineToPoint].contains(step.pointee.type) else { return }
                let point = step.pointee.points[0]
                let place = SIMD3(Float(point.x - middle.x), Float(middle.y - point.y), 0)
                if simd_distance(place, places[places.count - 1]) > 0.01 { places.append(place) }
            }
        let count = UInt32(places.count - 1)
        var mesh = MeshDescriptor()
        mesh.positions = .init(places)
        mesh.normals = .init(places.map { _ in SIMD3(0, 0, 1) })
        // SwiftUI goes with the clock, and what faces the person goes against it.
        mesh.primitives = .triangles((0..<count).flatMap { [0, ($0 + 1) % count + 1, $0 + 1] })
        return try .generate(from: [mesh])
    }
}
