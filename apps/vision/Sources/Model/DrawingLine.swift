import SwiftUI
import Synchronization

/// Has the threads' textures drawn a few at a time, so that they give way to all a person waits
/// for: first what's behind the thread one reads, then what else is in view, and last what isn't,
/// which never has more than half of the places. What nobody waits for any more isn't begun. It
/// goes on while the main thread is busy, as it is when the app starts.
final class DrawingLine: Sendable {
    /// The most at a time, with cores left for everything else.
    static let most = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))

    /// Whether a view can be seen. It may have scrolled into view since it asked.
    final class Sight: Sendable {
        private let value: Mutex<Bool>
        init(isIn: Bool = true) { value = Mutex(isIn) }
        var isIn: Bool {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    private struct Waiter {
        let sight: Sight?
        let answer: CheckedContinuation<UIImage?, Never>
    }

    private struct Job {
        let isFirst: Bool
        let draw: @Sendable () async -> UIImage?
        var isBegun = false
        var waiters: [UUID: Waiter] = [:]

        /// The lowest goes first.
        var rank: Int {
            let isInView = waiters.values.contains { $0.sight?.isIn != false }
            return isInView ? isFirst ? 0 : 1 : 2
        }
    }

    private struct State {
        var jobs: [String: Job] = [:]
        /// Those not begun yet, the one that came first in front.
        var line: [String] = []
        /// How many are being drawn that weren't in view as they were begun.
        var unseen = 0

        /// What to begin now, if there's room.
        mutating func next(most: Int) -> (name: String, job: Job, isInView: Bool)? {
            guard jobs.count - line.count < most else { return nil }
            let ranks = line.map { jobs[$0]?.rank ?? 2 }
            guard let rank = ranks.min(), let index = ranks.firstIndex(of: rank),
                rank < 2 || unseen < max(1, most / 2)
            else { return nil }
            let name = line.remove(at: index)
            jobs[name]?.isBegun = true
            if rank == 2 { unseen += 1 }
            return jobs[name].map { (name, $0, rank < 2) }
        }
    }

    private let state = Mutex(State())
    private let most: Int

    init(most: Int = most) { self.most = most }

    /// How many aren't begun yet.
    var waiting: Int { state.withLock { $0.line.count } }

    /// - Parameters:
    ///   - name: one that several ask for is drawn once.
    ///   - isFirst: whether it goes before others in view.
    ///   - draw: also keeps the picture, as whoever asked may be gone by then.
    /// - Returns: nil if it can't be drawn, or whoever asked no longer needs it.
    nonisolated(nonsending) func draw(
        _ name: String, first isFirst: Bool = false, for sight: Sight?,
        _ draw: @escaping @Sendable () async -> UIImage?
    ) async -> UIImage? {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                state.withLock { state in
                    if state.jobs[name] == nil {
                        state.jobs[name] = Job(isFirst: isFirst, draw: draw)
                        state.line.append(name)
                    }
                    state.jobs[name]?.waiters[id] = Waiter(sight: sight, answer: answer)
                }
                // It may have been too early for the handler to find it.
                if Task.isCancelled { leave(name, id) }
                fill()
            }
        } onCancel: {
            leave(name, id)
        }
    }

    private func leave(_ name: String, _ id: UUID) {
        let waiter = state.withLock { state in
            let waiter = state.jobs[name]?.waiters.removeValue(forKey: id)
            if let job = state.jobs[name], job.waiters.isEmpty, !job.isBegun {
                state.jobs[name] = nil
                state.line.removeAll { $0 == name }
            }
            return waiter
        }
        waiter?.answer.resume(returning: nil)
    }

    private func fill() {
        while let next = state.withLock({ $0.next(most: most) }) {
            // Someone waits for what's in view. The rest gives way to everything.
            Task.detached(priority: next.isInView ? .userInitiated : .utility) { [self] in
                let image = await next.job.draw()
                let job = state.withLock { state in
                    if !next.isInView { state.unseen -= 1 }
                    return state.jobs.removeValue(forKey: next.name)
                }
                job?.waiters.values.forEach { $0.answer.resume(returning: image) }
                fill()
            }
        }
    }

    /// How finely to draw for a screen. In a debug build it takes 40 times as long, for which the UI
    /// tests would wait. Those that want to see it pass `--animated`.
    @MainActor
    static func scale(_ scale: Double) -> Double {
        #if DEBUG
            if Rehearsal.shared.isHurried { return 1 }
        #endif
        return scale
    }
}

extension View {
    /// Has what's drawn for this wait for others while it's out of view.
    /// - Parameter isWaiting: whether it isn't there yet. After that nothing is worked out as one
    ///   scrolls.
    func tells(_ sight: DrawingLine.Sight, while isWaiting: Bool) -> some View {
        background {
            if isWaiting {
                Color.clear.onGeometryChange(for: Bool.self) { proxy in
                    // What lies behind a bar shows through it, though a scroll view ends before that.
                    let place = CGRect(origin: .zero, size: proxy.size).insetBy(dx: -100, dy: -100)
                    return [Axis.horizontal, .vertical].allSatisfy {
                        proxy.bounds(of: .scrollView(axis: $0))?.intersects(place) ?? true
                    }
                } action: {
                    sight.isIn = $0
                }
            }
        }
    }
}
