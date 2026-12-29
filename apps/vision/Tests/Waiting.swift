import Foundation

/// Whether it becomes so, for what takes a moment. All tests run at once, and the Mac may
/// have other work, so there's plenty of time.
@MainActor
func soon(_ isSo: () async throws -> Bool) async rethrows -> Bool {
    let end = ContinuousClock.now + .seconds(30)
    while ContinuousClock.now < end {
        if try await isSo() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return try await isSo()
}
