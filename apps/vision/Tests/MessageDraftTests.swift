import Foundation
import Testing

@testable import BBVision

struct MessageDraftTests {
    private static let resource = #"{"kind":"path","label":"read.md","path":"docs/read.md"}"#
    private static let stored = """
        {"attachments":[{"name":"One.png","path":"/a/One.png","type":"localImage"}],\
        "mentions":[{"end":14,"resource":\(resource),"start":4}],"text":"See @\\"read.md for 🎨 more"}
        """

    @Test func readsWhatTheWebAppKeeps() throws {
        let draft = MessageDraft(stored: Self.stored)
        #expect(
            draft.parts == [
                .text("See "),
                .mention(text: #"@"read.md "#, resource: Self.resource, label: "read.md"),
                .text("for 🎨 more"),
            ])
        #expect(draft.words == "See read.mdfor 🎨 more")
        let attachment = try #require(draft.attachments.first)
        #expect(attachment.isPicture && attachment.name == "One.png" && attachment.path == "/a/One.png")
        #expect(MessageDraft(stored: draft.stored) == draft)
    }

    @Test func keepsNothingOfAnEmptyOne() {
        #expect(MessageDraft().stored == nil)
        #expect(MessageDraft(stored: nil) == MessageDraft())
        #expect(MessageDraft(stored: "{}") == MessageDraft())
        #expect(!MessageDraft(parts: [.text(" \n")]).hasContent)
    }

    @Test func doesWithoutMentionsThatDoNotFit() {
        let stored = #"{"text":"One","mentions":[{"start":2,"end":9,"resource":{}}]}"#
        #expect(MessageDraft(stored: stored).parts == [.text("One")])
    }

    @Test func putsSomethingInTheMiddle() {
        let mention = MessageDraft.part("@read.md", Self.resource)
        let parts: [MessageDraft.Part] = [.text("See "), mention, .text(" and @re now")]
        #expect(parts.length == 17)
        #expect(
            parts.replacing(10..<13, with: [mention]) == [
                .text("See "), mention, .text(" and "), mention, .text(" now"),
            ])
        #expect(parts.slice(3..<6) == [.text(" "), mention, .text(" ")])
    }

    @Test func remembersTheProjectAFileIsKeptWith() throws {
        let answer = Data(#"{"type":"localFile","path":"/a/One.pdf","name":"One.pdf","sizeBytes":3}"#.utf8)
        let attachment = try #require(MessageDraft.Attachment(answer, project: "proj_1"))
        #expect(attachment.projectID == "proj_1" && !attachment.isPicture)
        #expect(attachment.json.contains(#""sizeBytes":3"#))
    }

    @Test func sendsAFileAsAForm() {
        let file = MessageFile(name: "a\"b.txt", type: "text/plain", data: Data("Hi".utf8))
        #expect(
            String(decoding: file.form("x"), as: UTF8.self)
                == "--x\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a%22b.txt\"\r\n"
                + "Content-Type: text/plain\r\n\r\nHi\r\n--x--\r\n")
    }
}
