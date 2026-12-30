import CoreGraphics
import Foundation
import ImageIO
import simd

/// Reads a glb, the one file of a glTF 2.0 model (registry.khronos.org/glTF), standing still as
/// it was made: its shapes, colours and pictures, and what a skeleton makes of them. Animations,
/// lines and points are left out, and a model that's packed in a way the app doesn't know isn't
/// read at all. Every place in the file is checked before it's used.
extension ModelParts {
    /// - Parameter room: how many bytes of memory there are for it. A small file can ask for a
    ///   lot, as its parts may share what they're made of.
    init(glb data: Data, room: Int = .max) throws {
        self = try data.withUnsafeBytes { try GLB($0).parts(within: room) }
    }
}

private struct GLB {
    private typealias Failure = ModelParts.Failure

    // MARK: - What the file says

    private struct Content: Decodable {
        var extensionsRequired: [String]?
        var scene: Int?
        var scenes: [Scene]?
        var nodes: [Node]?
        var meshes: [Mesh]?
        var skins: [Skin]?
        var accessors: [Accessor]?
        var bufferViews: [View]?
        var buffers: [Buffer]?
        var materials: [Material]?
        var textures: [Texture]?
        var images: [Image]?
        var samplers: [Sampler]?
    }

    private struct Scene: Decodable { var nodes: [Int]? }

    private struct Node: Decodable {
        var children: [Int]?
        var mesh, skin: Int?
        var matrix, translation, rotation, scale: [Float]?
    }

    private struct Mesh: Decodable {
        struct Primitive: Decodable {
            var attributes: [String: Int]
            var indices, material, mode: Int?
        }
        var primitives: [Primitive]
    }

    private struct Skin: Decodable {
        var inverseBindMatrices: Int?
        var joints: [Int]
    }

    private struct Accessor: Decodable {
        struct Sparse: Decodable {}
        var bufferView, byteOffset: Int?
        var componentType, count: Int
        var type: String
        var normalized: Bool?
        var sparse: Sparse?
    }

    private struct View: Decodable {
        var buffer, byteLength: Int
        var byteOffset, byteStride: Int?
    }

    private struct Buffer: Decodable { var uri: String? }

    private struct Material: Decodable {
        struct Slot: Decodable { var index: Int }
        struct Metal: Decodable {
            var baseColorFactor: [Float]?
            var metallicFactor, roughnessFactor: Float?
            var baseColorTexture, metallicRoughnessTexture: Slot?
        }
        struct Extensions: Decodable {
            struct Unlit: Decodable {}
            var KHR_materials_unlit: Unlit?
        }
        var pbrMetallicRoughness: Metal?
        var normalTexture, emissiveTexture: Slot?
        var emissiveFactor: [Float]?
        var alphaMode: String?
        var alphaCutoff: Float?
        var doubleSided: Bool?
        var extensions: Extensions?
    }

    private struct Texture: Decodable {
        struct Extensions: Decodable {
            struct WebP: Decodable { var source: Int }
            var EXT_texture_webp: WebP?
        }
        var source, sampler: Int?
        var extensions: Extensions?
    }

    private struct Image: Decodable { var bufferView: Int? }
    private struct Sampler: Decodable { var wrapS, wrapT: Int? }

    // MARK: - The file

    /// What a model may insist on.
    private static let known: Set = [
        "KHR_mesh_quantization", "KHR_materials_unlit", "EXT_texture_webp", "KHR_materials_emissive_strength",
        "KHR_materials_specular", "KHR_materials_ior", "KHR_materials_sheen", "KHR_materials_clearcoat",
        "KHR_materials_anisotropy", "KHR_materials_transmission", "KHR_materials_volume",
    ]
    private static let mostNodes = 50_000
    private static let mostParts = 20_000

    private let content: Content
    private let bytes: UnsafeRawBufferPointer

    init(_ file: UnsafeRawBufferPointer) throws {
        func number(at place: Int) -> Int {
            Int(UInt32(littleEndian: file.loadUnaligned(fromByteOffset: place, as: UInt32.self)))
        }
        guard file.count >= 20, number(at: 0) == 0x4654_6C67, number(at: 4) == 2, number(at: 16) == 0x4E4F_534A
        else { throw Failure.unreadable }
        let words = 20 + number(at: 12)
        guard words <= file.count,
            let content = try? JSONDecoder().decode(Content.self, from: Data(file[20..<words])),
            Self.known.isSuperset(of: content.extensionsRequired ?? [])
        else { throw Failure.unreadable }
        self.content = content
        if file.count >= words + 8, number(at: words + 4) == 0x004E_4942, words + 8 + number(at: words) <= file.count {
            bytes = UnsafeRawBufferPointer(rebasing: file[(words + 8)..<(words + 8 + number(at: words))])
        } else {
            bytes = UnsafeRawBufferPointer(rebasing: file[0..<0])
        }
    }

    // MARK: - All of it

    func parts(within room: Int) throws -> ModelParts {
        let nodes = content.nodes ?? []
        let turns = try turns(nodes)
        try check(turns.keys.compactMap { nodes[$0].mesh }, room)
        var known: [Int: [(ModelParts.Mesh, Int?)]] = [:]
        var materials: [Int: ModelParts.Material] = [:]
        var pictures: [Int: CGImage] = [:]
        var parts: [ModelParts.Part] = []
        for (index, turn) in turns.sorted(by: { $0.key < $1.key }) {
            guard let place = nodes[index].mesh else { continue }
            let skin = try nodes[index].skin.map { try joints(of: $0, turns) }
            var meshes = known[place]
            if meshes == nil || skin != nil {
                guard let mesh = content.meshes?[safe: place] else { throw Failure.unreadable }
                meshes = try mesh.primitives.filter { try size(of: $0).corners > 0 }
                    .map { (try self.mesh($0, skin: skin), $0.material) }
                if skin == nil { known[place] = meshes }
            }
            for (mesh, name) in meshes ?? [] {
                let key = name ?? -1
                let material = try materials[key] ?? material(name, &pictures)
                materials[key] = material
                // Bones have it where it belongs.
                parts.append(.init(mesh: mesh, material: material, turn: skin == nil ? turn : matrix_identity_float4x4))
            }
        }
        guard !parts.isEmpty else { throw Failure.unreadable }
        return ModelParts(parts: parts)
    }

    /// What becomes of a part, or of all those of a mesh.
    private struct Size {
        var parts = 0, corners = 0, places = 0

        /// A place has its normal, spot and colour with it.
        var bytes: Int { places * 56 + corners * 4 }

        static func += (all: inout Self, one: Self) {
            all.parts += one.parts
            all.corners += one.corners
            all.places += one.places
        }
    }

    /// Adds up what the file says it has, once for each place a mesh stands in, before any of it
    /// is made.
    private func check(_ meshes: [Int], _ room: Int) throws {
        var known: [Int: Size] = [:]
        var all = Size()
        for place in meshes {
            var size = known[place]
            if size == nil {
                guard let mesh = content.meshes?[safe: place] else { throw Failure.unreadable }
                size = try mesh.primitives.reduce(into: Size()) { $0 += try self.size(of: $1) }
                known[place] = size
            }
            all += size ?? Size()
            // What draws it has all of it once more, and something has to be left.
            guard all.parts <= Self.mostParts, all.corners / 3 <= ModelParts.mostTriangles,
                all.places <= ModelParts.mostTriangles * 3, all.bytes <= room / 3
            else { throw Failure.tooMuch }
        }
    }

    /// Without any corners if there's nothing to see of it.
    private func size(of primitive: Mesh.Primitive) throws -> Size {
        guard primitive.mode ?? 4 == 4, let place = primitive.attributes["POSITION"] else { return Size(parts: 1) }
        let places = try run(place).count
        let corners = try primitive.indices.map { try run($0).count } ?? places
        guard corners >= 3 else { return Size(parts: 1) }
        // Without normals, each triangle gets places of its own.
        let isFlat = try accessor("NORMAL", of: primitive, count: places) == nil
        return Size(parts: 1, corners: corners - corners % 3, places: places + (isFlat ? corners : 0))
    }

    /// Nil if it doesn't have as many as there are places.
    private func accessor(_ name: String, of primitive: Mesh.Primitive, count: Int) throws -> Int? {
        try primitive.attributes[name].flatMap { try run($0).count == count ? $0 : nil }
    }

    /// Where each node of the scene stands. One that's in it twice, or in itself, is no tree.
    private func turns(_ nodes: [Node]) throws -> [Int: simd_float4x4] {
        let roots: [Int]
        if let scene = content.scenes?[safe: content.scene ?? 0] {
            roots = scene.nodes ?? []
        } else {
            let inner = Set(nodes.flatMap { $0.children ?? [] })
            roots = nodes.indices.filter { !inner.contains($0) }
        }
        var turns: [Int: simd_float4x4] = [:]
        var due = roots.map { ($0, matrix_identity_float4x4) }
        while let (index, around) = due.popLast() {
            guard let node = nodes[safe: index], turns[index] == nil else { throw Failure.unreadable }
            guard turns.count < Self.mostNodes else { throw Failure.tooMuch }
            let turn = around * Self.turn(of: node)
            turns[index] = turn
            due += (node.children ?? []).map { ($0, turn) }
        }
        return turns
    }

    private static func turn(of node: Node) -> simd_float4x4 {
        if let all = node.matrix, all.count == 16 {
            return simd_float4x4(
                SIMD4(all[0], all[1], all[2], all[3]), SIMD4(all[4], all[5], all[6], all[7]),
                SIMD4(all[8], all[9], all[10], all[11]), SIMD4(all[12], all[13], all[14], all[15]))
        }
        func three(_ values: [Float]?, _ usual: Float) -> SIMD3<Float> {
            values.flatMap { $0.count == 3 ? SIMD3($0[0], $0[1], $0[2]) : nil } ?? SIMD3(repeating: usual)
        }
        let (move, scale) = (three(node.translation, 0), three(node.scale, 1))
        var turn = matrix_identity_float4x4
        if let part = node.rotation, part.count == 4 {
            let rotation = simd_quatf(ix: part[0], iy: part[1], iz: part[2], r: part[3])
            if rotation.length > 0 { turn = simd_float4x4(rotation.normalized) }
        }
        turn.columns.0 *= scale.x
        turn.columns.1 *= scale.y
        turn.columns.2 *= scale.z
        turn.columns.3 = SIMD4(move, 1)
        return turn
    }

    private func joints(of index: Int, _ turns: [Int: simd_float4x4]) throws -> [simd_float4x4] {
        guard let skin = content.skins?[safe: index] else { throw Failure.unreadable }
        var joints = skin.joints.map { turns[$0] ?? matrix_identity_float4x4 }
        if let place = skin.inverseBindMatrices {
            let run = try run(place)
            guard run.parts == 16, run.count >= joints.count else { throw Failure.unreadable }
            let values = (0..<joints.count * 16).map {
                number(run, run.start + $0 / 16 * run.stride + $0 % 16 * run.size)
            }
            for joint in joints.indices {
                func column(_ column: Int) -> SIMD4<Float> {
                    let start = joint * 16 + column * 4
                    return SIMD4(values[start], values[start + 1], values[start + 2], values[start + 3])
                }
                joints[joint] *= simd_float4x4(column(0), column(1), column(2), column(3))
            }
        }
        return joints
    }

    // MARK: - Triangles

    private func mesh(
        _ primitive: Mesh.Primitive, skin: [simd_float4x4]?
    ) throws -> ModelParts.Mesh {
        guard let place = primitive.attributes["POSITION"] else { return .init() }
        var mesh = ModelParts.Mesh()
        mesh.places = try vectors(place).map { SIMD3($0.x, $0.y, $0.z) }
        let count = mesh.places.count
        func others(_ name: String) throws -> [SIMD4<Float>]? {
            try accessor(name, of: primitive, count: count).map(vectors)
        }
        mesh.normals = try others("NORMAL")?.map { SIMD3($0.x, $0.y, $0.z) } ?? []
        mesh.spots = try others("TEXCOORD_0")?.map { SIMD2($0.x, $0.y) } ?? []
        // Without a fourth part it's as solid as can be.
        mesh.colours = try others("COLOR_0") ?? []
        if let place = primitive.indices {
            mesh.corners.reserveCapacity(try run(place).count)
            try eachIndex(place) { mesh.corners.append($0) }
        } else {
            mesh.corners = (0..<UInt32(count)).map(\.self)
        }
        mesh.corners.removeLast(mesh.corners.count % 3)
        guard mesh.corners.allSatisfy({ $0 < count }) else { throw Failure.unreadable }
        if let skin, let bones = try others("JOINTS_0"), let weights = try others("WEIGHTS_0") {
            Self.pose(&mesh, bones, weights, skin)
        }
        if mesh.normals.isEmpty { Self.flatten(&mesh) }
        return mesh
    }

    /// Moves each corner to where its bones have it.
    private static func pose(
        _ mesh: inout ModelParts.Mesh, _ bones: [SIMD4<Float>], _ weights: [SIMD4<Float>], _ skin: [simd_float4x4]
    ) {
        for index in mesh.places.indices {
            var turn = simd_float4x4()
            for part in 0..<4 where weights[index][part] > 0 {
                if let bone = Int(exactly: bones[index][part]).flatMap({ skin[safe: $0] }) { turn += weights[index][part] * bone }
            }
            let place = turn * SIMD4(mesh.places[index], 1)
            guard place.w > 0 else { continue }
            mesh.places[index] = SIMD3(place.x, place.y, place.z) / place.w
            guard !mesh.normals.isEmpty else { continue }
            let normal = turn * SIMD4(mesh.normals[index], 0)
            let length = simd_length(normal)
            if length > 0 { mesh.normals[index] = SIMD3(normal.x, normal.y, normal.z) / length }
        }
    }

    /// Gives each triangle corners of its own, as it's flat if nothing else is said.
    private static func flatten(_ mesh: inout ModelParts.Mesh) {
        func spread<Value>(_ values: [Value]) -> [Value] {
            values.isEmpty ? [] : mesh.corners.map { values[Int($0)] }
        }
        (mesh.places, mesh.spots, mesh.colours) = (spread(mesh.places), spread(mesh.spots), spread(mesh.colours))
        mesh.normals = ModelParts.flat(mesh.places)
        mesh.corners = (0..<UInt32(mesh.places.count)).map(\.self)
    }

    // MARK: - Numbers

    /// Where the numbers of an accessor are, all of them within the file.
    private struct Run {
        let count, parts, start, stride, size, kind: Int
        let isShare: Bool
    }

    private func run(_ index: Int) throws -> Run {
        let far = 1 << 40
        guard let accessor = content.accessors?[safe: index], accessor.sparse == nil,
            let view = accessor.bufferView.flatMap({ content.bufferViews?[safe: $0] }), view.buffer == 0,
            content.buffers?.first?.uri == nil,
            let parts = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16][accessor.type],
            let size = [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][accessor.componentType]
        else { throw Failure.unreadable }
        let (from, within) = (view.byteOffset ?? 0, accessor.byteOffset ?? 0)
        let step = view.byteStride ?? size * parts
        guard (0..<far).contains(from), (0..<far).contains(within), (0..<far).contains(view.byteLength),
            (1...1024).contains(step), (0..<(1 << 31)).contains(accessor.count),
            from + view.byteLength <= bytes.count,
            accessor.count == 0 || within + (accessor.count - 1) * step + size * parts <= view.byteLength
        else { throw Failure.unreadable }
        return Run(
            count: accessor.count, parts: parts, start: from + within, stride: step, size: size,
            kind: accessor.componentType, isShare: accessor.normalized == true)
    }

    private func number(_ run: Run, _ place: Int) -> Float {
        switch run.kind {
        case 5120:
            let value = Float(bytes.loadUnaligned(fromByteOffset: place, as: Int8.self))
            return run.isShare ? max(value / 127, -1) : value
        case 5121:
            let value = Float(bytes.loadUnaligned(fromByteOffset: place, as: UInt8.self))
            return run.isShare ? value / 255 : value
        case 5122:
            let value = Float(bytes.loadUnaligned(fromByteOffset: place, as: Int16.self))
            return run.isShare ? max(value / 32767, -1) : value
        case 5123:
            let value = Float(bytes.loadUnaligned(fromByteOffset: place, as: UInt16.self))
            return run.isShare ? value / 65535 : value
        case 5125: return Float(bytes.loadUnaligned(fromByteOffset: place, as: UInt32.self))
        default: return bytes.loadUnaligned(fromByteOffset: place, as: Float.self)
        }
    }

    private func vectors(_ index: Int) throws -> [SIMD4<Float>] {
        let run = try run(index)
        guard run.parts <= 4 else { throw Failure.unreadable }
        return (0..<run.count).map { item in
            var value = SIMD4<Float>(0, 0, 0, 1)
            for part in 0..<run.parts { value[part] = number(run, run.start + item * run.stride + part * run.size) }
            return value
        }
    }

    private func eachIndex(_ index: Int, _ use: (UInt32) -> Void) throws {
        let run = try run(index)
        guard run.parts == 1 else { throw Failure.unreadable }
        for item in 0..<run.count {
            let place = run.start + item * run.stride
            switch run.kind {
            case 5121: use(UInt32(bytes[place]))
            case 5123: use(UInt32(bytes.loadUnaligned(fromByteOffset: place, as: UInt16.self)))
            case 5125: use(bytes.loadUnaligned(fromByteOffset: place, as: UInt32.self))
            default: throw Failure.unreadable
            }
        }
    }

    // MARK: - Surfaces

    private func material(_ index: Int?, _ pictures: inout [Int: CGImage]) throws -> ModelParts.Material {
        guard let index else { return .init(metal: 0, hasBack: false) }
        guard let raw = content.materials?[safe: index] else { throw Failure.unreadable }
        let metal = raw.pbrMetallicRoughness
        var material = ModelParts.Material()
        if let colour = metal?.baseColorFactor, colour.count == 4 {
            material.colour = SIMD4(colour[0], colour[1], colour[2], colour[3])
        }
        if let glow = raw.emissiveFactor, glow.count == 3 { material.glow = SIMD3(glow[0], glow[1], glow[2]) }
        (material.metal, material.roughness) = (metal?.metallicFactor ?? 1, metal?.roughnessFactor ?? 1)
        material.isClear = raw.alphaMode == "BLEND"
        if raw.alphaMode == "MASK" { material.cutoff = raw.alphaCutoff ?? 0.5 }
        material.hasBack = raw.doubleSided == true
        material.isUnlit = raw.extensions?.KHR_materials_unlit != nil
        material.picture = texture(metal?.baseColorTexture, &pictures)
        material.metalAndRoughness = texture(metal?.metallicRoughnessTexture, &pictures)
        material.bumps = texture(raw.normalTexture, &pictures)
        material.glowing = texture(raw.emissiveTexture, &pictures)
        return material
    }

    /// Nil for one that can't be read. The model shows without it, then.
    private func texture(_ slot: Material.Slot?, _ pictures: inout [Int: CGImage]) -> ModelParts.Texture? {
        guard let texture = slot.flatMap({ content.textures?[safe: $0.index] }),
            let source = texture.extensions?.EXT_texture_webp?.source ?? texture.source,
            let image = pictures[source] ?? picture(source)
        else { return nil }
        pictures[source] = image
        let sampler = texture.sampler.flatMap { content.samplers?[safe: $0] }
        // A mirrored one is taken for one that repeats.
        return .init(image: image, repeats: (sampler?.wrapS != 33071, sampler?.wrapT != 33071))
    }

    /// How long the sides of a picture may be: the more there are, the shorter, so that all of them
    /// take a quarter of a gigabyte at most.
    private var side: Int {
        let count = content.images?.count ?? 0
        return [2048, 1024, 512, 256, 128, 64].first { count * $0 * $0 <= 16 * 2048 * 2048 } ?? 0
    }

    private func picture(_ index: Int) -> CGImage? {
        guard side > 0, let view = content.images?[safe: index]?.bufferView.flatMap({ content.bufferViews?[safe: $0] }),
            view.buffer == 0, view.byteOffset ?? 0 >= 0, view.byteLength > 0,
            view.byteLength <= bytes.count, view.byteOffset ?? 0 <= bytes.count - view.byteLength
        else { return nil }
        let start = view.byteOffset ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateWithData(Data(bytes[start..<(start + view.byteLength)]) as CFData, nil)
            .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
    }
}

extension Collection {
    fileprivate subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
