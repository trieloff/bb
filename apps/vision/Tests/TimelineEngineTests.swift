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

    private static func timeline(
        _ rows: [String], maxSeq: Int, todos: String = "null", commands: String = ""
    ) -> String {
        """
        {"maxSeq":\(maxSeq),"rows":[\(rows.joined(separator: ","))],"contextBoundarySeq":null,
         "completedTurnDisplay":"flat","activePromptMode":null,"activeThinking":null,
         "activeWorkflows":[],"activeBackgroundCommands":[\(commands)],"pendingSteers":[],
         "pendingTodos":\(todos),"extensionStates":{},"providerCommands":[],"sessionOptions":null,"modelFallback":null,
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
                updatedAt: 1, statusChangedAt: nil, lastReadAt: nil, latestAttentionAt: 0))
        #expect(try await engine.receive(Self.timeline(Self.rows, maxSeq: 3)) == .applied)
        return engine
    }

    @Test func learnsWhatAPluginSent() async throws {
        let engine = try await started()
        #expect(try await engine.originsQuery()?["afterSeq"] == "0")
        try await engine.addOrigins(#"[{"seq":1,"data":{"originPluginId":"night-report"}}]"#)
        #expect(try await engine.originsQuery() == nil)
        guard case .notice(let notice) = try await engine.render().rows.first else {
            Issue.record("It's the person's own")
            return
        }
        #expect(notice.sort == .automation && notice.title.plain == "Night report")
    }

    @Test func showsWhatTheServerSays() async throws {
        let engine = try await started()
        let update = try await engine.render()
        #expect(update.order == ["row-1", "run:row-2", "row-3"])
        guard case .message(let question) = update.rows[0], case .run(let run) = update.rows[1],
            case .answer(let answer) = update.rows[2]
        else {
            Issue.record("\(update.rows)")
            return
        }
        #expect(question.text.source.contains("a.ts"))
        #expect(!run.isLive && run.pictures.isEmpty)
        #expect(run.calls.map(\.title) == ["ls"])
        #expect(run.calls.map(\.state) == [.done])
        #expect(answer.text.source == "It's **there**.")
        #expect(try await engine.tag() == "tag-3")
    }

    @Test func gathersWhatWorkersWriteBelowWhereThePersonLeftOff() async throws {
        func letter(_ seq: Int) -> String {
            Self.row(
                seq,
                """
                "kind":"conversation","role":"user","messageSeq":\(seq),"text":"Done with \(seq)",
                "mentions":[],"attachments":null,"initiator":"agent","senderThreadId":"thr_w\(seq)",
                "systemMessageKind":"unlabeled","systemMessageSubject":null,
                "turnRequest":{"isGrouped":false,"kind":"message","status":"accepted"}
                """)
        }
        let engine = try TimelineEngine()
        try await engine.setThread(
            .init(
                id: "thr_a", status: "idle", displayStatus: "idle", hasPendingInteraction: false,
                updatedAt: 1, statusChangedAt: nil, lastReadAt: 3000, latestAttentionAt: 5000))
        _ = try await engine.receive(Self.timeline(Self.rows + [letter(4), letter(5)], maxSeq: 5))
        let update = try await engine.render()
        guard case .divider(_, let since) = update.rows[3], case .mail(let mail) = update.rows[4] else {
            Issue.record("\(update.rows)")
            return
        }
        #expect(since == Date(timeIntervalSince1970: 3))
        #expect(mail.messages.map(\.from?.threadId) == ["thr_w4", "thr_w5"])
        #expect(mail.messages.allSatisfy { $0.sort == .letter })
        #expect(try await engine.reveal(5).rowId == mail.id)
    }

    @Test func tellsOfWorkOnlyWhenItChanges() async throws {
        let engine = try await started()
        #expect(try await engine.render().work == nil)
        let todos = """
            {"sourceSeq":4,"updatedAt":1,"items":[
             {"id":"a","text":"Read","status":"completed"},{"id":"b","text":"Write","status":"in_progress"}]}
            """
        let command = Self.row(
            4,
            """
            "kind":"work","workKind":"workflow","status":"pending","itemId":"item","taskType":"local_bash",
            "workflowName":null,"description":"Serve","model":null,"taskStatus":"running","stoppable":true,
            "workflow":null,"usage":null,"summary":null,"error":null,"script":null,"completedAt":null
            """)
        let busy = Self.timeline(Self.rows, maxSeq: 4, todos: todos, commands: command)
        #expect(try await engine.receive(busy) == .applied)
        let work = try #require(try await engine.render().work)
        #expect(work.map(\.id) == [.todos, .jobs])
        #expect(work.map(\.label) == ["1/2 complete", "1 command"])
        #expect(work[1].items.map(\.stopId) == ["item"])
        guard case .steps(let steps) = work[0].items[0].bodies.first else {
            Issue.record("\(work[0])")
            return
        }
        #expect(steps.steps.map(\.text) == ["Write", "Read"])
        #expect(try await engine.render().work == nil)
    }

    @Test func readsWhatTheContextIsMadeOf() throws {
        let usage = try JSONDecoder().decode(
            ContextUsage.self,
            from: Data(
                """
                {"estimated":true,"modelContextWindow":200000,"usedTokens":170000,
                 "cost":{"amount":0.0421,"currency":"USD"},
                 "snapshot":{"capturedAt":"2026-01-01T00:00:00Z","categories":[
                  {"id":"m","label":"Messages","kind":"used","tokens":150000,
                   "entries":[{"id":"e","label":"Answers","tokens":9000}]},
                  {"id":"f","label":"Free","kind":"free","tokens":30000,"entries":[]},
                  {"id":"t","label":"Tools","kind":"deferred","tokens":5000,"entries":[]}]}}
                """.utf8))
        #expect(usage.share == 0.85)
        #expect(usage.categories(.used).map(\.label) == ["Messages"])
        #expect(usage.categories(.free, .reserved).map(\.id) == ["f"])
        // Written as in the device's region.
        #expect(usage.cost?.text.contains("0421") == true)
    }

    @Test func understandsWhatAgentsAsk() async throws {
        let asks = try await TimelineEngine().asks(
            """
            [{"id":"i1","threadId":"thr_a","turnId":"t1","status":"pending","statusReason":null,
              "origin":{"kind":"provider","providerId":"codex","providerThreadId":"p",
                "providerRequestId":"r"},
              "createdAt":1,"resolvedAt":null,"resolution":null,
              "payload":{"kind":"user_question","questions":[
                {"id":"a","prompt":"Which?","multiSelect":true,"allowFreeText":false,
                 "required":false,"options":[{"label":"One (Recommended)","value":"1"}]}]}},
             {"id":"i2","threadId":"thr_a","turnId":"t1","status":"pending","statusReason":null,
              "origin":{"kind":"provider","providerId":"codex","providerThreadId":"p",
                "providerRequestId":"r"},
              "createdAt":2,"resolvedAt":null,"resolution":null,
              "payload":{"kind":"approval","reason":null,"availableDecisions":["allow_once","deny"],
                "subject":{"kind":"plan","itemId":"p","plan":"1. Start","planFilePath":null}}}]
            """)
        guard case .questions(let inquiry) = asks.first, case .plan(let plan) = asks.last else {
            Issue.record("\(asks)")
            return
        }
        #expect(inquiry.questions.first?.options.first?.title == "One")
        #expect(inquiry.questions.first?.isRequired == false)
        #expect(plan.choices.map { $0.words(forPlan: true) } == [.startPlan, .changePlan])
        #expect(plan.choices.first?.resolution.contains("allow_once") == true)
    }

    @Test func takesTheFormForSecretsIfItKnowsIt() async throws {
        func ask(_ destination: String) async throws -> ThreadAsk? {
            try await TimelineEngine().asks(
                """
                [{"id":"i1","threadId":"thr_a","turnId":null,"status":"pending","statusReason":null,
                  "origin":{"kind":"plugin","pluginId":"secrets","rendererId":"secret-request"},
                  "createdAt":1,"resolvedAt":null,"resolution":null,
                  "payload":{"kind":"plugin","title":"Add secrets","data":{"purpose":null,
                    "destination":{"kind":"\(destination)","path":"/a/.env","machine":"studio"},
                    "fields":[{"name":"KEY","description":"A key"}]}}}]
                """
            ).first
        }
        guard case .secrets(let secrets) = try await ask("dotenv") else {
            Issue.record("The app leaves the form to the page")
            return
        }
        #expect(secrets.form.destination.machine == "studio")
        #expect(secrets.form.fields.map(\.description) == ["A key"])
        #expect(try await ask("vault") == .page(id: "i1"))
    }

    /// Nothing but their places names them there.
    @Test func asksWhatCodexAsksInAFormOfItsOwn() async throws {
        func ask(_ question: String) async throws -> ThreadAsk? {
            try await TimelineEngine().asks(
                """
                [{"id":"i1","threadId":"thr_a","turnId":null,"status":"pending","statusReason":null,
                  "origin":{"kind":"plugin","pluginId":"provider-codex","rendererId":"async-question"},
                  "createdAt":1,"resolvedAt":null,"resolution":null,
                  "payload":{"kind":"plugin","title":"Which?","data":{"questions":[\(question)]}}}]
                """
            ).first
        }
        guard case .questions(let inquiry) = try await ask(#"{"title":"Which?","options":["One","Two"]}"#) else {
            Issue.record("The app leaves the question to the page")
            return
        }
        #expect(inquiry.isDeclinable && !inquiry.isAnswered)
        let question = try #require(inquiry.questions.first)
        #expect(question.id == "question-1" && question.prompt == "Which?" && question.allowFreeText)
        #expect(question.options.map(\.value) == ["option-1", "option-2"])
        #expect(question.options.map(\.label) == ["One", "Two"])
        let answer = ThreadAsk.resolution(["question-1": .init(selected: ["option-2"])], forPlugin: true)
        #expect(answer.map { String(decoding: $0, as: UTF8.self) }
            == #"{"value":{"answers":{"question-1":{"selected":["option-2"]}}}}"#)

        guard case .questions(let open) = try await ask(#"{"title":"Why?","options":null}"#) else {
            Issue.record("The app leaves the open question to the page")
            return
        }
        #expect(open.questions.first?.options.isEmpty == true)
        #expect(try await ask(#"{"text":"Which?"}"#) == .page(id: "i1"))
    }

    /// What an option looks like is only in the page.
    @Test(arguments: [false, true])
    func asksWhatThePluginForQuestionsAsks(hasPreview: Bool) async throws {
        let preview = hasPreview ? #","preview":"+---+\n|   |\n+---+""# : ""
        let ask = try await TimelineEngine().asks(
            """
            [{"id":"i1","threadId":"thr_a","turnId":"t1","status":"pending","statusReason":null,
              "origin":{"kind":"plugin","pluginId":"ask-user-question","rendererId":"ask-user-question"},
              "createdAt":1,"resolvedAt":null,"resolution":null,
              "payload":{"kind":"plugin","title":"Pages","data":{"questions":[{"id":"pages",
                "prompt":"Which pages?","shortLabel":"Pages","multiSelect":true,"allowFreeText":true,
                "options":[{"value":"o1","label":"Home","description":"The start"\(preview)},
                           {"value":"o2","label":"Cart"}]}]}}}]
            """
        ).first
        guard !hasPreview else {
            #expect(ask == .page(id: "i1"))
            return
        }
        guard case .questions(let inquiry) = ask, let question = inquiry.questions.first else {
            Issue.record("The app leaves the question to the page")
            return
        }
        #expect(inquiry.isDeclinable && question.id == "pages" && question.multiSelect)
        #expect(question.options.map(\.description) == ["The start", nil])
        let answer = ThreadAsk.resolution(["pages": .init(selected: ["o1", "o2"])], forPlugin: true)
        #expect(answer.map { String(decoding: $0, as: UTF8.self) }
            == #"{"value":{"answers":{"pages":{"selected":["o1","o2"]}}}}"#)
    }

    @Test func understandsAndEditsTheQueue() async throws {
        let engine = try TimelineEngine()
        let json = """
            [{"id":"q1","origin":null,"originPluginId":null,"initiator":"user","senderThreadId":null,
              "threadId":"thr_a","content":[{"type":"text","text":"Then test","mentions":[]}],
              "model":"m","reasoningLevel":"medium","permissionMode":"full","serviceTier":"default",
              "groupWithNext":false,"sendAt":1800000000000,"state":"queued",
              "waitingOn":{"kind":"time"},"failureReason":null,"payload":{"kind":"inline"},
              "systemNotice":null,"editable":true,"createdAt":1,"updatedAt":7}]
            """
        let queue = try await engine.queue(json, status: "active")
        let message = try #require(queue.first)
        #expect(message.text == "Then test" && message.isOwn && message.canSend)
        #expect(message.caption() == message.date?.when(from: .now, in: .sentence).capitalizedFirst)
        let edit = try #require(try await engine.editing("q1", in: json, to: "Then lint"))
        #expect(edit.contains("Then lint") && edit.contains("\"expectedUpdatedAt\":7"))
        #expect(try await engine.editing("gone", in: json, to: "Then lint") == nil)
    }

    @Test func opensACall() async throws {
        let engine = try await started()
        _ = try await engine.render()
        let content = try #require(try await engine.call("row-2", isWhole: true))
        #expect(content.body == .command(.init(command: "ls", output: "a.ts\n", note: nil)))
        #expect(content.requests.isEmpty && content.thoughts.isEmpty)
        #expect(try await engine.call("gone", isWhole: true)?.body == nil)
    }

    @Test func understandsEveryKindOfContent() throws {
        let bodies = """
            [{"kind":"tool","detail":null,"name":"Read","arguments":[{"name":"path","value":"a"}],
              "output":"","note":"Denied"},
             {"kind":"steps","detail":null,"explanation":"Why",
              "steps":[{"text":"One","status":"active"}]},
             {"kind":"answers","items":[{"question":"Which?","answer":null}]},
             {"kind":"agents","detail":null,"error":null,"phases":[{"title":"Find",
              "agents":[{"id":1,"label":"A","state":"running","detail":null}]}]},
             {"kind":"code","text":"x"},
             {"kind":"markdown","text":"*x*","isQuiet":true}]
            """
        let decoded = try JSONDecoder().decode([ActivityBody].self, from: Data(bodies.utf8))
        #expect(decoded.count == 6)
        let ofCalls = """
            [{"kind":"command","command":"ls","output":"","note":null},
             {"kind":"diff","diff":"+a","stderr":null},{"kind":"text","text":"x"},
             {"kind":"tool","detail":null,"name":"Read","arguments":[],"output":"","note":null},
             {"kind":"steps","detail":null,"explanation":null,"steps":[]}]
            """
        #expect(try JSONDecoder().decode([CallBody].self, from: Data(ofCalls.utf8)).count == 5)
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
