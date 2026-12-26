import SwiftUI

extension View {
    /// The material of a control of the app's own that lies over the page.
    ///
    /// On iPhone and iPad that is glass. On Apple Vision Pro the window is made
    /// of it already, and what scrolls behind more of it could still be read. So
    /// there what is for writing is dark, and what is for tapping lighter.
    @ViewBuilder
    func floats(in shape: some InsettableShape, isButton: Bool = false) -> some View {
        #if os(visionOS)
            if isButton {
                background(Color(white: 0.24), in: shape)
                    .contentShape(.hoverEffect, shape)
                    .hoverEffect()
            } else {
                background(Color(white: 0.11), in: shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.1)) }
            }
        #else
            glassEffect(isButton ? .regular.interactive() : .regular, in: shape)
        #endif
    }

    /// The same for something with buttons and more to read in it, neither of
    /// which glass is good for.
    @ViewBuilder
    func floatsSolidly(in shape: some InsettableShape) -> some View {
        #if os(visionOS)
            floats(in: shape)
        #else
            background(Color(uiColor: .tertiarySystemBackground), in: shape)
                .overlay { shape.strokeBorder(.quaternary, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        #endif
    }

    /// Lights up in this shape when looked at, on Apple Vision Pro.
    @ViewBuilder
    func lightsUp(in shape: some Shape) -> some View {
        #if os(visionOS)
            contentShape(.hoverEffect, shape).hoverEffect()
        #else
            self
        #endif
    }
}

/// A button of only words or a sign that also takes a tap beside them. A plain one
/// takes none there, however large the frame around it.
struct RoomyButtonStyle: ButtonStyle {
    var width: CGFloat?
    let height: Double
    var corner = 8.0
    var alignment = Alignment.center

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: width, minHeight: height, alignment: alignment)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: corner))
            .opacity(configuration.isPressed ? 0.4 : 1)
    }
}

/// Lets glass that is close together flow into one, where there is any.
struct FloatingGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(visionOS)
            content
        #else
            GlassEffectContainer(spacing: 0) { content }
        #endif
    }
}

/// How large the buttons of the message box are.
enum ButtonSize {
    #if os(visionOS)
        /// Eyes need more room than fingers.
        static let side = 50.0
        static let gap = 4.0
    #else
        static let side = 36.0
        static let gap = 2.0
    #endif
    static let margin = 3.0
}

extension Color {
    /// What is drawn on something in the colour of text.
    static var onLabel: Color {
        #if os(visionOS)
            .black
        #else
            Color(uiColor: .systemBackground)
        #endif
    }
}
