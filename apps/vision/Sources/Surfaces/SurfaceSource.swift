import Foundation
import OrderedJSON

/// What only a surface that calculates needs of its text: JavaScript sees in which order the
/// keys of an object stand, and `JSONValue` doesn't.
struct SurfaceSource: Equatable, Sendable {
    /// Its calls of `js` and its data. Two can differ in nothing but the order, so each has
    /// a number, which the messages carry along.
    private var ordered: [CoreValue] = []
    /// The thread's own files it names. A function may choose one but not put one together.
    private(set) var addresses: Set<String> = []

    private static let number = "js_order"
    /// What has the data in each kind of message.
    private static let data = ["createSurface": "dataModel", "updateDataModel": "value"]

    /// `messages` are those of the text, and get the numbers.
    init(_ text: String, numbering messages: inout [JSONValue]) {
        let bytes = Data(text.utf8)
        let roots: [CoreValue]
        if let root = try? CoreValue.parse(bytes) {
            roots = root.array ?? root["messages"]?.array ?? [root]
        } else {
            roots = (SurfaceJSON.sequence(bytes) ?? []).compactMap { try? CoreValue.parse($0) }
        }
        guard roots.count == messages.count else { return }
        for index in roots.indices { number(&messages[index], as: roots[index], isMessage: true) }
    }

    private mutating func number(_ value: inout JSONValue, as written: CoreValue, isMessage: Bool = false) {
        switch (value, written) {
        case (.string(let text), _): if text.contains(":"), SurfaceAddress(text) != nil { addresses.insert(text) }
        case (.array(var values), .array(let written)) where values.count == written.count:
            for index in values.indices { number(&values[index], as: written[index]) }
            value = .array(values)
        case (.object(var values), .object(let known)):
            for (key, written) in known { if values[key] != nil { number(&values[key]!, as: written) } }
            if values["@call"] == "js", case .object(var arguments)? = values["args"] {
                arguments[Self.number] = keep(written)
                values["args"] = .object(arguments)
            }
            for (kind, key) in Self.data where isMessage {
                guard case .object(var body)? = values[kind], let data = known[kind]?[key] else { continue }
                body[Self.number] = keep(data)
                values[kind] = .object(body)
            }
            value = .object(values)
        default: break
        }
    }

    private mutating func keep(_ value: CoreValue) -> JSONValue {
        ordered.append(value)
        return .number(Double(ordered.count - 1))
    }

    private func known(_ value: JSONValue?) -> CoreValue? {
        value?[Self.number]?.int.flatMap { ordered.indices.contains($0) ? ordered[$0] : nil }
    }

    /// The same for A2UI's code, with its data and calls as they're written.
    func core(_ value: JSONValue) -> CoreValue? {
        switch value {
        case .array(let values): return .array(values.compactMap(core))
        case .object(var values):
            if values["@call"] == "js", let known = known(values["args"]) { return known }
            var data: [String: CoreValue] = [:]
            for (kind, key) in Self.data {
                guard case .object(var body)? = values[kind], let known = known(values[kind]) else { continue }
                body[Self.number] = nil
                body[key] = nil
                guard case .object(var whole)? = core(.object(body)) else { continue }
                whole[key] = known
                data[kind] = .object(whole)
                values[kind] = nil
            }
            // The rest is by name, for it to be the same each time.
            let rest = values.compactMap { key, value in core(value).map { (key, $0) } } + data.map { ($0, $1) }
            return .object(.init(uniqueKeysWithValues: rest.sorted { $0.0 < $1.0 }))
        default: return value.core
        }
    }

    /// Data from the server, with its keys in the order they have now.
    static func core(_ value: JSONValue, like now: CoreValue?) -> CoreValue? {
        switch value {
        case .array(let values):
            let now = now?.array ?? []
            return .array(
                values.enumerated().compactMap { index, value in
                    core(value, like: now.indices.contains(index) ? now[index] : nil)
                })
        case .object(let values):
            guard case .object(let now)? = now else { return value.core }
            let keys = now.keys.filter { values[$0] != nil } + values.keys.filter { now[$0] == nil }.sorted()
            return .object(
                .init(uniqueKeysWithValues: keys.compactMap { key in
                    values[key].flatMap { core($0, like: now[key]) }.map { (key, $0) }
                }))
        default: return value.core
        }
    }
}

extension CoreValue {
    func isCall(of name: String) -> Bool {
        if case .object(let values) = self { values["@call"] == .string(name) } else { false }
    }
}
