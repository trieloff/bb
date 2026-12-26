import WatchKit

/// What the wrist feels.
enum Feeling: Equatable, Sendable {
    /// Something new waits.
    case new
    /// Someone stands still.
    case stuck
    /// An answer went out.
    case sent
    case failed

    @MainActor
    func play() {
        // The Simulator has no wrist, and plays them through the Mac's speakers.
        #if !targetEnvironment(simulator)
            let haptic: WKHapticType = switch self {
            case .new: .notification
            case .stuck: .directionDown
            case .sent: .success
            case .failed: .failure
            }
            WKInterfaceDevice.current().play(haptic)
        #endif
    }
}
