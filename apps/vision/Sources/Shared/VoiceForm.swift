import Foundation

/// A recording for bb to write down, as `system/voice-transcription` takes it.
struct VoiceForm: Sendable {
    /// What was understood.
    struct Answer: Decodable { let text: String }

    static let path = "system/voice-transcription"

    let body: Data
    let type: String

    init(_ sound: Data, boundary: String = UUID().uuidString) {
        var body = Data(
            """
            --\(boundary)\r
            Content-Disposition: form-data; name="file"; filename="voice.m4a"\r
            Content-Type: audio/mp4\r
            \r

            """.utf8)
        body.append(sound)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        self.body = body
        type = "multipart/form-data; boundary=\(boundary)"
    }
}
