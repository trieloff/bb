import Foundation

/// What the app and its widgets have in common on a device. A build without the
/// entitlement has nothing to share, and its widgets say so.
enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "BBAppGroup") as? String

    private static var defaults: UserDefaults? { id.flatMap(UserDefaults.init(suiteName:)) }
    private static let serverKey = "server"

    /// The server in use, which the app leaves here for its widgets.
    static var server: ServerProfile? {
        get {
            defaults?.data(forKey: serverKey)
                .flatMap { try? JSONDecoder().decode(ServerProfile.self, from: $0) }
        }
        set { defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: serverKey) }
    }
}
