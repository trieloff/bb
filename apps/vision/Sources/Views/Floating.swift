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
            background(Color.raised, in: shape)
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
            .givesWay(configuration.isPressed, hasGround: false)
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

extension View {
    /// Dresses the window in the theme chosen in bb. On a Mac, SwiftUI would leave out the
    /// title and the toolbar, which are the window's own. On an iPhone it would decide about
    /// the clock, which has to be white over a thread's picture.
    @ViewBuilder
    func windowTheme(_ theme: ColorScheme?) -> some View {
        #if os(iOS)
            background { WindowTheme(theme: theme) }
        #else
            preferredColorScheme(theme)
        #endif
    }

    /// For a button in a bar. A Mac's doesn't show it, and has to do nothing by itself: when
    /// one is switched off or on, AppKit fails to lay the window's toolbar out while bb's
    /// theme isn't the Mac's, and ends the app. `UIImage.inBar` has it look switched off.
    @ViewBuilder
    func disabledInBar(_ isDisabled: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
            self
        #else
            disabled(isDisabled)
        #endif
    }

    /// A Mac's lists aren't pulled, and keep up by themselves. The control for it even ends
    /// the app at times: taking a list away has the toolbar made again from views that are
    /// half gone.
    @ViewBuilder
    func refreshedByPulling(_ refresh: @escaping @MainActor () async -> Void) -> some View {
        #if targetEnvironment(macCatalyst)
            self
        #else
            refreshable { await refresh() }
        #endif
    }
}

#if targetEnvironment(macCatalyst)
    extension UIImage {
        /// A sign for a button in the toolbar, faint for one that does nothing now. Only a faint
        /// one has a colour of its own, in the picture: a tint would give each button a ground.
        /// The system has the others grey while the window is in the background.
        static func inBar(_ sign: String, isFaint: Bool, in scheme: ColorScheme) -> UIImage {
            guard let picture = UIImage(sign: sign) else { return UIImage() }
            guard isFaint else { return picture }
            let colour = UIColor(Color.signs(isOnPicture: false, in: scheme).opacity(0.3))
            return picture.withTintColor(colour, renderingMode: .alwaysOriginal)
        }
    }
#endif

extension Color {
    #if !os(visionOS)
        /// The ground of what floats over a page and is filled. A Mac's third one is a
        /// dark grey, not white.
        #if targetEnvironment(macCatalyst)
            static let raised = Color(uiColor: .secondarySystemGroupedBackground)
        #else
            static let raised = Color(uiColor: .tertiarySystemBackground)
        #endif
    #endif

    /// What is drawn on something in the colour of text.
    static var onLabel: Color {
        #if os(visionOS)
            .black
        #else
            Color(uiColor: .systemBackground)
        #endif
    }
}
