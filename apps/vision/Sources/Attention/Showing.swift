import Foundation

#if !os(watchOS)
    import AVFoundation
#endif

/// What there is to show. Strips, cards and the large view take the first three. A recording is
/// something to hear, and only a card has it among them.
enum Showing: String, Hashable, Sendable {
    case picture = "image"
    case film, model, recording

    /// By how its address or its name ends. One without an ending that's known is a picture.
    init(_ source: String) { self = Self.told(by: source) ?? .picture }

    /// The same for one on a decision card.
    init(onCard source: String) { self = Self.isRecording(source) ? .recording : Self(source) }

    /// What every device of the app plays.
    private static let recordings: Set = ["wav", "mp3", "m4a", "aac", "caf", "aif", "aiff", "flac"]

    static func isRecording(_ source: String) -> Bool { recordings.contains(ending(of: source)) }

    /// What a recording's file is called, without its ending.
    static func name(of source: String) -> String {
        let file = source.contains("://") ? URL(string: source)?.lastPathComponent : nil
        let name = file ?? (source as NSString).lastPathComponent
        return isRecording(name) ? (name as NSString).deletingPathExtension : name
    }

    /// Nil for one that doesn't end like a film or a model.
    static func told(by source: String) -> Self? {
        switch ending(of: source) {
        case "mp4", "m4v", "mov": .film
        case "webm": playsWebM ? .film : nil
        case "glb", "stl", "usdz": .model
        default: nil
        }
    }

    /// In small letters and without the dot. What's written out in a message says its type instead.
    static func ending(of source: String) -> String {
        if source.hasPrefix("data:") {
            return ending(ofType: String(source.dropFirst(5).prefix { $0 != ";" && $0 != "," })) ?? ""
        }
        // In a path these are letters like any other.
        let path = source.contains("://") ? String(source.prefix { $0 != "?" && $0 != "#" }) : source
        return (path as NSString).pathExtension.lowercased()
    }

    /// Nil for a type that's neither a film's, a model's nor a recording's.
    private static func ending(ofType type: String) -> String? {
        switch type.lowercased() {
        case "video/mp4": "mp4"
        case "video/x-m4v": "m4v"
        case "video/quicktime": "mov"
        case "video/webm": "webm"
        case "model/gltf-binary": "glb"
        case "model/stl": "stl"
        case "model/vnd.usdz+zip": "usdz"
        case "audio/wav", "audio/x-wav", "audio/vnd.wave": "wav"
        case "audio/mpeg": "mp3"
        case "audio/mp4", "audio/x-m4a": "m4a"
        case "audio/aac": "aac"
        case "audio/x-caf": "caf"
        case "audio/aiff", "audio/x-aiff": "aiff"
        case "audio/flac", "audio/x-flac": "flac"
        default: nil
        }
    }

    /// The ending that the file of a film, a model or a recording needs to be read, if its address may have none:
    /// by that, or what the server says it is, or how it begins.
    func ending(of address: String, type: String?, start: Data) -> String {
        for ending in [Self.ending(of: address), type.flatMap(Self.ending(ofType:))].compactMap(\.self)
        where Self(onCard: "a.\(ending)") == self { return ending }
        guard self == .model else { return self == .recording ? "m4a" : "mp4" }
        if start.starts(with: Data("glTF".utf8)) { return "glb" }
        return start.starts(with: Data("PK".utf8)) ? "usdz" : "stl"
    }

    private static let playsWebM: Bool = {
        #if os(watchOS)
            false
        #else
            AVURLAsset.isPlayableExtendedMIMEType("video/webm")
        #endif
    }()

    var symbol: String {
        switch self {
        case .picture: "photo"
        case .film: "film"
        case .model: "cube"
        case .recording: "waveform"
        }
    }

    /// How wide it is for its height as long as nobody knows.
    var shape: Double { self == .film ? 16.0 / 9 : 4.0 / 3 }

    /// The words for it, or what it is.
    func title(_ words: String) -> String {
        guard words.isEmpty else { return words }
        return switch self {
        case .picture: "Picture"
        case .film: "Video"
        case .model: "3D model"
        case .recording: "Recording"
        }
    }

    /// "Video, 12 seconds, the new start page"
    func spoken(_ words: String, seconds: Int? = nil) -> String {
        if self == .picture { return title(words) }
        let length = seconds.map {
            Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
        return [title(""), length, words.isEmpty ? nil : words].compactMap(\.self).joined(separator: ", ")
    }
}

extension Showing: Decodable {
    /// One from a newer server is shown as a picture, or not at all.
    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .picture
    }
}
