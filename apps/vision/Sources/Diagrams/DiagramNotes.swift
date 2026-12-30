import Foundation
import Observation

/// What the person wrote at the parts of diagrams and hasn't sent yet. It stays with the diagram,
/// also across launches, as what's in a thread's message box does.
@MainActor
@Observable
final class DiagramNotes {
    static let shared = DiagramNotes()

    /// Where a diagram is: in a thread's message, by a short name of its source, or in a file.
    struct Place: Hashable, Codable, Sendable {
        let server, threadID: String
        var file: String?
        var source: String?
    }

    struct Note: Codable, Equatable, Sendable, Identifiable {
        struct ID: Hashable, Codable, Sendable {
            let on: String
            /// The part's name in the source.
            let name: String?
        }

        let id: ID
        var comment: String
        /// Whether there's something to send.
        var isWritten: Bool { comment.trimmed != nil }
    }

    enum Outcome: Equatable { case sent, archived, failed }

    private struct Page: Codable {
        let place: Place
        var notes: [Note]
    }

    /// What the plugin takes at once, and for how many diagrams notes are kept.
    private static let (most, longest, pages) = (50, 4000, 40)
    private static let key = "diagramNotes"

    private var all: [Page]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        all = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Page].self, from: $0) } ?? []
    }

    /// In the order they were begun, which is the number each has.
    subscript(place: Place) -> [Note] { all.first { $0.place == place }?.notes ?? [] }

    func comment(on id: Note.ID, at place: Place) -> String { self[place].first { $0.id == id }?.comment ?? "" }

    func write(_ comment: String, on id: Note.ID, at place: Place) {
        var notes = self[place]
        let comment = String(comment.prefix(Self.longest))
        if let index = notes.firstIndex(where: { $0.id == id }) {
            notes[index].comment = comment
        } else {
            notes.append(Note(id: id, comment: comment))
        }
        put(notes, at: place)
    }

    /// Lets go of those that were begun and have no words.
    func tidy(_ place: Place) { put(self[place].filter(\.isWritten), at: place) }

    func forget(_ server: String) {
        all.removeAll { $0.place.server == server }
        save()
    }

    private func put(_ notes: [Note], at place: Place) {
        guard notes != self[place] else { return }
        all.removeAll { $0.place == place }
        if !notes.isEmpty { all.append(Page(place: place, notes: notes)) }
        all.removeFirst(max(0, all.count - Self.pages))
        save()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(all), forKey: Self.key) }

    // MARK: - Sending them

    private struct Input: Encodable {
        struct Item: Encodable {
            let on: String
            let id: String?
            let comment: String

            private enum Key: CodingKey { case on, id, comment }

            /// The plugin wants to hear that there's no name.
            func encode(to encoder: any Encoder) throws {
                var values = encoder.container(keyedBy: Key.self)
                try values.encode(on, forKey: .on)
                try values.encode(id, forKey: .id)
                try values.encode(comment, forKey: .comment)
            }
        }

        let threadId, title: String
        let file: String?
        let notes: [Item]

        private enum Key: CodingKey { case threadId, title, file, notes }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Key.self)
            try values.encode(threadId, forKey: .threadId)
            try values.encode(title, forKey: .title)
            try values.encode(file, forKey: .file)
            try values.encode(notes, forKey: .notes)
        }
    }

    static func request(_ notes: [Note], title: String, at place: Place) throws -> ThreadBoard.Request {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let items = notes.compactMap { note in
            note.comment.trimmed.map { Input.Item(on: note.id.on, id: note.id.name, comment: $0) }
        }
        return .init(
            method: "POST", path: "plugins/fmc/rpc/annotate",
            body: try encoder.encode(
                Input(threadId: place.threadID, title: String(title.prefix(300)), file: place.file, notes: items)))
    }

    /// Sends them all as one message. What didn't get there stays.
    func send(title: String, at place: Place, _ send: DiagramStore.Send) async -> Outcome {
        struct Output: Decodable { let delivery: String }
        let notes = Array(self[place].filter(\.isWritten).prefix(Self.most))
        guard !notes.isEmpty, let request = try? Self.request(notes, title: title, at: place) else { return .failed }
        guard let data = try? await send(request), let output = try? PluginAnswer.result(Output.self, data)
        else { return .failed }
        guard output.delivery == "sent" else { return .archived }
        // One may have been changed meanwhile, or begun.
        put(self[place].filter { !notes.contains($0) }, at: place)
        return .sent
    }
}
