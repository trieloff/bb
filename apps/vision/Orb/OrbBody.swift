import Metal
import simd

#if os(iOS) && canImport(BBVision)
    // There only the tests have this file.
    @testable import BBVision
#endif

/// Makes the orb a body: a closed mesh around its field, and the picture of what lies around it
/// for its metal to mirror. All of it is the GPU's, in OrbBody.metal; this only says what and how fine.
final class OrbBody {
    /// Same layout as `Room` in OrbBody.metal.
    private struct Room {
        var cells: UInt32
        var points = UInt32(OrbBody.points)
        var indices = UInt32(OrbBody.indices)
        var apart: Float
        var lean: Float
    }

    /// Where it's in a point of the mesh, in bytes: its place, its normal, and a colour of its own.
    enum Point {
        static let normal = 12, paint = 24, stride = 40
    }

    /// As much as the largest needs, with half of that again. What's too much is left out.
    static let points = 36_000
    static let indices = 6 * points
    /// How fine: near, where a voice runs over it in small rings, and from far or while the device
    /// is hot.
    static let fine = 96, finest = 120, coarse = 56
    /// How far it may go from its middle, each way.
    static let reach: Float = 1.12
    /// How large the picture of what's around is.
    static let side = 256
    /// Of the sign for Muted.
    static let sign = 512

    private let field, faces, spots, around, signs: any MTLComputePipelineState
    private let values, cells: any MTLBuffer
    /// How many points and indices the last one has.
    let counts: any MTLBuffer
    let queue: any MTLCommandQueue

    /// - Parameter library: the app's own, or one made from the same file.
    init(_ device: any MTLDevice, library: any MTLLibrary) throws {
        func pipeline(_ name: String) throws -> any MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else { throw CocoaError(.featureUnsupported) }
            return try device.makeComputePipelineState(function: function)
        }
        field = try pipeline("orbField")
        spots = try pipeline("orbPoints")
        faces = try pipeline("orbFaces")
        around = try pipeline("orbRoom")
        signs = try pipeline("orbSign")
        let corners = Self.finest + 1
        guard let queue = device.makeCommandQueue(),
            let values = device.makeBuffer(length: corners * corners * corners * 4, options: .storageModePrivate),
            let cells = device.makeBuffer(length: Self.finest * Self.finest * Self.finest * 4, options: .storageModePrivate),
            let counts = device.makeBuffer(length: 8, options: .storageModeShared)
        else { throw CocoaError(.featureUnsupported) }
        (self.queue, self.values, self.cells, self.counts) = (queue, values, cells, counts)
    }

    /// - Parameters:
    ///   - life: what the voice and the fingers do to it, if the look is alive.
    ///   - apart: how far the icon's drops are from meeting, 1 when each is by itself.
    ///   - lean: how much of the depth it uses, 0 for none.
    ///   - points: room for `points` of `Point.stride`.
    ///   - indices: room for `indices` of 32 bits. Those not needed are 0, and draw nothing.
    func make(
        _ look: OrbLook, life: OrbLife = .none, apart: Float = 0, lean: Float = 1, cells count: Int = fine, points: any MTLBuffer,
        indices: any MTLBuffer, using buffer: any MTLCommandBuffer
    ) {
        guard let clearing = buffer.makeBlitCommandEncoder() else { return }
        clearing.fill(buffer: counts, range: 0..<8, value: 0)
        clearing.fill(buffer: indices, range: 0..<Self.indices * 4, value: 0)
        clearing.endEncoding()
        guard let encoder = buffer.makeComputeCommandEncoder() else { return }
        let count = min(count, Self.finest)
        var look = look
        var room = Room(cells: UInt32(count), apart: apart, lean: lean)
        encoder.setBytes(&look, length: MemoryLayout<OrbLook>.stride, index: 0)
        encoder.setBytes(&room, length: MemoryLayout<Room>.stride, index: 1)
        for (index, one) in [values, cells, counts, points, indices].enumerated() {
            encoder.setBuffer(one, offset: 0, index: index + 2)
        }
        encoder.setBytes(life.values, length: life.values.count * 4, index: 7)
        encoder.setThreadgroupMemoryLength(16, index: 0)
        for (step, side) in [(field, count + 1), (spots, count), (faces, count + 1)] {
            encoder.setComputePipelineState(step)
            encoder.dispatchThreads(
                MTLSize(width: side, height: side, depth: side),
                threadsPerThreadgroup: MTLSize(width: 4, height: 4, depth: 4))
        }
        encoder.endEncoding()
    }

    /// What's around it, for its metal: `side` square, in light that counts evenly.
    func surround(_ look: OrbLook, about: any MTLTexture, into out: any MTLTexture, using buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeComputeCommandEncoder() else { return }
        var look = look
        encoder.setComputePipelineState(around)
        encoder.setBytes(&look, length: MemoryLayout<OrbLook>.stride, index: 0)
        encoder.setTexture(about, index: 0)
        draw(encoder, into: out, index: 1)
    }

    /// The crossed-out microphone, white where it is.
    func sign(into out: any MTLTexture, using buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(signs)
        draw(encoder, into: out, index: 0)
    }

    private func draw(_ encoder: any MTLComputeCommandEncoder, into out: any MTLTexture, index: Int) {
        encoder.setTexture(out, index: index)
        encoder.dispatchThreads(
            MTLSize(width: out.width, height: out.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
    }
}
