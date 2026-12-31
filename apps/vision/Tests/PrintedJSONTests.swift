import Foundation
import Testing

@testable import BBVision

/// The colours of JSON among what a program printed.
struct PrintedJSONTests {
    /// With K, S and V around keys, strings and other values.
    private func marked(_ output: String) -> String {
        TerminalText(output: output).colouringJSON.lines.map { line in
            line.pieces.map { piece in
                switch piece.style.ink {
                case .code(.tag): "K<\(piece.text)>"
                case .code(.string): "S<\(piece.text)>"
                case .code(.value): "V<\(piece.text)>"
                default: piece.text
                }
            }.joined()
        }.joined(separator: "\n")
    }

    @Test(arguments: [
        // Between other lines, and after other words.
        (
            "Fri Jan 2 10:00:00 CET 2026\n{\"open\":true,\"next\":{\"at\":-1.5e3,\"by\":null}}\ndone",
            "Fri Jan 2 10:00:00 CET 2026\n{K<\"open\">:V<true>,K<\"next\">:{K<\"at\">:V<-1.5e3>,K<\"by\">:V<null>}}\ndone"
        ),
        ("10:00 INFO sent {\"id\":7} in 3 ms", "10:00 INFO sent {K<\"id\">:V<7>} in 3 ms"),
        ("[{\"a\":1}][{\"a\":2}]", "[{K<\"a\">:V<1>}][{K<\"a\">:V<2>}]"),
        // Over several lines. What comes after is no part of it.
        (
            "{\n  \"👍\" : [\n    \"a \\\"b\\\"\",\n    \"c\"\n  ],\n  \"d\": [\n    1,\n    2\n  ]\n}\n42",
            "{\n  K<\"👍\"> : [\n    S<\"a \\\"b\\\"\">,\n    S<\"c\">\n  ],\n  K<\"d\">: [\n    V<1>,\n    V<2>\n  ]\n}\n42"
        ),
        // Cut off at its beginning and at its end.
        ("rst part\",\"b\":[1]}", "S<rst part\">,K<\"b\">:[V<1>]}"),
        ("{\"a\":1,\"b\":\"the sec", "{K<\"a\">:V<1>,K<\"b\">:S<\"the sec>"),
        ("{\"a\":1,\"b\":tr", "{K<\"a\">:V<1>,K<\"b\">:tr"),
    ])
    func coloursJSON(_ output: String, _ marked: String) {
        #expect(self.marked(output) == marked)
        #expect(TerminalText(output: output).colouringJSON.plain == output)
    }

    @Test(arguments: [
        "[1/3] Building", "[1] 4242", "2026-01-02", "1 2 3", "\"a\",\"b\"", "- [ ] todo", "int a[] = {1, 2};",
        "error: expected \"}\" or \",\"", "say \"hi\"", "{{ name }}", "{'a': 1}", "trueish",
    ])
    func leavesOtherLinesAlone(_ output: String) {
        #expect(TerminalText(output: output).colouringJSON == TerminalText(output: output))
    }

    /// As those of jq.
    @Test func keepsTheColoursOfTheProgram() {
        let text = TerminalText(output: "{\u{1B}[34m\"a\"\u{1B}[0m:1}\n{\"a\":1}")
        #expect(text.colouringJSON.lines[0] == text.lines[0])
        #expect(text.colouringJSON.lines[1] != text.lines[1])
    }

    @Test func showsItInASmallWindow() {
        let call = AgentCall(
            id: "a", title: "gh api", isCommand: true, detail: nil, glyph: "terminal", tint: nil, state: .done,
            note: nil, startedAt: 0, endedAt: nil, added: 0, removed: 0, hasContent: true, ports: [], version: "1")
        let body = CallBody.command(.init(command: "gh api", output: "{\"a\":1}", note: nil))
        let text = TerminalText.excerpt(of: call, .init(body: body, thoughts: [], requests: [])).text
        #expect(text.lines[0].pieces.map(\.style.ink) == [.plain, .code(.tag), .plain, .code(.value), .plain])
        #expect(text.lines[0].pieces[1].style.ink.hex == 0x7EE787)
    }
}
