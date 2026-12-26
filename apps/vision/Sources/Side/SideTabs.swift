import Foundation
import Observation

/// A thread's tabs on the server, where other windows of bb change them as well.
/// What the person does shows at once, and is done again on top of what somebody
/// else did in the meantime.
@MainActor
@Observable
final class SideTabs {
    private struct Kept: Codable {
        let revision: Int
        let tabs: [JSONValue]
    }

    private struct Change: Encodable {
        let expectedRevision: Int
        let tabs: [JSONValue]
    }

    typealias Edit = (inout [SideTab]) -> Void

    private(set) var all: [SideTab] = []
    private(set) var hasLoaded = false
    var failure: String?

    @ObservationIgnored let threadID: String
    @ObservationIgnored private let send: (ThreadBoard.Request) async throws -> Data
    @ObservationIgnored private var kept: Kept?
    /// What the server doesn't have yet.
    @ObservationIgnored private var edits: [Edit] = []
    @ObservationIgnored private var isSending = false

    @ObservationIgnored private let pauses: [Duration]

    private static let mostTries = 4

    init(
        threadID: String, pauses: [Duration] = [0, 1, 2, 4, 8].map { .seconds($0) },
        send: @escaping (ThreadBoard.Request) async throws -> Data
    ) {
        self.threadID = threadID
        self.pauses = pauses
        self.send = send
    }

    /// The person's own in the order they have them.
    var listed: [SideTab] { all.filter(\.isListed) }

    subscript(_ id: SideTab.ID) -> SideTab? { all.first { $0.id == id } }

    private var path: String { "threads/\(threadID)/tabs" }

    /// Asks again for a while when that fails: an empty list would look like a thread
    /// with nothing open.
    func load() async {
        for pause in pauses {
            do {
                try await Task.sleep(for: pause)
                let data = try await send(.init(method: "GET", path: path))
                return take(try JSONDecoder().decode(Kept.self, from: data))
            } catch where Task.isCancelled {
                return
            } catch let error as ThreadBoard.RequestFailure where error.isMissing {
                // An older server has none.
                break
            } catch {}
        }
        hasLoaded = true
    }

    private func take(_ answer: Kept) {
        if let kept, kept.revision > answer.revision { return }
        kept = answer
        hasLoaded = true
        let next = edited(answer)
        if next != all { all = next }
    }

    private func edited(_ kept: Kept) -> [SideTab] {
        var tabs = kept.tabs.compactMap(SideTab.init)
        for edit in edits { edit(&tabs) }
        return tabs
    }

    // MARK: - Changing them

    func open(_ tab: SideTab) {
        change { tabs in
            if let index = tabs.firstIndex(where: { $0.id == tab.id }) {
                // The same file at other lines.
                tabs[index] = tab
            } else {
                tabs.append(tab)
            }
        }
    }

    func close(_ ids: Set<SideTab.ID>) { change { $0.removeAll { ids.contains($0.id) } } }

    /// Puts those the person sees in another order. The rest stay where they are.
    func arrange(_ ids: [SideTab.ID]) {
        change { tabs in
            let places = tabs.indices.filter { ids.contains(tabs[$0].id) }
            let known = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            for (place, tab) in zip(places, ids.compactMap { known[$0] }) { tabs[place] = tab }
        }
    }

    private func change(_ edit: @escaping Edit) {
        edits.append(edit)
        edit(&all)
        Task { await sendEdits() }
    }

    private func sendEdits() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        var tries = 0
        while !edits.isEmpty {
            let count = edits.count
            do {
                if kept == nil {
                    kept = try JSONDecoder().decode(
                        Kept.self, from: await send(.init(method: "GET", path: path)))
                }
                guard let kept else { return }
                let change = Change(
                    expectedRevision: kept.revision, tabs: edited(kept).map(\.json))
                let answer = try await send(
                    .init(method: "PUT", path: path, body: try JSONEncoder().encode(change)))
                edits.removeFirst(count)
                tries = 0
                take(try JSONDecoder().decode(Kept.self, from: answer))
            } catch let error as ThreadBoard.RequestFailure
                where error.status == 409 && tries < Self.mostTries
            {
                tries += 1
                kept = nil
            } catch {
                edits.removeFirst(min(count, edits.count))
                failure = error.localizedDescription
                if let kept { all = edited(kept) }
            }
        }
    }
}
