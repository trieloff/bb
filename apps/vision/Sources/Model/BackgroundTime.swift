import UIKit

extension UIApplication {
    /// Finishes this even if the person has just left the app. iOS ends an app that
    /// still wants time when there's none left, so it gives up before.
    static func finish(_ work: @escaping @MainActor () async -> Void) async {
        let working = Task { await work() }
        var time = UIBackgroundTaskIdentifier.invalid
        func end() {
            shared.endBackgroundTask(time)
            time = .invalid
        }
        time = shared.beginBackgroundTask {
            working.cancel()
            end()
        }
        await working.value
        end()
    }
}
