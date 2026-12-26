import UIKit

/// The person's own terminal app, which has the sessions of their machines on every
/// device. bb's plugin of the same name keeps one for each thread, in its folder.
@MainActor
enum Rex {
    static let plugin = "rex"

    #if DEBUG
        /// Gets the links instead, for the UI tests.
        static var standIn: URL?
    #endif

    /// Whether this device has it. See `LSApplicationQueriesSchemes`.
    static var isHere: Bool {
        #if DEBUG
            if standIn != nil { return true }
        #endif
        return URL(string: "rex://session").map(UIApplication.shared.canOpenURL) ?? false
    }

    static func open(_ link: URL) async -> Bool {
        guard link.scheme == "rex" else { return false }
        #if DEBUG
            if let standIn {
                var request = URLRequest(url: standIn.appending(path: "stand-in/opened"))
                request.httpMethod = "POST"
                request.httpBody = Data(link.absoluteString.utf8)
                return (try? await URLSession.shared.data(for: request)) != nil
            }
        #endif
        return await UIApplication.shared.open(link)
    }
}
