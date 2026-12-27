import AVFoundation

/// The microphone and the speaker of an open line: 24 kHz, one channel, 16 bit.
@MainActor
protocol LineSound: AnyObject {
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
}

/// Not in the Simulator: it would play through the Mac's speakers.
@MainActor
final class WatchSound: LineSound {
    enum Failure: Error, LocalizedError {
        case noMicrophone
        var errorDescription: String? { "There’s no microphone to use." }
    }

    /// CallKit turns the sound on by itself.
    private let isCall: Bool
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var observers: [any NSObjectProtocol] = []
    private var isRunning = false
    private var playback = Playback()
    private var renewal: Task<Void, Never>?
    private(set) var hearsItself = false

    /// watchOS takes the connection away some 36 seconds after the sound was last
    /// turned on, also while it plays. Turning it on once more in time prevents that.
    private static let renewalPause = Duration.seconds(20)

    init(isCall: Bool) { self.isCall = isCall }

    /// Has to come before CallKit is told of a call.
    static func prepare() throws {
        try AVAudioSession.sharedInstance().setCategory(
            .playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP])
    }

    func start(
        onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void
    ) async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw VoiceRecorder.Failure.denied
        }
        let session = AVAudioSession.sharedInstance()
        if !isCall {
            try Self.prepare()
            guard try await session.activate(options: []) else { throw VoiceRecorder.Failure.couldNotStart }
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
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: played)
        engine.inputNode.installTap(
            onBus: 0, bufferSize: 2_400, format: heard,
            block: Self.tap(from: heard, to: sent, onSound))
        engine.prepare()
        try engine.start()
        player.play()
        isRunning = true
        watch(session, onNews)
        guard !isCall else { return }
        renewal = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.renewalPause)
                if !Task.isCancelled { await self?.renew() }
            }
        }
    }

    func renew() async {
        guard !isCall, isRunning else { return }
        _ = try? await AVAudioSession.sharedInstance().activate(options: [])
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

    private func watch(_ session: AVAudioSession, _ onNews: @escaping @MainActor (String) -> Void) {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: session, queue: .main
            ) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let isOver = type == AVAudioSession.InterruptionType.ended.rawValue
                MainActor.assumeIsolated {
                    onNews(isOver ? "Sound may go on" : "Sound was interrupted")
                    if isOver { self?.resume(onNews) }
                }
            },
            center.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    onNews("Sound goes another way")
                    self?.resume(onNews)
                }
            },
        ]
        onNews("Sound through \(session.currentRoute.outputs.first?.portType.rawValue ?? "nothing")")
    }

    private func resume(_ onNews: @MainActor (String) -> Void) {
        guard isRunning, !engine.isRunning else { return }
        do {
            try engine.start()
            player.play()
        } catch {
            onNews("Sound didn’t go on: \(error.localizedDescription)")
        }
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var level: Double { playback.level(at: now) }
    var remaining: Double { playback.remaining(at: now) }

    func begin(_ item: String) { playback.begin(item) }

    func play(_ sound: Data) {
        guard isRunning, let buffer = Self.buffer(sound) else { return }
        let pause = playback.add(
            length: LineFormat.seconds(sound), peak: LineFormat.peak(sound), at: now)
        if pause > 0, let silence = Self.buffer(Data(count: Int(pause * LineFormat.rate) * 2)) {
            player.scheduleBuffer(silence, completionHandler: nil)
        }
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    private static func buffer(_ sound: Data) -> AVAudioPCMBuffer? {
        let frames = sound.count / 2
        guard frames > 0,
            let format = AVAudioFormat(standardFormatWithSampleRate: LineFormat.rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
            let out = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        sound.withUnsafeBytes { bytes in
            for frame in 0..<frames {
                let sample = bytes.loadUnaligned(fromByteOffset: frame * 2, as: Int16.self)
                out[frame] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }
        return buffer
    }

    func hush() -> (item: String, seconds: Double)? {
        let heard = playback.stop(at: now)
        player.stop()
        if isRunning, engine.isRunning { player.play() }
        return heard
    }

    func setMuted(_ isMuted: Bool) { engine.inputNode.isVoiceProcessingInputMuted = isMuted }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        renewal?.cancel()
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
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
    func play(_ sound: Data) {
        _ = playback.add(length: LineFormat.seconds(sound), peak: LineFormat.peak(sound), at: now)
    }
    func hush() -> (item: String, seconds: Double)? { playback.stop(at: now) }
    func renew() async {}
    func setMuted(_ isMuted: Bool) {}
    func stop() { speaking?.cancel() }
}
