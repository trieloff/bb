import SwiftUI

/// How the checks of a pull request went, which stands beside its own sign as on GitHub.
/// Whatever shows them has the sign, the colour and the words from here.
enum ChecksSign: CaseIterable, Sendable {
    case passed, failed, running

    /// - Parameters:
    ///   - state: as bb, bb-decisions or GitHub call it. Nil and all others are none.
    ///   - isDone: whether it's merged or closed. Nobody asks for the checks of one after that,
    ///     so they'd run forever.
    init?(_ state: String?, isDone: Bool = false) {
        switch state {
        case "passing", "success": self = .passed
        case "failing", "failure": self = .failed
        case "pending" where !isDone: self = .running
        default: return nil
        }
    }

    /// Of several: one that failed counts more than one that runs.
    init?(_ all: [ChecksSign]) {
        guard let first = [.failed, .running, .passed].first(where: all.contains) else { return nil }
        self = first
    }

    /// One that runs is a ring, `ProgressSign`, wherever one can be drawn.
    var symbol: String {
        switch self {
        case .passed: "checkmark"
        case .failed: "xmark"
        case .running: "circle.fill"
        }
    }

    var shade: Shade {
        switch self {
        case .passed: .pullOpen
        case .failed: .alarming
        case .running: .checksRunning
        }
    }

    /// With how many of them, where there's room for it.
    func words(_ count: Int) -> String {
        switch self {
        case .passed: "Passing"
        case .failed: "\(max(1, count)) failing"
        case .running: "\(max(1, count)) running"
        }
    }

    /// For who can't see the sign, where it stands alone.
    var spoken: String {
        switch self {
        case .passed: "checks passed"
        case .failed: "checks failed"
        case .running: "checks running"
        }
    }
}
