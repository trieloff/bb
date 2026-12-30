import Foundation
import Testing

@testable import BBVision

struct ShowingTests {
    @Test(arguments: [
        ("/a/tour.mp4", .film), ("/a/Tour.MOV", .film), ("https://example.com/tour.m4v?size=2#t=1", .film),
        ("/a/part #2.stl", .model), ("bb-api:threads/t/thread-storage/files/lamp.glb", .model),
        ("lamp-17-ab.usdz", .model), ("data:model/gltf-binary;base64,AA", .model),
        ("data:video/mp4;base64,AA", .film), ("data:image/png;base64,AA", .picture),
        // What only opens elsewhere.
        ("/a/lamp.step", .picture), ("/a/lamp.obj", .picture), ("/a/lamp.gltf", .picture),
        ("/a/mp4", .picture), ("https://example.com/watch?v=tour.mp4", .picture), ("/a/lamp.png", .picture),
    ] as [(String, Showing)])
    func tellsWhatThereIs(source: String, showing: Showing) {
        #expect(Showing(source) == showing)
    }

    @Test func saysWhatItIs() {
        #expect(Showing.film.spoken("The start page", seconds: 12) == "Video, 12 seconds, The start page")
        #expect(Showing.model.spoken("The lamp") == "3D model, The lamp")
        #expect(Showing.model.spoken("") == "3D model")
        #expect(Showing.picture.spoken("The lamp") == "The lamp" && Showing.picture.spoken("") == "Picture")
        #expect(PictureShow.Slide(place: "", source: "/a/lamp-stand.glb").spoken == "3D model, lamp stand")
    }

    /// The server says it where a path can't, and one it doesn't know yet stays a picture.
    @Test func readsAQuestionsKinds() throws {
        func image(_ fields: String) throws -> Attention.Entry.ContextImage {
            try JSONDecoder().decode(Attention.Entry.ContextImage.self, from: Data("{\(fields)}".utf8))
        }
        #expect(try image(#""image":"/a/b","size":null,"kind":"film""#).showing == .film)
        #expect(try image(#""image":"/a/b.png","kind":"scent""#).showing == .picture)
        #expect(try image(#""image":"/a/b.png""#).showing == .picture)
        #expect(try image(#""image":"https://example.com/b.glb""#).showing == .model)
    }

    /// A link to a film has a tile below the text; one to a picture, or one that shows already, has none.
    @Test func hasTilesForWhatIsLinked() {
        let text = MessageText(
            "See [the tour](/a/tour.mp4), [the lamp](/a/lamp.stl), [again](/a/tour.mp4), [light](/a/light.png)\n\n"
                + "![Shown](/a/shown.glb)\n\nIt's [here](/a/shown.glb).")
        #expect(text.linkedTiles.map(\.source) == ["/a/tour.mp4", "/a/lamp.stl"])
        #expect(text.linkedTiles.map(\.alt) == ["the tour", "the lamp"])
        // All of them go one after the other once one is open.
        let row = TimelineRow.answer(
            Answer(
                id: "a", startedAt: 0, messageSeq: 1, seqEnd: 1, text: text,
                attachments: TimelineAttachments(images: [], files: []), isLive: false))
        let shown = PictureShow.Slide.all([row], own: [.init(place: "a", source: "/a/shown.glb")])
        #expect(shown.map(\.id.source) == ["/a/tour.mp4", "/a/lamp.stl", "/a/light.png", "/a/shown.glb"])
    }

    @Test func goesThroughWhatWasSent() {
        let row = TimelineRow.answer(
            Answer(
                id: "a", startedAt: 0, messageSeq: 1, seqEnd: 1, text: MessageText("Here"),
                attachments: TimelineAttachments(
                    images: ["/one.png"],
                    files: [
                        .init(path: "tour-17-ab.mp4", name: "tour.mp4", sizeBytes: 9),
                        .init(path: "notes-17-ab.pdf", name: "notes.pdf", sizeBytes: 9),
                    ]), isLive: false))
        #expect(row.slides.map(\.showing) == [.picture, .film])
        #expect(row.slides.map(\.title) == ["one.png", "tour.mp4"])
    }

    /// A large one beside the one in front isn't fetched, and one in front waits for a tap.
    @Test @MainActor func waitsWithLargeOnes() async {
        let show = PictureShow()
        let slides = ["/a.stl", "/tour.mp4"].map { PictureShow.Slide(place: "", source: $0) }
        var calls: [String] = []
        show.open(slides[0].id, among: slides) { source, isAsked in
            calls.append("\(source) \(isAsked)")
            return isAsked ? .there(URL(filePath: source), shape: 1) : .waits(30_000_000)
        }
        await show.prepare()
        #expect(calls == ["/a.stl true"])
        show.go(1)
        await show.prepare()
        #expect(show.waiting[slides[1].id] == .some(30_000_000) && show.files[slides[1].id] == nil)
        await show.ask()
        #expect(show.files[slides[1].id]?.path == "/tour.mp4" && show.waiting.isEmpty)
        #expect(calls == ["/a.stl true", "/tour.mp4 false", "/tour.mp4 true"])
    }
}
