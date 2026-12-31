import AVFAudio

/// The sounds of the page's talk, from the app itself, as the page has none.
@MainActor
final class TalkSinger: OrbSinger {
    private let players = TalkPlayers()
    /// Where the orb is in its loops, for the hum to breathe with it.
    private let time: () -> Double

    init(time: @escaping () -> Double) { self.time = time }

    func hum() {
        let time = time()
        tell { $0.hum(from: time) }
    }
    func ring() { tell { $0.ring() } }
    func rest() { tell { $0.rest() } }

    private func tell(_ act: @escaping @Sendable (isolated TalkPlayers) -> Void) {
        // Nobody should hear a test on a Mac.
        #if !targetEnvironment(simulator)
            players.tell(act)
        #endif
    }
}

/// Plays in a queue of its own: the system may take its time, just when the page opens the microphone.
private actor TalkPlayers {
    private let queue = DispatchSerialQueue(label: "talk-sounds", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var humming: AVAudioPlayer?
    private var ringing: AVAudioPlayer?
    /// Whether the hum fades or has.
    private var isLeaving = false
    /// Counts what it was told, so that what was to come after an earlier one doesn't.
    private var turn = 0

    /// In the order it's told.
    nonisolated func tell(_ act: @escaping @Sendable (isolated TalkPlayers) -> Void) {
        queue.async { self.assumeIsolated(act) }
    }

    func hum(from time: Double) {
        if humming?.isPlaying == true, !isLeaving { return }
        guard AVAudioSession.sharedInstance().allowsTalk() else { return }
        turn += 1
        isLeaving = false
        if humming == nil {
            // As loud as it ever is: a player can only make it softer.
            let sound = OrbSong.own.hum().map { Double($0) * OrbSong.onLoudspeaker }
            humming = try? AVAudioPlayer(data: OrbSound.wave(sound, rate: OrbSong.rate))
            humming?.numberOfLoops = -1
            prepareTone()
        }
        guard let humming else { return }
        if !humming.isPlaying {
            humming.volume = 0
            humming.currentTime = time.truncatingRemainder(dividingBy: OrbSong.loop)
            guard humming.play() else { return }
        }
        let volume = AVAudioSession.sharedInstance().isOnLoudspeaker ? 1 : 1 / Float(OrbSong.onLoudspeaker)
        humming.setVolume(volume, fadeDuration: OrbSong.comes)
    }

    func ring() {
        guard AVAudioSession.sharedInstance().allowsTalk() else { return rest() }
        prepareTone()
        ringing?.volume = 1
        ringing?.currentTime = 0
        ringing?.play()
        leave(in: OrbSong.givesWay, after: OrbSong.toneLength)
    }

    func rest() {
        ringing?.setVolume(0, fadeDuration: OrbSong.goes)
        leave(in: OrbSong.goes, after: OrbSong.goes)
    }

    private func prepareTone() {
        guard ringing == nil else { return }
        ringing = try? AVAudioPlayer(data: OrbSound.wave(OrbSong.own.tone().map(Double.init), rate: OrbSong.rate))
        ringing?.prepareToPlay()
    }

    private func leave(in seconds: Double, after end: Double) {
        humming?.setVolume(0, fadeDuration: seconds)
        isLeaving = true
        turn += 1
        let turn = turn
        // A player that's a little late may still end what it has.
        queue.asyncAfter(deadline: .now() + end + 0.15) {
            self.assumeIsolated { if $0.turn == turn { $0.end() } }
        }
    }

    private func end() {
        humming?.stop()
        ringing?.stop()
        (humming, ringing) = (nil, nil)
        AVAudioSession.sharedInstance().leavesTalk()
    }
}
