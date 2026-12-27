import SwiftUI

/// What lies behind the bar over a thread: its picture, or its hills. What scrolls goes
/// away under it.
struct SkyBand: View {
    @Environment(AppModel.self) private var model
    let cover: Cover
    let colours: SkyColours
    /// How much of the window's top the bars take.
    let top: Double
    let width: Double
    /// A coordinator's days are the band's lower edge.
    var pace: Pace?
    /// What's free of sidebars, where the line goes.
    var sides = 0.0
    @State private var drawn: Drawn?

    private struct Drawn { let hash: String, size: CGSize, image: UIImage }

    /// The band ends a little below the bar.
    static let below = 4.0
    /// A Mac's toolbar has a ground nothing shows through. So the band lies below it, with
    /// nothing on it, and this is how high it is.
    #if targetEnvironment(macCatalyst)
        static let strip = 56.0
    #else
        static let strip = 0.0
    #endif
    private static let fade = 16.0

    /// How far a line may go down from there.
    static let rise = 36.0
    /// It begins a little above the end of the bar.
    private static let overlap = 6.0

    private var edge: Double { top + Self.below }
    private var line: Pace? { pace.flatMap { $0.isKnown ? $0 : nil } }
    private var size: CGSize {
        CGSize(width: width, height: line == nil ? edge : edge - Self.overlap + Self.rise)
    }

    var body: some View {
        Group {
            if let line { lined(line) } else { straight }
        }
        // Below the bar, a touch is for the messages.
        .contentShape(Path(CGRect(x: 0, y: 0, width: width, height: edge)))
    }

    private var straight: some View {
        art
            .frame(width: size.width, height: size.height)
            .clipped()
            .overlay(alignment: .bottom) { Rectangle().fill(Shade.hairline).frame(height: 0.5) }
            .background(alignment: .bottom) {
                LinearGradient(
                    colors: [mist, mist.opacity(0)], startPoint: .top, endPoint: .bottom
                )
                .frame(height: Self.fade)
                .offset(y: Self.fade)
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }

    private func lined(_ pace: Pace) -> some View {
        let whole = size.height + 2 * Self.fade
        return ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: ground, location: edge / whole),
                    .init(color: ground.opacity(0), location: 1),
                ], startPoint: .top, endPoint: .bottom
            )
            .frame(height: whole)
            .allowsHitTesting(false)
            art
                .frame(width: size.width, height: size.height)
                .clipShape(Above(pace: pace, sides: sides, rise: Self.rise))
                .accessibilityHidden(true)
            CourseLine(pace: pace, tint: colours.line(on: groundShade), width: 2.8, spare: 13)
                .frame(height: Self.rise)
                .padding(.horizontal, sides)
                .offset(y: edge - Self.overlap)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    /// Right below the band it's as in `ThreadGround`.
    private var groundShade: Shade { colours.glow }
    private var ground: Color { groundShade.resolve(in: environment) }

    /// Everything over a coordinator's line, which goes on level at the sides.
    private struct Above: Shape {
        let pace: Pace
        let sides: Double
        let rise: Double

        func path(in rect: CGRect) -> Path {
            let place = CGRect(
                x: rect.minX + sides, y: rect.maxY - rise, width: max(1, rect.width - 2 * sides),
                height: rise)
            let course = Course(pace, in: place.size, endsAtWork: true)
            var path = Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: place.minY - rect.minY))
            path.addPath(CourseShape(pace: pace, side: .above).path(in: place))
            for (x, height) in [(rect.minX, course.height(at: 0)), (place.maxX, course.end.y)] where sides > 0 {
                path.addRect(CGRect(x: x, y: place.minY, width: sides, height: height))
            }
            return path
        }
    }

    @Environment(\.self) private var environment
    @Environment(\.displayScale) private var scale

    private var mist: Color { colours.tint.resolve(in: environment) }

    @ViewBuilder
    private var art: some View {
        if let hash = cover.pictures.first?.hash {
            let image = image(hash)
            ZStack {
                // As dark as a picture is there, so that the bar looks the same on it.
                Rectangle().fill(colours.hills[2].dark)
                if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.15), value: image == nil)
            .task(id: Need(hash: hash, size: size)) {
                // Before the window is laid out it's not known how much the bars take.
                guard top > 0, width > 0,
                    let image = await model.board.covers.band(
                        hash, size: size, scale: scale, isBare: Self.strip > 0),
                    !Task.isCancelled
                else { return }
                drawn = Drawn(hash: hash, size: size, image: image)
            }
        } else {
            // A line has hills of its own.
            Hills(turns: cover.turns, colours: colours, hasRidges: line == nil)
        }
    }

    private struct Need: Equatable { let hash: String, size: CGSize }

    /// While the window is turned, the one from before will do.
    private func image(_ hash: String) -> UIImage? {
        if let drawn, drawn.hash == hash { return drawn.image }
        return model.board.covers.knownBand(hash, size: size)
    }
}

/// What a thread stands on: its colour, as if the band shone on it.
struct ThreadGround: View {
    @Environment(\.sky) private var sky
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.self) private var environment

    private static let glow = 110.0

    var body: some View {
        if let sky, contrast != .increased {
            GeometryReader { proxy in
                ZStack(alignment: .top) {
                    #if os(visionOS)
                        Ground()
                    #else
                        Rectangle().fill(sky.ground)
                    #endif
                    let bubble = sky.bubble.resolve(in: environment)
                    LinearGradient(
                        colors: [bubble.opacity(0.75), bubble.opacity(0)], startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: Self.glow)
                    .padding(.top, proxy.safeAreaInsets.top + SkyBand.strip + SkyBand.below)
                }
                .ignoresSafeArea()
            }
        } else {
            Ground()
        }
    }
}

/// The band over a thread, and the header it opens to.
struct ThreadSky: View {
    @Environment(AppModel.self) private var model
    @Environment(\.floatingRoom) private var floatingRoom
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    let thread: ThreadReference
    let cover: Cover
    let look: SkyLook

    var body: some View {
        let colours = SkyColours(hue: cover.hue)
        GeometryReader { proxy in
            let insets = room(proxy.safeAreaInsets)
            let width = proxy.size.width + insets.leading + insets.trailing
            ZStack(alignment: .top) {
                #if targetEnvironment(macCatalyst)
                    // The messages would come out from under the band again, in the toolbar.
                    Rectangle().fill(colours.tint).frame(height: proxy.safeAreaInsets.top)
                        .offset(y: -proxy.safeAreaInsets.top)
                #endif
                band(colours, top: insets.top, width: width)
                if look.isOpen {
                    // Beside a header that scrolls, it would end above the edge of the screen.
                    Dimmed { look.isOpen = false }.ignoresSafeArea(.container, edges: Self.edges)
                        .transition(.opacity)
                    ThreadHeader(
                        shell: shell, thread: thread, held: cover, look: look,
                        room: CGSize(width: width, height: proxy.size.height + insets.top),
                        insets: insets
                    )
                    .transition(
                        reducesMotion
                            ? .opacity
                            : .modifier(
                                active: Unfolding(share: 0, least: insets.top + SkyBand.below),
                                identity: Unfolding(share: 1, least: insets.top + SkyBand.below)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(.container, edges: Self.edges)
            .animation(reducesMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.34), value: look.isOpen)
        }
        .environment(\.sky, colours)
    }

    #if targetEnvironment(macCatalyst)
        private static let edges = Edge.Set.bottom

        private func room(_ insets: EdgeInsets) -> EdgeInsets {
            var insets = insets
            insets.top = SkyBand.strip - SkyBand.below
            // Between the sidebars, which show what lies below them.
            (insets.leading, insets.trailing) = (0, 0)
            return insets
        }

        /// It's all there is to open the header with.
        private func band(_ colours: SkyColours, top: Double, width: Double) -> some View {
            Button { look.isOpen = true } label: {
                skyBand(colours, top: top, width: width)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "chevron.down").font(.caption.bold())
                            .frame(width: 26, height: 26)
                            .background(.regularMaterial, in: .circle)
                            .padding(8)
                    }
            }
            .buttonStyle(.plain)
            .help("Pictures and actions")
            .accessibilityLabel("Pictures and actions")
            .accessibilityIdentifier("thread-band")
        }
    #else
        #if os(visionOS)
            /// Its sidebars don't float, and what's below them shows.
            private static let edges = Edge.Set.vertical

            private func room(_ insets: EdgeInsets) -> EdgeInsets {
                EdgeInsets(top: insets.top, leading: 0, bottom: insets.bottom, trailing: 0)
            }
        #else
            private static let edges = Edge.Set.all

            private func room(_ insets: EdgeInsets) -> EdgeInsets { insets }
        #endif

        /// VoiceOver has the title for the same.
        private func band(_ colours: SkyColours, top: Double, width: Double) -> some View {
            skyBand(colours, top: top, width: width)
                .onTapGesture { look.isOpen = true }
                .gesture(
                    DragGesture(minimumDistance: 12).onChanged {
                        if $0.translation.height > 24 { look.isOpen = true }
                    })
        }
    #endif

    private func skyBand(_ colours: SkyColours, top: Double, width: Double) -> SkyBand {
        SkyBand(
            cover: cover, colours: colours, top: top, width: width,
            pace: model.board.pace(of: thread.threadID), sides: floatingRoom?.side ?? 0)
    }
}

/// At the start of the messages, for the first not to lie below a coordinator's line, or
/// the band of a Mac.
struct RoomForSky: View {
    @Environment(AppModel.self) private var model
    let threadID: String

    var body: some View {
        let line = model.board.pace(of: threadID)?.isKnown == true ? SkyBand.rise : 0
        Color.clear.frame(height: line + SkyBand.strip)
    }
}

/// Over the thread while its header is open. A touch closes that.
private struct Dimmed: View {
    @Environment(\.colorScheme) private var scheme
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            Color.black.opacity(scheme == .dark ? 0.45 : 0.22).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("close-header")
    }
}

/// Lets go of the header from the band down.
private struct Unfolding: ViewModifier {
    let share: Double
    let least: Double

    func body(content: Content) -> some View {
        content
            .opacity(share)
            .mask(alignment: .top) { Curtain(share: share, least: least).padding(.bottom, -60) }
    }

    private struct Curtain: Shape {
        var share: Double
        let least: Double
        var animatableData: Double {
            get { share }
            set { share = newValue }
        }

        func path(in rect: CGRect) -> Path {
            Path(
                CGRect(
                    x: rect.minX, y: rect.minY, width: rect.width,
                    height: least + (rect.height - least) * share))
        }
    }
}
