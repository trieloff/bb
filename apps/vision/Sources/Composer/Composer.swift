import SwiftUI

/// What's being written at one place, and how it goes out. It stays with its
/// thread, wherever the person is, and across launches.
@MainActor
@Observable
final class Composer {
    /// Text for the box to show in place of what it has.
    struct Shown: Equatable, Sendable {
        var version = 0
        var parts: [MessageDraft.Part] = []
        /// The selection, with a mention counting as one character.
        var from = 0
        var to = 0
    }

    struct FocusRequest: Equatable {
        var isFocused: Bool
        var count: Int
    }

    struct Insertion: Equatable {
        var text: String
        var count: Int
    }

    /// How a message goes out while the agent works.
    enum Way: Sendable { case steer, queue, later }

    /// What opens from the box and needs the keyboard's room.
    enum Panel {
        case choices, memory, times, files, pill, menu
        /// Something of the page's over what the app shows.
        case page
    }

    let place: MessageBox.Place
    let server: PromptServer
    /// What a new thread is given besides its message; nil for one there is.
    let start: ThreadStart?
    /// What a new thread may be about; nil for one there is.
    let wall: ThreadWall?
    /// The latest screenshots, to choose from.
    let tray: ShotTray

    /// What the box was last told to show. What's typed since then isn't in it.
    private(set) var shown = Shown()
    /// What the message begins with quoting, which the box shows above the text.
    private(set) var quotes: [Quote] = []
    var attachments: [MessageDraft.Attachment] = []
    /// What is still on its way to the server.
    var uploads: [FileUpload] = []
    /// Small pictures of what's attached, by path.
    var pictures: [String: UIImage] = [:]
    /// Why something wasn't sent or attached.
    var problem: String?
    /// Whether what's written now has anything to send.
    private(set) var hasText = false
    /// The issues it names, as `#12` or `owner/name#12`.
    private(set) var issues: Set<String> = []
    /// Whether a thread is being started.
    private(set) var isStarting = false
    /// How often what was written here went out.
    private(set) var departures = 0
    /// Whether the server is being told to send it later.
    private(set) var isBooking = false
    /// Whether the person picks a time to send at.
    var isScheduling = false {
        didSet { if isScheduling != oldValue { follow(.times, isOpen: isScheduling) } }
    }
    /// Whether the agent is to read all of it again, rather than a summary.
    var keepsHistory = false

    // For Composer+Options.
    var options: PromptOptions?
    /// What's only for the next message. For a new thread that's no more than how much the
    /// agent may do; `ThreadStart.choices` has the rest.
    var chosen = PromptChoices()
    var settings: PromptServer.Settings?
    @ObservationIgnored var offered: String?
    /// The agent that's about.
    @ObservationIgnored var offeredProvider: String?
    @ObservationIgnored var defaults: String?
    @ObservationIgnored var optionReads = 0

    // For Composer+Suggesting.
    var suggestions: PromptSuggestions?
    /// Where in the window the list hangs above.
    var frame = CGRect.zero
    @ObservationIgnored var found: SuggestionMatch.Found?
    @ObservationIgnored var declined: SuggestionMatch.Found?
    @ObservationIgnored var lookup: Task<Void, Never>?
    /// What the server found last, which is there before it answers again.
    @ObservationIgnored var finds: [Finds] = []
    /// Whether to take the first one, once it's known what that is.
    @ObservationIgnored var isTaking = false
    @ObservationIgnored var past: PastMessages?

    /// What a button has the box write where the cursor is.
    private(set) var insertion = Insertion(text: "", count: 0)
    /// Whether the person is writing here.
    private(set) var isEditing = false
    /// Asks the box to take the keyboard, or let go of it.
    private(set) var focusRequest = FocusRequest(isFocused: false, count: 0)
    @ObservationIgnored private var expectsWriting: ContinuousClock.Instant?
    /// What's written now, and where the cursor is.
    @ObservationIgnored private(set) var written = Shown()
    /// Where in the window the pills above the box are.
    private(set) var pillFrames: [Pill: CGRect] = [:]
    /// The row that said so: as one takes another's place, both are there.
    @ObservationIgnored private var pillRows: [Pill: UUID] = [:]
    /// The same for what tells how full the agent's memory is.
    var contextFrame = CGRect.zero

    /// The thread's messages, once they're here.
    @ObservationIgnored var conversation: () -> Conversation? = { nil }
    /// What the keyboard may not correct.
    @ObservationIgnored var knownWords: () -> KnownWords = { KnownWords([]) }
    /// The threads that are coordinators, which are suggested apart from others.
    @ObservationIgnored var coordinators: () -> [String] = { [] }
    @ObservationIgnored let drafts: DraftStore
    /// Calls a function of box.js. Nil comes back while there's no page.
    @ObservationIgnored private let page: DraftStore.Page
    /// Leads to a thread that has just begun, and says there if something went wrong.
    @ObservationIgnored var onStart: ((ThreadReference, _ problem: String?) -> Void)?
    /// Is told once, of the first message out that was sent after it came. One that was on
    /// its way already is somebody else's, and whoever is gone by then isn't told.
    @ObservationIgnored var watch: SendWatch?
    /// Gives the page a key that isn't about writing.
    @ObservationIgnored var onShortcut: ((_ key: String, _ modifiers: [String: Bool]) -> Void)?
    /// Gives the page the keyboard, as for what a shortcut opened there.
    @ObservationIgnored var onHandOver: (() -> Void)?
    /// When the box got the keyboard it has.
    @ObservationIgnored private(set) var editingSince: ContinuousClock.Instant?

    /// Whether whoever wrote only stopped for something they opened from the box.
    @ObservationIgnored private var isInterrupted = false
    /// Whether what they opened is still on its way.
    @ObservationIgnored private var expectsPanel = false
    @ObservationIgnored private var interruptions = 0
    @ObservationIgnored private var panels: Set<Panel> = []
    @ObservationIgnored private var menuLeft = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var leftSince = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var lastShortcut = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var saving: Task<Void, Never>?

    static let patience = Duration.seconds(1)
    /// Tests set it.
    @ObservationIgnored var now: () -> ContinuousClock.Instant = { .now }

    init(
        place: MessageBox.Place, server: PromptServer, drafts: DraftStore, tray: ShotTray = ShotTray(),
        settings: UserDefaults = .standard,
        page: @escaping DraftStore.Page = { _, _ in nil }
    ) {
        self.page = page
        self.place = place
        self.server = server
        self.drafts = drafts
        self.tray = tray
        start = place == .newThread ? ThreadStart(server: server, settings: settings) : nil
        wall = place == .newThread ? ThreadWall(server: server) : nil
        show(MessageDraft(stored: drafts.draft(at: place.id)))
        start?.onChange = { [weak self] in await self?.readOptions() }
    }

    // MARK: - What's written

    /// All of it, as it would go out.
    var message: MessageDraft {
        let parts = Quote.prefix(quotes, before: written.parts).joined(with: written.parts)
        return MessageDraft(parts: parts, attachments: attachments)
    }

    /// Whether there's anything to send, be it only a picture.
    var hasMessage: Bool { hasText || !attachments.isEmpty }

    /// Has the box show a draft, with the cursor at its end.
    func show(_ draft: MessageDraft) {
        let split = Quote.split(draft.parts, isWriting: isEditing)
        quotes = split.quotes
        attachments = draft.attachments
        write(split.rest, cursor: split.rest.length)
    }

    /// Has the box show other words, whatever else there is staying.
    func write(_ parts: [MessageDraft.Part], cursor: Int) {
        shown = Shown(version: shown.version + 1, parts: parts, from: cursor, to: cursor)
        written = shown
        noteText()
    }

    /// How often a key was pressed, for the sign on the button to talk. It never learns which.
    @MainActor
    @Observable
    final class Keys {
        private(set) var count = 0
        func press() { count += 1 }
    }

    @ObservationIgnored let keys = Keys()

    /// The person wrote.
    func edit(_ parts: [MessageDraft.Part], from: Int, to: Int) {
        written = Shown(version: shown.version, parts: parts, from: from, to: to)
        problem = nil
        past = nil
        tray.close()
        noteText()
        save()
        lookUp()
    }

    /// The person went elsewhere in the text.
    func select(from: Int, to: Int) {
        written.from = from
        written.to = to
        lookUp()
    }

    private func noteText() {
        let hasText = !quotes.isEmpty || written.parts.hasText
        if hasText != self.hasText { self.hasText = hasText }
        guard wall != nil else { return }
        let issues = IssueName.all(in: written.parts)
        if issues != self.issues { self.issues = issues }
    }

    /// Writes where the cursor is, as if typed.
    func insert(_ text: String) {
        insertion = Insertion(text: text, count: insertion.count + 1)
    }

    /// Names an issue where the cursor is, or takes its name out again.
    func toggle(issue name: String) {
        let (parts, cursor) =
            issues.contains(name)
            ? IssueName.removing(name, from: written.parts)
            : IssueName.adding(name, to: written.parts, at: written.from)
        write(parts, cursor: cursor)
        problem = nil
        save()
    }

    func remove(_ quote: Quote) {
        quotes.removeAll { $0.id == quote.id }
        noteText()
        save()
    }

    /// Puts a message in the box as a quote, for the person to write below it.
    func quote(_ text: String) { add(Self.quoting(text, after: message.parts)) }

    /// Puts words in the box that the person can still change, below what's there.
    func suggest(_ text: String) {
        let parts = message.parts
        add(parts.joined(with: [.text((parts.hasText ? "\n" : "") + text)]))
    }

    private func add(_ parts: [MessageDraft.Part]) {
        show(MessageDraft(parts: parts, attachments: attachments))
        save()
        requestFocus(true)
    }

    /// The way the page does it for "Add to chat".
    static func quoting(_ text: String, after parts: [MessageDraft.Part]) -> [MessageDraft.Part] {
        parts.joined(with: [.text((parts.hasText ? "\n" : "") + text.quoted + "\n")])
    }

    // MARK: - Across launches, and with the page

    /// Keeps it once there's a moment, as writing goes on.
    func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { saveNow() }
        }
    }

    func saveNow() {
        saving?.cancel()
        saving = nil
        drafts.keep(message.stored, at: place.id)
        drafts.share(at: place.id, under: pageKey, with: page)
    }

    /// What the page keeps this one's draft under, once that's known.
    private var pageKey: String? {
        switch place {
        case .newThread: return DraftStore.newThreadKey
        case .thread(let thread):
            guard let project = conversation()?.about?.projectID ?? thread.projectID else {
                return nil
            }
            return DraftStore.key(project: project, thread: thread.threadID)
        }
    }

    /// Waits until the page has what's written, for what its plugins do with that.
    func shareNow() async {
        saveNow()
        guard let pageKey else { return }
        _ = await page("setDraft", [pageKey, message.stored ?? NSNull()])
    }

    /// The page is there now. What was last written here counts, but with nothing
    /// of that, what the page has comes here.
    func meetPage() async {
        guard let pageKey else { return }
        if hasMessage || !drafts.isShared(at: place.id) {
            saveNow()
        } else if let theirs = await page("draft", [pageKey]) as? String, !hasMessage, uploads.isEmpty {
            take(theirs)
        }
    }

    /// Something in the page changed its draft, such as one of its plugins.
    func hear(_ theirs: String?, under key: String) {
        // What the page doesn't have yet is newer than what it has.
        guard key == pageKey, saving == nil, !isStarting, drafts.isShared(at: place.id),
            MessageDraft(stored: theirs) != message
        else { return }
        take(theirs)
    }

    private func take(_ stored: String?) {
        show(MessageDraft(stored: stored))
        drafts.keep(stored, at: place.id)
        drafts.noteShared(at: place.id)
    }

    // MARK: - The keyboard

    func began() {
        expectsWriting = nil
        guard !isEditing else { return }
        isEditing = true
        isInterrupted = false
        editingSince = now()
    }

    func ended() {
        guard isEditing else { return }
        isEditing = false
        editingSince = nil
        stopSuggesting()
        if saving != nil { saveNow() }
    }

    /// Has the box take the keyboard, also if it's still to come.
    func expectWriting() {
        expectsWriting = now()
        requestFocus(true)
    }

    /// Whether it's to take the keyboard as it comes into view.
    var isExpected: Bool { expectsWriting.map { now() - $0 < .seconds(3) } ?? false }

    func requestFocus(_ isFocused: Bool) {
        if !isFocused {
            leftSince = now()
            expectsWriting = nil
        }
        focusRequest = FocusRequest(isFocused: isFocused, count: focusRequest.count + 1)
    }

    /// Whether the keyboard is still to go. Someone may be back in the box before
    /// the request to leave it gets there.
    var isLeaving: Bool { editingSince.map { $0 <= leftSince } ?? true }

    /// Lets go of the keyboard for something the box opens. Whoever is writing
    /// gets it back once that's gone.
    func interrupt() {
        guard isEditing else { return }
        isInterrupted = true
        expectsPanel = true
        interruptions += 1
        let interruption = interruptions
        requestFocus(false)
        Task {
            // Something else may have come of it, or nothing.
            try? await Task.sleep(for: Self.patience * 2)
            guard interruption == interruptions else { return }
            expectsPanel = false
            goOn()
        }
    }

    /// Takes note that one of them came or went.
    func follow(_ panel: Panel, isOpen: Bool) {
        expectsPanel = false
        if isOpen {
            panels.insert(panel)
            guard panel == .page, isEditing else { return }
            isInterrupted = true
            requestFocus(false)
            if now() - lastShortcut < Self.patience { onHandOver?() }
        } else if panels.remove(panel) != nil {
            if panel == .menu { menuLeft = now() }
            goOn()
        }
    }

    func place(_ pill: Pill, at frame: CGRect, in row: UUID) {
        pillFrames[pill] = frame
        pillRows[pill] = row
    }

    func remove(_ pill: Pill, of row: UUID) {
        guard pillRows[pill] == row else { return }
        pillFrames[pill] = nil
        pillRows[pill] = nil
    }

    /// Whether a menu is open over the box, or was a moment ago. The touch beside it
    /// that closes it is no reason to stop writing.
    var hasMenu: Bool { panels.contains(.menu) || now() - menuLeft < Self.patience / 2 }

    private func goOn() {
        guard isInterrupted, !expectsPanel, panels.isEmpty else { return }
        isInterrupted = false
        requestFocus(true)
    }

    func shortcut(_ key: String, _ modifiers: [String: Bool]) {
        lastShortcut = now()
        onShortcut?(key, modifiers)
    }

    // MARK: - Sending

    private var status: String { conversation()?.pending.status ?? "" }

    /// Whether the agent can be stopped.
    var isWorking: Bool { ["active", "provisioning", "starting"].contains(status) }

    /// The way a message goes out while the agent works; nil if it's just sent.
    var usualWay: Way? {
        if isWorking { return settings?.steers != false ? .steer : .queue }
        return ["stopping", "waiting-for-host"].contains(status) ? .queue : nil
    }

    var isReady: Bool {
        guard uploads.isEmpty, !isStarting else { return false }
        guard let start else { return hasMessage }
        return hasOpening && start.isReady && options?.selection != nil
    }

    /// Whether there's something for the agent to begin with. A coordinator has its
    /// brief.
    private var hasOpening: Bool {
        hasMessage || start.map { $0.makesCoordinator && !$0.brief.isEmpty } ?? false
    }

    /// The first message of a thread, with a coordinator's brief before it.
    private var opening: MessageDraft {
        let own = message
        guard let start, start.makesCoordinator, !start.brief.isEmpty else { return own }
        let brief = MessageDraft.Part.text(start.brief + (own.parts.hasText ? "\n\n" : ""))
        return MessageDraft(parts: [brief].joined(with: own.parts), attachments: own.attachments)
    }

    /// What reading it all again would take, when it's time to sum it up first.
    var tokensToCompact: Int? {
        guard ["idle", "error"].contains(status), let usage = conversation()?.context,
            let offer = usage.offersCompacting, offer <= .now
        else { return nil }
        return usage.usedTokens
    }

    /// What the button does.
    func submit() {
        if hasOpening {
            send(usualWay ?? .queue)
        } else if isWorking {
            stop()
        }
    }

    func stop() {
        guard let pending = conversation()?.pending else { return }
        Task { await pending.stop() }
    }

    /// Has the agent read it in the middle of its work, whatever the usual way.
    func steer() { send(usualWay == nil ? .queue : .steer) }

    /// One that waits for its turn goes at once if there's nothing to wait for.
    func send(_ way: Way) {
        guard isReady else { return }
        if way == .later {
            interrupt()
            isScheduling = true
            return
        }
        guard start == nil else {
            Task { if !isStarting { problem = await begin(at: nil) } }
            return
        }
        Task { await deliver(steers: way == .steer) }
    }

    /// Has the server send it then, whether this device is on or not. Answers what
    /// went wrong.
    func send(at date: Date) async -> String? {
        // A press before this one may have taken it.
        guard !isBooking, start != nil ? hasOpening : hasMessage else { return nil }
        isBooking = true
        defer { isBooking = false }
        let problem = start == nil ? await schedule(date) : await begin(at: date)
        if problem == nil { isScheduling = false }
        return problem
    }

    private func deliver(steers: Bool) async {
        // A press before this one may have taken it.
        guard hasMessage else { return }
        let watch = watch
        let message = message
        let conversation = conversation()
        let waits = usualWay != nil && !steers
        let compacts = tokensToCompact != nil && !keepsHistory
        let words = message.words
        clear()
        // A command isn't a message, and one that waits is in the pill above.
        let echo = waits || words.isEmpty || words.hasPrefix("/") ? nil : conversation?.echo(message.parts)
        do {
            let isQueued = try await post(message, steers: steers, compacts: compacts, at: nil)
            await conversation?.pending.reload?()
            // Not before the one that waits is there to take its place.
            if isQueued { conversation?.takeBack(echo) }
            if !isQueued { await settleOptions() }
            tell(watch, of: place.thread)
        } catch {
            conversation?.takeBack(echo)
            await takeBack(message)
            problem = error.localizedDescription
        }
    }

    private func schedule(_ date: Date) async -> String? {
        let watch = watch
        do {
            _ = try await post(message, steers: false, compacts: false, at: date)
            clear()
            await conversation()?.pending.reload?()
            tell(watch, of: place.thread)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Answers whether it waits for its turn.
    private func post(
        _ message: MessageDraft, steers: Bool, compacts: Bool, at date: Date?
    ) async throws -> Bool {
        struct Answer: Decodable { let delivery: String? }
        guard case .thread(let thread) = place else { return false }
        let body = try await TimelineEngine.forPrompts().sendBody(
            .init([
                "draft": .of(message.stored ?? ""), "execution": .raw(options?.selection),
                "steers": .of(steers), "compactsFirst": .of(compacts),
                "sendAt": .of(date?.milliseconds),
            ]))
        guard let body else { return false }
        let data = try await server.post("threads/\(thread.threadID)/send", body)
        return (try? JSONDecoder().decode(Answer.self, from: data))?.delivery == "queued"
    }

    /// Starts the thread. Answers what went wrong.
    private func begin(at date: Date?) async -> String? {
        guard let start, let project = start.projectID, let options,
            let provider = options.providerId, let execution = options.selection,
            let environment = start.places?.environment, !isStarting
        else { return "Choose where it runs first." }
        struct Begun: Decodable { let id, projectId: String }
        isStarting = true
        defer { isStarting = false }
        let watch = watch
        let title = start.makesCoordinator ? start.setup?.title : nil
        let draft = opening.stored ?? ""
        var chosen = choices(for: provider)
        // For another agent than the project's usual one, the server would go by its own.
        chosen.permissionMode = options.mode
        do {
            let body = try await TimelineEngine.forPrompts().createBody(
                .init([
                    "draft": .of(draft), "projectId": .of(project),
                    "providerId": .of(provider), "execution": .raw(execution),
                    "chosen": .of(chosen), "environment": .raw(environment),
                    "sendAt": .of(date?.milliseconds),
                ]))
            guard let body else { return nil }
            let thread = try JSONDecoder().decode(
                Begun.self, from: try await server.post("threads", Self.titled(body, title)))
            // The thread is there now, whatever becomes of the rest.
            let failure = title == nil ? nil : await server.startCoordinator(thread.id)
            clear()
            self.chosen = PromptChoices()
            start.forgetWhatWasForOne()
            let begun = ThreadReference(
                profileID: server.id, threadID: thread.id, projectID: thread.projectId)
            onStart?(begun, failure)
            tell(watch, of: begun)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func tell(_ watch: SendWatch?, of thread: ThreadReference?) {
        guard let watch, let thread, watch === self.watch else { return }
        self.watch = nil
        watch.onSent(thread)
    }

    /// Has bb not look for a name itself.
    nonisolated static func titled(_ body: String, _ title: String?) -> String {
        guard let title,
            var fields = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        else { return body }
        fields["title"] = title
        let data = try? JSONSerialization.data(withJSONObject: fields)
        return data.map { String(decoding: $0, as: UTF8.self) } ?? body
    }

    private func clear() {
        departures += 1
        problem = nil
        past = nil
        tray.close()
        keepsHistory = false
        stopSuggesting()
        show(MessageDraft())
        saveNow()
    }

    /// It couldn't be sent, so it's back here, before what was written since.
    private func takeBack(_ message: MessageDraft) async {
        let current = self.message
        var merged = message
        if current.hasContent, let unsent = message.stored, let written = current.stored,
            let engine = try? await TimelineEngine.forPrompts(),
            let both = try? await engine.merge(unsent, with: written)
        {
            merged = MessageDraft(stored: both)
        }
        show(merged)
        saveNow()
    }
}

/// Somebody who waits for a message to be sent.
@MainActor
final class SendWatch {
    let onSent: (ThreadReference) -> Void
    init(onSent: @escaping (ThreadReference) -> Void) { self.onSent = onSent }
}

/// Keeps what's written but not sent, and has the page's own box have the same.
///
/// The page keeps its drafts in its web view's storage, on this device as well. So
/// what was written there before the app had a box of its own is still here, and
/// what a plugin does to the page's draft happens to the app's.
@MainActor
final class DraftStore {
    typealias Page = @MainActor (_ function: String, _ arguments: [Any]) async -> Any?

    private struct Kept: Codable {
        /// Nil once it's gone here, but not in the page.
        var draft: String?
        /// Whether the page has it, too.
        var isShared: Bool
    }

    static let newThreadKey = "bb.promptbox.contents-draft-3"

    static func key(project: String, thread: String) -> String {
        "bb.promptbox.contents-\(project)-\(thread)-3"
    }

    private static var stores: [String: DraftStore] = [:]

    #if DEBUG
        private var isOver = false

        /// For the next UI test, which begins with settings as new. A box of the one
        /// before may still be about to save.
        static func forgetAll() {
            for store in stores.values { store.isOver = true }
            stores = [:]
        }
    #endif

    /// One for all windows.
    static func of(_ server: String) -> DraftStore {
        if let known = stores[server] { return known }
        let store = DraftStore(server: server)
        stores[server] = store
        return store
    }

    private let settings: UserDefaults
    private let name: String
    private var kept: [String: Kept]

    init(server: String, settings: UserDefaults = .standard) {
        self.settings = settings
        name = "drafts.\(server)"
        kept = settings.data(forKey: name)
            .flatMap { try? JSONDecoder().decode([String: Kept].self, from: $0) } ?? [:]
    }

    func draft(at place: String) -> String? { kept[place]?.draft }
    func isShared(at place: String) -> Bool { kept[place]?.isShared ?? true }

    func keep(_ draft: String?, at place: String) {
        #if DEBUG
            if isOver { return }
        #endif
        guard kept[place]?.draft != draft else { return }
        kept[place] = Kept(draft: draft, isShared: false)
        store()
    }

    /// Has the page have it as well, once there is one.
    func share(at place: String, under key: String?, with page: @escaping Page) {
        guard let key, !isShared(at: place) else { return }
        let draft = kept[place]?.draft
        Task {
            guard await page("setDraft", [key, draft ?? NSNull()]) as? Bool == true,
                kept[place]?.draft == draft
            else { return }
            noteShared(at: place)
        }
    }

    func noteShared(at place: String) {
        kept[place] = kept[place]?.draft.map { Kept(draft: $0, isShared: true) }
        store()
    }

    private func store() { settings.set(try? JSONEncoder().encode(kept), forKey: name) }
}
