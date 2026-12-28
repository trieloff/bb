import Foundation
import Observation

/// What pages in a conversation are dressed in: the colours and fonts of bb's
/// theme, which only the web page knows.
@MainActor
@Observable
final class PageLook {
    /// As packages/vision-timeline takes it.
    struct Look: Codable, Equatable, Sendable {
        var isDark: Bool
        var tokens: [String: String] = [:]
        /// Whether the window's glass shows through.
        var isClear = PageStyle.isRoomSized

        var json: String { String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self) }

        private enum CodingKeys: CodingKey { case isDark, tokens, isClear }

        init(isDark: Bool) { self.isDark = isDark }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            isDark = try values.decode(Bool.self, forKey: .isDark)
            tokens = try values.decode([String: String].self, forKey: .tokens)
        }
    }

    private(set) var current: Look?
    /// Asks the page for the values of some names, as JSON.
    @ObservationIgnored var read: ((_ names: String) async -> String?)?

    func refresh(_ names: String) async {
        guard let json = await read?(names),
            let look = try? JSONDecoder().decode(Look.self, from: Data(json.utf8))
        else { return }
        if look != current { current = look }
    }
}

/// A page an agent put in a message.
enum AgentPage: Hashable, Sendable {
    /// Written right into it.
    case source(String)
    /// A file in the thread's folder or its storage.
    case file(String, source: String?, height: Double?)

    var name: String {
        switch self {
        case .source: "Page"
        case .file(let path, _, _): (path as NSString).lastPathComponent
        }
    }
}

/// How high pages were, to leave them that much room before they say so again. It's what they
/// say themselves, whatever the size of the device's text.
@MainActor
enum PageHeights {
    private static var known: [AgentPage: Double] = [:]
    /// The same as in bb's web app.
    static let first = 224.0
    static let least = 80.0
    static let most = 2000.0

    static func height(of page: AgentPage, reported: Double?) -> Double {
        let content = reported ?? known[page]
        var asked: Double?
        if case .file(_, _, let height) = page { asked = height }
        return min(content ?? asked ?? first, asked ?? most)
    }

    static func remember(_ height: Double, of page: AgentPage) { known[page] = height }
}

extension Conversation {
    /// What a page of a message is made of.
    enum PageContent: Equatable, Sendable {
        case page(html: String, base: String)
        case text(MessageText)
        case failure(String)
    }

    func content(of page: AgentPage) async -> PageContent {
        guard case .file(let file, let source, _) = page else {
            guard case .source(let html) = page else { return .failure("There’s no such page.") }
            return .page(html: html, base: base("/"))
        }
        struct Input: Encodable {
            let threadId, file: String
            let source: String?
            let embedAssets = true
        }
        struct Preview: Decodable {
            let kind: String
            let content, url: String?
        }
        do {
            let input = Input(threadId: threadID, file: file, source: source)
            let data = try await ThreadBoard.send(
                .init(
                    method: "POST", path: "plugins/inline-vis/rpc/preparePreview",
                    body: try JSONEncoder().encode(input)), session)
            let preview = try PluginAnswer.result(Preview.self, data)
            switch (preview.kind, preview.content) {
            case ("html", let html?): return .page(html: html, base: base(preview.url ?? "/"))
            case ("markdown", let text?): return .text(MessageText(text))
            default: return .failure("There’s no file \(file).")
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Where a page's own addresses start from.
    private func base(_ path: String) -> String {
        URL(string: path, relativeTo: session.profile.serverURL)?.absoluteString ?? path
    }
}
