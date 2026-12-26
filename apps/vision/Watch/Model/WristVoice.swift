import Foundation
import Observation

/// Records what the person says and has bb write it down.
@MainActor
@Observable
final class WristVoice {
    enum Stage { case listening, writing }

    /// Whom it's for, and what becomes of the words.
    struct Talk: Identifiable {
        let id: String
        let name: String
        /// Whether it lasts as long as the finger is down.
        let isHeld: Bool
        let take: @MainActor (String) -> Void
    }

    private(set) var talk: Talk?
    private(set) var stage = Stage.listening
    /// How loud it was lately, each from 0 to 1.
    private(set) var levels: [Double] = []

    /// The one that fills the screen. A finger that's down keeps its button in view.
    var open: Talk? { talk.flatMap { $0.isHeld ? nil : $0 } }

    @ObservationIgnored var write: @MainActor (Data) async throws -> String = { _ in "" }
    @ObservationIgnored var fail: @MainActor (String) -> Void = { _ in }

    @ObservationIgnored private let ear: any Ear
    @ObservationIgnored private var began: ContinuousClock.Instant?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var heard = 0
    @ObservationIgnored private var number = 0

    static let bars = 18
    /// Shorter than that nobody says anything.
    private static let shortest = Duration.milliseconds(400)
    private static let longest = Duration.seconds(120)

    init(ear: any Ear) { self.ear = ear }

    convenience init() {
        #if targetEnvironment(simulator)
            self.init(ear: PretendEar())
        #else
            self.init(ear: VoiceRecorder())
        #endif
    }

    func begin(_ talk: Talk) async {
        guard self.talk == nil else { return }
        number += 1
        let mine = number
        (self.talk, stage, levels, heard, began) = (talk, .listening, [], 0, nil)
        do {
            try await ear.start { [weak self] in self?.hear($0) }
            // The person may have let go while the system asked them.
            guard mine == number, self.talk != nil else { return ear.discard() }
            began = .now
            limit = Task { [weak self] in
                try? await Task.sleep(for: Self.longest)
                if !Task.isCancelled { await self?.finish() }
            }
        } catch {
            guard mine == number, self.talk != nil else { return }
            self.talk = nil
            fail(error.localizedDescription)
        }
    }

    /// One bar for three levels, so that it moves at a pace the eye can follow.
    private func hear(_ level: Double) {
        heard += 1
        guard heard.isMultiple(of: 3) else { return }
        levels = (levels + [level]).suffix(Self.bars)
    }

    /// The person is done. What they said is written down and goes on its way.
    func finish() async {
        guard let talk, stage == .listening else { return }
        guard let began, ContinuousClock.now - began > Self.shortest else { return cancel() }
        limit?.cancel()
        stage = .writing
        let mine = number
        do {
            let words = try await write(try ear.finish()).trimmed
            guard mine == number, self.talk != nil else { return }
            self.talk = nil
            if let words { talk.take(words) } else { fail("Nothing was understood.") }
        } catch {
            guard mine == number, self.talk != nil else { return }
            self.talk = nil
            fail(Self.reason(error))
        }
    }

    func cancel() {
        limit?.cancel()
        if stage == .listening { ear.discard() }
        talk = nil
    }

    private static func reason(_ error: any Error) -> String {
        error as? ServerLink.Failure == .status(501)
            ? "bb isn’t set up for voice." : error.localizedDescription
    }
}
