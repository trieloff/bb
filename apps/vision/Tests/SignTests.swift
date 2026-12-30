import Foundation
import Signs
import SwiftUI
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

    @Test func saysHowTheChecksWent() {
        #expect(["passing", "success"].map { ChecksSign($0) } == [.passed, .passed])
        #expect(["failing", "failure"].map { ChecksSign($0, isDone: true) } == [.failed, .failed])
        #expect(ChecksSign("pending") == .running && ChecksSign("pending", isDone: true) == nil)
        #expect(ChecksSign("none") == nil && ChecksSign(nil) == nil)
        #expect(ChecksSign([.passed, .running, .failed]) == .failed && ChecksSign([.passed, .running]) == .running)
        #expect(ChecksSign([]) == nil)
        #expect(ChecksSign.allCases.map(\.spoken) == ["checks passed", "checks failed", "checks running"])
        #expect(ChecksSign.allCases.map { $0.words(2) } == ["Passing", "2 failing", "2 running"])
        #expect(ChecksSign.failed.words(0) == "1 failing", "Some servers don't say how many")
        #expect(ChecksSign.running.shade == .checksRunning && ChecksSign.running.shade != .asking)
    }

    @Test func saysHowFarSomethingIs() {
        let checks = ProgressSign.results(passed: 3, failed: 1, running: 1, skipped: 0)
        #expect(checks.spoken == "3 of 5 passed" && checks.symbol == nil)
        #expect(checks.parts().map(\.share) == [0.6, 0.2, 0.2])
        #expect(checks.parts().map(\.isRunning) == [false, false, true])
        #expect(ProgressSign.results(passed: 0, failed: 0, running: 0, skipped: 0).parts().isEmpty)
        #expect(ProgressSign.running.parts().map(\.share) == [1] && ProgressSign.running.spoken == nil)
        let (since, until) = (Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 100))
        let snooze = ProgressSign.snooze(since: since, until: until)
        for (now, share) in [(0.0, 0.04), (50, 0.5), (200, 1)] {
            #expect(snooze.parts(at: Date(timeIntervalSince1970: now)).map(\.share) == [share])
        }
        #expect(ProgressSign.snooze(since: until, until: until).parts(at: until).map(\.share) == [1])
    }

    /// Only a dot is news, and only what one has to do has the to-do sign.
    @Test func meansOneThingEach() {
        let states: [ThreadSummary.State] = [.needsYou, .failed, .running, .unread, .idle]
        #expect(states.filter { $0.symbol == NewsSign.symbol } == [.unread])
        #expect(states.allSatisfy { $0.symbol != "circle" && $0.symbol != "circle.dotted" })
        #expect(NewsSign.spoken == ThreadSummary.State.unread.label)
        #expect(Attention.Entry.Kind.loose.symbol == "checklist" && Attention.Entry.Kind.loose.bareSymbol == "checklist")
        #expect(!CallSign.symbols.values.contains { ["checklist", "clock", "circle"].contains($0) })
        #expect(ToneTests.contrast(NewsSign.shade.light, .white) >= 3)
        #expect(ToneTests.contrast(NewsSign.shade.dark, Color(hex: 0x1C1C1E)) >= 3)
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
        let naming = /(?:systemName|systemImage|[sS]ymbol|sign|image): (?:[^"\n\[]* [?:]{1,2} )?"([a-z0-9.]+)"/
        let cases = /case \.[^"\n]*: "([a-z0-9]+(?:\.[a-z0-9]+)+)"/
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.flatMap { file in
            let code = try String(contentsOf: file, encoding: .utf8)
            return (code.matches(of: naming).map(\.output.1) + code.matches(of: cases).map(\.output.1))
                .map { (String($0), file.lastPathComponent) }
        }
    }
}
