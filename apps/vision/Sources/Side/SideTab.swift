import Foundation

/// A tab of a thread's right panel, as the server keeps it for all of bb's windows.
struct SideTab: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        /// What the details show anyway.
        case info
        case changes
        case file(SideFile)
        /// A web page, and whether it's in a browser on some desktop.
        case page(title: String?, url: URL?, isElsewhere: Bool)
        /// One of bb's own, for which this app has Rex.
        case terminal
        case panel(plugin: String, title: String)
        /// One that a plugin always has there.
        case fixed(plugin: String)
        case other(String)
    }

    let id: String
    let content: Content
    /// All of it, with what only other versions of bb know.
    let json: JSONValue

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.string, let kind = json["kind"]?.string else { return nil }
        self.id = id
        self.json = json
        let plugin = json["pluginId"]?.string ?? ""
        content =
            switch kind {
            case "thread-info": .info
            case "git-diff": .changes
            case "plugin-fixed":
                switch (plugin, json["tabId"]?.string) {
                case ("bb--core", "info"), ("core", "info"): .info
                case ("bb--git", "diff"), ("core", "diff"): .changes
                default: .fixed(plugin: plugin)
                }
            case "plugin-panel":
                // Such as an editor that a plugin has for the file.
                if let file = json["fileOpenerOwner"].flatMap(SideFile.init(owner:)) {
                    .file(file)
                } else {
                    .panel(plugin: plugin, title: json["title"]?.string ?? plugin)
                }
            case "browser":
                .page(
                    title: json["title"]?.string, url: json["url"]?.string.flatMap(URL.init(string:)),
                    isElsewhere: json["desktopTarget"] != nil)
            case "terminal": .terminal
            default: SideFile(tab: json).map(Content.file) ?? .other(kind)
            }
    }

    /// Whether it's one of its own in the list, which can be closed and moved.
    var isListed: Bool {
        switch content {
        case .info, .changes, .terminal: false
        case .other(let kind): kind != "new-tab"
        default: true
        }
    }

    var canClose: Bool { if case .fixed = content { false } else { isListed } }

    var title: String {
        switch content {
        case .info: "Info"
        case .changes: "Changes"
        case .file(let file): file.name
        case .page(let title, let url, _): title ?? url?.host() ?? "Web page"
        case .terminal: "Terminal"
        case .panel(_, let title): title
        case .fixed(let plugin): plugin
        case .other(let kind): kind.replacing("-", with: " ").localizedCapitalized
        }
    }

    /// What tells it from others: of a file its folder, but only if one of them is called the same.
    func detail(among tabs: [SideTab]) -> String? {
        switch content {
        case .file(let file):
            tabs.contains { $0.id != id && $0.title == title } ? file.folder : nil
        case .page(let title, let url, let isElsewhere):
            isElsewhere ? "Open on a desktop" : title == nil ? nil : url?.host()
        default: nil
        }
    }

    var symbol: String {
        switch content {
        case .info: "info.circle"
        case .changes: "plus.forwardslash.minus"
        case .file(let file): file.kind.symbol
        case .page: "globe"
        case .terminal: "apple.terminal"
        case .panel("side-chat", _): "bubble.left.and.text.bubble.right"
        case .panel, .fixed, .other: "puzzlepiece.extension"
        }
    }

    // MARK: - New ones

    /// Its name on the server, which follows from what it shows.
    static func id(_ kind: String, _ path: String, in place: String? = nil) -> String {
        [kind, encoded(path), encoded(place ?? "none")].joined(separator: ":")
    }

    /// As JavaScript's `encodeURIComponent`.
    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    /// What someone wrote as an address, who may have left out how it begins; nil if it's none.
    static func address(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = text.contains("://")
        let isHere = text.starts(with: /(?:localhost|127\.|10\.|192\.168\.)/)
        guard let url = URL(string: hasScheme ? text : (isHere ? "http://" : "https://") + text),
            ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host(),
            host.contains(".") || host == "localhost"
        else { return nil }
        return url
    }

    static func page(_ url: URL) -> SideTab? {
        SideTab([
            "id": .string(id("browser", UUID().uuidString.lowercased())), "kind": "browser",
            "environmentId": .null, "title": .null, "url": .string(url.absoluteString),
        ])
    }

    static func fixed(plugin: String, tab: String) -> SideTab? {
        SideTab([
            "id": .string("plugin-fixed:\(plugin):\(tab)"), "kind": "plugin-fixed",
            "pluginId": .string(plugin), "tabId": .string(tab),
        ])
    }

    static let info = fixed(plugin: "bb--core", tab: "info")

    static func panel(plugin: String, action: String, title: String, params: String) -> SideTab? {
        SideTab([
            "id": .string(id("plugin-panel", "\(plugin):\(action):\(params)")),
            "kind": "plugin-panel", "pluginId": .string(plugin), "actionId": .string(action),
            "title": .string(title), "paramsJson": .string(params),
        ])
    }
}

/// JSON as it came, to send back whole.
enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    subscript(_ key: String) -> JSONValue? {
        guard case .object(let values) = self, let value = values[key], value != .null else {
            return nil
        }
        return value
    }

    var string: String? { if case .string(let text) = self { text } else { nil } }
    var int: Int? { if case .number(let number) = self { Int(exactly: number) } else { nil } }
    var array: [JSONValue]? { if case .array(let values) = self { values } else { nil } }

    init(_ text: String?) { self = text.map(Self.string) ?? .null }
}

extension JSONValue: Codable {
    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let text = try? value.decode(String.self) {
            self = .string(text)
        } else if let values = try? value.decode([JSONValue].self) {
            self = .array(values)
        } else {
            self = .object(try value.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let bool): try value.encode(bool)
        case .number(let number):
            if let whole = Int64(exactly: number) {
                try value.encode(whole)
            } else {
                try value.encode(number)
            }
        case .string(let text): try value.encode(text)
        case .array(let values): try value.encode(values)
        case .object(let values): try value.encode(values)
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral text: String) { self = .string(text) }
    init(dictionaryLiteral values: (String, JSONValue)...) {
        self = .object(Dictionary(values, uniquingKeysWith: { $1 }))
    }
}
