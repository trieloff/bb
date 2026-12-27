import Foundation
import StoreKit

/// Whether to offer what is only being tried out. The App Store never shows it.
enum Trial {
    static func isOffered() async -> Bool {
        #if DEBUG
            true
        #else
            guard case .verified(let app)? = try? await AppTransaction.shared else { return false }
            return app.environment == .sandbox
        #endif
    }
}
