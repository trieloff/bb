import Foundation
import Testing
import UIKit

@testable import BBVision

/// What the header shows of a thread's pictures besides its cover's.
@MainActor
struct PictureSearchTests {
    /// A page with a few lines of words, and a button that's one of two colours.
    private func page(_ button: UIColor, width: Double = 1200, height: Double = 760) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for line in 0..<9 {
                ("Lamps for the shop, row \(line)" as NSString).draw(
                    at: CGPoint(x: 60, y: 60 + Double(line) * 50), withAttributes: [.font: UIFont.systemFont(ofSize: 28)])
            }
            button.setFill()
            context.fill(CGRect(x: 60, y: height - 140, width: 260, height: 80))
        }
    }

    private func file(_ data: Data?) throws -> URL {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).picture")
        try #require(data).write(to: file)
        return file
    }

    /// As the plugin makes one.
    private func copy(of picture: UIImage) -> Data? {
        let size = CGSize(width: 900, height: (900 * picture.size.height / picture.size.width).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.75) { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }
    }

    @Test func knowsAPictureByItsSmallCopy() async throws {
        let blue = page(.systemBlue)
        let trace = try #require(await PictureTrace.read(file(blue.pngData())))
        let small = try #require(await PictureTrace.read(file(copy(of: blue))))
        #expect(trace.isLike(small))
        // Two of the same page, before and after, are two.
        let light = try #require(await PictureTrace.read(file(page(.systemYellow).pngData())))
        #expect(!light.isLike(small))
        let tall = try #require(await PictureTrace.read(file(page(.systemBlue, width: 760, height: 1200).pngData())))
        #expect(!tall.isLike(small))
    }

    @Test func addsWhatIsFoundLater() {
        let show = PictureShow()
        let slides = ["a", "b"].map { PictureShow.Slide(place: "", source: $0) }
        show.open(slides[1].id, among: slides) { _, _ in .gone }
        #expect(show.left == 0 && !show.canGo(1))
        let more = PictureShow.Slide(place: "", source: "/lamps/c.png")
        show.add(more)
        show.add(more)
        #expect(show.left == 1 && show.canGo(1) && show.count == "2 of 3")
        show.close()
        show.add(.init(place: "", source: "d"))
        #expect(show.slides.count == 3)
    }
}
