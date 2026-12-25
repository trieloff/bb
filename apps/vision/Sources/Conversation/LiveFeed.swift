import Foundation
import Synchronization

/// The server's live connection, as the page has one: it says what changes in
/// a thread as it happens, and sends the timeline's changes along.
struct LiveFeed {
    enum Event: Sendable {
        /// Connected, perhaps again: what happened before then is not known.
        case connected
        /// Broken off, and not for a moment only.
        case lost
        case message(String)
    }

    /// The time between two attempts, which the person can cut short.
    @MainActor
    final class Pause {
        private var sleep: Task<Void, Never>?

        fileprivate func last(_ time: Duration) async {
            let sleep = Task { _ = try? await Task.sleep(for: time) }
            self.sleep = sleep
            await withTaskCancellationHandler {
                await sleep.value
            } onCancel: {
                sleep.cancel()
            }
        }

        func end() { sleep?.cancel() }
    }

    private struct Target: Encodable {
        let kind, threadId: String
        var deferContent: Bool?

        private enum Key: CodingKey { case kind, threadId, deferContent, segmentLimit }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Key.self)
            try values.encode(kind, forKey: .kind)
            try values.encode(threadId, forKey: .threadId)
            guard let deferContent else { return }
            try values.encode(deferContent, forKey: .deferContent)
            try values.encodeNil(forKey: .segmentLimit)
        }
    }

    private struct Subscription: Encodable {
        let type = "subscribe"
        let targets: [Target]
    }

    private static let heartbeat = Duration.seconds(25)
    /// How long the server may take to answer that.
    private static let patience = Duration.seconds(8)
    private static let longestPause = 15.0

    static func subscription(threadID: String) -> String {
        let subscription = Subscription(targets: [
            Target(kind: "thread-timeline", threadId: threadID, deferContent: true),
            Target(kind: "thread-detail", threadId: threadID),
        ])
        let data = try? JSONEncoder().encode(subscription)
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// Goes on until the caller stops, connecting again when it breaks off.
    @MainActor
    static func events(
        _ session: ServerSession, threadID: String, pause: Pause = Pause()
    ) -> AsyncStream<Event> {
        AsyncStream { continuation in
            let task = Task {
                var failures = 0
                while !Task.isCancelled {
                    await session.prepare()
                    let start = ContinuousClock.now
                    try? await listen(session, threadID, continuation)
                    failures = .now - start > .seconds(30) ? 1 : failures + 1
                    if failures > 2 { continuation.yield(.lost) }
                    let time = min(longestPause, pow(2, Double(failures - 1)) / 2)
                    await pause.last(.seconds(time * .random(in: 0.7...1)))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    @MainActor
    private static func listen(
        _ session: ServerSession, _ threadID: String,
        _ continuation: AsyncStream<Event>.Continuation
    ) async throws {
        guard var address = URLComponents(url: session.profile.serverURL, resolvingAgainstBaseURL: false)
        else { return }
        address.scheme = address.scheme == "https" ? "wss" : "ws"
        address.path = "/ws"
        guard let url = address.url else { return }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        if let cookies = await session.cookieHeader() {
            request.setValue(cookies, forHTTPHeaderField: "cookie")
        }
        let socket = URLSession.shared.webSocketTask(with: request)
        socket.maximumMessageSize = 64 << 20
        socket.resume()
        try await withTaskCancellationHandler {
            defer { socket.cancel(with: .goingAway, reason: nil) }
            try await socket.send(.string(subscription(threadID: threadID)))
            continuation.yield(.connected)
            let heard = Mutex(ContinuousClock.now)
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    while true {
                        try await Task.sleep(for: heartbeat)
                        let asked = ContinuousClock.now
                        try await socket.send(.string(#"{"type":"ping"}"#))
                        try await Task.sleep(for: patience)
                        if heard.withLock({ $0 }) < asked { throw URLError(.networkConnectionLost) }
                    }
                }
                group.addTask {
                    while true {
                        let message = try await socket.receive()
                        heard.withLock { $0 = .now }
                        if case .string(let text) = message { continuation.yield(.message(text)) }
                    }
                }
                defer { group.cancelAll() }
                try await group.next()
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}
