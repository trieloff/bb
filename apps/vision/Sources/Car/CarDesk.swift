import Foundation
import Observation

/// What the car needs of the app: the talk, what waits, and the answers. It asks the
/// server itself, as the app may have no window on the iPhone.
@MainActor
@Observable
final class CarDesk {
    let line: OpenLine
    let desk = AttentionDesk()
    private(set) var problem: CarPlan.Problem?
    @ObservationIgnored private let link: ServerLink?
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// How often it looks for news while someone does.
    private static let pause = Duration.seconds(10)

    init(link: ServerLink? = try? ServerLink.current(), line: OpenLine = OpenLine()) {
        self.link = link
        self.line = line
        guard let link else {
            problem = .needsPhone
            return
        }
        desk.attach { request in
            try await link.send(request.method, request.path, request.body, type: request.bodyType)
        }
        line.onAnswer = { [weak self] in Task { await self?.refresh() } }
    }

    var stops: [Attention.Stop]? { desk.attention?.stops }

    var hasServer: Bool { link != nil }

    func follow(_ isFollowing: Bool) {
        reading?.cancel()
        reading = nil
        guard isFollowing else { return }
        reading = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    func refresh() async {
        guard let link else { return }
        let began = ContinuousClock.now
        do {
            let attention = try await link.attention()
            problem = nil
            desk.receive(attention, asOf: began)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            // What's there stays there through a tunnel.
            problem = CarPlan.Problem(error)
        }
    }

    func talk(about entry: Attention.Entry? = nil) async {
        let subject = entry.map { OpenLine.Subject(threadID: $0.threadID, entryID: $0.id) }
        if hasServer { await line.start(about: subject) }
    }

    /// Gives an answer by hand, and has the voice know.
    func give(_ answer: AttentionAnswer, to entry: Attention.Entry, saying receipt: String) async {
        if await desk.answer(answer, saying: receipt) {
            line.answered(entry.id, receipt, isUndone: false)
        }
        await refresh()
    }

    func undo() async {
        guard let last = desk.undoable else { return }
        await desk.undo()
        line.answered(last.entryID, last.text, isUndone: true)
        await refresh()
    }

    func close() {
        follow(false)
        line.hangUp()
        // An answer that's still held goes out.
        Task { [desk] in await desk.release() }
    }
}
