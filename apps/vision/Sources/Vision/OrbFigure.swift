import CoreGraphics
import Foundation
import Metal
import RealityKit
import simd

/// The orb as a thing in the room: its mesh and its metal, both made anew as it moves. `root` is
/// its middle, faces the person along z, and has it as large as in life.
@MainActor
final class OrbFigure {
    /// All that makes one frame of it.
    struct Frame: Equatable {
        var look = OrbLook()
        /// What the voice and the fingers do to it, if the look is alive.
        var life = OrbLife.none
        /// How far the icon's two drops are from meeting.
        var apart: Float = 0
        /// How much it leans out of the plane.
        var lean: Float = 1
        var cells = OrbBody.fine
    }

    /// How long 1 in the orb's own measure is, in metres. Round, it's 26 cm across.
    static let unit: Float = 0.22

    let root = Entity()
    private let body: OrbBody
    private let mesh: LowLevelMesh
    private let around, sign: LowLevelTexture
    private var material: ShaderGraphMaterial
    private var about: any MTLTexture
    private let device: any MTLDevice
    private var last: Frame?
    private var shown: Metal?
    /// How bright what it mirrors is.
    var light: Float = 1 {
        didSet { if light != oldValue, let last { colour(last.look) } }
    }

    /// The app's.
    convenience init() async throws {
        guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary(),
            let file = Bundle.main.url(forResource: "OrbMetal.usda", withExtension: "txt")
        else { throw CocoaError(.featureUnsupported) }
        try await self.init(device, library: library, metal: Data(contentsOf: file))
    }

    /// - Parameters:
    ///   - library: with OrbBody.metal.
    ///   - metal: OrbMetal.usda.txt.
    init(_ device: any MTLDevice, library: any MTLLibrary, metal: Data) async throws {
        self.device = device
        body = try OrbBody(device, library: library)
        mesh = try LowLevelMesh(
            descriptor: .init(
                vertexCapacity: OrbBody.points,
                vertexAttributes: [
                    .init(semantic: .position, format: .float3, offset: 0),
                    .init(semantic: .normal, format: .float3, offset: OrbBody.Point.normal),
                    .init(semantic: .uv0, format: .float2, offset: OrbBody.Point.paint),
                    .init(semantic: .uv1, format: .float2, offset: OrbBody.Point.paint + 8),
                ],
                vertexLayouts: [.init(bufferIndex: 0, bufferStride: OrbBody.Point.stride)],
                indexCapacity: OrbBody.indices, indexType: .uint32))
        mesh.parts.replaceAll([
            .init(indexCount: OrbBody.indices, topology: .triangle, bounds: .init(min: .init(repeating: -OrbBody.reach), max: .init(repeating: OrbBody.reach)))
        ])
        func texture(_ side: Int, _ format: MTLPixelFormat) throws -> LowLevelTexture {
            try LowLevelTexture(
                descriptor: .init(
                    pixelFormat: format, width: side, height: side, textureUsage: [.shaderRead, .shaderWrite]))
        }
        around = try texture(OrbBody.side, .rgba16Float)
        sign = try texture(OrbBody.sign, .r16Float)
        about = try Self.texture(nil, on: device)
        material = try await ShaderGraphMaterial(named: "/Root/Orb", from: metal)
        try await material.setParameter(name: "around", value: .textureResource(TextureResource(from: around)))
        try await material.setParameter(name: "sign", value: .textureResource(TextureResource(from: sign)))
        if let buffer = body.queue.makeCommandBuffer() {
            body.sign(into: sign.replace(using: buffer), using: buffer)
            buffer.commit()
        }
        root.components.set(ModelComponent(mesh: try await MeshResource(from: mesh), materials: [material]))
        root.scale = .init(repeating: Self.unit)
    }

    /// Hangs up what it mirrors: what it was about before and what it's about now, side by side.
    func hang(_ pictures: CGImage?) throws {
        about = try Self.texture(pictures, on: device)
        // It has to look at them again.
        last = nil
    }

    /// Nothing is made anew for the same frame as before.
    func draw(_ frame: Frame) {
        guard frame != last, let buffer = body.queue.makeCommandBuffer() else { return }
        let look = frame.look
        body.make(
            look, life: frame.life, apart: frame.apart, lean: frame.lean, cells: frame.cells,
            points: mesh.replace(bufferIndex: 0, using: buffer), indices: mesh.replaceIndices(using: buffer),
            using: buffer)
        if last.map({ !$0.look.mirrorsTheSame(as: look) }) ?? true {
            body.surround(look, about: about, into: around.replace(using: buffer), using: buffer)
        }
        buffer.commit()
        colour(look)
        last = frame
    }

    private func colour(_ look: OrbLook) {
        func share(_ isSo: (OrbState) -> Bool) -> Float {
            let (from, to) = (OrbState(rawValue: Int(look.from)), OrbState(rawValue: Int(look.to)))
            let share = (from.map(isSo) == true ? 1 - look.blend : 0) + (to.map(isSo) == true ? look.blend : 0)
            return share * min(1, max(0, (look.way - 0.3) / 0.7))
        }
        let far = look.far
        let next = Metal(
            dull: share { $0 == .muted || $0 == .over }, muted: share { $0 == .muted }, own: 1.25 * light,
            farAbove: far.above, farBelow: far.below, spin: look.spin)
        guard next != shown else { return }
        shown = next
        // The names are all there, or it wouldn't have been made.
        try? material.setParameter(name: "dull", value: .float(next.dull))
        try? material.setParameter(name: "muted", value: .float(next.muted))
        try? material.setParameter(name: "own", value: .float(next.own))
        try? material.setParameter(name: "farAbove", value: .color(next.farAbove))
        try? material.setParameter(name: "farBelow", value: .color(next.farBelow))
        // What it mirrors turns with it, as if it were painted on. Each of these is a row.
        let turned = simd_float3x3(simd_quatf(vector: next.spin))
        try? material.setParameter(name: "alongX", value: .simd3Float(turned.columns.0))
        try? material.setParameter(name: "alongY", value: .simd3Float(turned.columns.1))
        try? material.setParameter(name: "alongZ", value: .simd3Float(turned.columns.2))
        let away = 1 - next.spin.w * next.spin.w, share = min(1, max(0, away / 0.12))
        try? material.setParameter(name: "turned", value: .float(share * share * (3 - 2 * share)))
        root.components[ModelComponent.self]?.materials = [material]
    }

    /// What the material takes, as OrbMetal.usda.txt has it.
    private struct Metal: Equatable {
        let dull, muted, own: Float
        let farAbove, farBelow: CGColor
        let spin: SIMD4<Float>
    }

    private static func texture(_ picture: CGImage?, on device: any MTLDevice) throws -> any MTLTexture {
        let (width, height) = (picture?.width ?? 2, picture?.height ?? 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        if let picture, let space = CGColorSpace(name: CGColorSpace.sRGB) {
            CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let look = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: look) else { throw CocoaError(.featureUnsupported) }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return texture
    }
}

extension OrbLook {
    fileprivate func mirrorsTheSame(as other: OrbLook) -> Bool {
        above == other.above && below == other.below && aboveBefore == other.aboveBefore
            && belowBefore == other.belowBefore && melt == other.melt
    }

    /// Along its edge, as in orb.shader: what it's about, or the icon's light blue and green.
    fileprivate var far: (above: CGColor, below: CGColor) {
        func colour(_ before: SIMD4<Float>, _ now: SIMD4<Float>, _ icon: SIMD3<Float>) -> CGColor {
            func one(_ colour: SIMD4<Float>, _ isThere: Bool) -> SIMD3<Float> {
                isThere ? SIMD3(colour.x, colour.y, colour.z) : icon
            }
            let mixed = one(before, aboveBefore.w > 0.5) * (1 - melt) + one(now, above.w > 0.5) * melt
            return CGColor(
                srgbRed: Double(mixed.x), green: Double(mixed.y), blue: Double(mixed.z), alpha: 1)
        }
        return (
            colour(aboveBefore, above, [0x5C, 0xCB, 0xFA] / 255), colour(belowBefore, below, [0x5B, 0xF0, 0xC6] / 255)
        )
    }
}
