import AVFoundation
import Testing

@testable import BBVision

enum SampleMovie {
    /// Noise, which hardly gets any smaller. The picture is small, as GitHub's Macs take
    /// minutes to write a large one anew.
    static func make(seconds: Double = 2) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let size = (width: 320, height: 180)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width,
                AVVideoHeightKey: size.height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000],
            ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: size.width,
                kCVPixelBufferHeightKey as String: size.height,
            ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<20 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            let image = try #require(buffer)
            CVPixelBufferLockBaseAddress(image, [])
            let count = CVPixelBufferGetBytesPerRow(image) * size.height
            arc4random_buf(try #require(CVPixelBufferGetBaseAddress(image)), count)
            CVPixelBufferUnlockBaseAddress(image, [])
            adaptor.append(image, withPresentationTime: CMTime(seconds: Double(frame) * seconds / 20, preferredTimescale: 600))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        return url
    }
}

struct SharedMovieTests {
    @Test func makesARecordingFitWithoutCuttingIt() async throws {
        let url = try await SampleMovie.make()
        defer { try? FileManager.default.removeItem(at: url) }
        let limit = 600_000
        #expect(try url.byteCount > limit)
        let small = try #require(try await SharedMovie.fitting(url, limit: limit))
        defer { try? FileManager.default.removeItem(at: small) }
        #expect(try small.byteCount <= limit)
        #expect(small.pathExtension == "mp4")
        let duration = try await AVURLAsset(url: small).load(.duration).seconds
        #expect(abs(duration - 2) < 0.2)
        #expect(try await SharedMovie.fitting(url, limit: 2_000) == nil, "Nothing gets that small")
    }

    @Test func readsARecordingToBeSent() async throws {
        let url = try await SampleMovie.make()
        defer { try? FileManager.default.removeItem(at: url) }
        let whole = try await MessageFile.reading(url, of: .quickTimeMovie, named: "Recording 10.41.mov")
        #expect(whole.name == "Recording 10.41.mov" && whole.type == "video/quicktime")
        #expect(try whole.data.count == url.byteCount)
        let limit = 600_000
        let small = try await MessageFile.reading(
            url, of: .quickTimeMovie, named: "Recording 10.41.mov", limit: limit)
        #expect(small.name == "Recording 10.41.mp4" && small.type == "video/mp4")
        #expect(small.data.count <= limit)
        await #expect(throws: MessageFile.Unfit.tooLong) {
            try await MessageFile.reading(url, of: .quickTimeMovie, named: "Recording.mov", limit: 2_000)
        }
        await #expect(throws: MessageFile.Unfit.tooLarge) {
            try await MessageFile.reading(url, of: .data, named: "Backup", limit: limit)
        }
    }

    @Test func looksIntoAMovie() async throws {
        let url = try await SampleMovie.make(seconds: 12)
        defer { try? FileManager.default.removeItem(at: url) }
        let facts = try #require(await MovieReader.facts(of: url))
        #expect(abs(facts.shape - 16.0 / 9) < 0.01 && facts.length == .seconds(12))
        let still = try #require(await MovieReader.still(of: url, fitting: 320))
        #expect(still.size == CGSize(width: 320, height: 180))
        // What's written so far, without the end that says how to read it.
        let half = url.deletingPathExtension().appendingPathExtension("half.mov")
        defer { try? FileManager.default.removeItem(at: half) }
        try Data(contentsOf: url).prefix(100_000).write(to: half)
        #expect(await MovieReader.facts(of: half) == nil)
        #expect(await MovieReader.still(of: half, fitting: 320) == nil)
    }
}
