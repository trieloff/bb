import Foundation

/// What the car shows, in words, apart from how CarPlay shows it.
enum CarPlan {
    enum Problem: Equatable {
        /// Not paired yet, or no longer.
        case needsPhone
        /// The server has no bb-decisions, or one from before the queue.
        case noQueue
        case unreachable

        init(_ error: any Error) {
            self =
                switch error {
                case ServerLink.Failure.needsApp, ServerLink.Failure.status(401),
                    ServerLink.Failure.status(403):
                    .needsPhone
                case ServerLink.Failure.status(404), ServerLink.Failure.status(501), is DecodingError:
                    .noQueue
                default: .unreachable
                }
        }

        /// Apple allows nothing here that sends a driver to the iPhone.
        var words: String {
            switch self {
            case .needsPhone: "Not connected to bb"
            case .noQueue: "Needs bb’s Decisions plugin"
            case .unreachable: "No connection"
            }
        }
    }

    /// How the talk looks. CarPlay takes no more than five.
    enum Voice: String, CaseIterable {
        case connecting, listening, speaking, muted

        var words: String {
            switch self {
            case .connecting: "Connecting"
            case .listening: "Listening"
            case .speaking: "Speaking"
            case .muted: "Muted"
            }
        }

        /// Nil without a talk.
        @MainActor
        init?(_ line: OpenLine) {
            switch line.state {
            case .idle, .over: return nil
            case .connecting, .broken: self = .connecting
            case .open: self = line.voice == .bb ? .speaking : line.isMuted ? .muted : .listening
            }
        }
    }

    /// One thing that waits, as a row.
    struct Row: Equatable, Identifiable {
        let entry: Attention.Entry
        let title: String
        let detail: String
        var id: Attention.Entry.ID { entry.id }

        init(_ entry: Attention.Entry) {
            self.entry = entry
            title = entry.short ?? entry.text
            detail = entry.name
        }
    }

    /// What can be decided while driving. Keys and passwords can't be typed there, and
    /// the small things to do by hand can wait.
    static func rows(_ stops: [Attention.Stop], most: Int) -> [Row] {
        stops.flatMap(\.entries).filter { $0.kind != .secret && $0.kind != .loose }.prefix(most).map { Row($0) }
    }

    /// The answers that take one tap. The others need the iPhone, or a word.
    static func answers(to entry: Attention.Entry, most: Int) -> [AttentionChoice] {
        let direct = entry.choices.filter { if case .answer = $0.effect { true } else { false } }
        guard direct.count > most else { return direct }
        // The suggested one is never the one that's missing.
        let main = direct.filter(\.isMain)
        let kept = Set((main + direct.filter { !$0.isMain }).prefix(most).map(\.id))
        return direct.filter { kept.contains($0.id) }
    }

    /// Without the code of a colour, which is shown instead.
    static func title(of choice: AttentionChoice) -> String {
        guard let code = choice.swatch else { return choice.title }
        let name = choice.title.replacing(code, with: "").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? choice.title : name
    }
}
