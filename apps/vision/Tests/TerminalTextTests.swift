import Foundation
import Testing

@testable import BBVision

struct TerminalTextTests {
    private typealias Piece = TerminalText.Piece

    private func call(detail: String? = nil) -> AgentCall {
        AgentCall(
            id: "a", title: "ls", isCommand: true, detail: detail, glyph: "terminal", tint: nil,
            state: .done, note: nil, startedAt: 0, endedAt: nil, added: 0, removed: 0,
            hasContent: true, ports: [], version: "1")
    }

    private func content(_ body: CallBody?, thoughts: [String] = []) -> CallContent {
        CallContent(body: body, thoughts: thoughts, requests: [])
    }

    @Test func takesTheColoursOfAProgram() {
        let text = TerminalText(
            output: "\u{1B}[1;32mok\u{1B}[0m \u{1B}[91mno\u{1B}[39m\n\u{1B}[38;5;196mred\u{1B}[38;2;1;2;3mown\u{1B}[m.")
        #expect(
            text.lines.map(\.pieces) == [
                [
                    Piece(text: "ok", style: .init(ink: .green, isBold: true)), Piece(text: " "),
                    Piece(text: "no", style: .init(ink: .red)),
                ],
                [
                    Piece(text: "red", style: .init(ink: .own(0xFF0000))),
                    Piece(text: "own", style: .init(ink: .own(0x010203))), Piece(text: "."),
                ],
            ])
    }

    @Test(arguments: [
        ("\u{1B}[2K\u{1B}[1Gdone", "done"),
        ("\u{1B}]0;title\u{07}a\u{1B}]8;;http://a.b\u{1B}\\link\u{1B}]8;;\u{1B}\\", "alink"),
        ("10%\r50%\r100%\r\nnext\n\n", "100%\nnext"),
        ("\u{1B}[48;5;12mon blue\u{1B}[49m", "on blue"),
        ("cut off \u{1B}[3", "cut off "),
        ("a\u{08}\tb", "a\tb"),
    ])
    func leavesOutTheRestOfTheCodes(_ output: String, _ plain: String) {
        #expect(TerminalText(output: output).plain == plain)
    }

    @Test func showsTheEndOfALongOutput() {
        let output = (1...500).map { "line \($0)" }.joined(separator: "\n")
        let body = CallBody.command(.init(command: "seq", output: output, note: nil))
        let (text, isEnd) = TerminalText.excerpt(of: call(), content(body))
        #expect(isEnd && text.lines.count == 24)
        #expect(text.plain.hasSuffix("line 500"))
        #expect(TerminalText.whole(of: call(), content(body)).lines.count == 502)
    }

    @Test func showsTheCommandIfItPrintedNothing() {
        let body = CallBody.command(.init(command: "touch a &&\n  touch b", output: "\n", note: "Exit 1"))
        let (text, isEnd) = TerminalText.excerpt(of: call(), content(body))
        #expect(!isEnd && text.plain == "$ touch a &&\n  touch b")
        #expect(
            TerminalText.whole(of: call(), content(body, thoughts: ["First these"])).plain
                == "# First these\n\n$ touch a &&\n  touch b\n\nExit 1")
    }

    @Test func leavesTheNamesOutOfAnEdit() {
        let diff = """
            diff --git a/a.ts b/a.ts
            --- a/a.ts
            +++ b/a.ts
            @@ -1,2 +1,2 @@
             one
            --- two
            +++ three
            @@ -9 +9 @@
            +four
            """
        let lines = TerminalText.changes(.init(diff: diff, stderr: "No newline"))
        #expect(TerminalText(lines).plain == " one\n--- two\n+++ three\n⋯\n+four\nNo newline")
        #expect(lines.map(\.mark) == [nil, .removed, .added, nil, .added, nil])
    }

    @Test func saysWhatItIsAboutWithoutAnythingElse() {
        #expect(TerminalText.excerpt(of: call(detail: "/demo/a.ts"), nil).text.plain == "/demo/a.ts")
        #expect(TerminalText.whole(of: call(), nil).lines.isEmpty)
    }

    @Test func keepsColoursReadable() {
        #expect(TerminalText.Ink.own(0xFFFFFF).hex == 0xFFFFFF)
        #expect(TerminalText.Ink.own(0x000000).hex == 0x737373 || TerminalText.Ink.own(0x000000).hex == 0x727272)
    }
}

struct ThreadColumnTests {
    @Test func goesOnToTheEdgesFromFurtherIn() {
        let column = ThreadColumn(in: 1000)
        let inner = column.inset(by: 30)
        #expect(inner.lead == column.lead + 30 && inner.trail == column.trail)
        #expect(inner.lead + inner.width + inner.trail == 1000)
        let own = column.enclosed(by: 24)
        #expect(own.lead == 0 && own.trail == 0 && own.width == column.width - 24)
    }

    /// The marks of a list only stand in a margin that's there.
    @Test func hangsMarksOnlyInTheMargin() {
        let column = ThreadColumn(in: 402)
        #expect(column.hangsMarks && column.lead >= ThreadColumn.margin)
        #expect(ThreadColumn(in: 1300, beside: FloatingRoom(in: 1300)).hangsMarks)
        #expect(!column.inset(by: 0).hangsMarks && !column.enclosed(by: 24).hangsMarks)
        #expect(!ThreadColumn().hangsMarks)
    }
}
