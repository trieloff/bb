import Foundation

/// What's written for a message, and what goes along with it. It's kept the way
/// bb's web app keeps its drafts, so both can have the same one.
struct MessageDraft: Equatable, Sendable {
    enum Part: Equatable, Sendable {
        case text(String)
        /// Something of bb's, such as a file or a thread: what stands for it in
        /// the message, what it is as bb's JSON, and what it's called.
        case mention(text: String, resource: String, label: String)
    }

    /// A file the server has already.
    struct Attachment: Equatable, Identifiable, Sendable {
        /// What the server said of it.
        let json: String
        let path, name: String
        let isPicture: Bool
        /// The project the server keeps it with, unless that's the thread's.
        let projectID: String?

        var id: String { path }
    }

    var parts: [Part] = []
    var attachments: [Attachment] = []

    /// Whether there's anything to send.
    var hasContent: Bool { !attachments.isEmpty || parts.hasText }

    /// What it says, with the names of what's mentioned.
    var words: String { parts.words }
}

extension MessageDraft.Part {
    /// Its length as the box shows it, where a mention is one character.
    var length: Int {
        switch self {
        case .text(let text): text.utf16.count
        case .mention: 1
        }
    }
}

extension [MessageDraft.Part] {
    var hasText: Bool {
        contains {
            switch $0 {
            case .text(let text): text.contains { !$0.isWhitespace }
            case .mention: true
            }
        }
    }

    var words: String {
        map { part in
            switch part {
            case .text(let text): text
            case .mention(_, _, let label): label
            }
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var length: Int { reduce(0) { $0 + $1.length } }

    /// The part of it in `range`. A mention is in it or not.
    func slice(_ range: Range<Int>) -> [MessageDraft.Part] {
        var at = 0
        return compactMap { part in
            let place = at..<(at + part.length)
            at = place.upperBound
            let shared = place.clamped(to: range)
            guard !shared.isEmpty else { return nil }
            guard case .text(let text) = part else { return part }
            return .text(
                (text as NSString).substring(
                    with: NSRange(location: shared.lowerBound - place.lowerBound, length: shared.count)))
        }
    }

    func replacing(_ range: Range<Int>, with parts: [MessageDraft.Part]) -> [MessageDraft.Part] {
        slice(0..<range.lowerBound).joined(with: parts)
            .joined(with: slice(range.upperBound..<Swift.max(range.upperBound, length)))
    }

    /// Text beside text is one part.
    func joined(with next: [MessageDraft.Part]) -> [MessageDraft.Part] {
        guard case .text(let end)? = last, case .text(let start)? = next.first else {
            return self + next
        }
        return dropLast() + [.text(end + start)] + next.dropFirst()
    }
}

// MARK: - The web app's form

extension MessageDraft {
    /// `stored` is what the web app has in the browser's storage.
    init(stored: String?) {
        guard let stored, let values = Self.object(stored) else { return }
        attachments = (values["attachments"] as? [[String: Any]] ?? []).compactMap(Attachment.init)
        let text = (values["text"] as? String ?? "") as NSString
        let mentions = (values["mentions"] as? [[String: Any]] ?? [])
            .compactMap(Self.mention)
            .filter { $0.range.lowerBound >= 0 && $0.range.upperBound <= text.length }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
        var end = 0
        for (range, resource) in mentions where range.lowerBound >= end {
            add(text, end..<range.lowerBound)
            let words = text.substring(with: NSRange(range))
            parts.append(Self.part(words, resource))
            end = range.upperBound
        }
        add(text, end..<text.length)
    }

    /// Nil if there's nothing to keep.
    var stored: String? {
        var text = ""
        var mentions: [[String: Any]] = []
        for part in parts {
            switch part {
            case .text(let words): text += words
            case .mention(let words, let resource, _):
                let start = text.utf16.count
                text += words
                mentions.append([
                    "start": start, "end": text.utf16.count, "resource": Self.object(resource) ?? [:],
                ])
            }
        }
        guard !text.isEmpty || !attachments.isEmpty else { return nil }
        var values: [String: Any] = [
            "text": text, "attachments": attachments.compactMap { Self.object($0.json) },
        ]
        if !mentions.isEmpty { values["mentions"] = mentions }
        return Self.json(values)
    }

    /// `text` stands for what `resource` says in the message.
    static func part(_ text: String, _ resource: String) -> Part {
        let values = object(resource)
        // A command is written the way it's typed.
        let label = values?["kind"] as? String == "command" ? text : values?["label"] as? String
        return .mention(text: text, resource: resource, label: label ?? text)
    }

    private mutating func add(_ text: NSString, _ range: Range<Int>) {
        guard !range.isEmpty else { return }
        parts.append(.text(text.substring(with: NSRange(range))))
    }

    private static func mention(_ values: [String: Any]) -> (range: Range<Int>, resource: String)? {
        guard let start = values["start"] as? Int, let end = values["end"] as? Int, start < end,
            let resource = (values["resource"] as? [String: Any]).flatMap(json)
        else { return nil }
        return (start..<end, resource)
    }

    fileprivate static func object(_ json: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }

    /// The same for the same, whatever order it came in.
    fileprivate static func json(_ values: [String: Any]) -> String? {
        (try? JSONSerialization.data(
            withJSONObject: values, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }
}

extension MessageDraft.Attachment {
    init?(_ values: [String: Any]) {
        guard let path = values["path"] as? String, let name = values["name"] as? String,
            let json = MessageDraft.json(values)
        else { return nil }
        self.init(
            json: json, path: path, name: name,
            isPicture: values["type"] as? String == "localImage",
            projectID: values["sourceProjectId"] as? String)
    }

    /// `answer` is the server's to having got it, for a message in `project`.
    init?(_ answer: Data, project: String) {
        guard
            var values = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any]
        else { return nil }
        values["sourceProjectId"] = values["sourceProjectId"] ?? project
        self.init(values)
    }
}
