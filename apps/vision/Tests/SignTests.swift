import Foundation
import Signs
import Testing
import UIKit

@testable import BBVision

struct SignTests {
    @Test(arguments: GitHubSign.allCases) func isInTheApp(sign: GitHubSign) throws {
        let image = try #require(UIImage(sign: sign.symbol))
        #expect(image.isSymbolImage)
    }

    /// Its name in the bundle is the plug-in's own, and may change with a newer SF Giant.
    @Test(arguments: GiantSign.allCases) func isTakenFromSFGiant(sign: GiantSign) throws {
        let image = try #require(UIImage(sign: sign.rawValue))
        #expect(image.isSymbolImage)
    }

    @Test func showsWhoseAgentItIs() {
        #expect(CallSign.ofAgent("claude-code") == GiantSign.claude.rawValue)
        #expect(CallSign.ofAgent("codex") == GiantSign.openAI.rawValue)
        #expect(["acp-opencode", nil].map(CallSign.ofAgent) == ["cpu", "cpu"])
    }

    @Test func saysHowItStands() {
        #expect(
            GitHubSign.allCases.map(\.spoken) == [
                "open", "draft", "in the merge queue", "merged", "closed",
                "open", "closed as completed", "closed as not planned",
            ])
        #expect(
            GitHubSign.allCases.filter { !$0.isDone } == [.pull, .pullDraft, .pullQueued, .issue])
    }

    @Test(arguments: [
        ("pull", "open", "", GitHubSign.pull),
        ("pull", "open", #","inMergeQueue":true"#, .pullQueued),
        ("pull", "draft", "", .pullDraft),
        ("pull", "merged", "", .pullMerged),
        ("pull", "closed", "", .pullClosed),
        ("issue", "open", #","reason":null"#, .issue),
        ("issue", "closed", "", .issueCompleted),
        ("issue", "closed", #","reason":"not_planned""#, .issueUnplanned),
    ])
    func isOnWhatIsFound(kind: String, state: String, more: String, sign: GitHubSign) throws {
        let hit = try JSONDecoder().decode(
            WorkHit.self,
            from: Data(
                """
                {"kind":"\(kind)","repo":"e/shop","number":7,"title":"Cart","state":"\(state)","checks":null,
                 "url":"https://github.com/e/shop/pull/7","updatedAt":null,"threadId":null\(more)}
                """.utf8))
        #expect(hit.sign == sign)
    }

    /// Nothing else says that one is missing: the place for it stays empty. So every name
    /// in the code is looked for, wherever that lies on the Mac that runs this.
    @Test func hasEverySignTheCodeNames() throws {
        let app = AppFiles.folder
        let names = try ["Sources", "Watch", "Widgets"].flatMap { try Self.signs(in: app.appending(path: $0)) }
        try #require(names.count > 200 || !FileManager.default.fileExists(atPath: app.path()))
        for (name, file) in names { #expect(UIImage(sign: name) != nil, "\(name) in \(file)") }
    }

    private static func signs(in folder: URL) throws -> [(name: String, file: String)] {
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        let naming = /(?:systemName|systemImage|[sS]ymbol|sign|image): (?:[^"\n]* [?:]{1,2} )?"([a-z0-9.]+)"/
        let cases = /case \.[^"\n]*: "([a-z0-9]+(?:\.[a-z0-9]+)+)"/
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.flatMap { file in
            let code = try String(contentsOf: file, encoding: .utf8)
            return (code.matches(of: naming).map(\.output.1) + code.matches(of: cases).map(\.output.1))
                .map { (String($0), file.lastPathComponent) }
        }
    }
}
