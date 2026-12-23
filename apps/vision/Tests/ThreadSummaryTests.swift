import Foundation
import Testing

@testable import BBVision

struct ThreadSummaryTests {
    private func bootstrap(_ threads: [String]) throws -> [ThreadSummary] {
        let json = """
            {"sections":[],"projects":[{"id":"proj_a","name":"App","threads":[\(threads.joined(separator: ","))]}],
             "personalProject":{"id":"proj_personal","name":"Personal","threads":[]}}
            """
        return try JSONDecoder().decode(SidebarBootstrap.self, from: Data(json.utf8))
            .summaries(at: Date(milliseconds: 100)).flatMap(\.threads)
    }

    private func thread(
        _ id: String, status: String = "idle", pending: Bool = false, parent: String? = nil,
        read: Int? = 5, attention: Int = 5, updated: Int = 1, more: String = ""
    ) -> String {
        """
        {\(more)"id":"\(id)","projectId":"proj_a","title":null,"titleFallback":"T \(id)",
         "parentThreadId":\(parent.map { "\"\($0)\"" } ?? "null"),"runtime":{"displayStatus":"\(status)"},
         "hasPendingInteraction":\(pending),"pinnedAt":null,"lastReadAt":\(read.map(String.init) ?? "null"),
         "latestAttentionAt":\(attention),"updatedAt":\(updated)}
        """
    }

    @Test func readsStates() throws {
        let threads = try bootstrap([
            thread("asks", status: "active", pending: true, updated: 9),
            thread("broken", status: "error", read: 1, updated: 8),
            thread("busy", status: "active", updated: 7),
            thread("done", read: 1, attention: 2, updated: 6),
            thread("read", updated: 5),
        ])
        #expect(threads.map(\.state) == [.needsYou, .failed, .running, .unread, .idle])
        #expect(threads.first?.title == "T asks")
        #expect(try bootstrap([thread("seen", status: "error")]).first?.state == .idle)
    }

    @Test func countsWhatRunsInTheBackground() throws {
        func state(_ activity: String, since: Int) throws -> ThreadSummary.State? {
            let more = #""activity":{\#(activity)},"statusChangedAt":\#(since),"#
            return try bootstrap([thread("a", more: more)]).first?.state
        }
        #expect(try state(#""activeWorkflowCount":1"#, since: -9_000_000) == .running)
        #expect(try state(#""activeBackgroundAgentCount":1"#, since: 0) == .running)
        #expect(try state(#""activeBackgroundCommandCount":1"#, since: 0) == .running)
        // A server left running for an hour isn't work.
        #expect(try state(#""activeBackgroundCommandCount":1"#, since: -3_600_000) == .idle)
        #expect(try state(#""activeWorkflowCount":0"#, since: 0) == .idle)
    }

    @Test func knowsWhereAThreadComesFrom() throws {
        let threads = try bootstrap([
            thread("child", status: "active", parent: "x"),
            thread("asking", pending: true, parent: "x"),
            thread("fork", status: "active", parent: "x", more: #""originKind":"fork","#),
        ])
        #expect(threads.map(\.familyID) == ["x", "x", nil])
        // A child reports to its parent, unless it needs the person.
        #expect(threads.map(\.isLive) == [false, true, true])
    }

    @Test func tellsTimeBriefly() {
        let now = Date(timeIntervalSince1970: 10_000_000)
        #expect((now - 30).age(at: now) == "now")
        #expect((now - 59 * 60).age(at: now) == "59m")
        #expect((now - 23.9 * 3600).age(at: now) == "23h")
        #expect((now - 6 * 86400).age(at: now) == "6d")
        #expect((now - 15 * 86400).age(at: now) == "2w")
        #expect((now + 61).countdown(from: now) == "2m")
        #expect((now + 31.5 * 3600).countdown(from: now) == "32h")
        #expect((now + 60 * 3600).countdown(from: now) == "2d")
    }

    /// The routes and bodies in packages/server-contract/src/public-api.ts.
    @Test func asksTheServerForEachChange() throws {
        func request(_ action: ThreadBoard.Action) -> String {
            let request = ThreadBoard.request(action, threadID: "thr_a")
            let body = request.body.map { " " + String(decoding: $0, as: UTF8.self) } ?? ""
            return "\(request.method) \(request.path)\(body)"
        }
        #expect(request(.markRead) == "POST threads/thr_a/read")
        #expect(request(.markUnread) == "POST threads/thr_a/unread")
        #expect(request(.pin) == "POST threads/thr_a/pin")
        #expect(request(.unpin) == "POST threads/thr_a/unpin")
        #expect(request(.archive) == "POST threads/thr_a/archive-all")
        #expect(request(.unarchive) == "POST threads/thr_a/unarchive")
        #expect(request(.regenerateTitle) == "POST threads/thr_a/title/regenerate")
        #expect(request(.rename("New")) == #"PATCH threads/thr_a {"title":"New"}"#)
        #expect(request(.delete) == #"DELETE threads/thr_a {"childThreadsConfirmed":true}"#)
        let plugin = "POST plugins/decisions/rpc"
        #expect(request(.wake) == #"\#(plugin)/unsnooze {"threadId":"thr_a"}"#)
        #expect(
            request(.snooze(until: Date(milliseconds: 1500)))
                == #"\#(plugin)/snooze {"snoozedUntil":1500,"threadId":"thr_a"}"#)
        #expect(
            request(.quickSnooze(projectID: "p", pullRequest: nil))
                == #"\#(plugin)/quickSnooze {"projectId":"p","threadId":"thr_a"}"#)
        #expect(
            request(.quickSnooze(projectID: "p", pullRequest: URL(string: "https://x.test/1")))
                == #"\#(plugin)/quickSnooze {"projectId":"p","pullRequestUrl":"https://x.test/1","threadId":"thr_a"}"#
        )
        #expect(
            request(.setCoordinator(true))
                == #"\#(plugin)/setCoordinator {"threadId":"thr_a","value":"on"}"#)
        #expect(
            ThreadBoard.archivedIDs(Data(#"{"ok":true,"archivedThreadIds":["a","b"]}"#.utf8))
                == ["a", "b"])
    }

    #if os(visionOS)
        @MainActor @Test func placesEveryAgentInsideTheVolume() {
            for count in 1...8 {
                let places = (0..<count).map { AgentsScene.position($0, of: count) }
                #expect(Set(places).count == count)
                #expect(places.allSatisfy { abs($0.x) + 0.07 <= 0.38 && abs($0.y) <= 0.21 })
            }
        }
    #endif
}
