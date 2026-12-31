import Foundation
import Observation

/// Talking with bb. The page has the microphone, the sound and the connection,
/// and the app shows the call and sends commands; talk.js stands between them.
///
/// Without the Audio plugin, or with one too old to hand the call over, there
/// never is a call here, and its button in the toolbar does it all.
@MainActor
@Observable
final class PageTalk {
    struct Levels: Equatable, Sendable {
        var input = 0.0
        var output = 0.0
        /// What the microphone heard since the last time: from -1 to 1, the oldest first. Empty if the
        /// page doesn't say.
        var wave: [Double] = []
    }

    struct Voices: Decodable, Equatable, Sendable {
        struct Voice: Decodable, Equatable, Identifiable, Sendable {
            let id, name: String
            let language: String?
        }
        let provider: String
        var chosen: String
        let voices: [Voice]
    }

    private(set) var call: TalkCall? { didSet { cues.follow(.init(call)) } }
    /// What the full view shows: the call, also while the view goes after its end.
    var staged: TalkCall? { call?.isLive == true ? call : last }
    private var last: TalkCall?
    /// Apart from the call: only what moves with the sound follows it.
    private(set) var levels = Levels()
    /// What it's about, for the orb's metal to mirror; see `OrbAbout`.
    var mirrored: OrbSubject?
    /// What all orbs of the talk remember, and the way of one from the button and back.
    @ObservationIgnored let orb = OrbMemory()
    @ObservationIgnored private(set) lazy var flight = OrbFlight(orb)
    /// What's heard until the person is.
    @ObservationIgnored private(set) lazy var cues = OrbCues(
        home: TalkSinger { [orb] in Date.now.timeIntervalSince(orb.began) })
    /// Whether the person wants all of it in view and not only the bar.
    var isFull = false { didSet { if !isFull { isTyping = false } } }
    /// Whether that's in view. It comes and goes behind the ground that grows out of the button.
    var showsFull: Bool {
        guard let trip = flight.trip, trip.hasGround else { return isFull }
        return trip.showsFull && (isFull || !trip.isHere)
    }
    /// Whether the full view shows all that was said in place of the card.
    var showsText = false
    /// Whether the person writes to it, and what they have so far. Both stay while an iPhone Duo
    /// folds, which gives the full view another place.
    var isTyping = false
    var typed = ""
    /// What the lower half of a folded iPhone Duo asks, for the thread above to leave out.
    var askedBelow: Attention.Entry.ID?
    /// Nil until they were asked for, or if the server didn't say.
    private(set) var voices: Voices?

    /// Calls a function of talk.js, and waits for its answer or doesn't.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    @ObservationIgnored var ask: ((_ function: String) async -> Any?)?
    /// The voice gave an answer or took one back.
    @ObservationIgnored var onAnswer: (() -> Void)?

    #if os(visionOS)
        /// There's room for it beside the window.
        static let beginsFull = true
    #else
        static let beginsFull = false
    #endif

    /// Whether the next call opens in full, as the person asked for it from outside.
    @ObservationIgnored private var wantsFull = false
    /// The app was opened for a talk, and shows one that connects until the page has it.
    @ObservationIgnored private(set) var isAwaited = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// How long a page may take to have the Audio plugin ready.
    private static let patience = Duration.seconds(20)

    /// The call to show: one that runs, or that ended with something to say.
    var shown: TalkCall? { call?.state == .idle ? nil : call }

    func receive(_ report: TalkReport?) {
        // A page says what it has once it's there, before it was told to start.
        if isAwaited, report?.call.isLive != true, report?.call.state != .failed { return }
        stopWaiting()
        let before = call
        guard let report else {
            clear()
            return
        }
        var next = report.call
        next.lines = report.lines.applied(to: call?.lines ?? [])
        if before?.isLive == true, !next.isLive { last = before }
        if next != before { call = next }
        if before?.isLive != true, next.isLive {
            let isPressed = flight.takePress()
            (showsText, typed) = (false, "")
            flight.begin(isPressed: isPressed) { isFull = Self.beginsFull || wantsFull || isPressed }
        }
        if next.isLive { wantsFull = false }
        if !next.isLive {
            if before?.isLive == true { flight.end(isGone: next.state == .idle, isFull: isFull) }
            isFull = false
            levels = Levels()
        }
        if (before?.answers ?? []).map(\.id) != next.answers.map(\.id) { onAnswer?() }
    }

    func hear(_ levels: Levels) {
        guard call?.isLive == true else { return }
        orb.play.hear(levels.wave, level: levels.input, at: Date.now.timeIntervalSince(orb.began))
        self.levels = Levels(input: levels.input, output: levels.output)
    }

    /// The page went away, and the call with it.
    func clear() {
        guard !isAwaited else { return }
        flight.settle()
        call = nil
        levels = Levels()
        isFull = false
        showsText = false
        voices = nil
    }

    // MARK: - What the person does

    /// Shows the talk the app was opened for right away, though the page may take a while.
    func expect() {
        guard call?.isLive != true else { return }
        call = TalkCall(state: .connecting, muted: false, needsSettings: false, answers: [])
        isAwaited = true
        isFull = true
        showsText = false
        flight.arrive()
        waiting = Task { [weak self] in
            // For the page, and then for its call.
            try? await Task.sleep(for: Self.patience * 2)
            if !Task.isCancelled { self?.giveUp() }
        }
    }

    private func stopWaiting() {
        isAwaited = false
        waiting?.cancel()
        waiting = nil
    }

    /// It won't come any more.
    private func giveUp() {
        guard isAwaited else { return }
        stopWaiting()
        wantsFull = false
        last = call
        flight.end(isGone: true, isFull: isFull)
        isFull = false
        call = nil
    }

    /// Starts a talk and opens all of it, as soon as the page can. False if it can't.
    @discardableResult
    func begin() async -> Bool {
        if call?.isLive == true, !isAwaited {
            isFull = true
            return true
        }
        let end = ContinuousClock.now + Self.patience
        let wasAwaited = isAwaited
        while await ask?("isReady") as? Bool != true {
            guard !Task.isCancelled else { return false }
            guard ContinuousClock.now < end else {
                giveUp()
                return false
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        // The person may have hung up meanwhile.
        guard !Task.isCancelled, isAwaited == wasAwaited else { return false }
        wantsFull = true
        // The voice goes through what can be done here, as the lists do.
        page?("start", [["device": Device.current.rawValue]])
        return true
    }

    func toggleMute() {
        guard let call else { return }
        page?("setMuted", [!call.muted])
    }

    func hangUp() {
        page?("hangUp", [])
        giveUp()
    }
    func dismiss() { page?("dismiss", []) }

    func say(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { page?("sendText", [text]) }
    }

    func undo(_ answer: TalkCall.Answer) { page?("undo", [answer.id]) }

    /// Tells the voice what the person did on the screen, so that it doesn't
    /// ask for it again.
    func note(_ label: String, for entryID: String, isUndone: Bool = false) {
        if call?.isLive == true { page?("noteAnswer", [entryID, label, isUndone]) }
    }

    func openSettings() {
        isFull = false
        page?("openSettings", [])
        if call?.isLive == false { dismiss() }
    }

    func readVoices() async {
        guard let json = await ask?("voices") as? String else { return }
        voices = try? JSONDecoder().decode(Voices.self, from: Data(json.utf8))
    }

    func choose(_ voice: String) {
        voices?.chosen = voice
        page?("setVoice", [voice])
    }
}

extension OrbCues.Moment {
    /// The page has the microphone before it connects, and calls it connected once the voice service
    /// takes what it hears.
    init(_ call: TalkCall?) {
        guard let call, call.isLive else {
            self = .none
            return
        }
        self =
            call.isConnected
            ? .open(isMuted: call.muted, isSpeaking: call.state == .speaking) : .connecting
    }
}

extension TalkCall {
    /// What waits that the talk is about, if it does.
    func entry(in attention: Attention?) -> Attention.Entry? {
        guard let subject, let attention else { return nil }
        if let id = subject.entryId { return (attention.entries + attention.elsewhere).first { $0.id == id } }
        return attention.stops(first: subject.threadId).first?.entries
            .first { $0.belongs(to: subject.threadId) }
    }
}
