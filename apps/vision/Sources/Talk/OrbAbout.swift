import SwiftUI

/// Reads what the talk is about for every orb that shows it, once for a window: the thread's
/// pictures, or its drawing, and its colours. The orbs find it in `PageTalk.mirrored`.
struct OrbAbout: View {
    let shell: WebShell

    /// All that it's made from. The look of a thread may come later than its talk.
    private struct Need: Equatable {
        let threadID: String
        let hue: Int
        /// As in the header: the thread's own, the best first.
        let pictures: [String]
        let drawing: ThreadDrawing
    }

    private var board: ThreadBoard { shell.model.board }

    /// Nil without a talk, and at another server than the one in view, whose threads aren't known.
    private var threadID: String? {
        guard shell.talk.call?.isLive == true, shell.profile.id == shell.model.activeProfileID else { return nil }
        return shell.talk.call?.subject?.threadId
    }

    private var need: Need? {
        guard let threadID, let colours = board.colours(of: threadID) else { return nil }
        return Need(
            threadID: threadID, hue: colours.hue,
            pictures: (board.covers.covers[threadID]?.own ?? []).prefix(3).map(\.hash),
            drawing: board.drawing(of: threadID))
    }

    var body: some View {
        Color.clear
            .task(id: threadID) {
                if let threadID, board.colours(of: threadID) == nil { board.covers.want(threadID) }
            }
            .task(id: need) {
                guard let need else {
                    shell.talk.mirrored = nil
                    return
                }
                var pictures: [CGImage] = []
                for hash in need.pictures {
                    if let picture = await board.covers.image(hash, fitting: 240)?.cgImage { pictures.append(picture) }
                }
                let subject = await OrbSubject.of(pictures, need.drawing, hue: need.hue)
                if !Task.isCancelled { shell.talk.mirrored = subject }
            }
            .accessibilityHidden(true)
    }
}

extension OrbSubject {
    @concurrent
    static func of(_ pictures: [CGImage], _ drawing: ThreadDrawing, hue: Int) async -> OrbSubject {
        let (above, below) = colours(hue: hue)
        var pictures = pictures
        if pictures.isEmpty,
            let drawn = TextureArt.tile(drawing, hue: hue, isDark: false, side: 128, scale: 1).image()
        {
            pictures = [drawn]
        }
        return OrbSubject(above: above, below: below, picture: surroundings(pictures, tint: above))
    }

    /// The thread's colour above, and one near it below. As light as the icon's two are.
    static func colours(hue: Int) -> (above: SIMD3<Float>, below: SIMD3<Float>) {
        func tone(_ lightness: Double, _ chroma: Double, _ hue: Int) -> SIMD3<Float> {
            let colour = Color(lightness: lightness, chroma: chroma, hue: Double(hue % 360)).resolve(in: .init())
            return SIMD3(colour.red, colour.green, colour.blue)
        }
        return (tone(0.70, 0.13, hue), tone(0.76, 0.12, hue + 38))
    }
}
