import RealityKit
import SwiftUI

/// The icon's mark as a solid: two lids, the upper one behind the lower, and between
/// them the eye with its light. Closed, a lid covers the light and both circles are one.
@MainActor
struct EyeMark {
    /// Its middle is the eye's; it faces the reader.
    let root = Entity()
    private let upper: ModelEntity
    private let lower: ModelEntity
    private let eye: ModelEntity
    /// What comes up over the light, a part of the lower lid.
    private let cover: ModelEntity

    /// All measures are the icon's, on a canvas 1024 wide, over the mark's
    /// height of 778.
    private static let radius: Float = 268 / 778
    private static let offset: Float = 121 / 778
    private static let pupilRadius: Float = 90 / 778
    private static let thickness: Float = 0.055
    private static let chamfer: Float = 0.008
    /// Half the eye's width and height.
    private static let corner = (radius * radius - offset * offset).squareRoot()
    private static let opening = radius - offset
    /// The light reaches behind the lids, so that hardly a gap shows from the side.
    private static let reach: Float = 1.35

    /// - Parameter height: in meters, when open.
    init(height: Float, isOpen: Bool = true) {
        let half = acos(Self.offset / Self.radius)
        // Around each circle's outside, then back along the other one's edge.
        let lid = Self.arc(center: Self.offset, from: -.pi / 2 + half, to: 1.5 * .pi - half)
            + Self.arc(center: -Self.offset, from: .pi / 2 + half, to: .pi / 2 - half)
        let lens = Self.arc(center: -Self.offset, from: .pi / 2 - half, to: .pi / 2 + half)
            + Self.arc(center: Self.offset, from: 1.5 * .pi - half, to: 1.5 * .pi + half)
        upper = ModelEntity(mesh: Self.solid(lid), materials: [Self.glossy(0x1F86D6)])
        lower = ModelEntity(
            mesh: Self.solid(lid.reversed().map { CGPoint(x: $0.x, y: -$0.y) }),
            materials: [Self.glossy(0x14AB8A)])
        cover = ModelEntity(
            mesh: Self.solid(lens, depth: Self.thickness * 0.96), materials: [Self.glossy(0x14AB8A)])
        eye = ModelEntity(
            mesh: Self.solid(lens.map { CGPoint(x: $0.x * 1.03, y: $0.y * CGFloat(Self.reach)) }, depth: 0.02),
            materials: [Self.glossy(0x0A5C80)])
        if let light = Self.light {
            light.position.z = 0.02
            eye.addChild(light)
        }
        lower.addChild(cover)
        for part in [upper, lower, eye] { root.addChild(part) }
        root.scale = .init(repeating: height)
        set(isOpen: isOpen, animates: false)
    }

    /// Opens while something waits for the person.
    func set(isOpen: Bool, animates: Bool) {
        let duration = animates ? 0.6 : 0
        func move(_ part: Entity, scale: SIMD3<Float> = .one, to place: SIMD3<Float>) {
            let target = Transform(scale: scale, translation: place)
            if animates {
                part.move(to: target, relativeTo: part.parent, duration: duration, timingFunction: .easeInOut)
            } else {
                part.transform = target
            }
        }
        // They touch, but no surface lies in another, which would flicker.
        // The chamfers come on top of the thickness.
        let step = Self.thickness + 2.2 * Self.chamfer
        let slide = isOpen ? 0 : Self.offset
        move(upper, to: [0, -slide, 0])
        move(lower, to: [0, slide, step])
        // Open, the cover is a line inside the lower lid.
        move(cover, scale: [1, isOpen ? 0.02 : 1, 1], to: [0, isOpen ? -Self.opening - 0.02 : 0, 0])
        move(eye, to: [0, 0, -0.058])
    }

    /// Points on a circle whose middle lies on the mark's upright axis.
    private static func arc(center: Float, from start: Float, to end: Float) -> [CGPoint] {
        (0...64).map { step in
            let angle = start + (end - start) * Float(step) / 64
            return CGPoint(
                x: CGFloat(radius * cos(angle)), y: CGFloat(center + radius * sin(angle)))
        }
    }

    private static func solid(_ outline: [CGPoint], depth: Float = thickness) -> MeshResource {
        var path = Path()
        path.addLines(outline)
        path.closeSubpath()
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: depth)
        options.chamferRadius = min(chamfer, depth / 4)
        // Only fails for a path without an area.
        return (try? MeshResource(extruding: path, extrusionOptions: options))
            ?? .generateSphere(radius: radius)
    }

    /// The pupil and the light around it: the icon's own, in the shape of the eye.
    private static var light: ModelEntity? {
        let width = 512
        let scale = CGFloat(width) / CGFloat(2 * corner)
        let height = Int(CGFloat(2 * opening * reach) * scale)
        guard
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let gradient = CGGradient(
                colorsSpace: space,
                colors: [0xB4FFF0, 0x43E0D6, 0x0F9DB4, 0x0A6287].map { color($0).cgColor } as CFArray,
                locations: [0.38, 0.49, 0.70, 1])
        else { return nil }
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        func circle(_ radius: Float, at y: Float = 0) -> CGRect {
            CGRect(x: CGFloat(-radius), y: CGFloat(y - radius), width: CGFloat(2 * radius), height: CGFloat(2 * radius))
        }
        context.scaleBy(x: scale, y: scale)
        context.saveGState()
        context.scaleBy(x: 1, y: CGFloat(reach))
        for side in [offset, -offset] {
            context.addEllipse(in: circle(radius, at: side))
            context.clip()
        }
        context.scaleBy(x: 1, y: 1 / CGFloat(reach))
        context.drawRadialGradient(
            gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: CGFloat(corner),
            options: .drawsAfterEndLocation)
        context.restoreGState()
        context.setFillColor(color(0xFFFFFF).cgColor)
        context.fillEllipse(in: circle(pupilRadius))
        guard let image = context.makeImage(),
            let texture = try? TextureResource(image: image, options: .init(semantic: .color))
        else { return nil }
        var material = UnlitMaterial(texture: texture)
        material.blending = .transparent(opacity: 1.0)
        return ModelEntity(
            mesh: .generatePlane(width: 2 * corner, height: 2 * opening * reach), materials: [material])
    }

    private static func color(_ hex: Int) -> RealityKit.Material.Color {
        .init(
            red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    private static func glossy(_ hex: Int) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color(hex))
        material.roughness = 0.25
        material.clearcoat = 0.6
        // Enough to be seen in a dark room.
        material.emissiveColor = .init(color: color(hex))
        material.emissiveIntensity = 0.12
        return material
    }
}
