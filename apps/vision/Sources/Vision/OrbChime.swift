import AVFAudio
import RealityKit

/// The sound of a touch, heard from where the orb is.
@MainActor
final class OrbChime {
    private var playing: AudioPlaybackController?

    func ring(from orb: Entity, strength: Double, isSpeaking: Bool) {
        // Nobody should hear a test on a Mac.
        #if !targetEnvironment(simulator)
            guard AVAudioSession.sharedInstance().allowsTouch() else { return }
            let samples = OrbSound.drop.samples(strength: strength, chance: (.random(in: 0...1), .random(in: 0...1)))
            guard let sound = Self.buffer(samples), let resource = try? AudioBufferResource(buffer: sound) else { return }
            playing = orb.playAudio(resource)
            // What bb says goes on, and the touch is softer still meanwhile.
            playing?.gain = isSpeaking ? -6 : 0
        #endif
    }

    private static func buffer(_ samples: [Double]) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: OrbSound.rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0]
        else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = Float(sample) }
        buffer.frameLength = buffer.frameCapacity
        return buffer
    }
}
