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
    /// The text the page last set. What's typed since then isn't in it.
    private(set) var draft = Draft(version: 0, parts: [], from: 0, to: 0)
    /// How loud the recording has been lately, the latest last.
    private(set) var levels: [Double] = []
    /// The buttons of the open box, to show at once as it opens.
    private(set) var controls: [Control] = []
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
    /// Where in the window the line with the thread's card is.
    var cardFrame = CGRect.zero
    /// The same for what tells of the thread's work.
    var workFrames: [ActiveWork.Section: CGRect] = [:]

    /// Calls a function of composer.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// The menu the page opens next belongs to a button here. Answers how far
    /// from the left the button is, in the page's pixels.
    @ObservationIgnored var onOpenMenu: ((CGRect) -> Double)?
    /// The page opened something of its own for a key, and gets the next ones.
    @ObservationIgnored var onHandOver: (() -> Void)?
    /// When the page was last touched.
    @ObservationIgnored var lastTouch: (() -> ContinuousClock.Instant?)?
    /// When the box got the keyboard it has.
    @ObservationIgnored private(set) var editingSince: ContinuousClock.Instant?
    @ObservationIgnored private var lastPress = ContinuousClock.now - .seconds(60)
    @ObservationIgnored private var lastKey = ContinuousClock.now - .seconds(60)

    static let levelCount = 60
    /// How long the page may take to answer a button by asking for the keyboard.
    static let patience = Duration.seconds(1)

    struct FocusRequest: Equatable {
        var isFocused: Bool
        var count: Int
    }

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
            case add, voice, other, send, stop
            /// Only says something.
            case label
            /// Tells how full the agent's context is.
            case context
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
        if !next.isCollapsed { controls = next.controls }
        if next.voice == nil { levels = [] }
        if next.isCovered || next.voice != nil {
            guard isEditing else { return }
            requestFocus(false)
            if .now - lastKey < Self.patience { onHandOver?() }
            return
        }
        if isEditing {
            if next.isLeft, previous?.isLeft == false, isTouchedSince { requestFocus(false) }
        } else if next.isFocused, previous?.isFocused == false, .now - lastPress < Self.patience {
            // Otherwise it's only the page that likes to start out focused.
            requestFocus(true)
        }
    }

    /// Whether the page was touched since the box has the keyboard. The page tells
    /// a moment later that its box was left, by when this one may be in use again.
    private var isTouchedSince: Bool {
        guard let editingSince, let touch = lastTouch?() else { return true }
        return touch > editingSince
    }

    func receive(_ draft: Draft) {
        self.draft = draft
        written = draft
        hasText = Self.hasText(draft.parts)
    }

    func hear(_ level: Double) {
        levels = Array((levels + [level]).suffix(Self.levelCount))
    }

    /// The page went away.
    func clear() {
        state = nil
        controls = []
        levels = []
        requestFocus(false)
    }

    // MARK: - To the page

    func edit(_ parts: [Part], from: Int, to: Int) {
        hasText = Self.hasText(parts)
        written = Draft(version: draft.version, parts: parts, from: from, to: to)
        let values = parts.map { part -> [String: Any] in
            switch part {
            case .text(let text): ["text": text]
            case .mention(let json, _): ["mention": json]
            }
        }
        page?("edit", [["version": draft.version, "parts": values, "from": from, "to": to]])
    }

    func select(from: Int, to: Int) { page?("select", [from, to]) }

    func began() {
        guard !isEditing else { return }
        isEditing = true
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
        focusRequest = FocusRequest(isFocused: isFocused, count: focusRequest.count + 1)
    }

    func press(_ control: Control, at frame: CGRect) {
        press(control.id, at: frame)
        if control.opensPanel, isEditing { requestFocus(false) }
    }

    /// `frame` is the button in the window. What the page opens for it points
    /// there as well.
    func press(_ id: String, at frame: CGRect? = nil) {
        lastPress = .now
        let x = frame.flatMap { onOpenMenu?($0) }
        page?("press", [id, x.map { $0 as Any } ?? NSNull()])
    }

    func submit() {
        guard let state else { return }
        if state.submit.kind == .send || hasText {
            page?("submit", [])
            // The answer matters more now than the room for another message.
            if state.isCompact { requestFocus(false) }
        } else {
            press(state.submit.id)
        }
    }

    func openOptions(at frame: CGRect) {
        lastPress = .now
        _ = onOpenMenu?(frame)
        page?("openOptions", [])
    }

    func openAttachment(_ attachment: Attachment) { page?("openAttachment", [attachment.id]) }

    struct File: Sendable {
        let name: String
        let type: String
        let data: Data
    }

    func attach(_ files: [File]) {
        page?(
            "attach",
            [
                files.map {
                    ["name": $0.name, "type": $0.type, "data": $0.data.base64EncodedString()]
                }
            ])
    }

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
