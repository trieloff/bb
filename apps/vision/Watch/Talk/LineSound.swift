import AVFoundation

/// The microphone and the speaker of an open line: 24 kHz, one channel, 16 bit.
@MainActor
protocol LineSound: OrbSinger {
    /// `onSound` gets what the microphone hears, about ten times a second.
    func start(onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void)
        async throws
    /// What's played from now on belongs to this.
    func begin(_ item: String)
    func play(_ sound: Data)
    /// Stops at once, and says what was playing and how many seconds of it were heard.
    func hush() -> (item: String, seconds: Double)?
    /// How loud what plays right now is, from 0 to 1.
    var level: Double { get }
    /// Seconds until all that came has been played.
    var remaining: Double { get }
    /// Seconds of silence a reply begins with, so that it has no gaps later.
    var reserve: Double { get }
    /// How often and for how long a reply stopped, since this was last asked.
    func takeGaps() -> Playback.Gaps?
    /// Whether the microphone hears what's played, so that only one side can speak.
    var hearsItself: Bool { get }
    /// Asks the system anew to let the app keep a connection.
    func renew() async
    func setMuted(_ isMuted: Bool)
    func stop()
}

enum LineFormat {
    static let rate = 24_000.0

    static func seconds(_ sound: Data) -> Double { Double(sound.count / 2) / rate }

    /// The loudest there is in a piece, from 0 to 1.
    static func peak(_ sound: Data) -> Double {
        sound.withUnsafeBytes { bytes in
            var most = 0
            for at in stride(from: 0, to: bytes.count - 1, by: 2) {
                let sample = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: Int16.self))
                most = max(most, abs(Int(sample)))
            }
            return Double(most) / 32_768
        }
    }

    /// Each from -1 to 1.
    static func samples(_ sound: Data) -> [Float] {
        sound.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count - 1, by: 2).map {
                Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32_768
            }
        }
    }
}

/// Not in the Simulator: it would play through the Mac's speakers.
@MainActor
final class DeviceSound: LineSound {
    enum Failure: Error, LocalizedError {
        case noMicrophone
        var errorDescription: String? { "There’s no microphone to use." }
    }

    /// CallKit turns the sound on by itself.
    private let isCall: Bool
    private let engine = AVAudioEngine()
    private let tape = VoiceTape()
    private let song = OrbSongTape()
    /// One that still fades. The next has the device's sound only after it.
    private static var ending: Task<Void, Never>?
    private let kept: UserDefaults
    private var onNews: @MainActor (String) -> Void = { _ in }
    private var observers: [any NSObjectProtocol] = []
    private var isRunning = false
    private var playback: Playback
    private var renewal: Task<Void, Never>?
    private(set) var hearsItself = false

    /// watchOS takes the connection away some 36 seconds after the sound was last
    /// turned on, also while it plays. Turning it on once more in time prevents that.
    private static let renewalPause = Duration.seconds(20)
    private static let reserveKey = "voice-reserve"

    init(isCall: Bool, kept: UserDefaults = .standard) {
        self.isCall = isCall
        self.kept = kept
        playback = (kept.object(forKey: Self.reserveKey) as? Double).map(Playback.init) ?? Playback()
    }

    /// Has to come before CallKit is told of a call.
    static func prepare() async throws {
        await ending?.value
        try AVAudioSession.sharedInstance().setCategory(
            .playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP])
        #if os(watchOS)
            // The tap at the tone.
            try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
        #endif
    }

    func start(
        onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void
    ) async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw VoiceRecorder.Failure.denied
        }
        let session = AVAudioSession.sharedInstance()
        if !isCall {
            try await Self.prepare()
            #if os(watchOS)
                guard try await session.activate(options: []) else { throw VoiceRecorder.Failure.couldNotStart }
            #else
                try session.setActive(true)
            #endif
        }
        do {
            try engine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            hearsItself = true
            onNews("Hears itself: \(error.localizedDescription)")
        }
        let heard = engine.inputNode.outputFormat(forBus: 0)
        guard heard.sampleRate > 0, heard.channelCount > 0,
            let sent = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: LineFormat.rate, channels: 1,
                interleaved: true),
            let played = AVAudioFormat(standardFormatWithSampleRate: LineFormat.rate, channels: 1)
        else { throw Failure.noMicrophone }
        let voice = Self.voice(tape, played)
        engine.attach(voice)
        engine.connect(voice, to: engine.mainMixerNode, format: played)
        let cues = Self.source(played) { [song] in song.play(into: $0) }
        engine.attach(cues)
        engine.connect(cues, to: engine.mainMixerNode, format: played)
        engine.inputNode.installTap(
            onBus: 0, bufferSize: 2_400, format: heard,
            block: Self.tap(from: heard, to: sent, onSound))
        engine.prepare()
        try engine.start()
        isRunning = true
        makeSong(isLoud: session.isOnLoudspeaker && !hearsItself)
        self.onNews = onNews
        watch(session)
        #if os(watchOS)
            guard !isCall else { return }
            renewal = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: Self.renewalPause)
                    if !Task.isCancelled { await self?.renew() }
                }
            }
        #endif
    }

    func renew() async {
        guard !isCall, isRunning else { return }
        #if os(watchOS)
            _ = try? await AVAudioSession.sharedInstance().activate(options: [])
        #else
            try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    /// Takes a moment, in which it connects already. The microphone takes away what's played here, so
    /// it may be louder.
    private func makeSong(isLoud: Bool) {
        let gain = Float(isLoud ? OrbSong.onLoudspeaker : 1)
        Task.detached { [song] in
            song.load(hum: OrbSong.own.hum().map { $0 * gain }, tone: OrbSong.own.tone().map { $0 * gain })
        }
    }

    nonisolated static func voice(_ tape: VoiceTape, _ format: AVAudioFormat) -> AVAudioSourceNode {
        source(format) { tape.play(into: $0) }
    }

    /// Runs on the audio thread, too.
    private nonisolated static func source(
        _ format: AVAudioFormat, _ play: @escaping @Sendable (UnsafeMutableBufferPointer<Float>) -> Void
    ) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, _, list in
            for buffer in UnsafeMutableAudioBufferListPointer(list) { play(.init(buffer)) }
            return noErr
        }
    }

    /// Runs on the audio thread.
    private nonisolated static func tap(
        from heard: AVAudioFormat, to sent: AVAudioFormat, _ onSound: @escaping @Sendable (Data) -> Void
    ) -> AVAudioNodeTapBlock {
        let converter = AVAudioConverter(from: heard, to: sent)
        // Voice processing gives several channels, of which the first has the voice.
        converter?.channelMap = [0]
        return { buffer, _ in
            let room = AVAudioFrameCount(
                Double(buffer.frameLength) * sent.sampleRate / heard.sampleRate + 32)
            guard let converter, let out = AVAudioPCMBuffer(pcmFormat: sent, frameCapacity: room)
            else { return }
            nonisolated(unsafe) var isGiven = false
            nonisolated(unsafe) let source = buffer
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = isGiven ? .noDataNow : .haveData
                defer { isGiven = true }
                return isGiven ? nil : source
            }
            guard out.frameLength > 0, let samples = out.int16ChannelData else { return }
            onSound(Data(bytes: samples[0], count: Int(out.frameLength) * 2))
        }
    }

    private func watch(_ session: AVAudioSession) {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: session, queue: .main
            ) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let isOver = type == AVAudioSession.InterruptionType.ended.rawValue
                MainActor.assumeIsolated {
                    self?.onNews(isOver ? "Sound may go on" : "Sound was interrupted")
                    if isOver { self?.resume() }
                }
            },
            center.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onNews("Sound goes another way")
                    self?.resume()
                }
            },
        ]
        onNews("Sound through \(session.currentRoute.outputs.first?.portType.rawValue ?? "nothing")")
    }

    private func resume() {
        guard isRunning, !engine.isRunning else { return }
        song.resume()
        do {
            try engine.start()
        } catch {
            onNews("Sound didn’t go on: \(error.localizedDescription)")
        }
    }

    var level: Double { playback.level(at: tape.now) }
    var remaining: Double { playback.remaining(at: tape.now) }
    var reserve: Double { playback.reserve }
    func takeGaps() -> Playback.Gaps? { playback.takeGaps() }

    func begin(_ item: String) { playback.begin(item) }

    func play(_ sound: Data) {
        guard isRunning, sound.count > 1 else { return }
        let before = playback.gaps
        let start = playback.add(
            length: LineFormat.seconds(sound), peak: LineFormat.peak(sound), at: tape.now,
            cameAt: ProcessInfo.processInfo.systemUptime)
        tape.add(LineFormat.samples(sound), at: start)
        if playback.gaps != before {
            onNews("Voice stopped for \(LineLog.seconds(playback.gaps.seconds - before.seconds))")
        }
    }

    func hush() -> (item: String, seconds: Double)? {
        defer { tape.cut() }
        return playback.stop(at: tape.now)
    }

    func hum() { song.hum() }
    func ring() { song.ring() }
    func rest() { song.rest() }

    func setMuted(_ isMuted: Bool) { engine.inputNode.isVoiceProcessingInputMuted = isMuted }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        renewal?.cancel()
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        kept.set(playback.reserve, forKey: Self.reserveKey)
        guard song.isSounding else { return close() }
        tape.cut()
        Self.ending = Task {
            try? await Task.sleep(for: .seconds(OrbSong.goes))
            close()
        }
    }

    private func close() {
        engine.stop()
        if !isCall {
            try? AVAudioSession.sharedInstance().setActive(
                false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Says nothing and plays nothing, at the pace of a real one.
@MainActor
final class PretendSound: LineSound {
    private var speaking: Task<Void, Never>?
    private var playback = Playback()
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    let hearsItself = false

    func start(
        onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void
    ) async throws {
        speaking = Task {
            while !Task.isCancelled {
                onSound(Data(count: Int(LineFormat.rate / 10) * 2))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    var level: Double { playback.level(at: now) }
    var remaining: Double { playback.remaining(at: now) }
    func begin(_ item: String) { playback.begin(item) }
    var reserve: Double { playback.reserve }
    func takeGaps() -> Playback.Gaps? { playback.takeGaps() }
    func play(_ sound: Data) {
        _ = playback.add(
            length: LineFormat.seconds(sound), peak: LineFormat.peak(sound), at: now, cameAt: now)
    }
    func hush() -> (item: String, seconds: Double)? { playback.stop(at: now) }
    func renew() async {}
    func setMuted(_ isMuted: Bool) {}
    func hum() {}
    func ring() {}
    func rest() {}
    func stop() { speaking?.cancel() }
}
