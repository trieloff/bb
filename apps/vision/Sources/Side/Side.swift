import Foundation
import Observation
import UIKit

/// What opens beside a thread.
enum SideItem: Equatable {
    case details, changes, files
    /// A chat on the side, about an answer if there is one.
    case sideChat(about: Answer?)
    case file(SideFile)
    /// A file by the address a message has for it.
    case link(FileLink)
    /// One in the folder the thread works in.
    case path(String)
    case page(URL)
    case tab(SideTab.ID)
    /// What else the page has to choose from.
    case more
}

/// The right sidebar of a window: what each thread has open there.
@MainActor
@Observable
final class Side {
    /// Shows the sidebar, wherever the window has it.
    @ObservationIgnored var onOpen: (() -> Void)?
    @ObservationIgnored let pages = SidePages()
    @ObservationIgnored private weak var shell: WebShell?
    @ObservationIgnored private var rooms: [String: SideRoom] = [:]

    func attach(to shell: WebShell) {
        self.shell = shell
        pages.attach(to: shell)
    }

    func room(for thread: ThreadReference) -> SideRoom {
        if let room = rooms[thread.threadID] { return room }
        let session = shell.map { $0.model.session(for: $0.profile) }
        let room = SideRoom(thread: thread) { request in
            guard let session else { throw CancellationError() }
            return try await ThreadBoard.send(request, session)
        }
        room.sendPart = { request in
            guard let session else { throw CancellationError() }
            let (data, response) = try await ThreadBoard.answer(to: request, session)
            guard response?.statusCode == 206, let place = response?.value(forHTTPHeaderField: "content-range")
            else { return nil }
            return PageFiles.Part(data: data, place: place)
        }
        room.icon = { url, side in
            guard let session else { return nil }
            return await session.links.icon(of: url, fitting: side, session)
        }
        room.pages = pages
        rooms[thread.threadID] = room
        return room
    }

    /// Opens something of the thread on show, or of one that's about to be.
    func open(_ item: SideItem, in thread: ThreadReference? = nil) {
        guard let thread = thread ?? shell?.thread else { return }
        room(for: thread).open(item)
        onOpen?()
    }

    /// The details, where they list the pages and pictures.
    func openPictures(in thread: ThreadReference) {
        let room = room(for: thread)
        (room.showsPages, room.seeksPages) = (true, true)
        open(.details, in: thread)
    }

    /// The server says that a thread's tabs changed.
    func tabsDidChange(of threadID: String) {
        guard let room = rooms[threadID] else { return }
        Task { await room.tabs.load() }
    }

    /// The page opened its own panel, as a plugin or an agent may ask it to. The
    /// app shows what's in there in its place.
    func takeOver() async {
        guard let shell, let thread = shell.thread else { return }
        let tab = await shell.openTab(of: thread.threadID)
        shell.togglePanel()
        guard let tab else { return }
        let room = room(for: thread)
        if tab.content == .terminal { return await room.openRex() }
        if tab.isListed, room.tabs[tab.id] == nil { room.tabs.open(tab) }
        room.open(tab)
        onOpen?()
    }
}

/// One thread's part of the sidebar.
@MainActor
@Observable
final class SideRoom {
    /// What it has side by side, each with a way of its own from there.
    enum Pane: String, CaseIterable, Identifiable {
        case details, files, web
        var id: Self { self }

        var title: String {
            switch self {
            case .details: "Details"
            case .files: "Files"
            case .web: "Web"
            }
        }

        /// Where a tab is listed.
        init(of tab: SideTab) {
            switch tab.content {
            case .file: self = .files
            case .page: self = .web
            default: self = .details
            }
        }
    }

    enum Stop: Hashable {
        case tab(SideTab.ID)
        case changes
        case change(ChangedFile.ID)
        /// A folder of the thread's machine.
        case folder(String)
        /// The tabs themselves, to put in order.
        case order
        case more
        case automations
        case automation(Automation.ID)
    }

    /// Where the thread works.
    struct Place: Equatable, Sendable {
        var environmentIDs: [String] = []
        /// The first one's folder, and its machine.
        var root: String?
        var hostID: String?
        var projectID: String?
    }

    let thread: ThreadReference
    let tabs: SideTabs
    let changes: SideChanges
    var pane = Pane.details
    /// The way from there to what shows.
    var stops: [Stop] = [] { didSet { if stops.isEmpty { isMaximized = false } } }
    /// Whether what shows has all of the window rather than its side.
    var isMaximized = false
    /// Whether the details list each page and picture, and are to go there now.
    var showsPages = false
    var seeksPages = false
    private(set) var place = Place()
    private(set) var isOpening = false
    /// The names of the plugins the server has, by id.
    private(set) var plugins: [String: String] = [:]
    var failure: String?

    @ObservationIgnored let send: (ThreadBoard.Request) async throws -> Data
    /// The same for a part of a file; nil if the server gives none.
    @ObservationIgnored var sendPart: ((ThreadBoard.Request) async throws -> PageFiles.Part?)?
    /// The icon of a web page's site, if there's one to be had.
    @ObservationIgnored var icon: ((_ page: URL, _ side: Double) async -> UIImage?)?
    @ObservationIgnored fileprivate(set) var pages: SidePages?

    init(thread: ThreadReference, send: @escaping (ThreadBoard.Request) async throws -> Data) {
        self.thread = thread
        self.send = send
        tabs = SideTabs(threadID: thread.threadID, send: send)
        changes = SideChanges(send: send)
    }

    func load() async {
        async let tabs: Void = tabs.load()
        async let plugins: Void = readPlugins()
        await readPlace()
        _ = await (tabs, plugins)
    }

    private func readPlace() async {
        struct Thread: Decodable {
            let environmentId: String?
            let workEnvironmentIds: [String]?
            let projectId: String?
        }
        struct Environment: Decodable { let path, hostId: String? }
        guard
            let thread: Thread = await get("threads/\(thread.threadID)")
        else { return }
        var place = Place(
            environmentIDs: thread.environmentId.map { [$0] } ?? thread.workEnvironmentIds ?? [],
            projectID: thread.projectId ?? self.thread.projectID)
        if let id = place.environmentIDs.first {
            let environment: Environment? = await get("environments/\(id)")
            place.root = environment?.path
            place.hostID = environment?.hostId
        }
        if place != self.place { self.place = place }
    }

    private func readPlugins() async {
        struct Summary: Decodable {
            struct Plugin: Decodable { let id, name, status: String }
            let plugins: [Plugin]
        }
        guard plugins.isEmpty, let summary: Summary = await get("plugins/shell-summary") else {
            return
        }
        plugins = Dictionary(
            summary.plugins.filter { $0.status == "running" }.map { ($0.id, $0.name) },
            uniquingKeysWith: { $1 })
    }

    private func get<Answer: Decodable>(_ path: String) async -> Answer? {
        guard let data = try? await send(.init(method: "GET", path: path)) else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: data)
    }

    // MARK: - Tabs

    func title(of tab: SideTab) -> String {
        if case .fixed(let plugin) = tab.content { return plugins[plugin] ?? tab.title }
        return tab.title
    }

    var current: SideTab? {
        guard case .tab(let id)? = stops.first else { return nil }
        return tabs[id]
    }

    func listed(in pane: Pane) -> [SideTab] { tabs.listed.filter { Pane(of: $0) == pane } }

    func close(_ ids: Set<SideTab.ID>) {
        tabs.close(ids)
        stops.removeAll { if case .tab(let id) = $0 { ids.contains(id) } else { false } }
        for id in ids { pages?.close(id) }
    }

    /// A page's tab went on to be another.
    func follow(_ id: SideTab.ID) async {
        await tabs.load()
        if let tab = tabs[id] { pane = Pane(of: tab) }
        stops = [.tab(id)]
    }

    // MARK: - Opening

    func open(_ tab: SideTab) {
        pane = Pane(of: tab)
        switch tab.content {
        case .changes: stops = [.changes]
        case .info: stops = []
        case .other("new-tab"): stops = [.more]
        default: stops = [.tab(tab.id)]
        }
    }

    func open(_ item: SideItem) {
        switch item {
        case .details: (pane, stops) = (.details, [])
        case .changes: (pane, stops) = (.details, [.changes])
        case .files: (pane, stops) = (.files, [])
        case .more: (pane, stops) = (.details, [.more])
        case .tab(let id): if let tab = tabs[id] { open(tab) }
        case .file(let file): add(file.tab)
        case .page(let url): add(.page(url))
        case .sideChat(let answer): make { try await self.newSideChat(about: answer) }
        case .link, .path:
            if place == Place() {
                make {
                    await self.readPlace()
                    return self.file(item)?.tab
                }
            } else {
                add(file(item)?.tab)
            }
        }
    }

    func add(_ tab: SideTab?) {
        guard let tab else { return failure = "bb can’t show this file." }
        tabs.open(tab)
        pane = Pane(of: tab)
        stops = [.tab(tab.id)]
    }

    /// Opens what the server has to make first.
    private func make(_ tab: @escaping () async throws -> SideTab?) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do { add(try await tab()) } catch { failure = error.localizedDescription }
        }
    }

    /// The file that an address means here.
    func file(_ item: SideItem) -> SideFile? {
        switch item {
        case .path(let path): workspace(path)
        case .link(let link):
            if !link.path.hasPrefix("/") {
                workspace(link.path, link.lines)
            } else if let root = place.root, link.path.hasPrefix(root + "/") {
                workspace(String(link.path.dropFirst(root.count + 1)), link.lines)
            } else {
                SideFile(
                    place: .machine(
                        environmentID: place.environmentIDs.first, hostID: nil,
                        threadID: thread.threadID),
                    path: link.path, lines: link.lines)
            }
        default: nil
        }
    }

    func workspace(_ path: String, _ lines: ClosedRange<Int>? = nil) -> SideFile? {
        let environmentID = place.environmentIDs.first
        guard environmentID != nil || place.projectID != nil else { return nil }
        let steps = path.split(separator: "/").filter { $0 != "." }
        guard !steps.isEmpty, !steps.contains("..") else { return nil }
        return SideFile(
            place: .workspace(
                environmentID: environmentID, projectID: environmentID == nil ? place.projectID : nil,
                .current),
            path: steps.joined(separator: "/"), lines: lines)
    }

    /// Whether the thread can have a session there.
    var hasRex: Bool { plugins[Rex.plugin] != nil && Rex.isHere }

    /// Goes to the thread's session, which begins with the first time.
    func openRex() async {
        struct Input: Encodable { let threadId: String }
        struct Session: Decodable { let link: URL }
        await readPlugins()
        guard hasRex, !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        do {
            let input = try JSONEncoder().encode(Input(threadId: thread.threadID))
            let data = try await send(
                .init(method: "POST", path: "plugins/\(Rex.plugin)/rpc/open", body: input))
            let session = try PluginAnswer.result(Session.self, data)
            if await !Rex.open(session.link) { failure = "Rex didn’t open." }
        } catch { failure = error.localizedDescription }
    }

    private func newSideChat(about answer: Answer?) async throws -> SideTab? {
        struct Input: Encodable {
            let sourceThreadId: String
            let sourceSeqEnd: Int?
            let anchorText: String
        }
        struct Chat: Decodable { let threadId: String }
        struct Params: Encodable {
            let threadId, sourceThreadId, sourceMessageText: String
            let sourceSeqEnd: Int?
        }
        let text = answer?.text.source ?? ""
        let input = Input(
            sourceThreadId: thread.threadID, sourceSeqEnd: answer?.seqEnd, anchorText: text)
        let data = try await send(
            .init(
                method: "POST", path: "plugins/side-chat/rpc/createSideChat",
                body: try JSONEncoder().encode(input)))
        let params = Params(
            threadId: try PluginAnswer.result(Chat.self, data).threadId,
            sourceThreadId: thread.threadID, sourceMessageText: text, sourceSeqEnd: answer?.seqEnd)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return .panel(
            plugin: "side-chat", action: "side-chat", title: "Side chat",
            params: String(decoding: try encoder.encode(params), as: UTF8.self))
    }
}
