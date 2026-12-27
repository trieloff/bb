import RealityKit
import SwiftUI

/// One upright piece of the volume, with a face, and for coordinators a spine.
@MainActor
final class Slab {
    /// What's looked at and tapped. Its middle is at the bottom.
    let root = Entity()
    private let body: ModelEntity
    private let face = Entity()
    private let spine = Entity()
    private let size: SIMD3<Float>
    private var mark: EyeMark?
    private var shownFace: SlabFace?
    private var shownSpine: SpineText?
    private var shownFinish: Finish?
    private(set) var pose: Shelf.Pose?

    enum Finish: Hashable {
        /// At rest or at work.
        case calm, dim
        /// Asks for the person, or is the one that's open.
        case bright
        case paper
    }

    init(_ name: String, size: SIMD3<Float>, corner: Float) {
        self.size = size
        root.name = name
        body = ModelEntity(mesh: Self.mesh(size, corner: corner))
        // Its rounded edges can add to the depth. The front is where the face expects it.
        body.position = [0, size.y / 2, size.z / 2 - (body.model?.mesh.bounds.max.z ?? size.z / 2)]
        body.components.set(GroundingShadowComponent(castsShadow: true))
        face.position = [0, size.y / 2, size.z / 2 + 0.0006]
        // From the top down, on the edge that faces forward on the shelf.
        spine.position = [-size.x / 2 - 0.0006, size.y / 2, 0]
        spine.orientation =
            simd_quatf(angle: -.pi / 2, axis: [0, 1, 0]) * simd_quatf(angle: -.pi / 2, axis: [0, 0, 1])
        for part in [body, face, spine] { root.addChild(part) }
        root.components.set([
            InputTargetComponent(), HoverEffectComponent(.highlight(.init(strength: 0.4))),
            // No thinner than what eyes can hit.
            CollisionComponent(shapes: [
                .generateBox(size: [size.x, size.y, max(size.z, 0.016)])
                    .offsetBy(translation: [0, size.y / 2, 0])
            ]),
        ])
    }

    // MARK: - What it shows

    func show(_ face: SlabFace, _ finish: Finish, spine title: String? = nil) {
        if finish != shownFinish {
            shownFinish = finish
            body.model?.materials = [finish.material]
        }
        let showsSpine = pose?.isSpine == true
        self.face.isEnabled = !showsSpine
        spine.isEnabled = showsSpine
        if showsSpine {
            let text = SpineText(title: title ?? "", length: size.y, isBright: face.isBright)
            if text != shownSpine {
                shownSpine = text
                spine.components.set(ViewAttachmentComponent(rootView: text))
            }
        } else if face != shownFace {
            shownFace = face
            self.face.components.set(ViewAttachmentComponent(rootView: face))
            // Drawn as large as it's seen.
            self.face.scale = .init(repeating: 1 / face.magnification)
        }
        let asks = !showsSpine && face.asks
        if asks, mark == nil {
            let mark = EyeMark(height: 0.016)
            mark.root.position = [size.x / 2 - 0.013, size.y - 0.0145, size.z / 2 + 0.002]
            root.addChild(mark.root)
            self.mark = mark
        }
        mark?.root.isEnabled = asks
    }

    func describe(_ label: String, value: String = "") {
        var component = AccessibilityComponent()
        component.isAccessibilityElement = true
        component.label = "\(label)"
        component.value = "\(value)"
        component.traits = .button
        component.systemActions = [.activate]
        root.components.set(component)
    }

    // MARK: - Where it is

    /// Moves only when its place changes, and then rests.
    func move(to pose: Shelf.Pose, animates: Bool) {
        guard pose != self.pose else { return }
        self.pose = pose
        guard animates, root.parent != nil else { return root.transform = pose.transform }
        root.move(
            to: pose.transform, relativeTo: root.parent, duration: 0.55, timingFunction: .easeInOut)
    }

    /// Comes out of another one.
    func start(from other: Slab?) {
        guard let other else { return }
        root.transform = other.root.transform
        root.scale *= 0.3
    }

    // MARK: - The solid

    private static var meshes: [SIMD3<Float>: MeshResource] = [:]

    private static func mesh(_ size: SIMD3<Float>, corner: Float) -> MeshResource {
        if let mesh = meshes[size] { return mesh }
        var path = Path()
        path.addRoundedRect(
            in: CGRect(
                x: CGFloat(-size.x / 2), y: CGFloat(-size.y / 2), width: CGFloat(size.x),
                height: CGFloat(size.y)),
            cornerSize: CGSize(width: CGFloat(corner), height: CGFloat(corner)))
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: size.z)
        options.chamferRadius = min(0.0018, size.z / 3)
        options.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 12)
        // Only fails for a path without an area.
        let mesh =
            (try? MeshResource(extruding: path, extrusionOptions: options))
            ?? .generateBox(size: size, cornerRadius: min(corner, size.z / 2))
        meshes[size] = mesh
        return mesh
    }
}

extension Slab.Finish {
    @MainActor var material: PhysicallyBasedMaterial {
        let (color, glow): (UIColor, Float) =
            switch self {
            // Dark enough for white text.
            case .calm: (UIColor(red: 0.29, green: 0.39, blue: 0.43, alpha: 1), 0.05)
            case .dim: (UIColor(red: 0.21, green: 0.28, blue: 0.31, alpha: 1), 0.03)
            case .bright: (UIColor(red: 0.95, green: 0.97, blue: 0.97, alpha: 1), 0.18)
            case .paper: (UIColor(white: 0.92, alpha: 1), 0.12)
            }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = 0.45
        material.clearcoat = 0.3
        // Enough to be seen in a dark room.
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = glow
        return material
    }
}
