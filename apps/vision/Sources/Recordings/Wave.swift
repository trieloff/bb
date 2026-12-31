import AVFoundation
import Accelerate

/// How loud a recording is from its start to its end.
struct Wave: Codable, Equatable, Sendable {
    let seconds: Double
    /// Up to 255, where it's loudest.
    let levels: [UInt8]

    private static let count = 160
    /// Below this it's only the noise of a quiet room, which needn't look like words.
    private static let faint = 0.01

    /// Goes through all of a file. Nil for one the system can't read.
    @concurrent
    static func read(_ file: URL) async -> Wave? {
        guard let sound = try? AVAudioFile(forReading: file), sound.length > 0,
            sound.processingFormat.sampleRate > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: 1 << 16)
        else { return nil }
        let length = Int(sound.length)
        var sums = [Double](repeating: 0, count: count)
        var counts = [Int](repeating: 0, count: count)
        var place = 0
        while place < length, (try? sound.read(into: buffer)) != nil, buffer.frameLength > 0 {
            guard !Task.isCancelled, let channels = buffer.floatChannelData else { return nil }
            let frames = Int(buffer.frameLength)
            var start = 0
            while start < frames {
                let part = min(count - 1, (place + start) * count / length)
                let next = ((part + 1) * length + count - 1) / count
                let end = part == count - 1 ? frames : min(frames, max(start + 1, next - place))
                for channel in 0..<Int(buffer.format.channelCount) {
                    var sum: Float = 0
                    vDSP_svesq(channels[channel] + start, 1, &sum, vDSP_Length(end - start))
                    sums[part] += Double(sum)
                    counts[part] += end - start
                }
                start = end
            }
            place += frames
        }
        guard place > 0 else { return nil }
        let loudness = zip(sums, counts).map { $1 > 0 ? ($0 / Double($1)).squareRoot() : 0 }
        let most = max(loudness.max() ?? 0, faint)
        return Wave(
            seconds: Double(length) / sound.processingFormat.sampleRate,
            // What's half as loud doesn't sound like half.
            levels: loudness.map { UInt8((pow($0 / most, 0.7) * 255).rounded()) })
    }

    /// The same in as many bars as there's room for, from 0 to 1.
    func bars(_ count: Int) -> [Double] {
        guard count > 0, !levels.isEmpty else { return [] }
        return (0..<count).map { bar in
            let start = bar * levels.count / count
            let end = max(start + 1, (bar + 1) * levels.count / count)
            return Double(levels[start..<end].max() ?? 0) / 255
        }
    }
}
