import SwiftUI

/// What fills up, like a progress bar: checks, test results and snoozes. A ring stands for
/// nothing else. Whatever shows one has its parts, colours and words from here.
enum ProgressSign: Hashable, Sendable {
    case results(passed: Int, failed: Int, running: Int, skipped: Int)
    /// Checks that run, of which nobody says how many there are.
    case running
    case snooze(since: Date, until: Date)

    struct Part: Equatable {
        /// Of the whole ring.
        let share: Double
        let shade: Shade
        /// Whether that's still under way, and breathes.
        var isRunning = false
    }

    /// Clockwise from the top. What's left of the ring is still to come.
    func parts(at now: Date = .now) -> [Part] {
        switch self {
        case .running: return [Part(share: 1, shade: .checksRunning, isRunning: true)]
        case .results(let passed, let failed, let running, let skipped):
            let total = Double(max(1, passed + failed + running + skipped))
            return [
                Part(share: Double(passed) / total, shade: ChecksSign.passed.shade),
                Part(share: Double(failed) / total, shade: ChecksSign.failed.shade),
                Part(share: Double(skipped) / total, shade: .pullDraft),
                Part(share: Double(running) / total, shade: ChecksSign.running.shade, isRunning: true),
            ].filter { $0.share > 0 }
        case .snooze(let since, let until):
            let length = until.timeIntervalSince(since)
            let share = length > 0 ? now.timeIntervalSince(since) / length : 1
            // One that has just begun is seen to be one, too.
            return [Part(share: min(1, max(0.04, share)), shade: .softWords)]
        }
    }

    /// What's in the middle of it, if that isn't clear from what's beside it.
    var symbol: String? { if case .snooze = self { "moon.fill" } else { nil } }

    /// How far it is. When a snooze ends is said beside its ring.
    var spoken: String? {
        guard case .results(let passed, let failed, let running, let skipped) = self else { return nil }
        return "\(passed) of \(passed + failed + running + skipped) passed"
    }
}
