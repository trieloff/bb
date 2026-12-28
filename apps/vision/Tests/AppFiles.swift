import Foundation

/// The app's own files, for tests that read them. A build that all share was made from a
/// copy which the next build changes, so `Scripts/test.mjs` names the one that belongs to it.
enum AppFiles {
    static let folder =
        ProcessInfo.processInfo.environment["BB_APP"].map { URL(filePath: $0) }
        ?? URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
}
