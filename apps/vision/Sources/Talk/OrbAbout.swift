import SwiftUI

extension EnvironmentValues {
    /// What the talk is about, for the orb to mirror.
    @Entry var orbSubject: OrbSubject?
}

extension View {
    /// Every orb in it mirrors what the talk is about.
    func orbMirrorsSubject(of shell: WebShell?) -> some View { modifier(OrbMirror(shell: shell)) }
}

/// Reads the thread's pictures and colour once for all orbs, off the main thread.
private struct OrbMirror: ViewModifier {
    @Environment(AppModel.self) private var model
    let shell: WebShell?
    @State private var subject: OrbSubject?

    /// All that it's made from. The look of a thread may come later than its talk.
    private struct Need: Equatable {
        let threadID: String
        let hue: Int
        /// As in the header: the thread's own, the best first.
        let pictures: [String]
        let drawing: ThreadDrawing
    }

    private var need: Need? {
        let board = model.board
        guard let shell, shell.profile.id == model.activeProfileID,
            let id = shell.talk.call?.subject?.threadId, let colours = board.colours(of: id)
        else { return nil }
        return Need(
            threadID: id, hue: colours.hue,
            pictures: (board.covers.covers[id]?.own ?? []).prefix(3).map(\.hash), drawing: board.drawing(of: id))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.orbSubject, subject)
            .task(id: need) {
                guard let need else { return subject = nil }
                var pictures: [CGImage] = []
                for hash in need.pictures {
                    if let picture = await model.board.covers.image(hash, fitting: 240)?.cgImage { pictures.append(picture) }
                }
                let made = await OrbSubject.of(pictures, need.drawing, hue: need.hue)
                if !Task.isCancelled { subject = made }
            }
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
