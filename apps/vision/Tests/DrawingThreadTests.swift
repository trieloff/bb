import SwiftUI
import Testing

@testable import BBVision

/// SwiftUI builds some views on its drawing thread, as when a sheet or the whole app comes
/// back. Swift 6 stops an app there, unless project.yml leaves its checks out.
struct DrawingThreadTests {
    @Test func buildsAViewOnAnotherThread() async {
        let button = await EndButton(isRunning: true) {}
        let build: @MainActor () -> Void = { _ = button.body }
        let anywhere = unsafeBitCast(build, to: (@Sendable () -> Void).self)
        await Task.detached { anywhere() }.value
    }
}
