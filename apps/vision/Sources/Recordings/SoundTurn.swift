import AVFoundation

/// Something one hears, which stops for the next.
@MainActor
protocol Heard: AnyObject {
    func giveWay()
}

/// The device's sound. One film or recording has it at a time.
@MainActor
enum SoundTurn {
    private static weak var holder: (any Heard)?
    private static var tookSound = false

    /// - Parameter isSilent: whether it leaves the device's sound as it is.
    static func take(for next: any Heard, _ mode: AVAudioSession.Mode, isSilent: Bool = false) {
        if holder !== next { holder?.giveWay() }
        holder = next
        guard !isSilent else { return }
        // It's heard with the phone set to silent, too, as somebody asked for it. What listens to
        // the person keeps the sound as it has it.
        guard !WebShell.isTalking, !VoiceRecorder.isRecording else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: mode)
        tookSound = true
    }

    /// Lets others, such as the person's music, go on.
    static func leave(_ one: any Heard) {
        guard holder === one else { return }
        holder = nil
        guard tookSound else { return }
        tookSound = false
        let audio = AVAudioSession.sharedInstance()
        guard audio.category == .playback else { return }
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        try? audio.setCategory(.soloAmbient)
    }

    /// Has it quiet, for the person to be heard. What's still on its way doesn't play then either.
    static func clear() {
        holder?.giveWay()
        RecordingPlayer.shared.giveWay()
    }
}
