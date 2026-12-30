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

    private(set) var call: TalkCall?
    /// Apart from the call: only what moves with the sound follows it.
    private(set) var levels = Levels()
    /// What it's about, for the orb's metal to mirror; see `OrbAbout`.
    var mirrored: OrbSubject?
    /// Whether the person wants all of it in view and not only the bar.
    var isFull = false
    /// Whether the full view shows all that was said in place of the card.
    var showsText = false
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
    /// How long a page may take to have the Audio plugin ready.
    private static let patience = Duration.seconds(20)

    /// The call to show: one that runs, or that ended with something to say.
    var shown: TalkCall? { call?.state == .idle ? nil : call }

    func receive(_ report: TalkReport?) {
        let before = call
        guard let report else {
            clear()
            return
        }
        var next = report.call
        next.lines = report.lines.applied(to: call?.lines ?? [])
        if next != before { call = next }
        if before?.isLive != true, next.isLive {
            isFull = Self.beginsFull || wantsFull
            wantsFull = false
            showsText = false
        }
        if !next.isLive {
            isFull = false
            levels = Levels()
        }
        if (before?.answers ?? []).map(\.id) != next.answers.map(\.id) { onAnswer?() }
    }

    func hear(_ levels: Levels) {
        if call?.isLive == true { self.levels = levels }
    }

    /// The page went away, and the call with it.
    func clear() {
        call = nil
        levels = Levels()
        isFull = false
        showsText = false
        voices = nil
    }

    // MARK: - What the person does

    /// Starts a talk and opens all of it, as soon as the page can. False if it can't.
    @discardableResult
    func begin() async -> Bool {
        if call?.isLive == true {
            isFull = true
            return true
        }
        let end = ContinuousClock.now + Self.patience
        while await ask?("isReady") as? Bool != true {
            guard !Task.isCancelled, ContinuousClock.now < end else { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard !Task.isCancelled else { return false }
        wantsFull = true
        page?("start", [])
        return true
    }

    func toggleMute() {
        guard let call else { return }
        page?("setMuted", [!call.muted])
    }

    func hangUp() { page?("hangUp", []) }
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

extension TalkCall {
    /// What waits that the talk is about, if it does.
    func entry(in attention: Attention?) -> Attention.Entry? {
        guard let subject, let attention else { return nil }
        if let id = subject.entryId { return (attention.entries + attention.elsewhere).first { $0.id == id } }
        return attention.stops(first: subject.threadId).first?.entries
            .first { $0.belongs(to: subject.threadId) }
    }
}
