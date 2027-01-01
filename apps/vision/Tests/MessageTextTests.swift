import Foundation
import SwiftUI
import Testing
import UIKit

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

    private func tables(_ blocks: [MessageText.Block]) -> [MessageText.Table] {
        blocks.compactMap { if case .table(let table) = $0 { table } else { nil } }
    }

    /// Foundation has one on the left and one of which nothing is said as the same.
    @Test func knowsWhatIsSaidOfTheColumns() throws {
        let text = MessageText(
            """
            | A | B | C |
            | --- | --- | --- |
            | 1 | 2 | 3 |

            ```
            |:--|:--|:--|
            ```

            > | A | B | C |
            > |:--|:-:|---|
            > | 1 | 2 | 3 |
            """)
        #expect(tables(text.blocks).map(\.alignments) == [[nil, nil, nil]])
        guard case .quote(let blocks) = try #require(text.blocks.last) else { return }
        let table = try #require(tables(blocks).first)
        #expect(table.alignments == [.leading, .center, nil])
        #expect((0..<3).map(table.side) == [.leading, .center, .trailing])
    }

    @Test func leavesOutNamesThatAreEmpty() throws {
        let table = try #require(tables(MessageText("| | |\n|---|---|\n| a | 1 |").blocks).first)
        #expect(!table.hasHeader)
        #expect(table.rows.count == 1)
    }

    /// As an agent writes, letter by letter: rows are only added, and none is there in part.
    @Test func addsTheRowsOfATableOneByOne() {
        let whole = "So:\n\n| Name | Size |\n| --- | ---: |\n| a **b** | 1 |\n| [c](https://example.com) | 2 |\n"
        var counts: [Int] = []
        for end in whole.indices.dropFirst(6) {
            let text = MessageText(String(whole[..<end]))
            let written = text.written
            let table = tables(written).first
            // The names never show as a line of text.
            if table == nil { #expect(written.count == 1, "\(text.source)") }
            if let rows = table?.rows.count, rows != counts.last { counts.append(rows) }
            for row in table?.body ?? [] { #expect(["a b", "c"].contains(String(row[0].characters))) }
        }
        #expect(counts == [1, 2])
        #expect(tables(MessageText(whole).written).first?.rows.count == 3)
        // What only begins like one is shown once it's clear that it's none.
        #expect(MessageText("| a\nb").written.count == 1)
    }

    @Test func keepsTheLinesAPersonWrote() {
        #expect(MessageText("One\ntwo", keepsBreaks: true).blocks.map(plain) == ["One\ntwo"])
    }

    @Test func findsAddressesAndThreads() {
        let text = MessageText(
            "See https://example.com/a_(b), then @thread:thr_abcdefghjk#msg=4 or `thr_abcdefghjk`.")
        #expect(
            links(text) == [
                "https://example.com/a_(b)", "bb-mention://thread/thr_abcdefghjk#msg=4",
                "bb-mention://thread/thr_abcdefghjk",
            ])
        #expect(links(MessageText("`https://example.com` and my_thr_abcdefghjk")) == [])
    }

    @Test func knowsWhichCodeCanBeCopied() throws {
        let text = MessageText("Enter `AB12-34CD` in **`gh auth`**, not `thr_abcdefghjk` or [`docs`](https://example.com).")
        guard case .paragraph(let words)? = text.blocks.first else { return #expect(Bool(false)) }
        #expect(words.codePieces.map(\.text) == ["AB12-34CD", "gh auth"])
        // In a table there are signs for it to break.
        let path = MessageText("`Sources/Conversation/PictureStrip.swift`")
        guard case .paragraph(let code)? = path.blocks.first else { return #expect(Bool(false)) }
        #expect(code.breaking != code)
        #expect(code.breaking.codePieces.map(\.text) == ["Sources/Conversation/PictureStrip.swift"])
    }

    /// Layouts count the letters anew in each paragraph.
    @MainActor @Test func findsWhereCodeIsDrawn() async throws {
        var text = AttributedString()
        let parts: [(String, Int?)] = [
            ("👩‍👩‍👧 é ", nil), ("one", 0), ("\n\n\nThen ", nil), ("a longer one that goes on in the next line", 1), ("\n", nil),
            ("x", 2), ("\nשלום ", nil), ("last", 3), ("\n", nil),
        ]
        for (words, piece) in parts {
            var part = AttributedString(words)
            part[CodeIndex.self] = piece
            if piece != nil { part.font = .code(.subheadline) }
            text += part
        }
        var places: [CodePlace] = []
        let view = Text(text).frame(width: 220).overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { proxy in
                Color.clear.onAppear { places = CodePlace.all(of: text, in: layouts, proxy) }
            }
        }
        let staged = try StagedWindow(size: CGSize(width: 300, height: 400))
        staged.window.rootViewController = UIHostingController(rootView: view)
        staged.window.isHidden = false
        #expect(await soon { !places.isEmpty })
        #expect(Set(places.map(\.piece)) == [0, 1, 2, 3])
        #expect(places.map(\.piece) == places.map(\.piece).sorted())
        #expect(places.count { $0.piece == 1 } > 1 && places.count { $0.piece != 1 } == 3)
        // One letter of this font at its size.
        let letter = try #require(places.first { $0.piece == 2 }).frame.width
        #expect(abs(letter * 3 - places[0].frame.width) < 1 && letter > 5)
    }

    @Test func knowsWhichPagesItLeadsTo() throws {
        let text = MessageText(
            """
            Done, see [the guide](https://example.com/guide#top) and https://example.com/guide.

            https://github.com/example/shop/pull/7/files

            - https://example.org/list

            `https://example.net/code`
            """)
        let links = [
            MessageText.Link(url: try #require(URL(string: "https://example.com/guide")), isAlone: false),
            .init(url: try #require(URL(string: "https://github.com/example/shop/pull/7/files")), isAlone: true),
            .init(url: try #require(URL(string: "https://example.org/list")), isAlone: false),
        ]
        #expect(text.links == links)
        func chosen(_ touchCards: Bool, _ compact: Int) -> [URL] {
            LinkPreviews.Wishes(
                standalone: true, touchCards: touchCards, prActions: true, maxStandalone: 1, maxCompact: compact
            ).chosen(from: links)
        }
        #expect(chosen(false, 4) == [links[1].url])
        #expect(chosen(true, 0) == [links[1].url])
        #expect(chosen(true, 1) == links.map(\.url))
    }

    @Test func leavesPrivatePagesAlone() throws {
        for address in ["http://127.0.0.1:3000", "http://printer.local", "http://localhost", "https://bee.getbb.app/a"] {
            #expect(!LinkPreviews.isPublic(try #require(URL(string: address))), "\(address)")
        }
        #expect(LinkPreviews.isPublic(try #require(URL(string: "https://example.com"))))
    }

    @Test(arguments: [
        ("https://example.com/a?page=2", true), ("https://example.com/join?inviteToken=a1", false),
        ("https://example.com/login?code=1234", false), ("http://192.168.1.4/", false),
    ])
    func opensOnlyPagesThatItCanOpenTwice(address: String, may: Bool) throws {
        #expect(PageCamera.mayOpen(try #require(URL(string: address))) == may)
    }

    @MainActor @Test func knowsAnEmptyPicture() {
        let size = CGSize(width: 300, height: 156)
        func picture(_ draw: (CGContext) -> Void) -> UIImage {
            UIGraphicsImageRenderer(size: size).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                draw(context.cgContext)
            }
        }
        #expect(PageCamera.isBlank(picture { _ in }))
        #expect(
            !PageCamera.isBlank(
                picture {
                    $0.setFillColor(UIColor.black.cgColor)
                    $0.fill(CGRect(x: 20, y: 20, width: 120, height: 24))
                }))
    }

    @Test func knowsPullRequests() throws {
        let pull = PullRequestLink(try #require(URL(string: "https://github.com/example/shop/pull/7/files")))
        #expect(pull?.name == "shop#7")
        #expect(pull?.url.absoluteString == "https://github.com/example/shop/pull/7")
        #expect(PullRequestLink(try #require(URL(string: "https://github.com/example/shop/issues/7"))) == nil)
        #expect(PullRequestLink(try #require(URL(string: "https://example.com/example/shop/pull/7"))) == nil)
    }

    @Test func setsPicturesApart() {
        let text = MessageText("Look:\n![The list](/tmp/my%20list.png)\nGood?")
        #expect(text.blocks.count == 3)
        #expect(text.blocks[1] == .pictures([.init(source: "/tmp/my list.png", alt: "The list")]))
    }

    @Test func findsThePagesAnAgentPutIn() {
        let text = MessageText(
            """
            Before
            ```inline-vis
            <p>Hi</p>

            <b>there</b>
            ```
            ::inline-vis{file="docs/a b.html" source=workspace height=300}
            After
            ````md
            ```inline-vis
            ::inline-vis{file=c.html}
            ````
            """)
        #expect(text.blocks.count == 5)
        #expect(text.blocks[1] == .page(.source("<p>Hi</p>\n\n<b>there</b>")))
        #expect(text.blocks[2] == .page(.file("docs/a b.html", source: "workspace", height: 300)))
        #expect(plain(text.blocks[3]) == "After")
        guard case .code = text.blocks[4] else {
            Issue.record("\(text.blocks[4])")
            return
        }
    }

    @Test func findsTheBrowserOfAnAgent() {
        let id = "0b8f6a52-3c1d-4e7f-9a20-5d6c7b8e9f01"
        let text = MessageText("I look at it:\n::browser-preview{session=\"\(id)\"}\nThen I go on.")
        #expect(text.blocks.count == 3 && text.blocks[1] == .browser(id))
        #expect(plain(text.blocks[2]) == "Then I go on.")
        #expect(MessageText("It opens.\n::browser-preview{session=\"0b8f").blocks.map(plain) == ["It opens."])
        // Neither one that names none nor an example is one.
        let others = ["::browser-preview{session=mine}", "```\n::browser-preview{session=\"\(id)\"}\n```"]
        for other in others {
            #expect(!MessageText(other).blocks.contains { if case .browser = $0 { true } else { false } })
        }
    }

    @Test func waitsForTheEndOfAPage() {
        #expect(
            MessageText("```inline-vis\n<p>Hi").blocks.last == .unfinishedPage("<p>Hi"))
        #expect(MessageText("Look:\n::inline-vis{file=a").blocks.map(plain) == ["Look:"])
        #expect(
            MessageText("::inline-vis{file=a.html height=5}").blocks
                == [.page(.file("a.html", source: nil, height: nil))])
    }

    @Test func linksToWhatAPersonMentioned() throws {
        let mentions = [
            UserMessage.Mention(start: 4, end: 16, label: "a_b.ts"),
            UserMessage.Mention(start: 25, end: 47, label: "Water [it]"),
        ]
        let linked = UserMessage.linking(mentions, in: "Fix @file:a_b.ts 👍 with @thread:thr_garden0001.")
        #expect(
            linked == "Fix [a\\_b.ts](bb-mention://name/) 👍 with "
                + "[Water \\[it\\]](bb-mention://thread/thr_garden0001).")
        guard case .paragraph(let text) = MessageText(linked, keepsBreaks: true).blocks.first else {
            Issue.record("It isn't one paragraph")
            return
        }
        #expect(String(text.characters) == "Fix a_b.ts 👍 with Water [it].")
        #expect(
            text.runs.compactMap { $0.link.flatMap(MessageLink.init) } == [.name, .thread("thr_garden0001")])
    }

    // MARK: - Files

    private func file(_ source: String) -> MessageText { MessageText(file: source) { "at:" + $0 } }

    @Test(arguments: ["\n", "\r\n"])
    func showsTheHeadOfAFile(end: String) {
        let text = file(["---", "title: A", "tags: [b]", "---", "# A", "", "Text"].joined(separator: end))
        #expect(text.blocks.first == .code(language: "yaml", "title: A\ntags: [b]"))
        #expect(text.blocks.dropFirst().map(plain) == ["A", "Text"])
        #expect(file("---\n\nText\n\n---\n").blocks.map(plain) == ["", "Text", ""])
    }

    @Test func findsPicturesInAFile() {
        let text = file(
            """
            <p align="center">
              <img width="80" src="logo.png?a=1&amp;b=2" alt="Logo">
            </p>

            Before <img src='a b.png'> after

            - ![In a list](c.png)
            """)
        #expect(
            text.blocks == [
                .pictures([.init(source: "at:logo.png?a=1&b=2", alt: "Logo")]),
                text.blocks[1],
                .pictures([.init(source: "at:a b.png", alt: "")]),
                text.blocks[3],
                .list([
                    .init(marker: .bullet, blocks: [.pictures([.init(source: "at:c.png", alt: "In a list")])])
                ]),
            ])
        #expect(plain(text.blocks[1]).hasPrefix("Before") && plain(text.blocks[3]).hasSuffix("after"))
    }

    /// What's bright in an agent's report, along with its headings and bold words.
    @Test func knowsWhereTheAnswerIs() {
        #expect(MessageText("It works.\n\n## Why\n\nMore").lead == 0)
        #expect(MessageText("# Report\n\n## Result\n\nIt works.\n\nMore").lead == 2)
        #expect(MessageText("- One\n- Two\n\nMore").lead == 0)
        #expect(MessageText("# Only this").lead == 0)
    }

    @Test func findsHeadingsByTheirNames() {
        let text = file("# What's new?\n\n## Step 1: `run_it`\n\nText\n\n## What's new?\n")
        #expect(text.place(of: "whats-new") == 0)
        #expect(text.place(of: "step-1-run_it") == 1)
        #expect(text.place(of: "whats-new-1") == 3)
        #expect(text.place(of: "elsewhere") == nil)
    }
}
