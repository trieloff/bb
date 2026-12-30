import SceneKit
import Synchronization
import UIKit

/// A model with light and somebody who looks at it, a little from above and from the side.
struct ModelScene: @unchecked Sendable {
    let scene: SCNScene
    /// Turned around what's upright, and up and down.
    let around, above: SCNNode
    let eye: SCNNode

    static let start = (around: Float(0.6), above: Float(-0.38))
    /// From where all of it is in view.
    static let distance: Float = 3.7

    /// More than that isn't even tried.
    private static let mostBytes = 200_000_000

    /// Reads a file. It takes a while, so not on the main thread.
    init(file: URL) throws {
        let size = (try? file.byteCount) ?? 0
        guard size <= Self.mostBytes, size <= Self.room / 5 else { throw ModelParts.Failure.tooMuch }
        let model: SCNNode
        switch Showing.ending(of: file.lastPathComponent) {
        case "stl": model = Self.node(of: try ModelParts(stl: Data(contentsOf: file, options: .mappedIfSafe)))
        case "glb": model = Self.node(of: try ModelParts(glb: Data(contentsOf: file, options: .mappedIfSafe), room: Self.room))
        default:
            guard let scene = try? SCNScene(url: file) else { throw ModelParts.Failure.unreadable }
            model = SCNNode()
            for node in scene.rootNode.childNodes { model.addChildNode(node) }
            model.enumerateHierarchy { node, _ in
                (node.light, node.camera) = (nil, nil)
                node.removeAllAnimations()
            }
        }
        try self.init(model)
    }

    init(_ model: SCNNode) throws {
        let (low, high) = model.boundingBox
        let (from, to) = (SIMD3<Float>(low), SIMD3<Float>(high))
        let radius = simd_length(to - from) / 2
        guard radius.isFinite, radius > 0 else { throw ModelParts.Failure.unreadable }
        // As large as any other, and in the middle.
        let holder = SCNNode()
        model.simdPosition -= (from + to) / 2
        holder.addChildNode(model)
        holder.simdScale = SIMD3(repeating: 1 / radius)

        (scene, around, above, eye) = (SCNScene(), SCNNode(), SCNNode(), SCNNode())
        scene.rootNode.addChildNode(holder)
        scene.background.contents = UIColor.clear
        scene.lightingEnvironment.contents = Self.surroundings
        scene.lightingEnvironment.intensity = 1.1
        let camera = SCNCamera()
        camera.fieldOfView = 34
        camera.automaticallyAdjustsZRange = true
        eye.camera = camera
        let lamp = SCNNode()
        lamp.light = SCNLight()
        lamp.light?.type = .directional
        lamp.light?.intensity = 650
        lamp.simdEulerAngles = SIMD3(-0.7, -0.5, 0)
        // The light comes along with who looks.
        above.addChildNode(eye)
        above.addChildNode(lamp)
        around.addChildNode(above)
        scene.rootNode.addChildNode(around)
        reset()
    }

    func reset() {
        around.simdEulerAngles = SIMD3(0, Self.start.around, 0)
        above.simdEulerAngles = SIMD3(Self.start.above, 0, 0)
        eye.simdPosition = SIMD3(0, 0, Self.distance)
    }

    /// How many bytes of memory the app may still take.
    private static var room: Int {
        #if targetEnvironment(macCatalyst) || targetEnvironment(simulator)
            .max
        #else
            Int(os_proc_available_memory())
        #endif
    }

    // MARK: - What's in it

    private static func node(of model: ModelParts) -> SCNNode {
        let whole = SCNNode()
        var materials: [SCNMaterial] = []
        for part in model.parts {
            let material = Self.material(part.material)
            materials.append(material)
            let geometry = geometry(of: part.mesh)
            geometry.firstMaterial = material
            let node = SCNNode(geometry: geometry)
            node.simdTransform = part.turn
            whole.addChildNode(node)
        }
        guard !model.isUpright else { return whole }
        whole.simdEulerAngles = SIMD3(-.pi / 2, 0, 0)
        let holder = SCNNode()
        holder.addChildNode(whole)
        return holder
    }

    private static func geometry(of mesh: ModelParts.Mesh) -> SCNGeometry {
        func source<Value>(_ values: [Value], _ semantic: SCNGeometrySource.Semantic, _ parts: Int) -> SCNGeometrySource? {
            guard !values.isEmpty else { return nil }
            return SCNGeometrySource(
                data: values.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: values.count,
                usesFloatComponents: true, componentsPerVector: parts, bytesPerComponent: 4, dataOffset: 0,
                dataStride: MemoryLayout<Value>.stride)
        }
        return SCNGeometry(
            sources: [
                source(mesh.places, .vertex, 3), source(mesh.normals, .normal, 3),
                source(mesh.spots, .texcoord, 2), source(mesh.colours, .color, 4),
            ].compactMap(\.self),
            elements: [SCNGeometryElement(indices: mesh.corners, primitiveType: .triangles)])
    }

    private static func material(_ part: ModelParts.Material) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = part.isUnlit ? .constant : .physicallyBased
        let colour = colour(part.colour)
        if let picture = part.picture {
            put(picture, on: material.diffuse)
            material.multiply.contents = colour
        } else {
            material.diffuse.contents = colour
        }
        if let both = part.metalAndRoughness {
            put(both, on: material.metalness)
            put(both, on: material.roughness)
            material.metalness.textureComponents = .blue
            material.roughness.textureComponents = .green
            material.metalness.intensity = Double(part.metal)
            material.roughness.intensity = Double(part.roughness)
        } else {
            material.metalness.contents = NSNumber(value: part.metal)
            material.roughness.contents = NSNumber(value: part.roughness)
        }
        if let bumps = part.bumps { put(bumps, on: material.normal) }
        if let glowing = part.glowing {
            put(glowing, on: material.emission)
        } else {
            material.emission.contents = Self.colour(SIMD4(part.glow, 1))
        }
        material.isDoubleSided = part.hasBack
        if part.isClear {
            material.blendMode = .alpha
            material.transparency = Double(part.colour.w)
        } else {
            material.blendMode = .replace
        }
        // A picture may have holes that aren't meant.
        var modifiers: [SCNShaderModifierEntryPoint: String] = [:]
        if !part.isClear {
            // The colour's own part of it isn't in the picture's.
            let hole = part.cutoff.map {
                "if (_surface.diffuse.a * \(part.colour.w) < \($0)) { discard_fragment(); }\n"
            }
            modifiers[.fragment] = (hole ?? "") + "_output.color.a = 1.0;"
        }
        if part.glowing != nil {
            let glow = part.glow
            modifiers[.surface] = "_surface.emission.rgb *= float3(\(glow.x), \(glow.y), \(glow.z));"
        }
        material.shaderModifiers = modifiers
        return material
    }

    private static func put(_ texture: ModelParts.Texture, on place: SCNMaterialProperty) {
        place.contents = texture.image
        place.wrapS = texture.repeats.across ? .repeat : .clamp
        place.wrapT = texture.repeats.down ? .repeat : .clamp
        place.mipFilter = .linear
    }

    private static func colour(_ parts: SIMD4<Float>) -> CGColor {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB)!
        return CGColor(colorSpace: space, components: [parts.x, parts.y, parts.z, 1].map(CGFloat.init))!
    }

    /// A bright sky over a softer ground, for what shines to have something to show.
    private static let surroundings: CGImage? = {
        let (width, height) = (64, 32)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let context else { return nil }
        for row in 0..<height {
            // Counted from below.
            let up = Double(row) / Double(height - 1)
            context.setFillColor(gray: 0.38 + 0.6 * up * up * (3 - 2 * up), alpha: 1)
            context.fill(CGRect(x: 0, y: row, width: width, height: 1))
        }
        return context.makeImage()
    }()
}

/// Draws models, one after the other: each may need a lot of memory.
actor ModelStudio {
    static let shared = ModelStudio()
    private let device = MTLCreateSystemDefaultDevice()
    /// How many wait to be looked at. No still begins before them.
    private let opening = Mutex(0)

    /// A picture of it with nothing behind it; nil if it can't be read or drawn.
    func still(of file: URL, side: Double) async -> Data? {
        while opening.withLock({ $0 > 0 }) {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return nil }
        }
        guard let device, let model = try? scene(of: file) else { return nil }
        return autoreleasepool {
            let renderer = SCNRenderer(device: device)
            renderer.scene = model.scene
            renderer.pointOfView = model.eye
            model.eye.camera?.projectionDirection = .vertical
            // As wide as its tile is before anyone knows.
            return renderer.snapshot(
                atTime: 0, with: CGSize(width: side, height: side / Showing.model.shape),
                antialiasingMode: .multisampling4X
            ).pngData()
        }
    }

    /// One that somebody opened.
    nonisolated func open(_ file: URL) async throws -> ModelScene {
        opening.withLock { $0 += 1 }
        defer { opening.withLock { $0 -= 1 } }
        return try await scene(of: file)
    }

    private func scene(of file: URL) throws -> ModelScene { try autoreleasepool { try ModelScene(file: file) } }
}
