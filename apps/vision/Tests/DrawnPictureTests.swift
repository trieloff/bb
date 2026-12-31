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

    /// One that comes back into view, or with its thread, is there from the first frame, and doesn't fade.
    @Test func remembersPicturesForTheSizeTheyWereDrawnIn() {
        let memory = PictureMemory(most: 1 << 20)
        let file = URL(filePath: "/pictures/home.png")
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { $0.fill(.infinite) }
        #expect(memory[file, 660] == nil)
        memory[file, 660] = picture
        #expect(memory[file, 660] === picture && memory[file, 440] == nil)
        #expect(memory[URL(filePath: "/pictures/cart.png"), 660] == nil)
        #expect(PictureCard.fades(knowing: nil))
        #expect(!PictureCard.fades(knowing: .there(file, shape: 1)) && !PictureCard.fades(knowing: .waits(nil)))
    }

    @Test func takesOneOfARowAtATime() {
        var leaving = Leaving()
        var gone = 0
        let now = ContinuousClock.now
        leaving.leave(at: now) { gone += 1 }
        leaving.leave(at: now + .seconds(0.2)) { gone += 1 }
        #expect(gone == 1, "The second tap took what had only just got there")
        leaving.leave(at: now + .seconds(0.5)) { gone += 1 }
        #expect(gone == 2)
    }

    @Test func drawsOne() async throws {
        let data = svg(#"width="200" height="100""#)
        #expect(DrawnPicture.isDrawing(data))
        let picture = try #require(try await DrawnPicture.png(of: data).flatMap(UIImage.init(data:))?.cgImage)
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
        // Also at the top, where a window has its bar.
        let half = CGRect(x: picture.width / 2 + 4, y: 0, width: picture.width / 2 - 4, height: picture.height)
        #expect(await DrawnPicture.isClear(try #require(picture.cropping(to: half))))
    }

    @Test func leavesOutBadgesAndWhatIsBroken() async throws {
        #expect(try await DrawnPicture.png(of: svg(#"width="90" height="20""#)) == nil)
        #expect(try await DrawnPicture.png(of: Data("<svg".utf8)) == nil)
        #expect(!DrawnPicture.isDrawing(Data("<html><svg></svg></html>".utf8)))
    }

    /// It looks a few times, and ends.
    @Test func handsOutNoEmptyPicture() async {
        let empty = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100"></svg>"#.utf8)
        await #expect(throws: DrawnPicture.NothingShows.self) { try await DrawnPicture.png(of: empty) }
        #expect(await ThreadBoard.readable(empty) == nil)
    }

    @Test(arguments: [CGPoint(x: 0, y: 0), CGPoint(x: 299, y: 0), CGPoint(x: 299, y: 199), CGPoint(x: 150, y: 90)])
    func seesASinglePixel(at place: CGPoint) async throws {
        func picture(_ marks: Bool) throws -> CGImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200), format: format).image {
                UIColor.black.setFill()
                if marks { $0.fill(CGRect(origin: place, size: CGSize(width: 1, height: 1))) }
            }
            return try #require(image.cgImage)
        }
        #expect(await !DrawnPicture.isClear(try picture(true)))
        #expect(await DrawnPicture.isClear(try picture(false)))
    }
}
