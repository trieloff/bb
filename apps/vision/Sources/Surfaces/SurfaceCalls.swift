import A2UICore
import Foundation
import JSONSchema
import Observation
import OrderedJSON

/// The values that a surface's own functions have. Until a new one is there, the old one
/// stays: what's drawn never sees that something is being calculated.
@MainActor
@Observable
final class SurfaceCalls {
    /// Where a call stands: which one of which component, for which of a list's items.
    struct Site: Hashable {
        let component: String
        let number: Int
        let scope: String
    }

    private struct State {
        var wanted: SurfaceCall?
        var shown: SurfaceAnswer?
        var shownCall: SurfaceCall?
        /// When what it shows was asked for, as a count of calls.
        var shownTurn = 0

        /// Nil if it waits for nothing.
        var awaited: SurfaceCall? { wanted == shownCall ? nil : wanted }
    }

    private struct Run {
        let script: Leash
        let turn: Int
        let sites: [Site]
        var isUnwanted = false
    }

    /// Lets go of a script along with the surface.
    private final class Leash {
        let script = SurfaceScript()
        deinit { script.stop(within: 0) }
    }

    /// Whether anything has no value yet for what it's about now.
    private(set) var isWaiting = false
    /// Whether that has gone on for so long that it should be said.
    private(set) var isSlow = false
    private(set) var hasFailed = false

    /// Draws these components again.
    @ObservationIgnored var hasNews: (Set<String>) -> Void = { _ in }
    /// The components there are, with their place in the data.
    @ObservationIgnored var living: () -> Set<[String]> = { [] }
    /// The calls that say whether something can be sent.
    @ObservationIgnored var checks: Set<String> = []

    /// Nothing is calculated for one that nobody can see, except what was tapped waits for.
    @ObservationIgnored var isAwake = true {
        didSet {
            guard isAwake != oldValue else { return }
            if !isAwake { for (call, run) in runs where askers[call] == nil { run.script.script.stop(within: 0) } }
            schedule()
        }
    }

    @ObservationIgnored private var sites: [Site: State] = [:]
    /// Those of actions, which wait for theirs.
    @ObservationIgnored private var askers: [SurfaceCall: [CheckedContinuation<CoreValue?, Never>]] = [:]
    @ObservationIgnored private var runs: [SurfaceCall: Run] = [:]
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var isScheduled = false
    @ObservationIgnored private var slowness: Task<Void, Never>?

    /// One that isn't wanted any more may still end by itself: shown while a slider moves,
    /// it's better than nothing new.
    private static let patience = 0.25
    private static let slow = Duration.milliseconds(600)

    // MARK: - Asking

    /// The value now. Nil while there's none, and if the call failed. A call that's wrong
    /// already is nil.
    func value(at site: Site, of call: SurfaceCall?) -> CoreValue? {
        var state = sites[site] ?? State()
        if let call {
            if state.wanted != call {
                state.wanted = call
                if let known = sites.values.first(where: { $0.shownCall == call }) { show(known.shown, of: call, in: &state) }
            }
        } else {
            state = State(shown: .failed)
        }
        sites[site] = state
        schedule()
        if case .value(let value)? = state.shown { return value }
        return nil
    }

    /// The value once it's there. Nil if the call fails.
    func value(of call: SurfaceCall) async -> CoreValue? {
        await withCheckedContinuation {
            askers[call, default: []].append($0)
            schedule()
        }
    }

    /// Waits until everything that's drawn has a value, but not for long.
    func settle(within time: Duration) async {
        let end = ContinuousClock.now + time
        while sites.values.contains(where: { $0.awaited != nil }), .now < end {
            // Without one that's cancelled, which wouldn't sleep at all.
            guard (try? await Task.sleep(for: .milliseconds(4))) != nil else { return }
        }
    }

    /// Whether what a component may do is still being calculated.
    func decides(on component: String?, scope: String) -> [SurfaceCall] {
        sites.compactMap { site, state in
            site.component == component && site.scope == scope && checks.contains("\(site.component) \(site.number)")
                ? state.awaited : nil
        }
    }

    // MARK: - Calculating

    /// Not at once: many are asked for in one go, and some only in passing.
    func schedule() {
        guard !isScheduled else { return }
        isScheduled = true
        Task { [weak self] in self?.start() }
    }

    fileprivate func start() {
        isScheduled = false
        // Items of a list come and go.
        if sites.contains(where: { $0.key.scope != "/" || $0.value.shown == .failed }) {
            let living = living()
            sites = sites.filter { living.contains([$0.key.component, $0.key.scope]) }
        }
        var waiting: [SurfaceCall: [Site]] = askers.mapValues { _ in [] }
        for (site, state) in sites { if let call = state.awaited { waiting[call, default: []].append(site) } }
        for (call, run) in runs where waiting[call] == nil && !run.isUnwanted {
            runs[call]?.isUnwanted = true
            run.script.script.stop(within: Self.patience)
        }
        tell()
        for (call, sites) in waiting where runs[call] == nil && (isAwake || askers[call] != nil) {
            guard SurfaceTurns.shared.take(for: self) else { return }
            turn += 1
            let leash = Leash()
            runs[call] = Run(script: leash, turn: turn, sites: sites)
            let script = leash.script
            Task { [weak self] in
                let answer = await script.run(call)
                self?.finish(call, answer)
                SurfaceTurns.shared.giveBack()
            }
        }
    }

    private func finish(_ call: SurfaceCall, _ answer: SurfaceAnswer) {
        guard let run = runs.removeValue(forKey: call) else { return }
        defer { schedule() }
        guard answer != .stopped else { return }
        var changed: Set<String> = []
        for (site, state) in sites where state.awaited != nil {
            // One from a moment ago is newer than what's there, unless something came since.
            let isNewer = run.sites.contains(site) && run.turn > state.shownTurn && answer != .failed
            guard state.awaited == call || isNewer else { continue }
            var state = state
            show(answer, of: call, in: &state, turn: run.turn)
            sites[site] = state
            changed.insert(site.component)
        }
        // Something moves, so there's nothing to say yet.
        if !isSlow { stopWatch() }
        if !changed.isEmpty { hasNews(changed) }
        for asker in askers.removeValue(forKey: call) ?? [] {
            if case .value(let value) = answer { asker.resume(returning: value) } else { asker.resume(returning: nil) }
        }
    }

    private func show(_ answer: SurfaceAnswer?, of call: SurfaceCall, in state: inout State, turn: Int? = nil) {
        if turn == nil { self.turn += 1 }
        (state.shown, state.shownCall, state.shownTurn) = (answer, call, turn ?? self.turn)
    }

    private func tell() {
        let isWaiting = sites.values.contains { $0.awaited != nil } || !askers.isEmpty
        let hasFailed = sites.values.contains { $0.shown == .failed }
        if isWaiting != self.isWaiting { self.isWaiting = isWaiting }
        if hasFailed != self.hasFailed { self.hasFailed = hasFailed }
        if isWaiting, isAwake {
            guard slowness == nil else { return }
            slowness = Task { [weak self] in
                try? await Task.sleep(for: Self.slow)
                if !Task.isCancelled { self?.isSlow = true }
            }
        } else {
            stopWatch()
            if isSlow { isSlow = false }
        }
    }

    private func stopWatch() {
        slowness?.cancel()
        slowness = nil
    }
}

/// How many functions run at once in the whole app. Each may take up much memory.
@MainActor
private final class SurfaceTurns {
    static let shared = SurfaceTurns()
    private static let most = 2

    private struct Waiting { weak var calls: SurfaceCalls? }
    private var taken = 0
    private var line: [Waiting] = []

    func take(for calls: SurfaceCalls) -> Bool {
        guard taken < Self.most else {
            if !line.contains(where: { $0.calls === calls }) { line.append(.init(calls: calls)) }
            return false
        }
        taken += 1
        return true
    }

    func giveBack() {
        taken -= 1
        while taken < Self.most, !line.isEmpty { line.removeFirst().calls?.start() }
    }
}

// MARK: - In A2UI's code

/// `js` where something is drawn. A2UI's own way for functions that take a while leaves a part
/// empty until each new value is there. So this one answers at once with what there is, and
/// has the part resolved again once there's news. In an action `js` keeps its name, which
/// no catalog has: there A2UI's way is right, as an action waits for its values.
struct SurfaceDrawnCall: FunctionImplementation {
    static let name = "js_drawn"
    private static let site = "js_site"
    private static let turn = "js_turn"

    let calls: SurfaceCalls
    let api = FunctionAPI(name: name, returnType: .any, schema: try! Schema(instance: #"{"type":"object"}"#))

    private struct NoValue: Error {}

    @MainActor
    func evaluate(arguments: [String: CoreValue], context: DataContext) throws -> CoreValue {
        var arguments = arguments
        arguments[Self.turn] = nil
        guard let words = arguments.removeValue(forKey: Self.site)?.string?.split(separator: " "),
            words.count == 2, let number = Int(words[1])
        else { throw NoValue() }
        let site = SurfaceCalls.Site(
            component: String(words[0]), number: number, scope: SurfaceDrawnCall.scope(context.path))
        let isOurs = context.activeFunctionCatalogID == SurfaceText.catalog
        // Whatever is made of a value waits for it as well.
        guard let value = calls.value(at: site, of: isOurs ? SurfaceCall(arguments) : nil) else { throw NoValue() }
        return value
    }

    static func scope(_ path: String) -> String { path.isEmpty ? "/" : path }

    /// Has each call in a message say where it stands. Answers also which of them say
    /// whether something can be sent.
    static func place(_ message: CoreValue) -> (CoreValue, checks: Set<String>) {
        guard case .object(var message) = message else { return (message, []) }
        var checks: Set<String> = []
        for kind in ["createSurface", "updateComponents"] {
            guard case .object(var body)? = message[kind], let parts = body["components"]?.array else { continue }
            body["components"] = .array(
                parts.map { part in
                    guard case .object(var part) = part, let id = part["id"]?.string else { return part }
                    var number = 0
                    for (key, value) in part where key != "action" {
                        let first = number
                        part[key] = change(value) { arguments in
                            arguments[site] = .string("\(id) \(number)")
                            number += 1
                        }
                        if key.hasSuffix("checks") { checks.formUnion((first..<number).map { "\(id) \($0)" }) }
                    }
                    return .object(part)
                })
            message[kind] = .object(body)
        }
        return (.object(message), checks)
    }

    /// A component that has news: the same, but for a number that A2UI's code sees.
    static func renew(_ component: ComponentModel, turn: Int) -> ComponentModel {
        var component = component
        component.properties = component.properties.mapValues { value in
            change(value, "js_drawn") { $0[Self.turn] = .integer(turn) }
        }
        return component
    }

    private static func change(
        _ value: CoreValue, _ name: String = "js",
        _ change: (inout [String: CoreValue]) -> Void
    ) -> CoreValue {
        switch value {
        case .array(let values): return .array(values.map { Self.change($0, name, change) })
        case .object(let values):
            var values = values.mapValues { Self.change($0, name, change) }
            if values["@call"] == .string(name) {
                var arguments = values["args"]?.dictionaryValue ?? [:]
                change(&arguments)
                values["args"] = .object(.init(uniqueKeysWithValues: arguments.map { ($0, $1) }))
                values["@call"] = .string(Self.name)
            }
            return .object(values)
        default: return value
        }
    }

    static func isIn(_ value: CoreValue?) -> Bool {
        switch value {
        case .array(let values)?: values.contains { isIn($0) }
        case .object(let values)?: value?.isCall(of: "js") == true || values.values.contains { isIn($0) }
        default: false
        }
    }
}
