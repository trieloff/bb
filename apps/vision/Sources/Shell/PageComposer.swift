import SwiftUI

/// The message box of a page, as composer.js reports it, for the app to show
/// one of its own in its place.
///
/// The page's box stays where it is, unseen, and keeps the draft: the app sends
/// it what is typed and presses its buttons. So drafts, mentions, commands and
/// what plugins add to the box go on working.
@MainActor
@Observable
final class PageComposer {
    /// What the page's box shows; nil while the page has none, or one with
    /// something in it the app doesn't know, which the page then shows itself.
    private(set) var state: State?
    /// The text the page last set, without the quotes before it. What's typed
    /// since then isn't in it.
    private(set) var draft = Draft(version: 0, parts: [], from: 0, to: 0)
    /// What the message begins with quoting, which the box shows above the text.
    private(set) var quotes: [Quote] = []
    /// How loud the recording has been lately, the latest last.
    private(set) var levels: [Double] = []
    /// The buttons of the open box, to show at once as it opens.
    private(set) var controls: [Control] = []
    /// What the page has in the line under its box, for as long.
    private(set) var footer: State.Footer?
    /// The way the page sends while the agent works, which it only says once
    /// there's a text.
    private(set) var usualMode: SendMode?
    /// Whether the person picks a time to send at.
    var isScheduling = false {
        didSet { if isScheduling != oldValue { follow(.times, isOpen: isScheduling) } }
    }
    /// What is still on its way to the page.
    var incoming: [IncomingFile] = []
    /// Why something couldn't be attached.
    var problem: String?
    /// What a button has the box write where the cursor is.
    private(set) var insertion = Insertion(text: "", count: 0)
    /// Whether the person is writing in the app's box.
    private(set) var isEditing = false
    /// What's written now, for a box that starts out anew.
    @ObservationIgnored private(set) var written: Draft?
    /// Whether the app shows what agents ask, in the place of the box.
    @ObservationIgnored private var takesAsks = false
    @ObservationIgnored private var takesForms = false
    @ObservationIgnored private var takesWork = false
    /// Asks the box to take the keyboard, or let go of it.
    private(set) var focusRequest = FocusRequest(isFocused: false, count: 0)
    /// Whether what's written now has anything to send.
    private(set) var hasText = false
    /// How high the app's box is, with what stands on it.
    private(set) var height = 0.0
    /// How much of that isn't the box.
    private(set) var lead = 0.0
    /// How high the page is, for the box to leave most of it in view.
    var room = 800.0
    /// How high the list of suggestions would like to be.
    var suggestionsHeight = 0.0
    /// Whether the device stands like a laptop, with the box on its flat half.
    var isFoldedAcross = false
    /// Where in the window the pills above the box are.
    var pillFrames: [Pill: CGRect] = [:]
    /// The same for what tells how full the agent's context is.
    var contextFrame = CGRect.zero

    /// Calls a function of composer.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// The same for one that answers.
    @ObservationIgnored var ask: ((_ function: String, _ arguments: [Any]) async -> Any?)?
    /// The menu the page opens next belongs to a button here. Answers how far
    /// from the left the button is, in the page's pixels.
    @ObservationIgnored var onOpenMenu: ((PageMenuPresenter.Opener) -> Double)?
    /// The page opened something of its own for a key, and gets the next ones.
    @ObservationIgnored var onHandOver: (() -> Void)?
    /// When the page was last touched.
    @ObservationIgnored var lastTouch: (() -> ContinuousClock.Instant?)?
    /// When the box got the keyboard it has.
    @ObservationIgnored private(set) var editingSince: ContinuousClock.Instant?
    /// Whether whoever wrote only stopped for something they opened from the box.
    @ObservationIgnored private var isInterrupted = false
    /// Whether what they opened is still on its way.
    @ObservationIgnored private var interruptions = 0
    @ObservationIgnored private var expectsPanel = false
    @ObservationIgnored private var panels: Set<Panel> = []
    @ObservationIgnored private var leftSince = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var lastPress = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var lastKey = ContinuousClock.now - .seconds(60)

    static let levelCount = 60
    /// How far above the end of the page the app puts the box of a new thread.
    static let margin = 16.0
    /// How long the page may take to answer a button by asking for the keyboard.
    static let patience = Duration.seconds(1)

    struct FocusRequest: Equatable {
        var isFocused: Bool
        var count: Int
    }

    struct Insertion: Equatable {
        var text: String
        var count: Int
    }

    /// How a message goes out while the agent works.
    enum SendMode: String, Decodable, Sendable { case steer, queue, later }

    struct Picture: Decodable, Equatable, Sendable {
        /// A data URL.
        let data: String
        /// Whether it is one colour, for the app to choose.
        let isTemplate: Bool

        var image: UIImage? {
            data.split(separator: ",", maxSplits: 1).last
                .flatMap { Data(base64Encoded: String($0)) }
                .flatMap { UIImage(data: $0, scale: 3) }?
                .withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal)
        }
    }

    struct Control: Decodable, Equatable, Identifiable, Sendable {
        enum Kind: String, Decodable, Sendable {
            case add, voice, model, other, send, stop
            /// Offers to shorten what the agent has to read again.
            case compact
            /// Only says something.
            case label
            /// Tells how full the agent's context is.
            case context
            /// Says which project a new thread is for.
            case project
        }
        let id: String
        let kind: Kind
        let title: String
        /// What the page writes on it, if anything.
        let label: String?
        /// The name of one of bb's icons.
        let icon: String?
        let picture: Picture?
        let isOn: Bool
        let isDisabled: Bool
        /// Whether it opens something to choose from.
        let isMenu: Bool
        /// Whether that is more than a menu, which wants the keyboard's room.
        let opensPanel: Bool
        /// How much of the context is used.
        var percent: Int?
        var isBusy: Bool?
        /// Whether there are other ways to send, such as after the current run.
        var hasOptions: Bool?
        /// What happens to a message while the agent works.
        var mode: SendMode?

        var symbol: String? { PageMenuIcon.symbol(for: icon) ?? PageMenuIcon.unmarked[title] }
    }

    struct Attachment: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let picture: Picture?
        let isUploading: Bool
    }

    /// The buttons of a recording, by id.
    struct Voice: Decodable, Equatable, Sendable {
        let cancel, insert, send: String
        let isTranscribing: Bool
    }

    struct State: Decodable, Equatable, Sendable {
        /// In the page's pixels, `viewport` being the height of the page.
        struct Frame: Decodable, Equatable, Sendable {
            let x, y, width, height, viewport: Double
        }
        /// What the page has in the line under the box.
        struct Footer: Decodable, Equatable, Sendable {
            /// Whether it's that of a thread yet to start.
            let isNew: Bool
            let leading, trailing: [Control]
        }
        /// What the page tells above the text, such as that a recording failed.
        struct Notice: Decodable, Equatable, Identifiable, Sendable {
            let says: Control
            let controls: [Control]

            var id: String { says.id }
        }
        /// What could go where the cursor is, such as a file or a command.
        struct Suggestions: Decodable, Equatable, Sendable {
            struct Group: Decodable, Equatable, Sendable {
                let title: String
                let items: [Control]
            }
            /// Whether there is more room below the box than above it.
            let isBelow: Bool
            let isError: Bool
            /// What the page says while it has nothing to suggest.
            let note: String?
            let groups: [Group]

            /// The one the keyboard would take.
            var current: Control? { groups.lazy.flatMap(\.items).first(where: \.isOn) }
        }
        /// The page's address, to tell one thread from another.
        let path: String
        /// Whether the page is on its way to another thread, whose box comes in a
        /// moment. Until then this is still about the last one.
        let isAway: Bool
        let frame: Frame
        let placeholder: String
        /// Whether the page shows one line, and only the most needed buttons.
        let isCollapsed: Bool
        /// Whether the page is as narrow as on a phone.
        let isCompact: Bool
        /// Whether something of the page's, such as a sheet, lies over the box.
        let isCovered: Bool
        let isFocused: Bool
        /// Whether the person turned to something else in the page.
        let isLeft: Bool
        /// Whether the page suggests what could go where the cursor is.
        let isSuggesting: Bool
        /// Nil as well if it does so in a way only the page can show.
        let suggestions: Suggestions?
        let isLocked: Bool
        let isDisabled: Bool
        let controls: [Control]
        let submit: Control
        /// Nil while the page hides it, or shows it itself.
        let footer: Footer?
        let notices: [Notice]
        let voice: Voice?
        let attachments: [Attachment]
        /// The page only counts them while the box is collapsed.
        let attachmentCount: Int
        let error: String?
    }

    /// Text, or something in it that isn't, such as the mention of a file.
    enum Part: Equatable, Sendable {
        case text(String)
        /// `json` is the page's own, to hand back as it is.
        case mention(json: String, label: String)
    }

    struct Draft: Equatable, Sendable {
        let version: Int
        let parts: [Part]
        /// The selection, with a mention counting as one character.
        let from, to: Int
    }

    // MARK: - From the page

    func receive(_ next: State?) {
        let previous = state
        state = next
        guard let next else {
            if isEditing { requestFocus(false) }
            return
        }
        if next.isAway {
            leaveThread()
            return
        }
        if !next.isCollapsed {
            controls = next.controls
            footer = next.footer
        }
        note(next.submit)
        if next.voice == nil { levels = [] }
        if next.isCovered || next.voice != nil {
            guard isEditing else { return }
            isInterrupted = true
            expectsPanel = false
            requestFocus(false)
            if .now - lastKey < Self.patience { onHandOver?() }
            return
        }
        if isEditing {
            if next.isLeft, previous?.isLeft == false, isTouchedSince { requestFocus(false) }
        } else if next.isFocused, previous?.isFocused == false, .now - lastPress < Self.patience {
            // Otherwise it's only the page that likes to start out focused.
            requestFocus(true)
        } else {
            goOn()
        }
    }

    /// Whether the page was touched since the box has the keyboard. The page tells
    /// a moment later that its box was left, by when this one may be in use again.
    private var isTouchedSince: Bool {
        guard let editingSince, let touch = lastTouch?() else { return true }
        return touch > editingSince
    }

    func receive(_ draft: Draft) {
        let split = Quote.split(draft.parts, isWriting: isEditing)
        quotes = split.quotes
        self.draft = Draft(
            version: draft.version, parts: split.rest, from: max(0, draft.from - split.length),
            to: max(0, draft.to - split.length))
        written = self.draft
        hasText = !quotes.isEmpty || Self.hasText(split.rest)
    }

    /// What was written stays with its thread.
    private func leaveThread() {
        isInterrupted = false
        incoming = []
        problem = nil
        if isEditing { requestFocus(false) }
        guard hasText || !draft.parts.isEmpty else { return }
        draft = Draft(version: -draft.version - 1, parts: [], from: 0, to: 0)
        written = nil
        quotes = []
        hasText = false
    }

    private func note(_ submit: Control) {
        if let mode = submit.mode {
            usualMode = mode
        } else if submit.kind == .send, !submit.isDisabled {
            // Nothing runs any more, so there's nothing left to choose.
            usualMode = nil
        }
    }

    func hear(_ level: Double) {
        levels = Array((levels + [level]).suffix(Self.levelCount))
    }

    /// The page went away.
    func clear() {
        state = nil
        controls = []
        footer = nil
        levels = []
        usualMode = nil
        incoming = []
        isInterrupted = false
        isScheduling = false
        requestFocus(false)
    }

    /// What the page has for a thread yet to start, while it's on show.
    var beginning: State.Footer? {
        guard let state, !state.isAway, let footer, footer.isNew else { return nil }
        return footer
    }

    /// Whether the box of a new thread is at the end, where it will be once the
    /// thread has begun, though a wide page has it at the top.
    var isBroughtDown: Bool { beginning != nil && state?.isCompact == false }

    // MARK: - To the page

    func edit(_ parts: [Part], from: Int, to: Int) {
        hasText = !quotes.isEmpty || Self.hasText(parts)
        problem = nil
        written = Draft(version: draft.version, parts: parts, from: from, to: to)
        let quoted = Quote.prefix(quotes, before: parts)
        let values = Quote.joined(quoted, parts).map { part -> [String: Any] in
            switch part {
            case .text(let text): ["text": text]
            case .mention(let json, _): ["mention": json]
            }
        }
        let start = Quote.length(quoted)
        page?(
            "edit",
            [
                [
                    "version": draft.version, "parts": values, "from": from + start,
                    "to": to + start,
                ]
            ])
    }

    func select(from: Int, to: Int) {
        let start = Quote.length(Quote.prefix(quotes, before: written?.parts ?? []))
        page?("select", [from + start, to + start])
    }

    func remove(_ quote: Quote) {
        quotes.removeAll { $0.id == quote.id }
        let rest = written ?? draft
        edit(rest.parts, from: rest.from, to: rest.to)
    }

    /// Writes where the cursor is, as if typed.
    func insert(_ text: String) {
        insertion = Insertion(text: text, count: insertion.count + 1)
    }

    func began() {
        guard !isEditing else { return }
        isEditing = true
        isInterrupted = false
        editingSince = .now
        page?("focus", [])
    }

    func ended() {
        guard isEditing else { return }
        isEditing = false
        editingSince = nil
        page?("blur", [])
    }

    func requestFocus(_ isFocused: Bool) {
        if !isFocused { leftSince = .now }
        focusRequest = FocusRequest(isFocused: isFocused, count: focusRequest.count + 1)
    }

    /// What opens from the box and needs the keyboard's room.
    enum Panel { case choices, memory, times, files, pill, menu }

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
        } else if panels.remove(panel) != nil {
            goOn()
        }
    }

    /// Whether one of the page's menus is open over the box. The touch beside it
    /// that closes it is no reason to stop writing.
    var hasMenu: Bool { panels.contains(.menu) }

    private func goOn() {
        guard isInterrupted, !expectsPanel, panels.isEmpty, let state, !state.isAway,
            !state.isCovered, state.voice == nil
        else { return }
        isInterrupted = false
        requestFocus(true)
    }

    func press(_ control: Control, at frame: CGRect) {
        press(control.id, from: .init(frame: frame))
        if control.opensPanel { interrupt() }
    }

    /// `opener` is the button in the window. What the page opens for it points
    /// there as well.
    func press(_ id: String, from opener: PageMenuPresenter.Opener? = nil) {
        expectFocus()
        let x = opener.flatMap { onOpenMenu?($0) }
        page?("press", [id, x.map { $0 as Any } ?? NSNull()])
    }

    /// Takes one of the choices a button has, by the id the page's list gives it.
    /// Should it not be there, they all show, at `frame` in the window.
    func choose(_ value: String, of control: Control, at frame: CGRect) {
        _ = onOpenMenu?(.init(frame: frame))
        page?("choose", [control.id, value])
    }

    /// Whether the keyboard is still to go. Someone may be back in the box before
    /// the request to leave it gets there.
    var isLeaving: Bool { editingSince.map { $0 <= leftSince } ?? true }

    /// The page may ask for the keyboard now, as something it does needs it.
    func expectFocus() { lastPress = .now }

    /// Whether there's anything to send, be it only a picture.
    var hasMessage: Bool { hasText || state?.attachments.isEmpty == false }

    /// How the message goes out, or nil if it just does.
    var mode: SendMode? { hasMessage ? usualMode : nil }

    func submit() {
        guard let state, !state.isAway else { return }
        guard state.submit.kind == .send || hasMessage else {
            press(state.submit.id)
            return
        }
        send(usualMode)
    }

    /// Asks when, which needs the keyboard's room.
    private func schedule() {
        interrupt()
        isScheduling = true
    }

    /// Has the agent read it in the middle of its work, whatever the button says.
    /// Answers whether there's one at work.
    func steer() -> Bool {
        guard hasMessage, usualMode != nil else { return false }
        send(.steer)
        return true
    }

    private func send(_ mode: SendMode?) {
        page?("submit", [mode != nil && mode != usualMode])
    }

    /// Whether a message sent like that waits for its turn.
    func queues(_ arguments: [Any]) -> Bool {
        let isOtherWay = arguments.first as? Bool == true
        return usualMode == (isOtherWay ? .steer : .queue)
    }

    /// Sends the message another way than the usual one.
    func send(as mode: SendMode) {
        if mode == .later { schedule() } else if hasMessage { send(mode) }
    }

    func openOptions(from opener: PageMenuPresenter.Opener) {
        expectFocus()
        _ = onOpenMenu?(opener)
        page?("openOptions", [])
    }

    /// Has the page send the message at that time. Answers what went wrong.
    func send(at date: Date) async -> String? {
        let time = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute], from: date)
        let day = String(format: "%04d-%02d-%02d", time.year ?? 0, time.month ?? 0, time.day ?? 0)
        let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        let problem = await ask?("sendLater", [day, clock]) as? String
        if problem == nil {
            isScheduling = false
        }
        return problem
    }

    func openAttachment(_ attachment: Attachment) { page?("openAttachment", [attachment.id]) }

    func key(_ key: String, modifiers: [String: Bool] = [:]) {
        lastPress = .now
        lastKey = .now
        page?("key", [key, modifiers])
    }

    /// What to suggest to whoever writes. The page does so for a draft it only kept, too.
    var suggestions: State.Suggestions? {
        guard isEditing, let state, !state.isCovered else { return nil }
        return state.suggestions
    }

    func take(_ suggestion: Control) { page?("suggest", [suggestion.id]) }

    /// Has the page leave as much room as the app's box takes.
    func setHeight(_ height: Double) {
        guard abs(height - self.height) >= 0.5 else { return }
        self.height = height
        sendHeight()
    }

    /// The page's menus open above the box, not above what stands on it.
    func setLead(_ lead: Double) {
        guard abs(lead - self.lead) >= 0.5 else { return }
        self.lead = lead
        sendHeight()
    }

    private func sendHeight() { page?("setHeight", [height, lead]) }

    /// Has the page leave its place for what agents ask to the app, or not. The
    /// forms of plugins it only leaves with `hasForms`, and for a moment after,
    /// until it has caught up with the answer.
    func takeAsks(_ isTaken: Bool, hasForms: Bool = false) {
        guard isTaken != takesAsks || hasForms != takesForms else { return }
        takesAsks = isTaken
        takesForms = hasForms
        page?("takeAsks", [isTaken, hasForms])
    }

    /// Has the page leave out what the app tells of the thread's work, or not.
    func takeWork(_ isTaken: Bool) {
        guard isTaken != takesWork else { return }
        takesWork = isTaken
        page?("takeWork", [isTaken])
    }

    /// Tells a page that has just loaded what it can't know yet.
    func introduce() {
        sendHeight()
        page?("takeAsks", [takesAsks, takesForms])
        page?("takeWork", [takesWork])
    }

    static func hasText(_ parts: [Part]) -> Bool {
        parts.contains {
            switch $0 {
            case .text(let text): text.contains { !$0.isWhitespace }
            case .mention: true
            }
        }
    }
}

extension PageComposer.Part: Decodable {
    private enum Key: CodingKey { case text, mention, label }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        if let json = try values.decodeIfPresent(String.self, forKey: .mention) {
            self = .mention(json: json, label: try values.decode(String.self, forKey: .label))
        } else {
            self = .text(try values.decode(String.self, forKey: .text))
        }
    }
}

extension PageComposer.Draft: Decodable {}
