import Foundation
import Synchronization

/// Brings a film or a model straight to a file, so that it's never all in memory.
enum LargeFile {
    /// More than comes without being asked for.
    struct Waits: Error {
        /// How large it is, if the server says so.
        let bytes: Int?
    }

    static let most = 20_000_000

    /// - Parameter isAsked: whether the person wants it. Else a large one waits, and so does
    ///   any on a network where they save data.
    static func fetch(
        _ request: URLRequest, isAsked: Bool
    ) async throws -> (file: URL, type: String?) {
        var request = request
        // The server has all of it before it sends the first of it.
        request.timeoutInterval = 120
        if isAsked { return try await load(request, most: nil) }
        request.allowsConstrainedNetworkAccess = false
        do {
            return try await load(request, most: most)
        } catch let error as URLError where error.networkUnavailableReason == .constrained {
            // Only to see how large it is.
            request.allowsConstrainedNetworkAccess = true
            return try await load(request, most: 0)
        }
    }

    private static func load(
        _ request: URLRequest, most: Int?
    ) async throws -> (file: URL, type: String?) {
        let limit = most.map(Limit.init)
        do {
            let (file, response) = try await URLSession.shared.download(for: request, delegate: limit)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(status) else {
                try? FileManager.default.removeItem(at: file)
                throw ThreadBoard.RequestFailure(status: status)
            }
            return (file, response.mimeType)
        } catch {
            guard let excess = limit?.excess else { throw error }
            throw excess
        }
    }

    /// Ends a download as soon as it turns out to be larger than it may.
    private final class Limit: NSObject, URLSessionTaskDelegate {
        private struct State {
            var excess: Waits?
            var watch: NSKeyValueObservation?
        }

        private let most: Int
        private let state = Mutex(State())

        init(most: Int) { self.most = most }

        var excess: Waits? { state.withLock { $0.excess } }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            let watch = task.observe(\.countOfBytesReceived) { [weak self] task, _ in self?.look(at: task) }
            state.withLock { [watch = Watch(watch)] in $0.watch = watch.observation }
        }

        private struct Watch: @unchecked Sendable {
            let observation: NSKeyValueObservation
            init(_ observation: NSKeyValueObservation) { self.observation = observation }
        }

        private func look(at task: URLSessionTask) {
            let (expected, received) = (Int(task.countOfBytesExpectedToReceive), Int(task.countOfBytesReceived))
            guard received > 0, max(expected, received) > most else { return }
            state.withLock { $0.excess = Waits(bytes: expected > 0 ? expected : nil) }
            task.cancel()
        }
    }
}
