import Foundation

/// An interface an agent described in A2UI, read and checked. The rules are those of bb's
/// plugin a2ui, in its spec. Tests/Surfaces has the samples from there.
struct SurfaceText: Equatable, Sendable {
    enum Limit {
        /// Of what's written right into a message, and of a file.
        static let message = 128 << 10
        static let file = 1 << 20
        static let messages = 200
        static let components = 400
        static let depth = 24
        /// Of a call of `js`: its code and what comes back in letters, what it may take up in
        /// bytes, and how long it may take.
        static let code = 32 << 10
        static let result = 256 << 10
        static let callMemory = 64 << 20
        static let callSeconds = 5.0
    }

    /// Why it can't be shown at all.
    enum Refusal: String, Error {
        case tooLarge = "too-large"
        case notJSON = "not-json"
        case tooManyMessages = "too-many-messages"
        case notAMessage = "not-a-message"
        case tooDeep = "too-deep"
        case noCreate = "no-create"
        case severalSurfaces = "several-surfaces"
        case tooManyComponents = "too-many-components"
        case noRoot = "no-root"
        case endless
    }

    typealias Component = [String: JSONValue]
    /// Answers a component as it's to be used, or nil if there's something wrong with it.
    typealias Check = @Sendable (Component) -> Component?

    static let catalog = "https://getbb.app/a2ui/catalogs/bb/v1"

    let surfaceID: String
    let messages: [JSONValue]
    /// Whether anything in it can be sent to the agent.
    let hasActions: Bool
    /// Whether something was left out, or is named and isn't there.
    let hasMissing: Bool
    let kinds: Set<String>
    /// Set only if something in it calculates.
    let calls: SurfaceSource?

    init(_ text: String, most: Int = Limit.message, check: Check? = nil) throws(Refusal) {
        guard text.utf16.count <= most else { throw .tooLarge }
        guard var values = SurfaceJSON.values(in: text) else { throw .notJSON }
        guard values.count <= Limit.messages else { throw .tooManyMessages }
        guard values.allSatisfy({ $0.isWithin(depth: Limit.depth) || !$0.isObject }) else { throw .tooDeep }
        let calculates = values.contains { $0.hasMember { $0 == "@call" && $1 == "js" } }
        calls = calculates ? SurfaceSource(text, numbering: &values) : nil
        var messages: [Message] = []
        for value in values {
            guard case .object = value else { throw .notAMessage }
            guard value.isWithin(depth: Limit.depth) else { throw .tooDeep }
            guard let message = Message(value) else { throw .notAMessage }
            if let first = messages.first {
                guard message.kind != .create, message.surfaceID == first.surfaceID else {
                    throw .severalSurfaces
                }
            } else if message.kind != .create {
                throw .noCreate
            }
            messages.append(message)
            guard messages.reduce(0, { $0 + ($1.components?.count ?? 0) }) <= Limit.components else {
                throw .tooManyComponents
            }
        }
        guard let first = messages.first else { throw .noCreate }

        Self.repairIDs(&messages)
        let isWhole = check.map { Self.keepSound(&messages, $0) } ?? true
        let graph = Graph(messages)
        guard graph.hasRoot else { throw .noRoot }
        guard !graph.isEndless else { throw .endless }
        surfaceID = first.surfaceID
        hasMissing = graph.hasMissing || !isWhole
        kinds = graph.kinds
        self.messages = messages.map(\.json)
        hasActions = self.messages.contains { $0.hasMember { $0 == "event" && $1.isObject } }
    }

    static let fileEndings = [".a2ui.json", ".a2ui.jsonl"]

    /// What a file with one is called, if nobody says.
    static func name(of path: String) -> String {
        let name = (path as NSString).lastPathComponent
        let ending = fileEndings.first { name.lowercased().hasSuffix($0) }
        return String(name.dropLast(ending?.count ?? 0)).replacing("-", with: " ")
    }

    /// The first thing one says, without reading all of it.
    static func title(of source: String) -> String? {
        guard let match = source.firstMatch(of: /"(?:text|title)"\s*:\s*("(?:[^"\\]|\\.)*")/),
            let text = SurfaceJSON.value(Data(match.1.utf8))?.string
        else { return nil }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let words = line.replacing(/[#*`]/, with: "").trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : String(words.prefix(80))
    }

    // MARK: - Messages

    private struct Message {
        enum Kind: String, CaseIterable {
            case create = "createSurface"
            case components = "updateComponents"
            case data = "updateDataModel"
        }

        let kind: Kind
        let surfaceID: String
        /// What isn't an object among them is nil.
        var components: [Component?]?
        private var envelope, body: Component

        init?(_ value: JSONValue) {
            guard case .object(let envelope) = value,
                let kind = Kind.allCases.first(where: { envelope[$0.rawValue] != nil }),
                case .object(let body)? = envelope[kind.rawValue],
                let surfaceID = body["surfaceId"]?.string
            else { return nil }
            (self.kind, self.surfaceID, self.envelope, self.body) = (kind, surfaceID, envelope, body)
            components = body["components"]?.array?.map { if case .object(let part) = $0 { part } else { nil } }
            if envelope["version"].isMissing { self.envelope["version"] = "1.0" }
            if kind == .create, body["catalogId"].isMissing { self.body["catalogId"] = .string(SurfaceText.catalog) }
        }

        var json: JSONValue {
            var (envelope, body) = (envelope, body)
            if let components { body["components"] = .array(components.compactMap { $0.map(JSONValue.object) }) }
            envelope[kind.rawValue] = .object(body)
            return .object(envelope)
        }
    }

    // MARK: - Ids

    /// Where a component names another one.
    fileprivate static let references: Set = ["id", "child", "children", "trigger", "content", "componentId"]

    /// Ids have to be identifiers. Agents also write `save-button`, which can only mean one
    /// thing.
    private static func repairIDs(_ messages: inout [Message]) {
        var ordered: [String] = []
        var names: Set<String> = []
        for case .string(let id)? in messages.flatMap({ $0.components ?? [] }).map({ $0?["id"] })
        where names.insert(id).inserted {
            ordered.append(id)
        }
        var repaired: [String: String] = [:]
        for name in ordered where !isIdentifier(name) {
            var id = String(String.UnicodeScalarView(name.unicodeScalars.map { $0.properties.isIDContinue ? $0 : "_" }))
            if !isIdentifier(id) { id = "_" + id }
            while !names.insert(id).inserted { id += "_" }
            repaired[name] = id
        }
        guard !repaired.isEmpty else { return }

        func walk(_ value: JSONValue, isReference: Bool) -> JSONValue {
            switch value {
            case .string(let text): return isReference ? .string(repaired[text] ?? text) : value
            case .array(let values): return .array(values.map { walk($0, isReference: isReference) })
            case .object(let values): return .object(walk(values))
            default: return value
            }
        }
        func walk(_ values: Component) -> Component {
            guard values["@path"] == nil, values["@call"] == nil else { return values }
            return Dictionary(
                uniqueKeysWithValues: values.map { key, value in
                    (key, key == "action" ? value : walk(value, isReference: references.contains(key)))
                })
        }
        for index in messages.indices {
            messages[index].components = messages[index].components?.map { $0.map(walk) }
        }
    }

    private static func isIdentifier(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first else { return false }
        return (first == "_" || first.properties.isIDStart)
            && name.unicodeScalars.dropFirst().allSatisfy(\.properties.isIDContinue)
    }

    // MARK: - Checking

    /// Leaves out what's faulty. Answers whether that's nothing.
    private static func keepSound(_ messages: inout [Message], _ check: Check) -> Bool {
        var kinds: [String: JSONValue] = [:]
        var isWhole = true
        for index in messages.indices {
            messages[index].components = messages[index].components?.compactMap { part -> Component? in
                guard var part, let id = part["id"]?.string else {
                    isWhole = false
                    return nil
                }
                // An update may leave out what kind of component it is.
                if part["component"] == nil { part["component"] = kinds[id] }
                guard !asksForSecret(part), let sound = check(part) else {
                    isWhole = false
                    return nil
                }
                kinds[id] = part["component"]
                return sound
            }
        }
        // A2UI refuses an update of nothing, and the rest of the surface with it.
        messages.removeAll { $0.kind == .components && $0.components?.isEmpty == true }
        return isWhole
    }

    /// What's typed into a surface goes into the thread as text, so there's no field for a
    /// secret.
    private static func asksForSecret(_ part: Component) -> Bool {
        part["component"] == "TextField" && part["variant"] == "obscured"
    }

    /// The components as they are once every message is read, followed from the root.
    private struct Graph {
        private(set) var kinds: Set<String> = []
        private(set) var hasMissing = false
        private(set) var isEndless = false
        let hasRoot: Bool

        init(_ messages: [Message]) {
            var parts: [String: Component] = [:]
            for case let part? in messages.flatMap({ $0.components ?? [] }) {
                if let id = part["id"]?.string { parts[id] = part }
            }
            hasRoot = parts["root"] != nil
            kinds = Set(parts.values.compactMap { $0["component"]?.string })
            guard hasRoot else { return }
            var isOpen: [String: Bool] = [:]
            var hasMissing = false
            func isEndless(from id: String) -> Bool {
                guard let part = parts[id] else {
                    hasMissing = true
                    return false
                }
                if let isOpen = isOpen[id] { return isOpen }
                isOpen[id] = true
                defer { isOpen[id] = false }
                return Self.named(in: .object(part)).contains(where: isEndless)
            }
            self.isEndless = isEndless(from: "root")
            self.hasMissing = hasMissing
        }

        private static func named(in value: JSONValue) -> [String] {
            switch value {
            case .array(let values): values.flatMap(named)
            case .object(let values):
                values.flatMap { key, value -> [String] in
                    guard key != "action", key != "id" else { return [] }
                    guard references.contains(key) else { return named(in: value) }
                    switch value {
                    case .string(let id): return [id]
                    case .array(let values): return values.compactMap(\.string)
                    default: return named(in: value)
                    }
                }
            default: []
            }
        }
    }
}

extension JSONValue? {
    fileprivate var isMissing: Bool { self == nil || self == .some(.null) }
}

extension JSONValue {
    var isObject: Bool { if case .object = self { true } else { false } }

    /// Whether it's no more than so many objects and lists within one another.
    fileprivate func isWithin(depth: Int) -> Bool {
        switch self {
        case .array(let values): depth > 0 && values.allSatisfy { $0.isWithin(depth: depth - 1) }
        case .object(let values): depth > 0 && values.values.allSatisfy { $0.isWithin(depth: depth - 1) }
        default: true
        }
    }

    fileprivate func hasMember(_ isIt: (String, JSONValue) -> Bool) -> Bool {
        switch self {
        case .array(let values): values.contains { $0.hasMember(isIt) }
        case .object(let values): values.contains { isIt($0, $1) || $1.hasMember(isIt) }
        default: false
        }
    }
}

/// Reads JSON an agent wrote, which may be long. Decoding `JSONValue` would try one kind of
/// value after the other for each.
enum SurfaceJSON {
    /// One value, a list of messages, or messages one after another.
    static func values(in text: String) -> [JSONValue]? {
        let bytes = Data(text.utf8)
        guard let value = value(bytes) else {
            let values = sequence(bytes)?.map { value($0) }
            return values?.contains(nil) == false ? values?.compactMap(\.self) : nil
        }
        if let values = value.array ?? value["messages"]?.array { return values }
        return [value]
    }

    static func value(_ data: Data) -> JSONValue? {
        (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)).map(value)
    }

    private static func value(_ any: Any) -> JSONValue {
        switch any {
        case let text as String: .string(text)
        case let number as NSNumber:
            CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let values as [Any]: .array(values.map(value))
        case let values as [String: Any]: .object(values.mapValues(value))
        default: .null
        }
    }

    /// Nothing but spaces and commas may stand between them.
    static func sequence(_ bytes: Data) -> [Data]? {
        var values: [Data] = []
        var (depth, start) = (0, 0)
        var isInText = false
        var isEscaped = false
        for (index, byte) in bytes.enumerated() {
            if isInText {
                if isEscaped {
                    isEscaped = false
                } else if byte == UInt8(ascii: "\\") {
                    isEscaped = true
                } else if byte == UInt8(ascii: "\"") {
                    isInText = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\"") where depth > 0: isInText = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                if depth == 0 { start = index }
                depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth -= 1
                guard depth >= 0 else { return nil }
                guard depth == 0 else { continue }
                values.append(bytes[start...index])
            case UInt8(ascii: " "), UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: "\t"), UInt8(ascii: ","): continue
            default: guard depth > 0 else { return nil }
            }
        }
        return depth == 0 && !isInText && !values.isEmpty ? values : nil
    }
}

/// A path an agent wrote for one of the thread's files.
enum SurfacePath {
    /// The same without percent-encoding. Nil for one that leads out of its folder, also once
    /// it's decoded a second time: whoever gets the request may take `%2e%2e` for `..`.
    static func read(_ written: String) -> String? {
        guard let path = written.removingPercentEncoding, !path.isEmpty, !path.hasPrefix("/"),
            !path.contains(/(?i)%(?:2e|2f|5c)/), !path.contains(where: { $0 == "\\" || $0.isControl }),
            !path.split(separator: "/").contains("..")
        else { return nil }
        return path
    }
}

extension Character {
    fileprivate var isControl: Bool { unicodeScalars.contains { $0.properties.generalCategory == .control } }
}

/// Where a picture of a surface is.
enum SurfaceAddress: Equatable {
    /// One of the thread's own files.
    case storage(String)
    case workspace(String)
    case web(URL)

    /// Nil for one that leads out of its folder, or to anywhere else.
    init?(_ text: String) {
        if let match = text.wholeMatch(of: /(workspace|thread-storage):(?!\/\/)([^\s?#]+)/) {
            guard let path = SurfacePath.read(String(match.2)) else { return nil }
            self = match.1 == "workspace" ? .workspace(path) : .storage(path)
        } else if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil {
            self = .web(url)
        } else {
            return nil
        }
    }
}

/// Which surface it is, for the server to remember what was sent from it.
struct SurfacePlace: Hashable, Codable, Sendable {
    let threadId, messageId: String
    /// Which of the message's surfaces.
    let index: Int

    init(threadID: String, messageID: String, index: Int) {
        (threadId, messageId, self.index) = (threadID, messageID, index)
    }

    /// One in a file is another one as soon as the file says something else.
    init(threadID: String, file path: String, text: String) {
        let hash = text.utf16.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }
        self.init(
            threadID: threadID, messageID: String("file:\(path):\(String(hash, radix: 36))".suffix(200)), index: 0)
    }
}
