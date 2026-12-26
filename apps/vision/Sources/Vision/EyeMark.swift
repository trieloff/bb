import RealityKit
import SwiftUI

/// The icon's mark as a solid: two discs, one above and behind the other, and
/// the eye where they overlap. Closed, both discs are one and the eye is shut.
@MainActor
struct EyeMark {
    /// Its middle is the eye's; it faces the reader.
    let root = Entity()
    private let upper: ModelEntity
    private let lower: ModelEntity
    private let eye: ModelEntity
    private let pupil: ModelEntity

    /// All measures are the icon's, on a canvas 1024 wide, over the mark's
    /// height of 800.
    private static let radius: Float = 268 / 800
    private static let offset: Float = 132 / 800
    private static let pupilRadius: Float = 86 / 800
    private static let thickness: Float = 0.055

    /// - Parameter height: in meters, when open.
    init(height: Float, isOpen: Bool = true) {
        let disc = MeshResource.generateCylinder(height: Self.thickness, radius: Self.radius)
        upper = ModelEntity(mesh: disc, materials: [Self.glossy(0x83B7CB)])
        lower = ModelEntity(mesh: disc, materials: [Self.glossy(0x4B9C8F)])
        eye = ModelEntity(mesh: Self.lens, materials: [Self.glossy(0x143646)])
        pupil = ModelEntity(
            mesh: .generateSphere(radius: Self.pupilRadius),
            materials: [Self.glossy(0xFFFFFF, glow: 0.25)])
        for part in [upper, lower, eye, pupil] { root.addChild(part) }
        root.scale = .init(repeating: height)
        set(isOpen: isOpen, animates: false)
    }

    /// Opens while something waits for the person.
    func set(isOpen: Bool, animates: Bool) {
        let duration = animates ? 0.6 : 0
        let facing = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let offset = isOpen ? Self.offset : 0
        func move(_ part: Entity, scale: SIMD3<Float>, turn: simd_quatf, to place: SIMD3<Float>) {
            let target = Transform(scale: scale, rotation: turn, translation: place)
            if animates {
                part.move(to: target, relativeTo: root, duration: duration, timingFunction: .easeInOut)
            } else {
                part.transform = target
            }
        }
        // They touch, but no surface lies in another, which would flicker.
        let step = Self.thickness * 1.02
        move(upper, scale: .one, turn: facing, to: [0, offset, -step])
        move(lower, scale: .one, turn: facing, to: [0, -offset, 0])
        // Shut, the eye is a thin line.
        move(eye, scale: [1, isOpen ? 1 : 0.06, 1], turn: .init(), to: [0, 0, step])
        move(
            pupil, scale: .init(repeating: isOpen ? 1 : 0.01), turn: .init(),
            to: [0, 0, isOpen ? step + Self.thickness * 0.3 : 0])
    }

    /// Where the two discs overlap.
    private static let lens: MeshResource = {
        let radius = CGFloat(Self.radius), offset = CGFloat(Self.offset)
        let half = acos(offset / radius)
        var path = Path()
        // The lower disc's upper edge, then the upper disc's lower edge.
        path.addArc(
            center: CGPoint(x: 0, y: -offset), radius: radius,
            startAngle: .radians(.pi / 2 - half), endAngle: .radians(.pi / 2 + half), clockwise: false)
        path.addArc(
            center: CGPoint(x: 0, y: offset), radius: radius,
            startAngle: .radians(1.5 * .pi - half), endAngle: .radians(1.5 * .pi + half), clockwise: false)
        path.closeSubpath()
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: Self.thickness)
        options.chamferRadius = 0.008
        options.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 48)
        // Only fails for a path without an area.
        return (try? MeshResource(extruding: path, extrusionOptions: options))
            ?? .generateSphere(radius: Self.pupilRadius)
    }()

    private static func glossy(_ hex: Int, glow: Float = 0.12) -> PhysicallyBasedMaterial {
        let color = RealityKit.Material.Color(
            red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = 0.25
        material.clearcoat = 0.6
        // Enough to be seen in a dark room.
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = glow
        return material
    }
}
