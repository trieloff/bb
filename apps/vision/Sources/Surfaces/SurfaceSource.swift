import Foundation
import OrderedJSON

/// What only a surface that calculates needs of its text: JavaScript sees in which order the
/// keys of an object stand, and `JSONValue` doesn't.
struct SurfaceSource: Equatable, Sendable {
    /// Its data, and its calls of `js`.
    private var ordered: [JSONValue: CoreValue] = [:]
    /// The thread's own files it names. A function may choose one but not put one together.
    private(set) var addresses: Set<String> = []

    init(_ text: String) {
        let bytes = Data(text.utf8)
        let roots = (try? CoreValue.parse(bytes)).map { [$0] }
        for root in roots ?? (SurfaceJSON.sequence(bytes) ?? []).compactMap({ try? CoreValue.parse($0) }) {
            read(root)
        }
    }

    private mutating func read(_ value: CoreValue) {
        switch value {
        case .string(let text): if text.contains(":"), SurfaceAddress(text) != nil { addresses.insert(text) }
        case .array(let values): for value in values { read(value) }
        case .object(let values):
            for (key, value) in values {
                if Self.isData(key), value.array != nil || value.dictionaryValue != nil { ordered[JSONValue(value)] = value }
                read(value)
            }
            if value.isCall(of: "js") { ordered[JSONValue(value)] = value }
        default: break
        }
    }

    private static func isData(_ key: String) -> Bool { key == "dataModel" || key == "value" }

    /// The same for A2UI's code, with its data and calls as they're written.
    func core(_ value: JSONValue) -> CoreValue? {
        switch value {
        case .array(let values): return .array(values.compactMap(core))
        case .object(let values):
            if values["@call"] == "js", let known = ordered[value] { return known }
            // The rest is by name, for it to be the same each time.
            return .object(
                .init(
                    uniqueKeysWithValues: values.sorted { $0.key < $1.key }.compactMap { key, value in
                        ((Self.isData(key) ? ordered[value] : nil) ?? core(value)).map { (key, $0) }
                    }))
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
