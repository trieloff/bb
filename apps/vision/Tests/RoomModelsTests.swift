#if os(visionOS)
    import Foundation
    import RealityKit
    import Testing
    import simd

    @testable import BBVision

    @Suite("The model that stands out of its tile")
    @MainActor
    struct RoomModelsTests {
        /// A post of 2 by 4 that's 10 high, with z up as for a printer, far from 0.
        private static let post = [
            SIMD3<Float>(100, 50, 0), SIMD3(102, 50, 0), SIMD3(102, 54, 10),
            SIMD3(100, 50, 0), SIMD3(102, 54, 10), SIMD3(100, 54, 10),
        ]

        private func file(_ places: [SIMD3<Float>]) throws -> URL {
            var data = Data(count: 80)
            func add(_ value: some Any) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
            add(UInt32(places.count / 3))
            for first in stride(from: 0, to: places.count, by: 3) {
                for place in [.zero] + places[first..<first + 3] { [place.x, place.y, place.z].forEach { add($0) } }
                add(UInt16(0))
            }
            let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).stl")
            try data.write(to: file)
            return file
        }

        @Test("It stands upright in the middle, with its reach") func stands() async throws {
            let file = try file(Self.post)
            defer { try? FileManager.default.removeItem(at: file) }
            let model = try #require(await RoomModels.model(of: file))
            let bounds = model.entity.visualBounds(relativeTo: nil)
            #expect(simd_length(bounds.center) < 0.001, "Its middle is at \(bounds.center)")
            #expect(simd_distance(bounds.extents, SIMD3(2, 10, 4)) < 0.001, "It measures \(bounds.extents)")
            #expect(simd_distance(model.reach, SIMD2(sqrt(5), 5)) < 0.001, "It reaches \(model.reach)")
        }

        @Test("Two tiles can show the same one") func isAnotherEachTime() async throws {
            let file = try file(Self.post)
            defer { try? FileManager.default.removeItem(at: file) }
            let (one, other) = (await RoomModels.model(of: file), await RoomModels.model(of: file))
            #expect(one != nil && other != nil && one?.entity !== other?.entity)
        }

        @Test("One can see through what's clear, whether there's light on it or not", arguments: [false, true])
        func isClear(isUnlit: Bool) async throws {
            func look(_ change: (inout ModelParts.Material) -> Void) async -> (opacity: Float?, cutoff: Float?) {
                var look = ModelParts.Material(colour: SIMD4(1, 1, 1, 0.4), isUnlit: isUnlit)
                change(&look)
                let part = ModelParts.Part(mesh: .init(), material: look, turn: matrix_identity_float4x4)
                let made = await RoomModels.material(part)
                let (blending, cutoff) =
                    (made as? UnlitMaterial).map { ($0.blending, $0.opacityThreshold) }
                    ?? (made as? PhysicallyBasedMaterial).map { ($0.blending, $0.opacityThreshold) } ?? (.opaque, nil)
                guard case .transparent(let opacity) = blending else { return (nil, cutoff) }
                return (opacity.scale, cutoff)
            }
            #expect(await look { _ in } == (nil, nil))
            #expect(await look { $0.isClear = true } == (0.4, nil))
            #expect(await look { $0.cutoff = 0.3 } == (0.4, 0.3))
        }

        @Test("What can't be read stays a still") func leavesTheStill() async throws {
            let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).glb")
            try Data("glTF, but nothing more".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            #expect(await RoomModels.model(of: file) == nil)
        }
    }
#endif
