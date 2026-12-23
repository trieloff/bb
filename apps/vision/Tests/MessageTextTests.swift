import Foundation
import Testing

@testable import BBVision

struct MessageTextTests {
    private func plain(_ block: MessageText.Block) -> String {
        switch block {
        case .paragraph(let text), .heading(_, let text): String(text.characters)
        case .code(_, let text): text
        default: ""
        }
    }

    private func links(_ text: MessageText) -> [String] {
        text.blocks.flatMap { block -> [String] in
            guard case .paragraph(let text) = block else { return [] }
            return text.runs.compactMap { $0.link?.absoluteString }
        }
    }

    @Test func takesTheTextApart() throws {
        let text = MessageText(
            """
            # Plan
            One
            two

            1. First
               - Inner
            2. Second

            - [x] Done
            - [ ] Open

            > Quoted

            ```swift
            let a = 1

            ```
            ---
            """)
        try #require(text.blocks.count == 7)
        #expect(plain(text.blocks[0]) == "Plan")
        #expect(plain(text.blocks[1]) == "One two")
        guard case .list(let steps) = text.blocks[2], case .list(let tasks) = text.blocks[3],
            case .quote(let quoted) = text.blocks[4], case .code(let language, let code) = text.blocks[5]
        else {
            Issue.record("\(text.blocks)")
            return
        }
        #expect(steps.map(\.marker) == [.number(1), .number(2)])
        #expect(steps[0].blocks.count == 2)
        #expect(tasks.map(\.marker) == [.task(isDone: true), .task(isDone: false)])
        #expect(tasks[1].blocks.map(plain) == ["Open"])
        #expect(quoted.map(plain) == ["Quoted"])
        #expect(language == "swift")
        #expect(code == "let a = 1\n")
        #expect(text.blocks[6] == .rule)
    }

    @Test func readsTables() throws {
        let text = MessageText("| Name | Size |\n|:--|--:|\n| a | 1 |\n| b |  |")
        guard case .table(let table) = try #require(text.blocks.first) else {
            Issue.record("\(text.blocks)")
            return
        }
        #expect(table.alignments == [.leading, .trailing])
        #expect(table.hasHeader)
        #expect(table.rows.map { $0.map { String($0.characters) } } == [["Name", "Size"], ["a", "1"], ["b", ""]])
    }

    @Test func keepsTheLinesAPersonWrote() {
        #expect(MessageText("One\ntwo", keepsBreaks: true).blocks.map(plain) == ["One\ntwo"])
    }

    @Test func findsAddressesAndThreads() {
        let text = MessageText(
            "See https://example.com/a_(b), then @thread:thr_abcdefghjk#msg=4 or `thr_abcdefghjk`.")
        #expect(
            links(text) == [
                "https://example.com/a_(b)", "bb-mention://thread/thr_abcdefghjk",
                "bb-mention://thread/thr_abcdefghjk",
            ])
        #expect(links(MessageText("`https://example.com` and my_thr_abcdefghjk")) == [])
    }

    @Test func setsPicturesApart() {
        let text = MessageText("Look:\n![The list](/tmp/my%20list.png)\nGood?")
        #expect(text.blocks.count == 3)
        #expect(text.blocks[1] == .picture("/tmp/my list.png", alt: "The list"))
    }

    @Test func namesWhatAPersonMentioned() {
        let named = UserMessage.naming(
            [.init(start: 4, end: 16, label: "a_b.ts")], in: "Fix @file:a_b.ts 👍")
        #expect(named == "Fix **a\\_b.ts** 👍")
    }
}
