import CoreGraphics
import Foundation
import ImageIO

/// The watch's pictures: a file for each state it shows, with every phase at the first level, then
/// at the next. The watch reads one picture out of it at a time.
extension Tool {
    private static let watchSide = 222
    private static let watchFPS = 10.0
    private static let watchLevels = 4

    static func watch(_ renderer: OrbRenderer, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, state) in renderer.spec.states where name != "over" {
            let phases = max(1, Int((state.loop * watchFPS).rounded()))
            let levels = ["listening", "speaking"].contains(name) ? watchLevels : 1
            let file = folder.appending(path: "orb-\(name).heic")
            guard
                let out = CGImageDestinationCreateWithURL(
                    file as CFURL, "public.heic" as CFString, phases * levels, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            for level in 0..<levels {
                for phase in 0..<phases {
                    var look = OrbLook()
                    look.from = Float(state.index)
                    look.to = look.from
                    look.time = Float(Double(phase) / watchFPS)
                    look.hear({ _ in Double(level) / Double(max(1, levels - 1)) }, at: 0)
                    guard let picture = renderer.picture(look, side: watchSide) else {
                        throw CocoaError(.featureUnsupported)
                    }
                    CGImageDestinationAddImage(
                        out, picture, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
                }
            }
            guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
        }
    }
}
