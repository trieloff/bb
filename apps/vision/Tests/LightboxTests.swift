#if os(visionOS)
    import CoreGraphics
    import Testing

    @testable import BBVision

    @Suite("The box behind a picture")
    struct LightboxTests {
        @Test("Each side has the light of the picture's edge there") func isLitByItsEdges() throws {
            let walls = try #require(BoxWalls(try picture { $0 < 8 ? SIMD4(240, 40, 40, 1) : SIMD4(40, 40, 240, 1) }))
            let (left, right) = (try colour(walls.images[.left]), try colour(walls.images[.right]))
            #expect(left.x > 3 * left.z, "The left side isn't red: \(left)")
            #expect(right.z > 3 * right.x, "The right side isn't blue: \(right)")
            #expect(walls.images.count == BoxWalls.Side.allCases.count)
        }

        @Test("One that's clear in places has none") func leavesClearOnesFlat() throws {
            #expect(BoxWalls(try picture { SIMD4(200, 200, 200, $0 < 4 ? 0 : 1) }) == nil)
        }

        @Test("The window's round corners shut it, and its straight edges don't") func shutsInCorners() {
            func share(_ x: Double, _ bottom: Double) -> Double {
                WindowCorner.share(
                    of: CGRect(x: x, y: bottom - 120, width: 180, height: 120), in: CGSize(width: 1000, height: 600))
            }
            #expect(share(16, 540) == 1)
            #expect(share(16, 590) == 0, "The corner ends 11 points higher there")
            #expect((0.1..<0.9).contains(share(16, 570)), "It opens bit by bit")
            #expect(share(400, 660) == 1 && share(-20, 300) == 1)
            #expect(share(16, 700) == 0 && share(810, 660) == 0)
        }

        private func picture(_ colour: @escaping @Sendable (Int) -> SIMD4<Float>) throws -> CGImage {
            try #require(Pixels(width: 16, height: 16, hasAlpha: true) { x, _ in colour(x) }.image)
        }

        private func colour(_ image: CGImage?) throws -> SIMD3<Float> {
            var bytes = [UInt8](repeating: 0, count: 4)
            let image = try #require(image)
            try bytes.withUnsafeMutableBytes { bytes in
                let context = try #require(
                    CGContext(
                        data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return SIMD3(Float(bytes[0]), Float(bytes[1]), Float(bytes[2]))
        }
    }
#endif
