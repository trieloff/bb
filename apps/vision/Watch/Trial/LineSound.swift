import AVFoundation

/// The microphone and the speaker of an open line: 24 kHz, one channel, 16 bit.
@MainActor
protocol LineSound: AnyObject {
    func start(onSound: @escaping @Sendable (Data) -> Void, onNews: @escaping @MainActor (String) -> Void)
        async throws
    /// What's played from now on is something new.
    func beginAnew()
    func play(_ sound: Data)
    /// Stops at once, and says how many seconds were heard since it began anew.
    func hush() -> Double
    func setMuted(_ isMuted: Bool)
    func stop()
}

enum LineFormat {
    static let rate = 24_000.0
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
    private var heard = 0
    /// One more for each `beginAnew`, as what was queued before still plays.
    private var part = 0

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
        // Otherwise it hears itself speak, and interrupts itself.
        try? engine.inputNode.setVoiceProcessingEnabled(true)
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

    func beginAnew() {
        part += 1
        heard = 0
    }

    func play(_ sound: Data) {
        let frames = sound.count / 2
        guard isRunning, frames > 0,
            let format = AVAudioFormat(standardFormatWithSampleRate: LineFormat.rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
            let out = buffer.floatChannelData?[0]
        else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        sound.withUnsafeBytes { bytes in
            for frame in 0..<frames {
                let sample = bytes.loadUnaligned(fromByteOffset: frame * 2, as: Int16.self)
                out[frame] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self, part] _ in
            Task { @MainActor in
                if self?.part == part { self?.heard += frames }
            }
        }
    }

    func hush() -> Double {
        // Stopping tells of all that was queued as if it had been played.
        let seconds = Double(heard) / LineFormat.rate
        beginAnew()
        player.stop()
        if isRunning, engine.isRunning { player.play() }
        return seconds
    }

    func setMuted(_ isMuted: Bool) { engine.inputNode.isVoiceProcessingInputMuted = isMuted }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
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
    private(set) var played = 0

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

    func beginAnew() { played = 0 }
    func play(_ sound: Data) { played += sound.count }
    func hush() -> Double { Double(played / 2) / LineFormat.rate }
    func setMuted(_ isMuted: Bool) {}
    func stop() { speaking?.cancel() }
}
