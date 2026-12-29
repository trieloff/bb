import Foundation

/// What the app and its widgets have in common on a device. A build without the
/// entitlement has nothing to share, and its widgets say so.
enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "BBAppGroup") as? String

    private static var defaults: UserDefaults? { id.flatMap(UserDefaults.init(suiteName:)) }
    private static let serverKey = "server"
    private static let projectKey = "sharingProject"

    /// Where the keychain items are that the app shares. On a Mac an app group is none of the
    /// keychain's, so there it's another.
    static let keychain = Bundle.main.object(forInfoDictionaryKey: "BBKeychainGroup") as? String ?? id

    /// The app has just left its server here, or paired with it anew.
    static let serverWasLeft = Notification.Name("bbvision.serverWasLeft")

    /// The server in use, which the app leaves here for its widgets.
    static var server: ServerProfile? {
        get {
            defaults?.data(forKey: serverKey)
                .flatMap { try? JSONDecoder().decode(ServerProfile.self, from: $0) }
        }
        set { defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: serverKey) }
    }

    /// The project that something was last shared with as a new thread.
    static var sharingProject: String? {
        get { defaults?.string(forKey: projectKey) }
        set { defaults?.set(newValue, forKey: projectKey) }
    }
}
