import Foundation
import Testing
import UIKit

@testable import BBVision

/// SVG pictures, which the system doesn't read.
@MainActor
struct DrawnPictureTests {
    private func svg(_ size: String) -> Data {
        Data(
            """
            <?xml version="1.0"?>
            <svg xmlns="http://www.w3.org/2000/svg" \(size) viewBox="0 0 200 100">
              <rect width="100" height="100" fill="#f00"/>
            </svg>
            """.utf8)
    }

    @Test func drawsOne() async throws {
        let data = svg(#"width="200" height="100""#)
        #expect(DrawnPicture.isDrawing(data))
        let picture = try #require(await DrawnPicture.png(of: data).flatMap(UIImage.init(data:))?.cgImage)
        #expect(abs(Double(picture.width) / Double(picture.height) - 2) < 0.02)
        #expect(picture.width > 1500)
        var pixels = [UInt8](repeating: 0, count: 8)
        let context = try #require(
            CGContext(
                data: &pixels, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Else the red runs into the empty half.
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 2, height: 1))
        #expect(pixels[0] > 220 && pixels[3] > 220, "\(pixels)")
        #expect(pixels[7] < 30, "What's empty isn't: \(pixels)")
    }

    @Test func leavesOutBadgesAndWhatIsBroken() async {
        #expect(await DrawnPicture.png(of: svg(#"width="90" height="20""#)) == nil)
        #expect(await DrawnPicture.png(of: Data("<svg".utf8)) == nil)
        #expect(!DrawnPicture.isDrawing(Data("<html><svg></svg></html>".utf8)))
    }
}
