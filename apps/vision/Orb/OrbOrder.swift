extension OrbState {
    /// What wins when several are true. Whoever speaks is heard anyway, and that it works is
    /// worth more than that the microphone is off, which its button shows as well.
    init(isLive: Bool, isConnected: Bool, isSpeaking: Bool, isWorking: Bool, isMuted: Bool) {
        self =
            !isLive ? .over : !isConnected ? .connecting : isSpeaking ? .speaking
            : isWorking ? .working : isMuted ? .muted : .listening
    }

    /// Whether it ever changes by itself.
    var moves: Bool { loop > 0 }
}
