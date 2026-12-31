import AVFAudio
import RealityKit

/// The sound of a touch and those of a talk, heard from where the orb is.
@MainActor
final class OrbChime: OrbSinger {
    private let orb: Entity
    /// Where the orb is in its loops, for the hum to breathe with it.
    private let time: () -> Double
    private var playing: AudioPlaybackController?
    private var humming, ringing: AudioPlaybackController?
    private var making: Task<Void, Never>?

    init(_ orb: Entity, time: @escaping () -> Double) { (self.orb, self.time) = (orb, time) }

    func touch(strength: Double, isSpeaking: Bool) {
        // Nobody should hear a test on a Mac.
        #if !targetEnvironment(simulator)
            guard AVAudioSession.sharedInstance().allowsTouch() else { return }
            let samples = OrbSound.samples(strength: strength, chance: (.random(in: 0...1), .random(in: 0...1)))
            guard let sound = Self.buffer(samples.map(Float.init), rate: OrbSound.rate), let resource = try? AudioBufferResource(buffer: sound) else { return }
            playing = orb.playAudio(resource)
            // What bb says goes on, and the touch is softer still meanwhile.
            playing?.gain = isSpeaking ? -6 : 0
        #endif
    }

    func hum() {
        #if !targetEnvironment(simulator)
            guard making == nil, humming?.isPlaying != true else { return }
            making = Task {
                let samples = await Task.detached { OrbSong.own.hum() }.value
                guard !Task.isCancelled else { return }
                making = nil
                // From where the orb is in it.
                let start = Int(time() * OrbSong.rate) % samples.count
                humming = play(Array(samples[start...] + samples[..<start]), isLoop: true)
                humming?.gain = Self.silent
                humming?.fade(to: 0, duration: OrbSong.comes)
            }
        #endif
    }

    func ring() {
        #if !targetEnvironment(simulator)
            leave(&humming, in: OrbSong.givesWay)
            ringing = play(OrbSong.own.tone(), isLoop: false)
        #endif
    }

    func rest() {
        leave(&humming, in: OrbSong.goes)
        leave(&ringing, in: OrbSong.goes)
    }

    private static let silent = -50.0

    private func leave(_ sound: inout AudioPlaybackController?, in seconds: Double) {
        making?.cancel()
        making = nil
        guard let leaving = sound else { return }
        sound = nil
        leaving.fade(to: Self.silent, duration: seconds)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            leaving.stop()
        }
    }

    private func play(_ samples: [Float], isLoop: Bool) -> AudioPlaybackController? {
        guard AVAudioSession.sharedInstance().allowsTalk(),
            let sound = Self.buffer(samples, rate: OrbSong.rate),
            let resource = try? AudioBufferResource(buffer: sound, configuration: .init(shouldLoop: isLoop))
        else { return nil }
        return orb.playAudio(resource)
    }

    private static func buffer(_ samples: [Float], rate: Double) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0]
        else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = buffer.frameCapacity
        return buffer
    }
}
