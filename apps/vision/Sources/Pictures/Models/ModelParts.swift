import CoreGraphics
import Foundation
import ImageIO
import simd

/// What's in the file of a 3D model, as far as it shows.
struct ModelParts: Sendable {
    /// Triangles that share a surface.
    struct Mesh: Sendable {
        var places: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var spots: [SIMD2<Float>] = []
        var colours: [SIMD4<Float>] = []
        var corners: [UInt32] = []
    }

    struct Material: Sendable {
        /// Light as it is, not as a screen has it.
        var colour = SIMD4<Float>(1, 1, 1, 1)
        var glow = SIMD3<Float>()
        var metal: Float = 1
        var roughness: Float = 1
        var picture: Texture?
        /// How metallic it is in blue, and how rough in green.
        var metalAndRoughness: Texture?
        var bumps: Texture?
        var glowing: Texture?
        /// Whether one can see through it, or up to which alpha there's nothing.
        var isClear = false
        var cutoff: Float?
        var hasBack = false
        var isUnlit = false
    }

    struct Texture: Sendable {
        let image: CGImage
        let repeats: (across: Bool, down: Bool)
    }

    struct Part: Sendable {
        let mesh: Mesh
        let material: Material
        let turn: simd_float4x4
    }

    var parts: [Part] = []
    /// Whether z is up in it, as for a printer.
    var isUpright = true

    enum Failure: Error, Equatable {
        /// Nothing the app can read.
        case unreadable
        /// More than the device can hold or draw.
        case tooMuch
    }

    /// About a hundred million bytes of triangles.
    static let mostTriangles = 3_000_000
}

// MARK: - STL

extension ModelParts {
    /// A calm grey, as these have no colour.
    private static let grey = Material(
        colour: SIMD4(0.42, 0.44, 0.47, 1), metal: 0, roughness: 0.65, hasBack: true)

    /// Triangles, as numbers or in words.
    init(stl data: Data) throws {
        let places = try data.withUnsafeBytes { bytes in
            try Self.numbers(bytes) ?? Self.words(bytes)
        }
        guard !places.isEmpty else { throw Failure.unreadable }
        var mesh = Mesh(places: places)
        mesh.corners = (0..<UInt32(places.count)).map(\.self)
        // Those in the file are often zero.
        mesh.normals = Self.flat(places)
        parts = [Part(mesh: mesh, material: Self.grey, turn: matrix_identity_float4x4)]
        isUpright = false
    }

    /// Nil if it isn't as long as it says. Some of these begin with the word for the other kind.
    private static func numbers(_ bytes: UnsafeRawBufferPointer) throws -> [SIMD3<Float>]? {
        guard bytes.count >= 84 else { return nil }
        let count = Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 80, as: UInt32.self)))
        guard count > 0, bytes.count >= 84 + count * 50 else { return nil }
        guard count <= mostTriangles else { throw Failure.tooMuch }
        return [SIMD3<Float>](unsafeUninitializedCapacity: count * 3) { places, filled in
            for triangle in 0..<count {
                let start = 84 + triangle * 50 + 12
                for corner in 0..<3 {
                    func number(_ axis: Int) -> Float {
                        bytes.loadUnaligned(fromByteOffset: start + corner * 12 + axis * 4, as: Float.self)
                    }
                    places.initializeElement(at: triangle * 3 + corner, to: SIMD3(number(0), number(1), number(2)))
                }
            }
            filled = count * 3
        }
    }

    private static func words(_ bytes: UnsafeRawBufferPointer) throws -> [SIMD3<Float>] {
        guard bytes.starts(with: Array("solid".utf8)) else { throw Failure.unreadable }
        var places: [SIMD3<Float>] = []
        /// How many numbers of a corner are still to come.
        var due = 0
        var place = SIMD3<Float>()
        for word in bytes.lazy.split(whereSeparator: { $0 <= 0x20 }) {
            if due > 0 {
                guard let number = Float(String(decoding: word, as: UTF8.self)) else { throw Failure.unreadable }
                place[3 - due] = number
                due -= 1
                if due == 0 { places.append(place) }
            } else if word.count == 6, word.elementsEqual("vertex".utf8) {
                due = 3
                guard places.count < mostTriangles * 3 else { throw Failure.tooMuch }
            }
        }
        guard due == 0, places.count.isMultiple(of: 3) else { throw Failure.unreadable }
        return places
    }

    /// One for each corner of triangles that share none.
    static func flat(_ places: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: places.count)
        for start in stride(from: 0, to: places.count - 2, by: 3) {
            let across = simd_cross(places[start + 1] - places[start], places[start + 2] - places[start])
            let length = simd_length(across)
            guard length > 0, length.isFinite else { continue }
            for corner in 0..<3 { normals[start + corner] = across / length }
        }
        return normals
    }
}
