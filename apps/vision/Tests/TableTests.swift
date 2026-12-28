import Foundation
import Testing

@testable import BBVision

struct TableTests {
    // MARK: - Numbers

    @Test(arguments: [
        "about 170%", "1.2 GB", "−86", "$4", "12 min", "128,400", "+4", "0.8 s", "38–39 s", "76 (57%)", "1 h 20 min",
        "~16m", "26.7 °C", "9/10", "1,320 files", "×3", "2.35×", "€1.80", "under 5 ms",
    ])
    func knowsANumber(_ words: String) {
        // The sign for "times" may only be behind it.
        #expect(TableNumbers.isNumber(words) == (words != "×3"), "\(words)")
    }

    @Test(arguments: [
        "#214", "1.62.0", "v2.1", "2026-10-07", "16:30", "7 June", "8cd37efd4", "iPhone 18", "15 pass, 3 fail", "",
        "3.15.3-5", "Nov 21",
    ])
    func knowsWhatOnlyHasDigits(_ words: String) { #expect(!TableNumbers.isNumber(words), "\(words)") }

    @Test func knowsAColumnOfNumbers() {
        #expect(TableNumbers.areNumbers(["1", "—", "20"], named: "Tests"))
        #expect(TableNumbers.areNumbers(["302 s", "279 s", "none", "250 s"], named: "Before"))
        #expect(!TableNumbers.areNumbers(["—", ""], named: "Tests"))
        #expect(!TableNumbers.areNumbers(["1", "whatever is left", "2"], named: "Tests"))
        // What something is called.
        #expect(!TableNumbers.areNumbers(["214", "215"], named: "PR"))
        #expect(!TableNumbers.areNumbers(["3.11", "3.9"], named: "Python version"))
        #expect(!TableNumbers.areNumbers(["2024", "2025"], named: "When"))
        #expect(TableNumbers.areNumbers(["5 s", "7 s"], named: "Build"))
    }

    // MARK: - Widths

    private func column(_ cells: [Double], word: Double = 60, name: Double = 40, isNumeric: Bool = false)
        -> TableWidths.Column
    {
        .init(name: name, nameWord: name, cells: cells, word: min(word, cells.max() ?? 0), isNumeric: isNumeric)
    }

    @Test func isOnlyAsWideAsItNeeds() {
        let fit = TableWidths([column([80, 120]), column([30, 20], isNumeric: true)], room: 760, scale: 1)
        #expect(fit.widths == [120, 40])
        #expect(!fit.isPushed)
    }

    @Test func givesSentencesWhatShortColumnsLeave() {
        let columns = [column([90, 100]), column([900, 300]), column([40, 60], isNumeric: true)]
        for room in [362.0, 760] {
            let fit = TableWidths(columns, room: room, scale: 1)
            #expect(fit.widths[0] == 100 && fit.widths[2] == 60)
            #expect(abs(fit.whole - room) < 0.01)
        }
    }

    /// The longer text gets more, but not so much that the other gets high.
    @Test func sharesBetweenSentences() {
        let fit = TableWidths([column([400, 380]), column([1600, 1500])], room: 760, scale: 1)
        #expect(fit.widths[1] > 2 * fit.widths[0])
        #expect(fit.widths[0] > 100)
        #expect(abs(fit.whole - 760) < 0.01)
    }

    @Test func takesTwoLinesForALongName() {
        let fit = TableWidths(
            [column([700]), .init(name: 240, nameWord: 80, cells: [20], word: 20, isNumeric: true)], room: 362, scale: 1)
        #expect(fit.widths[1] < 120)
    }

    /// Whatever is in them.
    @Test(arguments: [2, 3]) func twoOrThreeAlwaysFitAPhone(count: Int) {
        for word in [40.0, 90, 180, 400] {
            for longest in [60.0, 300, 4000] {
                let columns = Array(repeating: column([longest, 20], word: word), count: count)
                let fit = TableWidths(columns, room: 353, scale: 1)
                #expect(!fit.isPushed)
                #expect(fit.whole <= 353.01)
            }
        }
    }

    @Test func isPushedAsideRatherThanSqueezed() {
        let columns = Array(repeating: column([600, 200]), count: 6)
        let phone = TableWidths(columns, room: 362, scale: 1)
        #expect(phone.isPushed && phone.whole > 362)
        // What stays leaves room for the rest.
        #expect(phone.widths[0] < 362 / 2)
        #expect(!TableWidths(columns, room: 1000, scale: 1).isPushed)
        // With large text not even three have room for their words.
        let three = Array(repeating: column([600, 200], word: 180), count: 3)
        #expect(TableWidths(three, room: 362, scale: 2.4).isPushed)
    }

    @Test func showsAllOfAColumnBesideTheOneThatStays() {
        let columns = Array(repeating: column([900, 200], word: 90), count: 5)
        let fit = TableWidths(columns, room: 362, scale: 1)
        #expect(fit.isPushed)
        #expect(fit.widths.dropFirst().allSatisfy { fit.widths[0] + fit.gap + $0 <= 362.01 })
    }

    @Test func keepsShortWordsOnOneLineWhereThereIsRoom() {
        let columns = [column([140]), column([1200]), column([150]), column([90], name: 58)]
        let pad = TableWidths(columns, room: 760, scale: 1)
        #expect(pad.widths[0] == 140 && pad.widths[2] == 150 && pad.widths[3] == 90)
    }

    @Test func keepsANumberWithWhatItCounts() {
        var columns = [column([10], name: 10), column([80])]
        columns += Array(repeating: column([600]), count: 5)
        #expect(TableWidths(columns, room: 362, scale: 1).kept == 2)
        #expect(TableWidths(Array(columns.dropFirst()), room: 362, scale: 1).kept == 1)
    }

    /// Row by row as an agent writes it.
    @Test func columnsStayWhileItGrows() {
        let first: [Double] = [420, 460, 500, 540, 580]
        let second: [Double] = [700, 790, 880]
        var last: TableWidths?
        var changes = 0
        for count in 1...20 {
            let rows = 0..<count
            let columns: [TableWidths.Column] = [
                column(rows.map { first[$0 % 5] }), column(rows.map { second[$0 % 3] }), column(rows.map { _ in 60 }),
            ]
            let next = TableWidths(columns, room: 760, scale: 1, keeping: last)
            if let last, last != next { changes += 1 }
            last = next
        }
        #expect(changes <= 1)
        // But a word that needs more gets it.
        let wide = TableWidths(
            [column([420]), column([700]), column([110])], room: 760, scale: 1, keeping: last)
        #expect(wide.widths[2] == 110)
    }

    // MARK: - Copying

    private func table(_ source: String) throws -> MessageText.Table {
        guard case .table(let table) = try #require(MessageText(source).blocks.first) else {
            throw CocoaError(.featureUnsupported)
        }
        return table
    }

    @Test func copiesItAsATableAndAsMarkdown() throws {
        let source = """
            | Name | Size |
            | --- | --: |
            | **a** & `b\\|c` | 1 |
            | [guide](https://example.com/?a=1&b=2) for @thread:thr_abcdefghjk | 2 |
            """
        let table = try table(source)
        let url = try #require(MessageLink.thread("thr_abcdefghjk").url)
        let copy = TableCopy(table, names: [url: "Water the garden"])
        #expect(copy.markdown == source)
        #expect(copy.tabbed == "Name\tSize\na & b|c\t1\nguide for Water the garden\t2")
        #expect(copy.html.contains("<b>a</b> &amp; <code>b|c</code></td>"))
        #expect(copy.html.contains("<a href=\"https://example.com/?a=1&amp;b=2\">guide</a> for Water the garden"))
        #expect(copy.html.contains("text-align: right; vertical-align: top\">2</td>"))
        #expect(!copy.html.contains("bb-mention"))
        #expect(copy.items.keys.contains("public.html") && copy.items.keys.contains("public.utf8-plain-text"))
    }

    // MARK: - What's too long

    @Test @MainActor func breaksCodeAtItsSigns() throws {
        let table = try table("| A | B |\n|---|---|\n| `src/restoreGuestCart.ts` | restoreGuestCart.ts and more |")
        let broken = table.rows[1].map { String($0.breaking.characters) }
        #expect(broken[0] == "src/\u{200B}restore\u{200B}Guest\u{200B}Cart.\u{200B}ts")
        #expect(broken[1] == "restoreGuestCart.ts and more")
    }

    @Test @MainActor func measuresNamesAndWords() throws {
        let table = try table("| A |\n|---|\n| two words and @thread:thr_abcdefghjk |\n| `a_very_long_name_of_a_function_that_never_ends` |")
        let url = try #require(MessageLink.thread("thr_abcdefghjk").url)
        let fonts = TableCells.Fonts(.init())
        let short = fonts.measure(table.rows[1][0], isName: false, [url: "It"])
        let long = fonts.measure(table.rows[1][0], isName: false, [url: "A much longer title than that one had"])
        #expect(long.width > short.width + 150)
        #expect(long.word < 60)
        let code = fonts.measure(table.rows[2][0], isName: false, [:])
        #expect(code.longest > 300 && code.word <= 96)
    }
}
