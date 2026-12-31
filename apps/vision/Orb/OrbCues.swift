import AVFAudio

/// Whatever can make an `OrbSong` heard. If it can't, it leaves it, and nobody waits for it.
@MainActor
protocol OrbSinger: AnyObject {
    /// Comes slowly and goes on. Asked once more, it only sees to it that it still does.
    func hum()
    /// The hum gives way to the one tone.
    func ring()
    /// Whatever is to be heard fades.
    func rest()
}

/// Which sound a talk has when: a hum while it connects, and a tone once the person is heard.
@MainActor
final class OrbCues {
    enum Moment: Equatable {
        /// There's no talk.
        case none
        /// Nobody hears the person: for the first time, or as the connection broke.
        case connecting
        case open(isMuted: Bool, isSpeaking: Bool)
    }

    /// Where no orb is that it could come from.
    private let home: (any OrbSinger)?
    /// Where the orb is.
    weak var place: (any OrbSinger)? {
        didSet {
            guard place !== oldValue, isHumming else { return }
            (oldValue ?? home)?.rest()
            singer?.hum()
        }
    }
    var onRing: () -> Void = {}

    /// What connects sooner is silent until the tone.
    private let patience: Duration
    private let glance: Duration
    private var moment = Moment.none
    private var isHumming = false
    /// Whether the person is still to be told that they're heard.
    private var owesTone = false
    /// Whether the tone may still be heard.
    private var hasRung = false
    private var humming: Task<Void, Never>?

    init(home: (any OrbSinger)? = nil, patience: Duration = .milliseconds(500), glance: Duration = .seconds(1)) {
        (self.home, self.patience, self.glance) = (home, patience, glance)
    }

    private var singer: (any OrbSinger)? { place ?? home }

    func follow(_ next: Moment) {
        guard next != moment else { return }
        moment = next
        switch next {
        case .connecting:
            owesTone = true
            wait()
        case .open(_, isSpeaking: true):
            // Who is spoken to knows that it's connected.
            owesTone = false
            rest()
        case .open(isMuted: true, _):
            // It's still to come, once the microphone is on.
            rest()
        case .open:
            guard owesTone else { return }
            stopWaiting()
            (owesTone, hasRung) = (false, true)
            singer?.ring()
            onRing()
        case .none:
            owesTone = false
            rest()
        }
    }

    private func wait() {
        humming?.cancel()
        humming = Task { [weak self, patience, glance] in
            try? await Task.sleep(for: patience)
            // Headphones that go over to a call can stop it at any time.
            while !Task.isCancelled, let self {
                isHumming = true
                singer?.hum()
                try? await Task.sleep(for: glance)
            }
        }
    }

    private func stopWaiting() {
        humming?.cancel()
        (humming, isHumming) = (nil, false)
    }

    private func rest() {
        if isHumming || hasRung { singer?.rest() }
        hasRung = false
        stopWaiting()
    }
}

extension AVAudioSession {
    /// Rather than through something in or on the ears.
    var isOnLoudspeaker: Bool {
        currentRoute.outputs.contains { [.builtInSpeaker, .carAudio].contains($0.portType) }
    }
}
