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

    @Test func knowsWhereAProjectsCodeIs() throws {
        func project(_ remote: String) throws -> ProjectSummary? {
            let json = """
                {"projects":[{"id":"a","name":"App","gitRemoteUrl":\(remote),"createdAt":3000,"threads":[],
                  "sources":[{"path":"/old"},{"path":"/home/dev/app","isDefault":true}]}],
                 "personalProject":{"id":"proj_personal","name":"Personal","threads":[]}}
                """
            return try JSONDecoder().decode(SidebarBootstrap.self, from: Data(json.utf8))
                .summaries(at: .now).last
        }
        for remote in ["https://github.com/acme/app.git", "git@github.com:acme/app.git", "https://git.acme.test/acme/app"] {
            #expect(try project("\"\(remote)\"")?.repository == "acme/app")
        }
        let own = try project("null")
        #expect(own?.repository == nil && own?.folder == "/home/dev/app")
        #expect(own?.usedAt == Date(timeIntervalSince1970: 3))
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

    @Test func tellsHowLongWhileItGoesOnAndWhenItsOver() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var thread = try #require(try bootstrap([thread("a")]).first)
        thread.attentionAt = now - 3 * 60
        thread.statusChangedAt = now - 48 * 60
        thread.state = .running
        #expect(thread.time(at: now) == "48 min")
        thread.state = .needsYou
        #expect(thread.time(at: now) == "3 min")
        thread.state = .unread
        #expect(thread.time(at: now) == thread.attentionAt.when(from: now))
        thread.archivedAt = now - 2 * 86_400
        #expect(thread.time(at: now) == thread.archivedAt?.when(from: now))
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
        #expect(request(.setCoordinator(false)).hasSuffix(#""value":"off"}"#))
        #expect(
            ThreadBoard.archivedIDs(Data(#"{"ok":true,"archivedThreadIds":["a","b"]}"#.utf8))
                == ["a", "b"])
    }
}
