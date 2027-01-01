import SwiftUI

extension EnvironmentValues {
    /// The corners of the card that a picture or a drawing fills. On Apple Vision Pro it lies
    /// behind an opening in the glass, which no clip shape cuts off.
    @Entry var boxCorners = RectangleCornerRadii()
    /// How deep the boxes are, up to 1. With 0 there are none.
    @Entry var boxDepth = 1.0
    /// How much of that a box has where it gets to an edge that wouldn't cut it. With 0 it's shut,
    /// and ready to open.
    @Entry var boxShare = 1.0
}

extension View {
    func boxCorners(_ radius: Double) -> some View {
        environment(\.boxCorners, .init(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius))
    }

    /// Has the picture that this shows flat at the back of a lit box, on Apple Vision Pro.
    /// - Parameters:
    ///   - alignment: the part it keeps where it's higher or wider than its place.
    ///   - model: brings the file, if it's the still of a 3D model. That stands out of it.
    func lightbox(
        _ picture: UIImage?, from alignment: Alignment = .center, model: (() async -> URL?)? = nil
    ) -> some View {
        #if os(visionOS)
            overlay {
                if let model {
                    ModelInBox(file: model)
                } else if let picture {
                    Lightbox(picture: picture, alignment: alignment)
                }
            }
        #else
            self
        #endif
    }

    /// Puts what lies on a picture in front of its box. Elsewhere the order of the views does.
    /// SwiftUI would cut it off if it were padded or moved before.
    func inFront(_ points: Double = 6) -> some View {
        #if os(visionOS)
            modifier(InFront(points: points))
        #else
            self
        #endif
    }
}

#if os(visionOS)
    /// Comes back to the glass with a box that shuts, or the window couldn't cut it there.
    private struct InFront: ViewModifier {
        @Environment(\.boxShare) private var share
        let points: Double

        func body(content: Content) -> some View {
            content.offset(z: share > 0 ? 1 + (points - 1) * share : 0)
        }
    }
#endif

extension View {
    /// Shuts the box in this while a round corner of the window cuts it, on Apple Vision Pro.
    func shutsInCorners() -> some View {
        #if os(visionOS)
            modifier(ShutsInCorners())
        #else
            self
        #endif
    }

    /// Has what waits next stand behind the one to answer in this box, on Apple Vision Pro.
    func standsBeforeNext(of shell: WebShell, isUnfolded: Bool) -> some View {
        #if os(visionOS)
            modifier(NextBehind(shell: shell, isUnfolded: isUnfolded)).environment(shell.model)
        #else
            self
        #endif
    }

    /// Lights up when looked at, as `lightsUp` does, but before the box that fills all of it: there
    /// nobody would see the system's light. It goes into a button's label, so that touches
    /// still get to the button.
    func glowsInFront(in shape: some Shape) -> some View {
        #if os(visionOS)
            overlay {
                shape.fill(.white.opacity(0.13))
                    .hoverEffect { effect, isActive, _ in effect.opacity(isActive ? 1 : 0) }
                    .inFront(3)
                    .accessibilityHidden(true)
            }
        #else
            self
        #endif
    }
}

/// How far before the messages, and before the signs on their boxes, what lies over them stands.
enum Lift {
    static let title = 5.0
    static let button = 8.0
    static let box = 10.0
    static let panel = 14.0
    static let header = 18.0
    static let notice = 30.0
}
