import Foundation
import UIKit

#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit
#endif

/// What whoever sends from the Mac has to know of this device; see `push/`.
struct PushRegistration: Codable, Equatable, Sendable {
    let device: String
    let app: String
    let environment: String
    let server: String
    /// What it is, for what's only counted on some. A server's older plugin takes none that
    /// says so.
    var kind: String?
    /// Begins a Live Activity.
    var start: String?
    /// The one that shows.
    var activity: String?
    var widgets: String?

    var isEmpty: Bool { start == nil && activity == nil && widgets == nil }

    /// Says what there isn't as well, so that the server drops what it had.
    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(device, forKey: .device)
        try values.encode(app, forKey: .app)
        try values.encode(environment, forKey: .environment)
        try values.encode(server, forKey: .server)
        try values.encodeIfPresent(kind, forKey: .kind)
        try values.encode(start, forKey: .start)
        try values.encode(activity, forKey: .activity)
        try values.encode(widgets, forKey: .widgets)
    }
}

/// Hands Apple's push tokens to the person's server, which then keeps the Live Activity
/// and the widgets right while the app is closed. A server without the plugin for it
/// turns them down, and all goes on as before.
@MainActor
final class PushHandover {
    /// The plugin on one server. A test has one of its own.
    struct Desk: Sendable {
        let server: String
        var register: @Sendable (PushRegistration) async throws -> Void
        var forget: @Sendable (String) async throws -> Void
    }

    struct Said: Codable, Equatable {
        let registration: PushRegistration
        let at: Date
    }

    static let shared = PushHandover(
        defaults: .standard, desk: { try? .current() }, tokens: { PushTokens.shared.registration })

    /// The server forgets a device it hasn't heard of for a month.
    static let renewal: TimeInterval = 24 * 3600
    private static let saidKey = "pushRegistration"

    private let defaults: UserDefaults
    private let desk: () -> Desk?
    private let tokens: () -> PushRegistration?
    /// Kept, for after signing out its pairing is gone from the keychain.
    private var last: Desk?
    private var telling: Task<Void, Never>?
    private var isDue = false

    init(
        defaults: UserDefaults, desk: @escaping () -> Desk?,
        tokens: @escaping () -> PushRegistration?
    ) {
        self.defaults = defaults
        self.desk = desk
        self.tokens = tokens
        last = desk()
    }

    private(set) var said: Said? {
        get {
            defaults.data(forKey: Self.saidKey)
                .flatMap { try? JSONDecoder().decode(Said.self, from: $0) }
        }
        set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.saidKey)
        }
    }

    /// Something may be another. Tokens come in twos and threes, so it waits a moment.
    func tell() {
        isDue = true
        guard telling == nil else { return }
        telling = Task {
            // iOS may have started the app for this alone.
            await UIApplication.finish {
                while self.isDue, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    self.isDue = false
                    await self.handOver()
                }
            }
            telling = nil
        }
    }

    func handOver(at now: Date = .now) async {
        let desk = desk()
        let registration = tokens()
        if let said, said.registration.server != desk?.server {
            // The server it was at shall send no more.
            if let last, last.server == said.registration.server {
                try? await last.forget(said.registration.device)
            }
            self.said = nil
        }
        last = desk
        guard let desk, let registration, registration.server == desk.server else { return }
        if let said {
            let age = now.timeIntervalSince(said.at)
            if said.registration == registration, (0..<Self.renewal).contains(age) { return }
        } else if registration.isEmpty {
            return
        }
        do {
            if registration.isEmpty {
                try await desk.forget(registration.device)
                said = nil
            } else {
                try await register(registration, at: desk)
                said = Said(registration: registration, at: now)
            }
        } catch {
            // Tried again with the next token, or when the app is opened.
        }
    }

    /// Pushes with a number that may be too high are better than none.
    private func register(_ registration: PushRegistration, at desk: Desk) async throws {
        do {
            try await desk.register(registration)
        } catch ServerLink.Failure.status(400) where registration.kind != nil {
            var older = registration
            older.kind = nil
            try await desk.register(older)
        }
    }
}

extension PushHandover.Desk {
    private static let plugin = "plugins/vision-push/rpc"

    static func current() throws -> Self {
        let link = try ServerLink.current()
        return Self(
            server: link.profile.id,
            register: { registration in
                _ = try await link.send(
                    "POST", "\(plugin)/register", try JSONEncoder().encode(registration))
            },
            forget: { device in
                _ = try await link.send(
                    "POST", "\(plugin)/forget", try JSONEncoder().encode(["device": device]))
            })
    }
}

/// The tokens there are on this device.
@MainActor
final class PushTokens {
    static let shared = PushTokens()

    /// Of Apple's two push services, the one this build belongs to.
    private static let environment =
        Bundle.main.object(forInfoDictionaryKey: "BBPushEnvironment") as? String

    /// From the very launch: iOS starts the app in the background when a push began a
    /// Live Activity, whose token the server needs.
    func start() {
        for name in [AppGroup.serverWasLeft, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in PushHandover.shared.tell() }
            }
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
            watchActivities()
        #endif
        PushHandover.shared.tell()
    }

    /// Nil without a server.
    var registration: PushRegistration? {
        guard let server = AppGroup.server, let app = Bundle.main.bundleIdentifier,
            let environment = Self.environment,
            // Another on each device, also after moving to a new one from a backup.
            let device = UIDevice.current.identifierForVendor?.uuidString
        else { return nil }
        var registration = PushRegistration(
            device: device, app: app, environment: environment, server: server.id, kind: Device.current.rawValue,
            widgets: OneCardPushToken.current)
        #if os(iOS) && !targetEnvironment(macCatalyst)
            if isOn {
                registration.start = startToken(on: device)
                registration.activity = newest?.pushToken?.hexadecimal
            }
        #endif
        return registration
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
        private typealias Shown = ActivityKit.Activity<FlockAttributes>

        private struct StartToken: Codable {
            let device: String
            let token: String
        }

        private static let startKey = "pushStartToken"
        private var followed: Set<String> = []

        private var isOn: Bool {
            UserDefaults.standard.object(forKey: Preference.liveActivity) as? Bool ?? true
        }

        private var newest: Shown? {
            Shown.activities.filter { [.active, .stale].contains($0.activityState) }
                .max { $0.attributes.startedAt < $1.attributes.startedAt }
        }

        /// iOS says it once and not again at each launch.
        private func startToken(on device: String) -> String? {
            let defaults = UserDefaults.standard
            if let token = Shown.pushToStartToken?.hexadecimal {
                defaults.set(
                    try? JSONEncoder().encode(StartToken(device: device, token: token)),
                    forKey: Self.startKey)
                return token
            }
            let kept = defaults.data(forKey: Self.startKey)
                .flatMap { try? JSONDecoder().decode(StartToken.self, from: $0) }
            return kept?.device == device ? kept?.token : nil
        }

        private func watchActivities() {
            Task { for await _ in Shown.pushToStartTokenUpdates { PushHandover.shared.tell() } }
            Task {
                Shown.activities.forEach(follow)
                for await activity in Shown.activityUpdates { follow(activity) }
            }
        }

        private func follow(_ activity: Shown) {
            guard followed.insert(activity.id).inserted else { return }
            let isElsewhere = AppGroup.server.map { $0.id != activity.attributes.serverID } ?? false
            if !isOn || isElsewhere {
                // Sent before the server heard that it isn't wanted.
                Task { await Self.end(activity.id) }
                return
            }
            Task { for await _ in activity.pushTokenUpdates { PushHandover.shared.tell() } }
        }

        private nonisolated static func end(_ id: String) async {
            for activity in Shown.activities where activity.id == id {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    #endif
}

extension Data {
    /// As Apple's push service has tokens in its addresses.
    var hexadecimal: String { map { String(format: "%02x", $0) }.joined() }
}
