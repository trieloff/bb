import A2UICore
import BasicCatalog
import Combine
import Foundation
import Observation
import UIKit

/// A surface that shows: what the person put in, and what was sent from it.
@MainActor
@Observable
final class SurfaceModel {
    enum Delivery: Equatable { case sending, sent }

    /// What there is to say about the last tap.
    enum Remark {
        case waits, isArchived, failed

        func words(_ ending: Ending) -> String {
            switch self {
            case .waits: "After this turn"
            case .isArchived: ending.sentence
            case .failed: "Not sent"
            }
        }
    }

    struct Broken: Error {}

    let text: SurfaceText
    /// Nil for one that nothing can be sent from.
    let place: SurfacePlace?
    /// The folder that its `workspace:` addresses are in.
    let environmentID: String?
    private(set) var root: Node?
    private(set) var deliveries: [String: Delivery] = [:]
    private(set) var remark: Remark?
    /// Whether the person did anything with it. Before that nothing is a mistake.
    private(set) var isTouched = false
    /// The values it calculates.
    let calls = SurfaceCalls()

    @ObservationIgnored private let send: (ThreadBoard.Request) async throws -> Data
    @ObservationIgnored private let desk = SurfaceDesk()
    @ObservationIgnored private var processor: MessageProcessor?
    @ObservationIgnored private(set) var surface: SurfaceViewModel?
    @ObservationIgnored private var watches: Set<AnyCancellable> = []
    @ObservationIgnored private var words: [String: MessageText] = [:]
    @ObservationIgnored private var isRestoring = false

    init(
        _ text: SurfaceText, place: SurfacePlace?, environmentID: String?,
        send: @escaping (ThreadBoard.Request) async throws -> Data
    ) throws {
        (self.text, self.place, self.environmentID, self.send) = (text, place, environmentID, send)
        // Only the one for actions: with the other one an agent could also call functions.
        let processor = MessageProcessor(
            catalogs: SurfaceCatalog.all(opener: desk, calls: calls), actionHandler: desk)
        try processor.processMessages(messages())
        guard let surface = processor.surfaceGroupModel.surfacesMap[text.surfaceID] else { throw Broken() }
        // Resolves all of it anew, so it comes before anything looks at the parts.
        if text.calls != nil { surface.agentFunctionCaller = answerAction }
        guard let root = surface.rootNode else { throw Broken() }
        (self.processor, self.surface, self.root) = (processor, surface, root)
        surface.$rootNode.dropFirst().sink { [weak self] in self?.root = $0 }.store(in: &watches)
        try surface.dataModel.watch("/") { [weak self] _ in self?.dataChanged() }.store(in: &watches)
        desk.deliver = { [weak self] in self?.deliver($0, from: $1) }
        desk.giveUp = { [weak self] in self?.giveUp($0) }
        calls.hasNews = { [weak self] in self?.renew($0) }
        calls.living = { [weak self] in self?.living ?? [] }
    }

    // MARK: - What it calculates

    /// For A2UI's code, with each call that's drawn saying where it stands.
    private func messages() throws -> CoreValue {
        guard let source = text.calls else {
            guard let messages = JSONValue.array(text.messages).core else { throw Broken() }
            return messages
        }
        return .array(
            text.messages.compactMap(source.core).map {
                let (message, checks) = SurfaceDrawnCall.place($0)
                calls.checks.formUnion(checks)
                return message
            })
    }

    @ObservationIgnored private var turn = 0

    private func renew(_ components: Set<String>) {
        guard let model = surface?.componentsModel else { return }
        turn += 1
        model.applyBatch(adding: components.compactMap(model.get).map { SurfaceDrawnCall.renew($0, turn: turn) })
    }

    private var living: Set<[String]> {
        var found: Set<[String]> = []
        func walk(_ node: Node) {
            if let id = component(of: node)?.id { found.insert([id, SurfaceDrawnCall.scope(node.dataContextPath)]) }
            node.allChildNodes.forEach(walk)
        }
        if let root = surface?.rootNode { walk(root) }
        return found
    }

    /// What it's made from. A2UI's code calls the items of a list `card_0`, `card_1` and so
    /// on, with one more number for each list around that.
    private func component(of node: Node) -> ComponentModel? {
        guard let model = surface?.componentsModel else { return nil }
        var id = node.id.prefix { $0 != "#" }
        guard node.scopeKey != nil else { return model.get(String(id)) }
        while let end = id.lastIndex(of: "_") {
            id = id[..<end]
            if let component = model.get(String(id)), component.type == node.type { return component }
        }
        return nil
    }

    /// Only actions ask here, and nothing goes to an agent: functions it could have are none
    /// of the surface's.
    private var answerAction: AgentFunctionCaller {
        { [calls, desk] call in
            if call.name == "js", call.catalogID == SurfaceText.catalog, let own = SurfaceCall(call.args),
                let value = await calls.value(of: own)
            {
                return value
            }
            desk.failed()
            throw FunctionError.functionNotFound(call.name)
        }
    }

    // MARK: - What the person does

    /// Triggers the action of a button. Without a tap nothing is ever sent or opened.
    func tap(_ node: Node) {
        guard !desk.isWaiting else { return }
        guard !undecided(node).isEmpty else { return act(node) }
        Task {
            // What it's about may change again meanwhile.
            while let call = undecided(node).first { _ = await calls.value(of: call) }
            if canTap(node) { act(node) }
        }
    }

    private func undecided(_ node: Node) -> [SurfaceCall] {
        calls.decides(on: component(of: node)?.id, scope: SurfaceDrawnCall.scope(node.dataContextPath))
    }

    private func act(_ node: Node) {
        guard !desk.isWaiting, let action = node.action(for: "action", userActivation: true) else { return }
        desk.tap = .init(component: node.place, label: String(label(of: node).prefix(400)))
        if text.calls != nil, SurfaceDrawnCall.isIn(component(of: node)?.properties["action"]) {
            desk.isWaiting = true
            deliveries[node.place] = .sending
            remark = nil
        }
        action()
        if !desk.isWaiting { desk.tap = nil }
    }

    /// What it would have sent or opened couldn't be calculated. After opening something
    /// there's nothing to say.
    private func giveUp(_ outcome: SurfaceDesk.Outcome) {
        guard let place = desk.tap?.component else { return }
        deliveries[place] = nil
        if outcome == .failed { remark = .failed }
    }

    func touch() { if !isTouched { isTouched = true } }

    /// Whether it can be tapped now.
    func canTap(_ node: Node) -> Bool {
        guard node.isValid, deliveries[node.place] == nil else { return false }
        guard case .event? = node.action(for: "action", userActivation: true)?.identity else { return true }
        return place != nil
    }

    private struct Send: Encodable {
        struct Action: Encodable {
            let name, surfaceId, sourceComponentId, timestamp: String
            let context: [String: JSONValue]
            let userMessage: String?
        }
        let place: SurfacePlace
        let label: String
        let data: JSONValue?
        let action: Action
    }

    private struct Receipt: Decodable {
        enum Delivery: String, Decodable { case sent, queued, archived }
        let delivery: Delivery
    }

    private func deliver(_ action: ResolvedAction, from tap: SurfaceDesk.Tap) {
        guard let place, case .event(let name, let context, let userMessage) = action.identity else { return }
        let data = surface?.dataModel.get("/").map(JSONValue.init)
        let input = Send(
            place: place, label: tap.label, data: data,
            action: .init(
                name: name, surfaceId: text.surfaceID, sourceComponentId: tap.component,
                timestamp: Date.now.formatted(.iso8601), context: (context ?? [:]).mapValues(JSONValue.init),
                userMessage: userMessage))
        deliveries[tap.component] = .sending
        remark = nil
        Task {
            do {
                let answer = try await send(
                    .init(method: "POST", path: "plugins/a2ui/rpc/send", body: JSONEncoder().encode(input)))
                let receipt = try PluginAnswer.result(Receipt.self, answer)
                deliveries[tap.component] = receipt.delivery == .archived ? nil : .sent
                remark =
                    switch receipt.delivery {
                    case .sent: nil
                    case .queued: .waits
                    case .archived: .isArchived
                    }
            } catch {
                deliveries[tap.component] = nil
                remark = .failed
            }
        }
    }

    /// What waited for the agent went out with its end.
    func agentIsDone() { if remark == .waits { remark = nil } }

    /// Another answer can be sent again.
    private func dataChanged() {
        guard !isRestoring else { return }
        touch()
        if deliveries.values.contains(.sent) { deliveries = [:] }
    }

    /// Shows what was sent before, from here or another device.
    func restore() async {
        struct Sent: Decodable {
            struct Entry: Decodable {
                let component: String
                let data: JSONValue?
            }
            let sent: [Entry]
        }
        guard text.hasActions, let place,
            let data = try? await send(
                .init(method: "POST", path: "plugins/a2ui/rpc/sent", body: JSONEncoder().encode(place))),
            let sent = try? PluginAnswer.result(Sent.self, data).sent, !sent.isEmpty,
            // The person was faster.
            !isTouched, deliveries.isEmpty
        else { return }
        isRestoring = true
        if let data = sent.last?.data,
            let core = text.calls == nil ? data.core : SurfaceSource.core(data, like: surface?.dataModel.get("/"))
        {
            surface?.dataModel.set("/", value: core)
        }
        isRestoring = false
        deliveries = Dictionary(sent.map { ($0.component, .sent) }, uniquingKeysWith: { $1 })
    }

    // MARK: - Words

    /// Takes Markdown apart once.
    func words(_ source: String) -> MessageText {
        if let known = words[source] { return known }
        // One that's calculated may be another each time.
        if words.count >= 400 { words = [:] }
        let text = MessageText(surface: source)
        words[source] = text
        return text
    }

    /// What it says on a part, for the thread to have if the agent wrote no other words.
    func label(of node: Node) -> String {
        let own = node.type == "Text" ? node.string(for: "text").map { words($0).plain } : nil
        let parts = [own] + (node.child(for: "child").map { [label(of: $0)] } ?? [])
            + node.children(for: "children").map { label(of: $0) }
        return parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Takes what A2UI's code reports, and lets only through what a tap brought about.
@MainActor
private final class SurfaceDesk: ActionHandling, OpenURLHandler {
    struct Tap {
        let component, label: String
    }

    enum Outcome { case opened, failed }

    var tap: Tap?
    /// Whether what was tapped still calculates what it sends.
    var isWaiting = false
    var deliver: (ResolvedAction, Tap) -> Void = { _, _ in }
    var giveUp: (Outcome) -> Void = { _ in }

    // They all come on the main thread, right from the tap or once its values are there.

    nonisolated func handle(action: ResolvedAction, from surfaceID: String) {
        MainActor.assumeIsolated {
            guard let tap else { return }
            deliver(action, tap)
            end()
        }
    }

    /// Faulty parts were left out before. What's left concerns one value, or what was tapped.
    nonisolated func handle(error: RendererError, from surfaceID: String) {
        MainActor.assumeIsolated {
            if case .generic(let error) = error, error.expression == SurfaceDrawnCall.name { return }
            failed()
        }
    }

    nonisolated func open(_ url: URL) {
        MainActor.assumeIsolated {
            guard tap != nil else { return }
            if ["http", "https", "mailto"].contains(url.scheme?.lowercased()) { UIApplication.shared.open(url) }
            if isWaiting { giveUp(.opened) }
            end()
        }
    }

    func failed() {
        guard isWaiting else { return }
        giveUp(.failed)
        end()
    }

    private func end() {
        guard isWaiting else { return }
        (isWaiting, tap) = (false, nil)
    }
}
