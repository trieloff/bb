import Foundation
import Testing
import UIKit

@testable import BBVision

@MainActor
struct PictureShowTests {
    private func answer(_ id: String, _ text: String, attached: [String] = []) -> TimelineRow {
        .answer(
            Answer(
                id: id, startedAt: 0, messageSeq: 1, seqEnd: 1, text: MessageText(text),
                attachments: TimelineAttachments(images: attached, files: []), isLive: false))
    }

    private func file(_ size: CGSize) throws -> URL {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try data.write(to: file)
        return file
    }

    /// A thread shows a picture again and again. The one that's opened stays among its own.
    @Test func goesThroughAThreadOnce() {
        let rows = [
            answer("a", "![Before](/one.png)\n![After](/two.png)"),
            answer("b", "See [the cart](/three.png), [the code](/cart.ts:12) and [bb](https://example.com/x.png)."),
            answer("c", "![Again](/one.png)", attached: ["/four.jpg", "/two.png"]),
        ]
        #expect(rows[1].slides.map(\.title) == ["the cart"])
        let fromTheEnd = PictureShow.Slide.all(rows, own: rows[2].slides)
        #expect(fromTheEnd.map(\.id.source) == ["/three.png", "/one.png", "/four.jpg", "/two.png"])
        #expect(fromTheEnd.map(\.id.place) == ["b", "c", "c", "c"])
        let fromTheStart = PictureShow.Slide.all(rows, own: rows[0].slides)
        #expect(fromTheStart.map(\.id.source) == ["/one.png", "/two.png", "/three.png", "/four.jpg"])
    }

    /// One in a list, a quote or a table counts as well.
    @Test func findsLinkedPictures() {
        let text = MessageText(
            "- [Light](/a/light.png)\n  - [Dark](file:///a/dark%20one.png)\n\n> [Old](old.png)\n\n| x |\n| --- |\n| [T](/t.webp) |")
        #expect(text.pictures.map(\.source) == ["/a/light.png", "/a/dark one.png", "/t.webp"])
    }

    @Test func leavesOutWhatIsGone() async throws {
        let there = try file(CGSize(width: 40, height: 20))
        let show = PictureShow()
        let slides = ["a", "gone", "lost", "b"].map { PictureShow.Slide(place: "", source: $0) }
        show.open(slides[0].id, among: slides) { source, _ in
            source.count == 1 ? .there(there, shape: 2) : .gone
        }
        #expect(show.count == "1 of 4")
        await show.prepare()
        #expect(show.slides.map(\.id.source) == ["a", "b"])
        #expect(Set(show.looks.keys) == Set(show.slides.map(\.id)))
        #expect(!show.canGo(-1))
        show.go(1)
        #expect(show.count == "2 of 2")
        #expect(!show.canGo(1))
    }

    /// Only the one looked at closely is held in full.
    @Test func holdsLittleOfItsNeighbours() async throws {
        let large = try file(CGSize(width: 3000, height: 1500))
        let show = PictureShow()
        let slides = ["a", "b", "c", "d"].map { PictureShow.Slide(place: "", source: $0) }
        func width(_ index: Int) -> Double? { (show.looks[slides[index].id]?.size.width).map(Double.init) }
        show.open(slides[0].id, among: slides) { _, _ in .there(large, shape: 2) }
        await show.prepare()
        #expect([width(0), width(1), width(2)] == [2400, 2400, nil])
        await show.sharpen()
        #expect(width(0) == 3000)
        show.go(1)
        await show.prepare()
        #expect([width(0), width(1), width(2), width(3)] == [2400, 2400, 2400, nil])
        show.go(3)
        #expect(show.current == slides[1].id)
        show.go(1)
        await show.prepare()
        #expect(width(0) == nil)
    }
}
