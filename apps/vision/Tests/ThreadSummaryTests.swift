import Foundation
import Testing

@testable import BBVision

struct ThreadSummaryTests {
    private func bootstrap(_ threads: [String]) throws -> [ThreadSummary] {
        let json = """
            {"sections":[],"projects":[{"id":"proj_a","name":"App","threads":[\(threads.joined(separator: ","))]}],
             "personalProject":{"id":"proj_personal","name":"Personal","threads":[]}}
            """
        return try JSONDecoder().decode(SidebarBootstrap.self, from: Data(json.utf8)).summaries
            .flatMap(\.threads)
    }

    private func thread(
        _ id: String, status: String = "idle", pending: Bool = false, parent: String? = nil,
        read: Int? = 5, attention: Int = 5, updated: Int = 1
    ) -> String {
        """
        {"id":"\(id)","projectId":"proj_a","title":null,"titleFallback":"T \(id)",
         "parentThreadId":\(parent.map { "\"\($0)\"" } ?? "null"),"runtime":{"displayStatus":"\(status)"},
         "hasPendingInteraction":\(pending),"pinnedAt":null,"lastReadAt":\(read.map(String.init) ?? "null"),
         "latestAttentionAt":\(attention),"updatedAt":\(updated)}
        """
    }

    @Test func readsStates() throws {
        let threads = try bootstrap([
            thread("asks", status: "active", pending: true, updated: 9),
            thread("broken", status: "error", updated: 8),
            thread("busy", status: "active", updated: 7),
            thread("done", read: 1, attention: 2, updated: 6),
            thread("read", updated: 5),
        ])
        #expect(threads.map(\.state) == [.needsYou, .failed, .running, .unread, .idle])
        #expect(threads.first?.title == "T asks")
    }

    @Test func showsAChildOnlyWhenItNeedsThePerson() throws {
        let threads = try bootstrap([
            thread("child", status: "active", parent: "x"),
            thread("asking", pending: true, parent: "x"),
        ])
        #expect(threads.map(\.id) == ["asking"])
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
