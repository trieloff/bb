import SwiftUI

/// How a pull request or an issue stands: GitHub's sign for it, the colour and the words.
/// Whatever shows one has them from here.
enum GitHubSign: String, CaseIterable, Sendable {
    case pull = "github.pull"
    case pullDraft = "github.pull.draft"
    /// Open, and to be merged once those before it are.
    case pullQueued = "github.pull.queued"
    case pullMerged = "github.pull.merged"
    case pullClosed = "github.pull.closed"
    case issue = "github.issue"
    case issueCompleted = "github.issue.completed"
    case issueUnplanned = "github.issue.unplanned"

    /// Its name in `Resources/GitHub.xcassets`, for `Image(sign:)`.
    var symbol: String { rawValue }

    var shade: Shade {
        switch self {
        case .pull, .issue: .pullOpen
        case .pullDraft, .issueUnplanned: .pullDraft
        case .pullQueued: .pullQueued
        case .pullMerged, .issueCompleted: .pullMerged
        case .pullClosed: .alarming
        }
    }

    /// As GitHub has it beside the sign.
    var word: String {
        switch self {
        case .pull, .issue: "Open"
        case .pullDraft: "Draft"
        case .pullQueued: "Queued"
        case .pullMerged: "Merged"
        case .pullClosed, .issueCompleted: "Closed"
        case .issueUnplanned: "Not planned"
        }
    }

    /// The same for who can't see the sign, which tells more than the word does.
    var spoken: String {
        switch self {
        case .pullQueued: "in the merge queue"
        case .issueCompleted: "closed as completed"
        case .issueUnplanned: "closed as not planned"
        default: word.lowercased()
        }
    }

    /// Whether it's merged or closed. One in the queue is open.
    var isDone: Bool {
        switch self {
        case .pull, .pullDraft, .pullQueued, .issue: false
        case .pullMerged, .pullClosed, .issueCompleted, .issueUnplanned: true
        }
    }
}

private func isOwnSign(_ name: String) -> Bool {
    GitHubSign(rawValue: name) != nil || GiantSign(rawValue: name) != nil
}

extension Image {
    /// One of the system's symbols, or one of GitHub's or SF Giant's, which are the app's own.
    /// VoiceOver has no name for those, so there are always words beside them.
    init(sign name: String, variableValue: Double? = nil) {
        if isOwnSign(name) {
            self.init(decorative: name, bundle: .main)
        } else {
            self.init(systemName: name, variableValue: variableValue)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: some StringProtocol, sign: String) {
        self.init {
            Text(title)
        } icon: {
            Image(sign: sign)
        }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: some StringProtocol, sign: String, action: @escaping @MainActor () -> Void) {
        self.init(action: action) { Label(title, sign: sign) }
    }
}

#if canImport(UIKit)
    extension UIImage {
        convenience init?(sign name: String) {
            if isOwnSign(name) { self.init(named: name) } else { self.init(systemName: name) }
        }
    }
#endif
