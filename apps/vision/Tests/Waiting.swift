import Foundation
import UIKit

/// How long a test has waited. All tests run at once, and for up to a minute one may not get to
/// look at all. Nothing it waits for had its turn then either, so each look counts as a quarter
/// of a second at most, however long it took to come round.
struct WaitingTime {
    private(set) var passed = Duration.zero
    private var last: ContinuousClock.Instant

    init(from start: ContinuousClock.Instant = .now) { last = start }

    mutating func look(at now: ContinuousClock.Instant = .now) {
        passed += min(now - last, .milliseconds(250))
        last = now
    }
}

/// Whether it becomes so, for what takes a moment. `#expect(await soon { … })` says what was
/// waited for if it doesn't.
@MainActor
func soon(within limit: Duration = .seconds(60), _ isSo: () async throws -> Bool) async rethrows -> Bool {
    var time = WaitingTime()
    while time.passed < limit {
        if try await isSo() { return true }
        // A test whose time is up has no use for it any more.
        guard (try? await Task.sleep(for: .milliseconds(20))) != nil else { break }
        time.look()
    }
    return try await isSo()
}

/// Until something has been the same for so many looks, at least 0.04 s apart.
@MainActor
func rest<Value: Equatable>(looks: Int = 10, _ value: () async throws -> Value) async rethrows {
    var time = WaitingTime()
    var last = try await value()
    var still = 0
    while still < looks, time.passed < .seconds(60) {
        guard (try? await Task.sleep(for: .milliseconds(40))) != nil else { return }
        time.look()
        let next = try await value()
        still = next == last ? still + 1 : 0
        last = next
    }
}

/// Until so many frames were drawn. What was to be laid out for one is there at the next, so
/// a slow Mac does as much in them as a fast one, and only takes longer.
@MainActor
func frames(_ count: Int) async {
    await withCheckedContinuation { FrameCount(count, $0).start() }
}

@MainActor
private final class FrameCount: NSObject {
    private var left: Int
    private let end: CheckedContinuation<Void, Never>

    init(_ count: Int, _ end: CheckedContinuation<Void, Never>) { (left, self.end) = (count, end) }

    /// The link keeps this until it's over.
    func start() { CADisplayLink(target: self, selector: #selector(count)).add(to: .main, forMode: .common) }

    @objc private func count(_ link: CADisplayLink) {
        left -= 1
        guard left <= 0 else { return }
        link.invalidate()
        end.resume()
    }
}
