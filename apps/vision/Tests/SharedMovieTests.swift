import AVFoundation
import Testing

@testable import BBVision

struct SharedMovieTests {
    /// Two seconds of noise, which hardly gets any smaller.
    private func movie() async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let size = (width: 1280, height: 720)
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
            adaptor.append(image, withPresentationTime: CMTime(value: Int64(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    @Test func makesARecordingFitWithoutCuttingIt() async throws {
        let url = try await movie()
        defer { try? FileManager.default.removeItem(at: url) }
        let limit = 1_000_000
        #expect(try url.byteCount > limit)
        let small = try #require(try await SharedMovie.fitting(url, limit: limit))
        defer { try? FileManager.default.removeItem(at: small) }
        #expect(try small.byteCount <= limit)
        #expect(small.pathExtension == "mp4")
        let duration = try await AVURLAsset(url: small).load(.duration).seconds
        #expect(abs(duration - 2) < 0.2)
        #expect(try await SharedMovie.fitting(url, limit: 2_000) == nil, "Nothing gets that small")
    }
}
