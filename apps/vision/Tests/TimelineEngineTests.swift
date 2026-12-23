import Foundation
import Testing

@testable import BBVision

/// The bundled engine, and whether the app understands what it says.
struct TimelineEngineTests {
    private static func row(_ seq: Int, _ rest: String) -> String {
        """
        {"id":"row-\(seq)","threadId":"thr_a","turnId":"t1","sourceSeqStart":\(seq),
         "sourceSeqEnd":\(seq),"startedAt":\(seq)000,"createdAt":\(seq)000,\(rest)}
        """
    }

    private static let rows = [
        row(
            1,
            """
            "kind":"conversation","role":"user","messageSeq":1,"text":"Look at @file:a.ts",
            "mentions":[],"attachments":null,"initiator":"user","senderThreadId":null,
            "systemMessageKind":"unlabeled","systemMessageSubject":null,
            "turnRequest":{"isGrouped":false,"kind":"message","status":"accepted"}
            """),
        row(
            2,
            """
            "kind":"work","workKind":"command","status":"completed","callId":"c2","command":"ls",
            "description":null,"cwd":"/demo","source":null,"output":"a.ts\\n","exitCode":0,
            "completedAt":2500,"approvalStatus":null,"activityIntents":[]
            """),
        row(
            3,
            """
            "kind":"conversation","role":"assistant","messageSeq":3,"text":"It's **there**.",
            "attachments":null,"turnRequest":null
            """),
    ]

    private static func timeline(_ rows: [String], maxSeq: Int) -> String {
        """
        {"maxSeq":\(maxSeq),"rows":[\(rows.joined(separator: ","))],"contextBoundarySeq":null,
         "completedTurnDisplay":"flat","activePromptMode":null,"activeThinking":null,
         "activeWorkflows":[],"activeBackgroundCommands":[],"pendingSteers":[],
         "pendingTodos":null,"extensionStates":{},"providerCommands":[],"sessionOptions":null,"modelFallback":null,
         "contextWindowUsage":null,"tag":"tag-\(maxSeq)",
         "timelinePage":{"returnedSegmentCount":1,"olderCursor":null,"historySnapshot":null,
         "olderRowsSourceSeqEnd":null}}
        """
    }

    private func started() async throws -> TimelineEngine {
        let engine = try TimelineEngine()
        try await engine.setThread(
            .init(
                id: "thr_a", status: "idle", displayStatus: "idle", hasPendingInteraction: false,
                updatedAt: 1, lastReadAt: nil, latestAttentionAt: 0, activeTurnDisplay: "rows"))
        #expect(try await engine.receive(Self.timeline(Self.rows, maxSeq: 3)) == .applied)
        return engine
    }

    @Test func showsWhatTheServerSays() async throws {
        let engine = try await started()
        let update = try await engine.render()
        #expect(update.order == ["row-1", "row-2", "row-3"])
        guard case .message(let question) = update.rows[0], case .activity(let step) = update.rows[1],
            case .answer(let answer) = update.rows[2]
        else {
            Issue.record("\(update.rows)")
            return
        }
        #expect(question.text.source.contains("a.ts"))
        #expect(step.isExpandable && !step.isOpen && step.bodies.isEmpty)
        #expect(step.title.plain.contains("ls"))
        #expect(answer.text.source == "It's **there**.")
        #expect(try await engine.tag() == "tag-3")
    }

    @Test func opensAStep() async throws {
        let engine = try await started()
        _ = try await engine.render()
        try await engine.setOpen("row-2", true)
        let update = try await engine.render()
        #expect(update.order == nil)
        guard case .activity(let step) = try #require(update.rows.first),
            case .command(let command) = try #require(step.bodies.first)
        else {
            Issue.record("\(update.rows)")
            return
        }
        #expect(update.rows.count == 1)
        #expect(command.output == "a.ts\n")
        #expect(command.exitCode == 0)
    }

    @Test func understandsEveryKindOfContent() throws {
        let bodies = """
            [{"kind":"command","command":"ls","source":null,"output":"","exitCode":null,"note":null},
             {"kind":"tool","detail":null,"name":"Read","arguments":[{"name":"path","value":"a"}],
              "output":"","note":"Denied"},
             {"kind":"diff","path":"a.ts","diff":"+a","stderr":null},
             {"kind":"image","path":"/tmp/a.png","error":null},
             {"kind":"steps","detail":null,"explanation":"Why",
              "steps":[{"text":"One","status":"active"}]},
             {"kind":"answers","items":[{"question":"Which?","answer":null}]},
             {"kind":"agents","detail":null,"error":null,"phases":[{"title":"Find",
              "agents":[{"id":1,"label":"A","state":"running","detail":null}]}]},
             {"kind":"code","text":"x"},
             {"kind":"markdown","text":"*x*","isQuiet":true}]
            """
        let decoded = try JSONDecoder().decode([ActivityBody].self, from: Data(bodies.utf8))
        #expect(decoded.count == 9)
        let notes = """
            [{"kind":"text","text":"Failed","isBad":true},{"kind":"since","startedAt":1000},
             {"kind":"diff","added":3,"removed":1}]
            """
        #expect(
            try JSONDecoder().decode([TimelineTitle.Note].self, from: Data(notes.utf8)) == [
                .text("Failed", isBad: true), .since(Date(timeIntervalSince1970: 1)),
                .diff(added: 3, removed: 1),
            ])
    }
}
