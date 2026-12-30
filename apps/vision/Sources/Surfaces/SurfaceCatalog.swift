import A2UICore
import A2UIJSON
import BasicCatalog
import Foundation
import JSONSchema
import OrderedJSON

/// The JSON of A2UI's own code. The app has a `JSONValue` as well.
typealias CoreValue = OrderedJSON.JSONValue

/// What a surface can be made of: A2UI's own parts, and the four that bb adds.
enum SurfaceCatalog {
    private static let basic = "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"

    /// One of bb's own, with the properties it knows.
    private struct Own {
        let api: AnyComponentAPI
        let properties: Set<String>
    }

    private static let own: [Own] = {
        guard let url = Bundle.main.url(forResource: "surface-catalog", withExtension: "json"),
            let data = try? Data(contentsOf: url), let catalog = SurfaceJSON.value(data),
            case .object(let components)? = catalog["components"]
        else { return [] }
        let context = A2UISchemaRegistry.makeContext()
        return components.compactMap { name, schema in
            guard let core = schema.core, let made = try? Schema(rawSchema: core, context: context) else {
                return nil
            }
            var properties: Set = ["id", "component", "@accessibility", "@catalogId", "@metadata"]
            for part in schema["allOf"]?.array ?? [] {
                if case .object(let known)? = part["properties"] { properties.formUnion(known.keys) }
            }
            return Own(api: AnyComponentAPI(name: name, schema: made), properties: properties)
        }
    }()

    private static let properties = Dictionary(uniqueKeysWithValues: own.map { ($0.api.name, $0.properties) })
    private static let components = V10BasicCatalog.components + own.map(\.api)
    private static let names = Set(components.map(\.name))

    /// A surface may name either. `opener` is asked where it wants to open an address, and
    /// `calls` have the values of `js`.
    static func all(
        opener: (any OpenURLHandler)? = nil, calls: SurfaceCalls? = nil
    ) -> [Catalog<AnyComponentAPI>] {
        let own = calls.map { [SurfaceDrawnCall(calls: $0)] } ?? []
        let functions = V10BasicFunctions.makeFunctions(openURLHandler: opener) + own
        return [SurfaceText.catalog, basic].map {
            Catalog(id: $0, protocolVersion: A2UIProtocolVersion.v10, components: components, functions: functions)
        }
    }

    private static let validator = PayloadValidator(catalog: all()[0], config: .relaxed)

    /// A property that a part doesn't have costs nothing, and is left out. With anything
    /// else wrong the part is.
    static let check: SurfaceText.Check = { component in
        // The validator lets kinds pass that it doesn't know.
        guard let name = component["component"]?.string, names.contains(name) else { return nil }
        var component = component
        if let known = properties[name] {
            component = component.filter { known.contains($0.key) }
        }
        guard let core = JSONValue.object(component).core else { return nil }
        do {
            try validator.validateComponent(core)
            return component
        } catch {
            return nil
        }
    }
}

extension JSONValue {
    /// The same for A2UI's code.
    var core: CoreValue? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? CoreValue.parse(data)
    }

    init(_ core: CoreValue) {
        self =
            if let text = core.string {
                .string(text)
            } else if let isOn = core.boolean {
                .bool(isOn)
            } else if let number = core.numeric {
                .number(number)
            } else if let values = core.array {
                .array(values.map(JSONValue.init))
            } else if let values = core.dictionaryValue {
                .object(values.mapValues(JSONValue.init))
            } else {
                .null
            }
    }

    /// What A2UI's code made of a property, with the data it's bound to filled in.
    @MainActor
    init(_ value: (any Resolved)?) {
        self =
            switch value {
            case let text as String: .string(text)
            case let isOn as Bool: .bool(isOn)
            case let number as Int: .number(Double(number))
            case let number as Double: .number(number)
            case let value as CoreValue: JSONValue(value)
            case let bound as DataBinding<String>: JSONValue(bound.value)
            case let bound as DataBinding<Bool>: bound.value.map(JSONValue.bool) ?? .null
            case let bound as DataBinding<Double>: bound.value.map(JSONValue.number) ?? .null
            case let bound as DataBinding<Int>: bound.value.map { .number(Double($0)) } ?? .null
            case let bound as DataBinding<[String]>: .array((bound.value ?? []).map(JSONValue.string))
            case let bound as DataBinding<CoreValue>: bound.value.map(JSONValue.init) ?? .null
            case let values as ResolvedArray: .array(values.elements.map { JSONValue($0) })
            case let values as ResolvedDictionary: .object(values.storage.mapValues { JSONValue($0) })
            default: .null
            }
    }
}

extension Node {
    /// A property as it's now, whatever way it's written.
    @MainActor
    func json(_ key: String) -> JSONValue { JSONValue(properties[key]) }

    /// Which one it is, among those that a list made of the same part.
    var place: String { id + (dataContextPath == "/" ? "" : dataContextPath) }
}
