import RealityKit
import SwiftUI

/// A 3D model in a box over its still, which shows until it's there and stays where it can't be.
/// It stands partly before the glass and sways a little, so that one sees it's a solid.
struct ModelInBox: View {
    @Environment(\.boxCorners) private var corners
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// Brings its file; nil if that's too large for a tile.
    let file: () async -> URL?

    var body: some View {
        GeometryReader { proxy in
            BoxView(size: proxy.size, corners: corners) { await fill($0) }
                .id(Kind(size: proxy.size, isStill: reducesMotion))
        }
        .allowsHitTesting(false)
    }

    private struct Kind: Hashable {
        let size: CGSize
        let isStill: Bool
    }

    private func fill(_ box: Box) async -> Bool {
        guard let file = await file(), let model = await RoomModels.model(of: file), let wall = Self.wall,
            let back = await BoxSheet(wall)
        else { return false }
        // All of it fits, however it's turned.
        let size = SIMD2(Float(box.size.width), Float(box.size.height)) * 0.38
        let (across, up) = (model.reach.x, model.reach.y * cos(Self.above) + model.reach.x * sin(Self.above))
        let scale = min(size.x / across, size.y / up)
        let depth = Double(across * scale * 1.15)
        if let walls = BoxWalls(wall, 1.4) { await box.addWalls(walls, depth: depth) }
        box.add(back, size: box.size, at: [0, 0, Float(-depth)])

        let (stand, turn) = (Entity(), Entity())
        turn.addChild(model.entity)
        turn.scale = SIMD3(repeating: scale)
        stand.addChild(turn)
        // As the still has it: seen a little from above and from the side.
        stand.orientation = simd_quatf(angle: Self.above, axis: [1, 0, 0])
        turn.orientation = Self.turn(0)
        if let lamp = await RoomModels.lamp() {
            box.inside.addChild(lamp)
            stand.visitAll { $0.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lamp)) }
        }
        stand.visitAll {
            $0.components.set(PortalCrossingComponent())
            // Only what's before the glass would have the light of the room.
            $0.components.set(EnvironmentLightingConfigurationComponent(environmentLightingWeight: 0))
        }
        box.inside.addChild(stand)
        let place = Transform(rotation: stand.orientation, translation: [0, 0, across * scale * 0.35])
        guard !reducesMotion else {
            stand.transform = place
            return true
        }
        stand.move(to: place, relativeTo: box.inside, duration: 0.8, timingFunction: .easeOut)
        sway(turn)
        return true
    }

    private static let above = -ModelScene.start.above

    private static func turn(_ more: Float) -> simd_quatf {
        simd_quatf(angle: -ModelScene.start.around + more, axis: [0, 1, 0])
    }

    /// From where the still has it to one side, and then from side to side for as long as it's in view.
    private func sway(_ entity: Entity) {
        let sides = [Float(0), 0.5, -0.5].map { Transform(scale: entity.scale, rotation: Self.turn($0)) }
        let (first, rest) = (
            FromToByAnimation<Transform>(
                from: sides[0], to: sides[1], duration: 3.5, timing: .easeOut, bindTarget: .transform),
            FromToByAnimation<Transform>(
                from: sides[1], to: sides[2], duration: 7, timing: .easeInOut, bindTarget: .transform,
                repeatMode: .autoReverse, trimDuration: .infinity)
        )
        guard let first = try? AnimationResource.generate(with: first),
            let rest = try? AnimationResource.generate(with: rest),
            let sway = try? AnimationResource.sequence(with: [first, rest])
        else { return }
        entity.playAnimation(sway)
    }

    /// The light falls on its middle.
    private static let wall = Pixels(width: 64, height: 64, hasAlpha: false) { x, y in
        let far = simd_length(SIMD2(Float(x) - 32, Float(y) - 28)) / 42
        return SIMD4(SIMD3(98, 105, 114) * (1.2 - 0.75 * min(1, far)), 1)
    }.image
}

extension Entity {
    fileprivate func visitAll(_ act: (Entity) -> Void) {
        act(self)
        for child in children { child.visitAll(act) }
    }
}

/// The models seen last, ready to stand in a tile with their middle at 0.
@MainActor
enum RoomModels {
    struct Model {
        let entity: Entity
        /// From the middle to where it ends: to the sides however it's turned, and up.
        let reach: SIMD2<Float>

        fileprivate var another: Self { Self(entity: entity.clone(recursive: true), reach: reach) }
    }

    private static var known: [(file: URL, model: Model)] = []
    private static let most = 6
    /// More than that is for the large one, which has all of the device.
    nonisolated private static let limits = (bytes: 40_000_000, triangles: 400_000)

    static func model(of file: URL) async -> Model? {
        if let index = known.firstIndex(where: { $0.file == file }) {
            let one = known.remove(at: index)
            known.append(one)
            return one.model.another
        }
        guard let size = try? file.byteCount, size <= limits.bytes, let model = try? await read(file) else { return nil }
        let bounds = model.visualBounds(relativeTo: nil)
        let reach = SIMD2(simd_length(SIMD2(bounds.extents.x, bounds.extents.z)), bounds.extents.y) / 2
        guard reach.x.isFinite, reach.y.isFinite, reach.x > 0 else { return nil }
        let whole = Entity()
        model.position -= bounds.center
        whole.addChild(model)
        let made = Model(entity: whole, reach: reach)
        known.append((file, made))
        if known.count > most { known.removeFirst() }
        return made.another
    }

    private static func read(_ file: URL) async throws -> Entity? {
        guard ["stl", "glb"].contains(Showing.ending(of: file.lastPathComponent)) else {
            return try await Entity(contentsOf: file)
        }
        guard let read = try await parts(of: file) else { return nil }
        let whole = Entity()
        for part in read.parts {
            guard let mesh = try await mesh(part.mesh) else { return nil }
            let entity = ModelEntity(mesh: mesh, materials: [await material(part)])
            entity.transform = Transform(matrix: part.turn)
            whole.addChild(entity)
        }
        guard !read.isUpright else { return whole }
        whole.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        let holder = Entity()
        holder.addChild(whole)
        return holder
    }

    /// Nil for one with more than a tile should have, or with a colour for each corner, which
    /// RealityKit's own surfaces don't show.
    @concurrent
    private static func parts(of file: URL) async throws -> ModelParts? {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let parts =
            Showing.ending(of: file.lastPathComponent) == "stl"
            ? try ModelParts(stl: data) : try ModelParts(glb: data, room: limits.bytes * 10)
        let triangles = parts.parts.reduce(0) { $0 + $1.mesh.corners.count / 3 }
        guard triangles <= limits.triangles, parts.parts.allSatisfy({ Set($0.mesh.colours).count <= 1 }) else { return nil }
        return parts
    }

    @concurrent
    private static func mesh(_ part: ModelParts.Mesh) async throws -> MeshResource? {
        var mesh = MeshDescriptor()
        mesh.positions = .init(part.places)
        if part.normals.count == part.places.count { mesh.normals = .init(part.normals) }
        if part.spots.count == part.places.count {
            // Here they're counted from below.
            mesh.textureCoordinates = .init(part.spots.map { SIMD2($0.x, 1 - $0.y) })
        }
        mesh.primitives = .triangles(part.corners)
        return try await MeshResource(from: [mesh])
    }

    private static func material(_ part: ModelParts.Part) async -> any RealityKit.Material {
        let look = part.material
        let tint = look.colour * (part.mesh.colours.first ?? SIMD4(repeating: 1))
        let picture = await texture(look.picture, .color)
        // What's mirrored has its front where the back was.
        let isMirrored = simd_determinant(part.turn) < 0
        let showsBack = look.hasBack || isMirrored
        let opacity: PhysicallyBasedMaterial.Opacity? =
            look.isClear || look.cutoff != nil
            ? .init(scale: tint.w, texture: await texture(look.picture, .color, .alpha)) : nil
        if look.isUnlit {
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: colour(tint), texture: picture)
            if let opacity {
                material.blending = .transparent(opacity: opacity)
                material.opacityThreshold = look.cutoff
            }
            material.faceCulling = showsBack ? .none : .back
            return material
        }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: colour(tint), texture: picture)
        // One picture has both, each in a colour of its own.
        material.metallic = .init(scale: look.metal, texture: await texture(look.metalAndRoughness, .raw, .blue))
        material.roughness = .init(scale: look.roughness, texture: await texture(look.metalAndRoughness, .raw, .green))
        material.normal = .init(texture: await texture(look.bumps, .normal))
        material.emissiveColor = .init(
            color: colour(SIMD4(look.glow, 1)), texture: await texture(look.glowing, .color))
        material.emissiveIntensity = 1
        if let opacity {
            material.blending = .transparent(opacity: opacity)
            material.opacityThreshold = look.cutoff
        }
        material.faceCulling = showsBack ? .none : .back
        return material
    }

    private static func texture(
        _ texture: ModelParts.Texture?, _ semantic: TextureResource.Semantic, _ channel: MTLTextureSwizzle? = nil
    ) async -> MaterialParameters.Texture? {
        guard let texture,
            let resource = try? await TextureResource(
                image: texture.image, options: .init(semantic: semantic, mipmapsMode: .allocateAndGenerateAll))
        else { return nil }
        let sampler = MTLSamplerDescriptor()
        (sampler.minFilter, sampler.magFilter, sampler.mipFilter) = (.linear, .linear, .linear)
        sampler.sAddressMode = texture.repeats.across ? .repeat : .clampToEdge
        sampler.tAddressMode = texture.repeats.down ? .repeat : .clampToEdge
        var made = MaterialParameters.Texture(resource, sampler: .init(sampler))
        if let channel { made.swizzle = .init(red: channel, green: channel, blue: channel, alpha: channel) }
        return made
    }

    private static func colour(_ parts: SIMD4<Float>) -> UIColor {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB)!
        return UIColor(cgColor: CGColor(colorSpace: space, components: [parts.x, parts.y, parts.z, 1].map(CGFloat.init))!)
    }

    // MARK: - Light

    private static var sky: EnvironmentResource?

    /// A soft sky with a window in it, for what shines to have something to show.
    static func lamp() async -> Entity? {
        if sky == nil {
            let picture = Pixels(width: 64, height: 32, hasAlpha: false) { x, y in
                let isWindow = (3...15).contains(x) && (4...13).contains(y)
                return SIMD4(SIMD3(repeating: isWindow ? 255 : 48 + 130 * (1 - Float(y) / 31)), 1)
            }.image
            if let picture { sky = try? await EnvironmentResource(equirectangular: picture) }
        }
        guard let sky else { return nil }
        let lamp = Entity()
        lamp.components.set(ImageBasedLightComponent(source: .single(sky), intensityExponent: 1.6))
        return lamp
    }
}
