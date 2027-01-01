import SwiftUI

/// What a thread is known by: its colour and a few pictures, as the Decisions plugin keeps
/// them.
struct Cover: Codable, Equatable, Sendable {
    struct Picture: Codable, Hashable, Identifiable, Sendable {
        /// Of what's in it, so it never changes.
        let hash: String
        let width, height: Double
        /// "hand", "user", "shown", "agent", "readme" or "repo".
        let from: String
        var id: String { hash }
    }

    let threadId: String
    /// The thread's from its creation on. Only the person changes it.
    var hue: Int
    /// "hand", or where bb once had it from: "name", "pinned", "picture" or "project".
    var hueFrom: String
    /// The best first, six at most. A project's are among them.
    var pictures: [Picture] = []
    /// How many the thread has in all; nil while that isn't known.
    var total: Int?
    /// When the thread was created, in milliseconds since 1970; nil if the plugin is too old to
    /// say.
    var createdAt: Double?
    /// What it's written in; nil if the plugin is too old to say.
    var languages: Languages?

    /// The thread's own, with its thumbnail and what's behind its bar first. A project's would be
    /// the same in all its threads, so a thread has a drawing of its own instead.
    var own: [Picture] { pictures.filter { $0.from != "readme" && $0.from != "repo" } }

    /// What's known of the thread where the app's lists aren't.
    var look: ThreadLook {
        ThreadLook(
            threadID: threadId, hue: hue, picture: own.first?.hash, createdAt: createdAt, languages: languages)
    }

    /// Whether the person chose it rather than bb.
    var isByHand: Bool { hueFrom == "hand" || pictures.first?.from == "hand" }
}

extension Cover {
    /// For a thread bb has no cover of, or not yet: no pictures, and the colour its name has
    /// everywhere, as the plugin works it out for a new one. One that's alone needn't be told from
    /// others with that name.
    init(threadID: String, name: String, isAlone: Bool) {
        let look = ThreadLook(threadID: threadID, name: name, isAlone: isAlone)
        self.init(threadId: threadID, hue: look.hue, hueFrom: "name")
    }
}
