import AVFoundation
import Foundation

/// Records voice input for the page, which has bb transcribe it. The format
/// is the iPhone and iPad app's: mono AAC in an .m4a file, sent as base64.
@MainActor
final class VoiceRecorder {
    enum Failure: Error, LocalizedError {
        case busy, denied, couldNotStart, notRecording
        var errorDescription: String? {
            switch self {
            case .busy: "Voice recording already started"
            case .denied: "Microphone permission denied"
            case .couldNotStart: "The microphone could not start recording"
            case .notRecording: "No voice recording is running"
            }
        }
    }

    /// Whether any of them does.
    private(set) static var isRecording = false

    private var recorder: AVAudioRecorder?
    private var levels: Task<Void, Never>?
    private var isStarting = false

    func start(onLevel: @escaping @MainActor (Double) -> Void) async throws {
        guard recorder == nil, !isStarting else { throw Failure.busy }
        isStarting = true
        defer { isStarting = false }
        guard await AVAudioApplication.requestRecordPermission() else { throw Failure.denied }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default)
        try audio.setActive(true)
        let file = FileManager.default.temporaryDirectory
            .appending(path: "voice-\(UUID().uuidString).m4a")
        let recorder = try AVAudioRecorder(
            url: file,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            try? FileManager.default.removeItem(at: file)
            deactivate()
            throw Failure.couldNotStart
        }
        self.recorder = recorder
        Self.isRecording = true
        levels = Task { [weak self] in
            while !Task.isCancelled, let recorder = self?.recorder {
                recorder.updateMeters()
                onLevel(min(1, max(0, pow(10, Double(recorder.averagePower(forChannel: 0)) / 20))))
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Ends the recording and returns it, base64-encoded.
    func stop() throws -> String {
        guard let recorder else { throw Failure.notRecording }
        end()
        defer { try? FileManager.default.removeItem(at: recorder.url) }
        return try Data(contentsOf: recorder.url).base64EncodedString()
    }

    func discard() {
        guard let recorder else { return }
        end()
        try? FileManager.default.removeItem(at: recorder.url)
    }

    private func end() {
        levels?.cancel()
        levels = nil
        recorder?.stop()
        recorder = nil
        Self.isRecording = false
        deactivate()
    }

    private func deactivate() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        // Or the app's own sounds would take it for something that still listens.
        try? audio.setCategory(.soloAmbient)
    }
}
