import Foundation

/// The paths a page was just sent away from. It may still report one of them for
/// a moment, which would take the person back to where they were.
struct Departures {
    private static let time = Duration.seconds(3)
    private var left: [String: ContinuousClock.Instant] = [:]

    mutating func leave(_ path: String, for next: String, at now: ContinuousClock.Instant = .now) {
        left[path] = now
        left[next] = nil
    }

    func isLate(_ path: String, at now: ContinuousClock.Instant = .now) -> Bool {
        left[path].map { now - $0 < Self.time } ?? false
    }

    /// The page is where it was sent to.
    mutating func arrive() { left = [:] }
}
