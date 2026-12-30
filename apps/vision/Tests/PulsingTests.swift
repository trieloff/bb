import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct PulsingTests {
    @Observable
    final class Above {
        var height = 40.0
    }

    private struct Rows: View {
        let above: Above

        var body: some View {
            ScrollView {
                VStack(spacing: 0) {
                    Color.white.frame(height: above.height)
                    Color.red.frame(height: 20).modifier(Pulsing(isOn: true))
                    Color.white.frame(height: 1000)
                }
            }
            .background(.white)
            .ignoresSafeArea()
        }
    }

    /// The rows of a thread learn how high they are bit by bit. What breathes below them
    /// once drifted all over its card.
    @Test(.enabled(if: !UIAccessibility.isReduceMotionEnabled))
    func goesAlongWithItsRowAtOnce() async throws {
        let staged = try StagedWindow(size: CGSize(width: 100, height: 400))
        let above = Above()
        staged.window.rootViewController = UIHostingController(rootView: Rows(above: above))
        staged.window.isHidden = false
        #expect(await soon { Self.top(in: staged.window).map { Self.isNear($0, 40) } == true })

        above.height = 240
        var tops: [Int] = []
        let end = ContinuousClock.now + .milliseconds(700)
        while ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(30))
            if let top = Self.top(in: staged.window) { tops.append(top) }
        }
        #expect(tops.last.map { Self.isNear($0, 240) } == true)
        #expect(tops.allSatisfy { Self.isNear($0, 40) || Self.isNear($0, 240) }, "It glides: \(tops)")
    }

    /// The edge may be drawn half a point off.
    private static func isNear(_ top: Int, _ place: Int) -> Bool { abs(top - place) <= 1 }

    /// Where the red begins, as it's on the screen right now.
    private static func top(in window: UIWindow) -> Int? {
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
        return (0..<height).first { y in
            let start = (y * width + width / 2) * 4
            return pixels[start] > 200 && pixels[start + 1] < 200
        }
    }
}
