import UIKit

/// The person's own terminal app, which has the sessions of their machines on every
/// device. bb's plugin of the same name keeps one for each thread, in its folder.
@MainActor
enum Rex {
    static let plugin = "rex"

    /// Whether this device has it. See `LSApplicationQueriesSchemes`.
    static var isHere: Bool {
        URL(string: "rex://session").map(UIApplication.shared.canOpenURL) ?? false
    }

    static func open(_ link: URL) async -> Bool {
        guard link.scheme == "rex" else { return false }
        return await UIApplication.shared.open(link)
    }
}
