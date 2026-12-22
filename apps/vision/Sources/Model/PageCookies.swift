import Foundation
import WebKit

/// The web pages' cookies, for the app's own requests.
///
/// WebKit keeps them in a process it pauses while no page is in sight, as on an
/// iPhone showing the list. Asking it then takes until a page shows again, so
/// whoever asks gets the cookies last seen after a short wait.
@MainActor
final class PageCookies {
    static let shared = PageCookies(
        read: { await WKWebsiteDataStore.default().httpCookieStore.allCookies() },
        write: { await WKWebsiteDataStore.default().httpCookieStore.setCookie($0) })

    private static let patience: Duration = .milliseconds(300)

    private let read: @MainActor () async -> [HTTPCookie]
    private let write: @MainActor (HTTPCookie) async -> Void
    private var known: [HTTPCookie]?
    private var reading: Task<Void, Never>?

    init(
        read: @escaping @MainActor () async -> [HTTPCookie],
        write: @escaping @MainActor (HTTPCookie) async -> Void
    ) {
        self.read = read
        self.write = write
    }

    func current() async -> [HTTPCookie] {
        let task = reading ?? Task {
            known = await read()
            reading = nil
        }
        reading = task
        await wait(for: task)
        return known ?? []
    }

    func add(_ cookie: HTTPCookie) async {
        known?.removeAll {
            $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path
        }
        known?.append(cookie)
        await wait(for: Task { await write(cookie) })
    }

    func forget(host: String) {
        known?.removeAll { $0.domain == host }
    }

    /// Waits as long as it takes only while there's nothing to fall back on.
    private func wait(for task: Task<Void, Never>) async {
        guard known != nil else { return await task.value }
        let (done, finish) = AsyncStream<Void>.makeStream()
        Task {
            await task.value
            finish.finish()
        }
        let deadline = Task {
            try? await Task.sleep(for: Self.patience)
            finish.finish()
        }
        for await _ in done {}
        deadline.cancel()
    }
}
