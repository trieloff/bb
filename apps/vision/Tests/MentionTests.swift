import Testing
import UIKit

@testable import BBVision

@Suite("What's mentioned in the message box")
@MainActor
struct MentionTests {
    private static let garden = MessageDraft.Part.mention(
        text: "@thread:thr_garden0001", resource: #"{"kind":"thread","threadId":"thr_garden0001"}"#,
        label: "Water the garden")
    private static let file = MessageDraft.Part.mention(
        text: "@read.md", resource: #"{"kind":"path"}"#, label: "read.md")

    private func box(_ parts: [MessageDraft.Part], width: Double = 300) -> ComposerTextView {
        let view = ComposerTextView()
        view.frame = CGRect(x: 0, y: 0, width: width, height: 200)
        view.show(parts, from: parts.length, to: parts.length)
        view.layoutIfNeeded()
        return view
    }

    private func mentions(in view: ComposerTextView) -> [MentionAttachment] {
        var found: [MentionAttachment] = []
        view.textStorage.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: view.textStorage.length)
        ) { value, _, _ in (value as? MentionAttachment).map { found.append($0) } }
        return found
    }

    @Test("It's deleted as one, and VoiceOver reads its name") func isOne() {
        let view = box([.text("Ask "), Self.garden])
        #expect(view.textStorage.length == 5)
        #expect(mentions(in: view).map(\.accessibilityLabel) == ["Water the garden"])
        view.deleteBackward()
        #expect(view.parts == [.text("Ask ")])
    }

    @Test("What's typed after it is in the words' own colour") func leavesTyping() {
        let view = box([Self.garden, .text(" ")])
        view.take(.systemPink, caret: nil, fades: false)
        view.insertText("now")
        #expect(view.parts == [Self.garden, .text(" now")])
        let last = view.textStorage.attributes(at: view.textStorage.length - 1, effectiveRange: nil)
        #expect(last[.foregroundColor] as? UIColor == .label)
    }

    @Test("It takes no more height than the words, whatever it is") func keepsTheLine() {
        let words = box([.text("Ask them")]).sizeThatFits(CGSize(width: 300, height: 900)).height
        for mention in [Self.garden, Self.file] {
            let height = box([.text("Ask "), mention]).sizeThatFits(CGSize(width: 300, height: 900)).height
            #expect(abs(height - words) < 1)
        }
    }

    @Test("It's drawn in the colour of a link, without a ground") func looksLikeALink() throws {
        let view = box([Self.garden])
        view.take(UIColor(red: 1, green: 0, blue: 0, alpha: 1), caret: nil, fades: false)
        let image = try #require(mentions(in: view).first?.image?.cgImage)
        var parts = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(
            CGContext(
                data: &parts, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = stride(from: 0, to: parts.count, by: 4).map { parts[$0..<($0 + 4)].map(Int.init) }
        #expect(pixels.contains { $0[3] > 250 && $0[0] > 240 && $0[1] < 20 })
        // Most of it is empty, and its corner is.
        #expect(pixels[0][3] == 0 && pixels.count { $0[3] == 0 } > pixels.count / 2)
    }

    @Test("A long name goes to the next line, and is cut only where none has room for it")
    func fits() {
        #expect(MentionAttachment.width(120, left: 200, line: 300) == 120)
        #expect(MentionAttachment.width(250, left: 100, line: 300) == 250)
        #expect(MentionAttachment.width(500, left: 200, line: 300) == 200)
        #expect(MentionAttachment.width(500, left: 60, line: 300) == 300)
        let long = MessageDraft.Part.mention(
            text: "@thread:thr_long000001", resource: "{}",
            label: String(repeating: "Water the garden ", count: 8))
        let view = box([.text("Ask "), long], width: 200)
        #expect(
            view.sizeThatFits(CGSize(width: 200, height: 900)).height
                < view.lineHeight * 1.5 + view.verticalInsets)
    }

    @Test("It only says that it's on its way after three seconds, however often its row is made")
    func waitsWithTheWord() {
        let now = ContinuousClock.now
        let echo = Conversation.Echo(parts: [.text("Go")], time: now)
        #expect(echo.patience(at: now) == .seconds(3) && echo.patience(at: now + .seconds(2)) == .seconds(1))
        #expect(echo.patience(at: now + .seconds(9)) == .zero)
    }

    @Test("On its way a message has its links in colour already") func echoes() {
        let echo = Conversation.Echo(parts: [.text(" Ask "), Self.garden, .text(" about "), Self.file, .text(" ")])
        let text = echo.text(links: .pink)
        #expect(String(text.characters) == "Ask Water the garden about read.md")
        let named = text.runs.filter {
            $0.foregroundColor == .pink && $0.inlinePresentationIntent == .stronglyEmphasized
        }
        #expect(named.map { String(text[$0.range].characters) } == ["Water the garden", "read.md"])
    }

    @Test("Only a thread that's suggested has a thread's colour") func knowsThreads() throws {
        func item(_ resource: String) throws -> PromptSuggestions.Item {
            PromptSuggestions.Item(
                id: "a", title: "A", detail: nil, icon: "File", text: "@a", resource: resource, submits: false)
        }
        #expect(try item(#"{"kind":"thread","threadId":"thr_a"}"#).threadID == "thr_a")
        #expect(try item(#"{"kind":"plugin","threadId":"thr_a"}"#).threadID == nil)
        #expect(try item("{}").threadID == nil)
    }
}
