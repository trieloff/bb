import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct PulsingTests {
    @Observable
    final class Row {
        /// What's above it, further down than the system blurs the edge.
        var above = 140.0
        var side = 20.0
    }

    private struct Rows: View {
        let row: Row

        var body: some View {
            ScrollView {
                VStack(spacing: 0) {
                    Color.white.frame(height: row.above)
                    Color.red.frame(width: row.side, height: row.side).modifier(Pulsing(isOn: true))
                    Color.white.frame(height: 1000)
                }
                .frame(maxWidth: .infinity)
            }
            .background(.white)
            .ignoresSafeArea()
        }
    }

    /// The rows of a thread learn how high they are bit by bit. What breathes below them
    /// once drifted all over its card, and later still slid and grew if its own size changed, as
    /// that of a ring does with the words around it.
    @Test(.enabled(if: !UIAccessibility.isReduceMotionEnabled))
    func goesAlongWithItsRowAtOnce() async throws {
        let staged = try StagedWindow(size: CGSize(width: 100, height: 400))
        let row = Row()
        staged.window.rootViewController = UIHostingController(rootView: Rows(row: row))
        staged.window.isHidden = false
        #expect(await soon { Self.look(at: staged.window).map { Self.isNear($0.red, 140..<160) } == true })

        (row.above, row.side) = (240, 60)
        var places: [Range<Int>] = []
        var shades: Set<UInt8> = []
        // A busy Mac takes half a second for one look.
        let start = ContinuousClock.now
        while ContinuousClock.now < start + .milliseconds(1500) || shades.count < 4 && ContinuousClock.now < start + .seconds(30) {
            try await Task.sleep(for: .milliseconds(30))
            guard let look = Self.look(at: staged.window) else { continue }
            places.append(look.red)
            shades.insert(look.shade)
        }
        #expect(places.last.map { Self.isNear($0, 240..<300) } == true)
        #expect(places.allSatisfy { Self.isNear($0, 140..<160) || Self.isNear($0, 240..<300) }, "It glides: \(places)")
        #expect(shades.count > 3, "It doesn't breathe: \(shades)")
    }

    /// An edge may be drawn half a point off.
    private static func isNear(_ red: Range<Int>, _ place: Range<Int>) -> Bool {
        abs(red.lowerBound - place.lowerBound) <= 1 && abs(red.upperBound - place.upperBound) <= 1
    }

    /// Where the red is, as it's on the screen right now, and how much white shows through it.
    private static func look(at window: UIWindow) -> (red: Range<Int>, shade: UInt8)? {
        let (width, height) = (Int(window.bounds.width), Int(window.bounds.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let image = image.cgImage,
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        let green = (0..<height).map { pixels[($0 * width + width / 2) * 4 + 1] }
        guard let first = green.firstIndex(where: { $0 < 200 }), let last = green.lastIndex(where: { $0 < 200 })
        else { return nil }
        return (first..<last + 1, green[(first + last) / 2])
    }
}
