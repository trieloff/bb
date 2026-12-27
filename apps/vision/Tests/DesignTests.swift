import PaperKit
import PencilKit
import SwiftUI
import Testing

@testable import BBVision

@MainActor
struct DesignTests {
    /// A white design twice as wide as high with marks on it.
    private func drawnOn(_ draw: (inout PaperMarkup) -> Void) async throws -> CGImage {
        let size = CGSize(width: 200, height: 100)
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let white = UIGraphicsImageRenderer(size: size, format: format).pngData {
            UIColor.white.setFill()
            $0.fill(CGRect(origin: .zero, size: size))
        }
        try white.write(to: file)
        var markup = PaperMarkup(bounds: CGRect(origin: .zero, size: size))
        draw(&markup)
        let data = try #require(await markup.flattened(on: file))
        return try #require(UIImage(data: data)?.cgImage)
    }

    @Test func drawsWhereItWasDrawn() async throws {
        let picture = try await drawnOn {
            $0.insertNewShape(
                configuration: .init(type: .rectangle, fillColor: UIColor.red.cgColor),
                frame: CGRect(x: 10, y: 10, width: 60, height: 30))
        }
        #expect(picture.width == 1800 && picture.height == 900)
        // Nine times as large.
        let mark = try red(in: picture)
        #expect(abs(mark.minX - 90) < 5 && abs(mark.minY - 90) < 5, "\(mark)")
        #expect(abs(mark.width - 540) < 9 && abs(mark.height - 270) < 9, "\(mark)")
    }

    /// As it comes from the canvas on Vision Pro.
    @Test func drawsInkWhereItWasDrawn() async throws {
        let points = stride(from: 20.0, through: 80, by: 5).map {
            PKStrokePoint(
                location: CGPoint(x: $0, y: 30), timeOffset: $0 / 100, size: CGSize(width: 4, height: 4),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(
            ink: PKInk(.monoline, color: .red), path: PKStrokePath(controlPoints: points, creationDate: .now))
        let picture = try await drawnOn { $0.append(contentsOf: PKDrawing(strokes: [stroke])) }
        let mark = try red(in: picture)
        #expect(abs(mark.midX - 450) < 20 && abs(mark.midY - 270) < 9, "\(mark)")
        #expect(abs(mark.width - 540) < 70 && mark.height < 90, "\(mark)")
    }

    /// Where it's red, counted from the top.
    private func red(in picture: CGImage) throws -> CGRect {
        let (width, height) = (picture.width, picture.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(
            CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        var area = CGRect.null
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 1] < 90 {
                area = area.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return area
    }

    /// The answer may be given in another window than the drawing.
    @Test func anAnswerEndsTheDrawingItIsFor() async throws {
        let entries = [("a", Attention.Entry.Kind.question), ("b", .loose)].map { id, kind in
            Attention.Entry(
                id: id, kind: kind, threadID: "t", projectID: "p", title: "Icon", since: .now, text: id)
        }
        let (entry, other) = (entries[0], entries[1])
        let board = ThreadBoard()
        var ends = 0
        board.designs.beginDrawing(for: entry) { ends += 1 }
        _ = try await board.designs.completing(
            AttentionAnswer(entryID: "b", action: .done), to: other, for: board)
        #expect(ends == 0)
        _ = try await board.designs.completing(
            AttentionAnswer(entryID: "a", action: .answer, values: ["Teal"]), to: entry, for: board)
        #expect(ends == 1)
    }

    @Test func sendsPicturesOnlyWhenThereAreSome() throws {
        var answer = AttentionAnswer(entryID: "a", action: .answer, values: ["Mint"])
        #expect(!String(decoding: try JSONEncoder().encode(answer), as: UTF8.self).contains("pictures"))
        answer.pictures = [.init(path: "drawn.png", sourceProjectId: "p")]
        let sent = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(answer)) as? [String: Any])
        let pictures = try #require(sent["pictures"] as? [[String: String]])
        #expect(pictures == [["path": "drawn.png", "sourceProjectId": "p"]])
    }
}
