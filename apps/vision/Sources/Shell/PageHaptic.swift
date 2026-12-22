import UIKit

/// The taps a page asks for, by the names packages/mobile-bridge gives them.
enum PageHaptic: String, Sendable {
    case selection
    case light = "impact-light"
    case medium = "impact-medium"
    case heavy = "impact-heavy"
    case success, warning, error

    /// Only iPhones have the hardware.
    @MainActor static var isSupported: Bool {
        #if os(visionOS)
            false
        #else
            UIDevice.current.userInterfaceIdiom == .phone
        #endif
    }

    @MainActor
    func play(in view: UIView) {
        #if !os(visionOS)
            switch self {
            case .selection: UISelectionFeedbackGenerator(view: view).selectionChanged()
            case .light: UIImpactFeedbackGenerator(style: .light, view: view).impactOccurred()
            case .medium: UIImpactFeedbackGenerator(style: .medium, view: view).impactOccurred()
            case .heavy: UIImpactFeedbackGenerator(style: .heavy, view: view).impactOccurred()
            case .success: notify(.success, in: view)
            case .warning: notify(.warning, in: view)
            case .error: notify(.error, in: view)
            }
        #endif
    }

    #if !os(visionOS)
        @MainActor
        private func notify(
            _ kind: UINotificationFeedbackGenerator.FeedbackType, in view: UIView
        ) {
            UINotificationFeedbackGenerator(view: view).notificationOccurred(kind)
        }
    #endif
}
