import UIKit
import UniformTypeIdentifiers

/// A table to paste elsewhere: as a table in Mail and Pages, as cells in Numbers, and as
/// Markdown where there are only letters.
struct TableCopy {
    let table: MessageText.Table
    /// What the threads and projects in it are called.
    let names: [URL: String]

    init(_ table: MessageText.Table, names: [URL: String] = [:]) { (self.table, self.names) = (table, names) }

    @MainActor
    func copy() {
        UIPasteboard.general.items = [items.mapValues { Data($0.utf8) }]
    }

    var items: [String: String] {
        [
            UTType.html.identifier: html, UTType.utf8TabSeparatedText.identifier: tabbed,
            UTType.tabSeparatedText.identifier: tabbed, UTType.utf8PlainText.identifier: markdown,
        ]
    }

    // MARK: - As a table

    var html: String {
        let rows = table.rows.enumerated().map { index, row in
            let tag = index == 0 && table.hasHeader ? "th" : "td"
            return row.enumerated().map { column, cell in
                "<\(tag) style=\"text-align: \(side(column)); vertical-align: top\">\(Self.html(cell, names))</\(tag)>"
            }.joined()
        }
        return "<meta charset=\"utf-8\"><table border=\"1\" cellspacing=\"0\" cellpadding=\"6\" "
            + "style=\"border-collapse: collapse\">"
            + rows.map { "<tr>\($0)</tr>" }.joined() + "</table>"
    }

    private func side(_ column: Int) -> String {
        switch table.side(column) {
        case .leading: "left"
        case .center: "center"
        case .trailing: "right"
        }
    }

    private static func html(_ cell: AttributedString, _ names: [URL: String]) -> String {
        cell.runs.map { run in
            let intent = run.inlinePresentationIntent ?? []
            var words = (run.link.flatMap { names[$0] } ?? String(cell[run.range].characters)).escaped
                .replacing("\n", with: "<br>")
            if intent.contains(.code) { words = "<code>\(words)</code>" }
            if intent.contains(.stronglyEmphasized) { words = "<b>\(words)</b>" }
            if intent.contains(.emphasized) { words = "<i>\(words)</i>" }
            // One to a thread leads nowhere outside of the app.
            guard let link = run.link, ["http", "https", "mailto"].contains(link.scheme?.lowercased()) else { return words }
            return "<a href=\"\(link.absoluteString.escaped)\">\(words)</a>"
        }.joined()
    }

    // MARK: - As cells

    var tabbed: String {
        table.rows.map { row in
            row.map { cell in
                cell.runs.map { run in run.link.flatMap { names[$0] } ?? String(cell[run.range].characters) }.joined()
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    // MARK: - As Markdown

    var markdown: String {
        let rows = table.rows.map { "| \($0.map(Self.markdown).joined(separator: " | ")) |" }
        let marks = table.alignments.map { side in
            switch side {
            case .leading: ":--"
            case .center: ":-:"
            case .trailing: "--:"
            case nil: "---"
            }
        }
        let line = "| \(marks.joined(separator: " | ")) |"
        let names = table.hasHeader ? rows.prefix(1) : ["|\(String(repeating: "  |", count: table.columns))"]
        return (names + [line] + rows.dropFirst(table.hasHeader ? 1 : 0)).joined(separator: "\n")
    }

    /// Threads keep their ids, for bb to know them.
    private static func markdown(_ cell: AttributedString) -> String {
        cell.runs.map { run in
            let intent = run.inlinePresentationIntent ?? []
            var words = String(cell[run.range].characters)
                .replacing("|", with: "\\|").replacing("\n", with: "<br>")
            if intent.contains(.code) { words = "`\(words)`" }
            if intent.contains(.stronglyEmphasized) { words = "**\(words)**" }
            if intent.contains(.emphasized) { words = "*\(words)*" }
            guard let link = run.link, MessageLink(link) == nil, link.absoluteString != words else { return words }
            return "[\(words)](\(link.absoluteString))"
        }.joined()
    }
}

extension String {
    fileprivate var escaped: String {
        replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }
}
