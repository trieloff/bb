import SwiftUI
import UIKit

extension Animation {
    /// For what moves across the screen: with Reduce Motion it's there at once.
    @MainActor
    static func unlessStill(_ animation: Animation = .default) -> Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : animation
    }
}
