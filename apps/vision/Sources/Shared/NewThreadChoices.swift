import Foundation

/// What the person chose last for a new thread, which the next one begins with in every
/// project, also from the share sheet or a link. It stays on this device. How much an agent may do isn't part of it, as that
/// goes by project.
struct NewThreadChoices: Equatable {
    struct Agent: Codable, Equatable { var model, effort, tier: String? }

    struct Agents: Codable, Equatable {
        var provider: String?
        /// How each of them answers, by its id.
        var known: [String: Agent] = [:]
    }

    private static let placeKey = "newThreadPlace"
    private static let agentsKey = "newThreadAgents"

    var place: String?
    var agents: Agents
    var provider: String? { agents.provider }

    /// Where the app and its share sheet both get at them. Tests have settings of their own.
    static func home(of settings: UserDefaults = .standard) -> UserDefaults {
        settings === UserDefaults.standard ? AppGroup.defaults ?? settings : settings
    }

    /// They used to be in the app's own settings, where the share sheet can't read them.
    static func move(from old: UserDefaults = .standard, to new: UserDefaults = home()) {
        guard old !== new else { return }
        for key in [placeKey, agentsKey] {
            guard let value = old.object(forKey: key) else { continue }
            if new.object(forKey: key) == nil { new.set(value, forKey: key) }
            old.removeObject(forKey: key)
        }
    }

    static func forget(in settings: UserDefaults = home()) {
        for key in [placeKey, agentsKey] { settings.removeObject(forKey: key) }
    }

    init(in settings: UserDefaults) {
        place = settings.string(forKey: Self.placeKey)
        agents =
            settings.data(forKey: Self.agentsKey)
            .flatMap { try? JSONDecoder().decode(Agents.self, from: $0) } ?? Agents()
    }

    func keep(in settings: UserDefaults) {
        settings.set(place, forKey: Self.placeKey)
        settings.set(try? JSONEncoder().encode(agents), forKey: Self.agentsKey)
    }
}
