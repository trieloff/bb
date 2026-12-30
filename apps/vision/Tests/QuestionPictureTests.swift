import Foundation
import Testing

@testable import BBVision

struct QuestionPictureTests {
    private static let images = """
        "contextImages":[{"image":"/lamps/list.jpg","size":{"width":1280,"height":720}},
         {"image":"https://example.com/lamp.svg","size":null}],
        """

    private func queue(_ images: String) throws -> Attention {
        let answer = """
            {"entries":[{"id":"a","kind":"question","threadId":"t","projectId":"p","title":"Lamps",
              "since":1000,"text":"Is the list right?",\(images)
              "options":[{"value":"Yes","label":"Yes"}],"multiSelect":false,"allowsText":true,
              "waiting":0,"source":{"type":"card","itemId":"q0"}}],
             "held":[],"coordinators":{"total":1,"working":0}}
            """
        return try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
    }

    private func inbox(_ images: String) throws -> DecisionInbox {
        let answer = """
            {"ok":true,"result":{"cards":[{"threadId":"t","projectId":"p","title":"Lamps","at":1000,
              "summary":"One left","items":[{"id":"q0","kind":"question","text":"Is the list right?",
              \(images)"options":["Yes"],"state":"open"}]}]}}
            """
        return try DecisionsAnswer.inbox(Data(answer.utf8))
    }

    @Test func readsWhatAQuestionIsAbout() throws {
        let entry = try #require(try queue(Self.images).entries.first)
        #expect(entry.contextImages.map(\.image) == ["/lamps/list.jpg", "https://example.com/lamp.svg"])
        #expect(entry.contextImages.map(\.shape) == [1280.0 / 720, 4.0 / 3])
        #expect(!entry.hasPictures, "They're no answers")

        let inbox = try inbox(Self.images)
        let card = try #require(inbox.cards.first)
        let pictures = try #require(entry.questionPictures)
        #expect(card.questionPictures(of: card.items[0]) == pictures)
        // Without a queue, the Inbox is made from the cards.
        let fallback = Attention(inbox: inbox, decisions: nil, threads: [])
        #expect(fallback.entries.first?.questionPictures == pictures)
    }

    /// Only the queue says what an address without an ending is. The card in the thread has the same.
    @Test @MainActor func hasTheSameKindsInBothPlaces() throws {
        let card = try #require(
            try inbox(#""contextImages":[{"image":"/lamps/tour"}],"images":["/lamps/1"],"#).cards.first)
        #expect(ThreadBoard.item(0, of: card.items[0], on: card)?.showing == .picture)
        var entry = try #require(
            try queue(#""contextImages":[{"image":"/lamps/tour","kind":"film"}],"#).entries.first)
        entry.options = [.init(value: "Yes", label: "Yes", image: "/lamps/1", kind: .model)]
        let told = card.telling([entry])
        #expect(ThreadBoard.item(0, of: told.items[0], on: told) == ThreadBoard.item(0, of: entry))
        #expect(ThreadBoard.item(0, of: entry)?.showing == .model)
        #expect(told.questionPictures(of: told.items[0]) == entry.questionPictures)
        // Its answers when there's no queue.
        #expect(told.entry(for: told.items[0]).options.map(\.showing) == [.model])
        // One that came before it, with the same ids.
        entry.options[0].image = "/lamps/2"
        #expect(card.telling([entry]).items[0].kinds == nil)
    }

    @Test func readsAServerThatHasNone() throws {
        for images in ["", #""contextImages":[],"#] {
            #expect(try #require(try queue(images).entries.first).questionPictures == nil)
            let card = try #require(try inbox(images).cards.first)
            #expect(card.questionPictures(of: try #require(card.items.first)) == nil)
        }
    }

    @Test func asksForAPictureByItsPlace() {
        let posted = Date(timeIntervalSince1970: 4)
        func query(_ picture: ThreadBoard.CardPicture) -> [String] {
            let request = ThreadBoard.request(for: picture, of: "q0", in: "t", posted: posted)
            #expect(request.path == "plugins/decisions/http/decision-image")
            return request.query.map { "\($0.name)=\($0.value ?? "")" }
        }
        #expect(query(.context(1)) == ["threadId=t", "itemId=q0", "contextIndex=1", "v=4000"])
        #expect(query(.option(1)) == ["threadId=t", "itemId=q0", "index=1", "v=4000"])
        let still = ThreadBoard.request(for: .context(0), of: "q0", in: "t", posted: posted, isStill: true)
        #expect(still.query.last == URLQueryItem(name: "still", value: "1"))
    }

    /// Also an icon that's as low as a badge.
    @Test(arguments: [240, 24]) @MainActor
    func showsADrawing(width: Int) async throws {
        let lamp = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="\(width / 2)" viewBox="0 0 2 1">
              <rect width="2" height="1" fill="#0f766e"/>
            </svg>
            """
        #expect(ThreadBoard.pictureSuffix(Data(lamp.utf8)) == nil)
        let (data, suffix) = try #require(await ThreadBoard.readable(Data(lamp.utf8)))
        #expect(suffix == "png")
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try ThreadBoard.keep(data, as: "Picture 1.png", in: folder)
        let shape = try #require(PictureReader.shapeNow(of: file))
        #expect(abs(shape - 2) < 0.02)
        // What's a picture already stays as it is.
        #expect(await ThreadBoard.readable(data)?.0 == data)
        #expect(await ThreadBoard.readable(Data("No picture".utf8)) == nil)
    }

    @Test func loadsAnAddressAsItIs() {
        let request = ThreadBoard.webRequest(for: "https://example.com/lamp.png?size=2")
        #expect(request?.url?.absoluteString == "https://example.com/lamp.png?size=2")
        #expect(request?.httpShouldHandleCookies == false)
        #expect(ThreadBoard.webRequest(for: "/lamps/list.jpg") == nil)
    }
}
