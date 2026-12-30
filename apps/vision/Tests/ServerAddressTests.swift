import Foundation
import Testing

@testable import BBVision

struct ServerAddressTests {
    @Test(arguments: [
        ("https://BB.example.com/", "https://bb.example.com"),
        (" http://192.168.1.20:18524/ ", "http://192.168.1.20:18524"),
        ("http://studio.local/bb/", "http://studio.local/bb"),
        ("http://localhost:3000?x=1#y", "http://localhost:3000"),
    ])
    func acceptsAddresses(input: String, expected: String) throws {
        #expect(try ServerAddress.validateDirect(input).get().absoluteString == expected)
    }

    @Test(arguments: [
        "", "bb.example.com", "ftp://bb.example.com", "javascript://x", "http://bb.example.com",
        "http://1.2.3.4.example.com",
    ])
    func refusesAddresses(input: String) {
        #expect(throws: ServerAddress.Problem.self) {
            try ServerAddress.validateDirect(input).get()
        }
    }

    @Test func recognizesItsOwnPages() throws {
        let server = try #require(URL(string: "https://bee.getbb.app"))
        func isPage(_ url: String) -> Bool {
            ServerAddress.isPage(URL(string: url)!, of: server)
        }
        #expect(isPage("https://bee.getbb.app/threads/a"))
        #expect(isPage("https://bee.getbb.app:443/"))
        #expect(!isPage("https://bee.getbb.app.evil.com/"))
        #expect(!isPage("https://wasp.getbb.app/"))
        #expect(!isPage("http://bee.getbb.app/"))
    }

    @Test func keepsPathsInsideAPrefix() throws {
        let server = try #require(URL(string: "https://host.example/bb"))
        #expect(
            ServerAddress.pagePath(URL(string: "https://host.example/bb/threads/a?x=1")!, of: server)
                == "/threads/a?x=1")
        #expect(ServerAddress.pagePath(URL(string: "https://host.example/bbq")!, of: server) == nil)
        #expect(
            ServerAddress.pageURL(server: server, path: "/threads/a")?.absoluteString
                == "https://host.example/bb/threads/a")
    }

    @Test func readsThreadsFromPaths() {
        #expect(
            ThreadReference(profileID: "p", path: "/projects/proj_a/threads/thr_b?x=1")
                == ThreadReference(profileID: "p", threadID: "thr_b", projectID: "proj_a"))
        #expect(ThreadReference(profileID: "p", path: "/threads/thr_b")?.path == "/threads/thr_b")
        #expect(ThreadReference(profileID: "p", path: "/settings/general") == nil)
        #expect(
            ThreadReference(profileID: "p", threadID: "t", projectID: "proj_personal").path
                == "/threads/t")
    }

    @MainActor @Test func readsLinks() {
        func link(_ text: String) -> AppModel.Link? {
            AppModel.link(URL(string: text)!, on: "p")
        }
        #expect(link("bbvision://threads/thr_a?x=1") == .page(path: "/threads/thr_a?x=1"))
        #expect(
            link("bbvision://window/projects/p/threads/t") == .thread(path: "/projects/p/threads/t"))
        #expect(link(AppLink.projects.absoluteString) == .visit(.tab(.projects)))
        #expect(link(AppLink.inbox.absoluteString) == .visit(.tab(.inbox)))
        #expect(link(AppLink.work.absoluteString) == .visit(.tab(.work)))
        #expect(link(AppLink.thread("thr_a").absoluteString) == .page(path: "/threads/thr_a"))
        let entry = Attention.Entry(
            id: "card:a&b", kind: .question, threadID: "thr_a", projectID: "proj_a",
            title: "Harbor", since: .now, text: "Which one?")
        #expect(
            link(AppLink.inbox(entry).absoluteString)
                == .visit(
                    .inbox(
                        first: .init(profileID: "p", threadID: "thr_a", projectID: "proj_a"),
                        entry: "card:a&b")))
        #expect(
            link("bbvision://pair?code=abcd")
                == .pair(ConnectPairing(code: "ABCD", base: ConnectPairing.defaultBase)))
        #expect(link("https://example.com/threads/a") == nil)
        #expect(link("bbvision://window//evil.com") == nil)

        // As in the web app's addresses.
        #expect(link("bb://threads/thr_a") == .page(path: "/threads/thr_a"))
        #expect(link("BB://threads/thr_a#msg=42") == .page(path: "/threads/thr_a", message: 42))
        #expect(
            link("bb://projects/proj_a/threads/thr_b") == .page(path: "/projects/proj_a/threads/thr_b"))
        #expect(link("bb://projects/") == .visit(.tab(.projects)))
        #expect(link("bb://") == nil)
        // As in the official app.
        #expect(
            link("bb://connect?code=abcd")
                == .pair(ConnectPairing(code: "ABCD", base: ConnectPairing.defaultBase)))
    }
}
