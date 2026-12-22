import Foundation
import Testing

@testable import BBVision

@MainActor
struct PageCookiesTests {
    private func cookie(_ value: String) throws -> HTTPCookie {
        try #require(
            HTTPCookie(properties: [
                .name: "bbs", .value: value, .domain: "bb.example.test", .path: "/",
            ]))
    }

    /// On iPhone the list shows while WebKit has paused the page and its cookies.
    @Test(.timeLimit(.minutes(1)))
    func answersWhileWebKitIsPaused() async throws {
        let first = try cookie("first")
        var isPaused = false
        func pause() async {
            while isPaused { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let cookies = PageCookies(
            read: {
                await pause()
                return [first]
            },
            write: { _ in await pause() })
        #expect(await cookies.current().map(\.value) == ["first"])

        isPaused = true
        #expect(await cookies.current().map(\.value) == ["first"])
        await cookies.add(try cookie("renewed"))
        #expect(await cookies.current().map(\.value) == ["renewed"])
        cookies.forget(host: "bb.example.test")
        #expect(await cookies.current().isEmpty)
        isPaused = false
    }
}
