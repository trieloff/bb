#if os(iOS)
    import ActivityKit

    /// What the Live Activity shows. The server writes the same as JSON when it
    /// sends news, at most 4 KB of it.
    struct FlockAttributes: ActivityAttributes {
        struct ContentState: Codable, Hashable {
            /// How many things wait for the person.
            var waiting: Int
        }

        let serverID: String
    }
#endif
