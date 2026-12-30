import Foundation

#if !os(watchOS)
    import AVFoundation
#endif

/// What there is to show. Strips, cards and the large view take all three.
enum Showing: String, Hashable, Sendable {
    case picture = "image"
    case film, model

    /// By how its address or its name ends. One without an ending that's known is a picture.
    init(_ source: String) { self = Self.told(by: source) ?? .picture }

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

    /// Nil for a type that's neither a film's nor a model's.
    private static func ending(ofType type: String) -> String? {
        switch type.lowercased() {
        case "video/mp4": "mp4"
        case "video/x-m4v": "m4v"
        case "video/quicktime": "mov"
        case "video/webm": "webm"
        case "model/gltf-binary": "glb"
        case "model/stl": "stl"
        case "model/vnd.usdz+zip": "usdz"
        default: nil
        }
    }

    /// The ending that a film's or a model's file needs to be read, if its address may have none:
    /// by that, or what the server says it is, or how it begins.
    func ending(of address: String, type: String?, start: Data) -> String {
        for ending in [Self.ending(of: address), type.flatMap(Self.ending(ofType:))].compactMap(\.self)
        where Self.told(by: "a.\(ending)") == self { return ending }
        guard self == .model else { return "mp4" }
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
