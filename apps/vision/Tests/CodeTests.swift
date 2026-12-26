import SwiftUI
import Testing

@testable import BBVision

/// The colours of code.
struct CodeTests {
    @Test func callsKindsAsTheReaderDoes() async {
        #expect(await CodeReader.shared.kinds == CodeRun.Kind.allCases.map { "\($0)" })
    }

    @Test func readsAFile() async {
        let runs = await CodeReader.shared.runs(of: "const a = \"👍\"; // b", "src/a.ts")
        #expect(
            runs == [
                .init(length: 5, kind: .keyword), .init(length: 5, kind: .plain),
                .init(length: 4, kind: .string), .init(length: 2, kind: .plain),
                .init(length: 4, kind: .comment),
            ])
        #expect(await CodeReader.shared.runs(of: "const a", "a.nothing").isEmpty)
    }

    @Test func splitsAtTheEndsOfLines() {
        let runs: [CodeRun] = [.init(length: 7, kind: .comment), .init(length: 3, kind: .keyword)]
        #expect(
            CodeReader.split(runs, at: [3, 0, 4]) == [
                [.init(length: 3, kind: .comment)], [],
                [.init(length: 2, kind: .comment), .init(length: 2, kind: .keyword)],
            ])
    }

    /// The start of a comment in what was says nothing about what is.
    @Test func readsWhatWasAndWhatIsApart() async throws {
        let lines = CodeLine.lines(ofPatch: "@@ -1,2 +1,2 @@\n-/* old\n+let a = 1\n let b = 2\n")
        let runs = await CodeReader.shared.runs(of: lines, "a.js")
        let kinds = lines.map { runs[$0.id]?.first?.kind }
        #expect(kinds.suffix(3) == [.comment, .keyword, .keyword])
    }

    @Test func coloursPieces() {
        let text = "let 👍 = 1".coloured([.init(length: 3, kind: .keyword), .init(length: 3, kind: .plain)])
        #expect(String(text.characters) == "let 👍 = 1")
        #expect(text.runs.first?.foregroundColor == CodeRun.Kind.keyword.color)
        #expect(text.runs.count == 2)
    }
}
