import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct RowPlaceTests {
    @Observable
    final class Beside { var id: String? }

    private struct Rows: View {
        let beside: Beside

        var body: some View {
            List { Color.clear.frame(height: 80).modifier(RowPlace(id: "open")) }
                .environment(\.threadBeside, beside.id)
        }
    }

    /// With `listRowBackground` it keeps the colours it had when the thread opened.
    @Test("The open thread's row turns dark and light again") func followsTheSystem() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        let beside = Beside()
        window.rootViewController = UIHostingController(rootView: Rows(beside: beside))
        window.isHidden = false
        defer { window.isHidden = true }
        func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
        /// How light the middle of the row is, from 0 to 1.
        func light() -> Double? {
            guard let cell = views(window).first(where: { $0 is UICollectionViewCell }) else { return nil }
            let middle = cell.convert(CGPoint(x: cell.bounds.midX, y: cell.bounds.midY), to: window)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
                let place = CGPoint(x: -middle.x, y: -middle.y)
                window.drawHierarchy(in: CGRect(origin: place, size: window.bounds.size), afterScreenUpdates: true)
            }
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            guard let context, let image = image.cgImage else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Double(pixel[1]) / 255
        }
        func isSoon(_ range: ClosedRange<Double>) async -> Bool {
            await soon(within: .seconds(20)) { light().map(range.contains) ?? false }
        }
        #expect(await isSoon(0.97...1), "\(String(describing: light()))")
        beside.id = "open"
        #expect(await isSoon(0.8...0.96), "\(String(describing: light()))")
        window.overrideUserInterfaceStyle = .dark
        #expect(await isSoon(0...0.4), "\(String(describing: light()))")
        window.overrideUserInterfaceStyle = .light
        #expect(await isSoon(0.8...0.96), "\(String(describing: light()))")
    }
}
