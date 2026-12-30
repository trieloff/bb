import CoreGraphics
import Foundation
import Testing
import UIKit
import simd

@testable import BBVision

struct ModelPartsTests {
    private func bytes<Value>(_ values: [Value]) -> Data { values.withUnsafeBytes { Data($0) } }

    // MARK: - STL

    private let corners: [Float] = [0, 0, 0, 2, 0, 0, 0, 2, 0]

    /// Binary ones often begin like the others.
    private func stl(_ count: UInt32 = 1) -> Data {
        var data = Data("solid lamp".utf8) + Data(count: 70)
        data += bytes([count]) + bytes([Float](repeating: 0, count: 3) + corners) + Data(count: 2)
        return data
    }

    @Test func readsAnSTL() throws {
        let words = "solid lamp\n facet normal 0 0 0\n  outer loop\n   vertex 0 0 0\n   vertex 2.0e0 0 0\n"
            + "   vertex 0 2 0\n  endloop\n endfacet\nendsolid lamp\n"
        for data in [stl(), Data(words.utf8)] {
            let model = try ModelParts(stl: data)
            let mesh = try #require(model.parts.first?.mesh)
            #expect(mesh.places == [SIMD3(0, 0, 0), SIMD3(2, 0, 0), SIMD3(0, 2, 0)])
            // The file leaves them at zero.
            #expect(mesh.normals == [SIMD3<Float>](repeating: SIMD3(0, 0, 1), count: 3))
            #expect(mesh.corners == [0, 1, 2] && !model.isUpright)
        }
    }

    @Test func refusesABrokenSTL() {
        for data in [stl(2), stl().dropLast(20), Data("solid a vertex 1 2".utf8), Data("solid a".utf8), Data()] {
            #expect(throws: ModelParts.Failure.unreadable) { try ModelParts(stl: Data(data)) }
        }
        let many = UInt32(ModelParts.mostTriangles + 1)
        #expect(throws: ModelParts.Failure.tooMuch) { try ModelParts(stl: stl(many) + Data(count: Int(many) * 50)) }
    }

    // MARK: - glb

    private func glb(_ content: String, _ own: Data = Data()) -> Data {
        func chunk(_ type: UInt32, _ data: Data, _ fill: UInt8) -> Data {
            let data = data + Data(repeating: fill, count: (4 - data.count % 4) % 4)
            return bytes([UInt32(data.count), type]) + data
        }
        let chunks = chunk(0x4E4F_534A, Data(content.utf8), 0x20) + (own.isEmpty ? Data() : chunk(0x004E_4942, own, 0))
        return bytes([UInt32(0x4654_6C67), 2, UInt32(12 + chunks.count)]) + chunks
    }

    /// A triangle that hangs from another node, with `more` in its mesh and `end` after it all.
    private func triangle(
        count: Int = 3, more: String = "", node: String = "", end: String = "", indices: [UInt16] = [0, 1, 2]
    ) -> Data {
        glb(
            """
            {"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],
             "nodes":[{"children":[1],"translation":[0,3,0]},{"mesh":0,"scale":[2,2,2]\(node)}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1\(more)}]}],
             "buffers":[{"byteLength":44}],
             "bufferViews":[{"buffer":0,"byteLength":36},{"buffer":0,"byteOffset":36,"byteLength":6}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":\(count),"type":"VEC3"},
              {"bufferView":1,"componentType":5123,"count":3,"type":"SCALAR"}]\(end)}
            """, bytes(corners) + bytes(indices))
    }

    @Test func readsAGLB() throws {
        let model = try ModelParts(
            glb: triangle(
                more: #","material":0"#,
                end: #","materials":[{"doubleSided":true,"pbrMetallicRoughness":{"baseColorFactor":[1,0,0,1],"metallicFactor":0}}]"#))
        let part = try #require(model.parts.first)
        #expect(model.isUpright && part.mesh.corners == [0, 1, 2])
        #expect(part.mesh.places[1] == SIMD3(2, 0, 0))
        #expect(part.mesh.normals == [SIMD3<Float>](repeating: SIMD3(0, 0, 1), count: 3))
        #expect(part.material.colour == SIMD4(1, 0, 0, 1) && part.material.metal == 0 && part.material.hasBack)
        // First its own size, then where the other one is.
        #expect(part.turn * SIMD4(2, 0, 0, 1) == SIMD4(4, 3, 0, 1))
    }

    /// Everything a file says may be wrong, and none of it may end the app.
    @Test func refusesABrokenGLB() {
        let broken = [
            triangle(count: 4), triangle(count: -1), triangle(count: 1 << 60), triangle(indices: [0, 1, 9]),
            triangle(more: #","material":7"#), triangle(node: #","children":[0]"#), triangle(node: #","skin":3"#),
            triangle(end: #","extensionsRequired":["KHR_draco_mesh_compression"]"#),
            triangle().dropLast(12), glb("{"), glb(#"{"scenes":[{"nodes":[5]}]}"#), glb("{}"), Data("glTF".utf8),
        ]
        for (index, data) in broken.enumerated() {
            #expect(throws: ModelParts.Failure.unreadable, "\(index)") { try ModelParts(glb: Data(data)) }
        }
    }

    /// Parts may share all they're made of. The first one here can't even be read, and nobody gets
    /// to it: what there is is added up before any of it is made.
    @Test func countsBeforeItReads() throws {
        let count = 30_000
        let own = bytes([Float](repeating: 0, count: count * 3)) + bytes([UInt32(0), 1, 99_999])
        func model(parts: Int, nodes: Int) -> Data {
            let part = #"{"attributes":{"POSITION":0}}"#
            let first = #"{"attributes":{"POSITION":0},"indices":1}"#
            let node = [String](repeating: #"{"mesh":0}"#, count: nodes).joined(separator: ",")
            return glb(
                """
                {"nodes":[\(node)],
                 "meshes":[{"primitives":[\(([first] + [String](repeating: part, count: parts)).joined(separator: ","))]}],
                 "buffers":[{"byteLength":\(own.count)}],"bufferViews":[{"buffer":0,"byteLength":\(own.count - 12)},
                  {"buffer":0,"byteOffset":\(own.count - 12),"byteLength":12}],
                 "accessors":[{"bufferView":0,"componentType":5126,"count":\(count),"type":"VEC3"},
                  {"bufferView":1,"componentType":5125,"count":3,"type":"SCALAR"}]}
                """, own)
        }
        #expect(throws: ModelParts.Failure.tooMuch) { try ModelParts(glb: model(parts: 400, nodes: 1)) }
        #expect(throws: ModelParts.Failure.tooMuch) { try ModelParts(glb: model(parts: 1, nodes: 400)) }
        // A few would do, but not where there's little memory.
        #expect(throws: ModelParts.Failure.unreadable) { try ModelParts(glb: model(parts: 1, nodes: 1)) }
        #expect(throws: ModelParts.Failure.tooMuch) { try ModelParts(glb: model(parts: 1, nodes: 1), room: 1_000_000) }
    }

    /// A figure stands as its bones have it, whatever its own node says.
    @Test func posesAFigure() throws {
        let own = bytes(corners) + bytes([UInt8](repeating: 0, count: 12))
            + bytes((0..<3).flatMap { _ in [1, 0, 0, 0] as [Float] })
        let data = glb(
            """
            {"scenes":[{"nodes":[0,1]}],"nodes":[{"mesh":0,"skin":0,"translation":[9,9,9]},{"translation":[0,0,5]}],
             "skins":[{"joints":[1]}],"meshes":[{"primitives":[{"attributes":{"POSITION":0,"JOINTS_0":1,"WEIGHTS_0":2}}]}],
             "buffers":[{"byteLength":96}],"bufferViews":[{"buffer":0,"byteLength":36},
              {"buffer":0,"byteOffset":36,"byteLength":12},{"buffer":0,"byteOffset":48,"byteLength":48}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},
              {"bufferView":1,"componentType":5121,"count":3,"type":"VEC4"},
              {"bufferView":2,"componentType":5126,"count":3,"type":"VEC4"}]}
            """, own)
        let part = try #require(try ModelParts(glb: data).parts.first)
        #expect(part.mesh.places == [SIMD3(0, 0, 5), SIMD3(2, 0, 5), SIMD3(0, 2, 5)])
        #expect(part.turn == matrix_identity_float4x4)
    }

    // MARK: - To look at

    /// It's in the middle and as large as any other, and what's up in it is up.
    @Test func setsUpAModel() throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).stl")
        defer { try? FileManager.default.removeItem(at: file) }
        var data = stl()
        // A tall one: its second corner is ten above.
        data.replaceSubrange((84 + 24)..<(84 + 36), with: bytes([0, 0, 10] as [Float]))
        try data.write(to: file)
        let model = try ModelScene(file: file)
        let holder = try #require(model.scene.rootNode.childNodes.first)
        let (low, high) = holder.boundingBox
        let size = SIMD3<Float>(high) - SIMD3<Float>(low)
        #expect(size.y > size.x && size.y > size.z)
        #expect(simd_length(size) * holder.simdScale.x / 2 - 1 < 0.01)
        #expect(simd_length(SIMD3<Float>(high) + SIMD3<Float>(low)) < 0.01)
    }

    @Test @MainActor func turnsOnlyFromTheMiddle() throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).glb")
        defer { try? FileManager.default.removeItem(at: file) }
        try triangle().write(to: file)
        let view = TurningView(try ModelScene(file: file))
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        #expect(view.turns(from: CGPoint(x: 200, y: 400)))
        #expect(!view.turns(from: CGPoint(x: 200, y: 100)) && !view.turns(from: CGPoint(x: 10, y: 400)))
    }
}
