import SwiftUI

/// Which part of a window all of the talk has. The app has the rest.
enum TalkSpot: Equatable {
    /// All of it.
    case cover
    /// The left half of an open iPhone Duo.
    case half
    /// The flat half of one that stands like a laptop, below the fold.
    case desk
    /// A panel at the top right, on iPad.
    case panel

    init(pose: Fold.Direction?, isCompact: Bool, isRoomy: Bool, isInSheet: Bool) {
        self =
            // A sheet is narrow, and folds with the window all the same.
            if pose == .across, isInSheet || !isCompact {
                .desk
            } else if isInSheet || isCompact {
                .cover
            } else {
                isRoomy ? .panel : .half
            }
    }
}

/// Where a window shows all of the talk: over everything on a phone, in the
/// left half of an open iPhone Duo or below its fold, in a panel at the top right on
/// iPad, and as an orb in the room on Apple Vision Pro (`OrbHost`). Where the app stays
/// in view, it also stays in use.
struct TalkStage: ViewModifier {
    let shell: WebShell?
    /// Whether it's for the sheet with a page of bb's. That needs its own: nothing
    /// can cover a window whose sheet is open.
    var isInSheet = false

    /// Once for a window, whose sheet has the same talk.
    @ViewBuilder
    private var about: some View {
        if let shell, !isInSheet {
            OrbAbout(shell: shell).id(ObjectIdentifier(shell))
            OrbSky(shell: shell)
        }
    }

    #if os(visionOS)
        @Environment(AppModel.self) private var model
        @Environment(\.openImmersiveSpace) private var openSpace
        @Environment(\.dismissImmersiveSpace) private var closeSpace
        @Environment(\.openWindow) private var openWindow
        @Environment(\.dismissWindow) private var closeWindow

        private var doors: OrbHost.Doors {
            .init(openSpace: openSpace, closeSpace: closeSpace, openWindow: openWindow, closeWindow: closeWindow)
        }

        /// Whether a talk may begin or go on here.
        private var offersTalk: Bool {
            shell?.talk.call?.isLive == true || shell?.toolbar.items.contains(where: \.beginsTalk) == true
        }

        func body(content: Content) -> some View {
            content
                .background { about }
                .background { if offersTalk, !isInSheet, let shell { OrbWindow(flight: shell.talk.flight) } }
                .task(id: offersTalk) {
                    guard offersTalk, !isInSheet else { return }
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { model.orb.prepare() }
                }
                .onChange(of: !isInSheet && shell?.talk.isFull == true) { _, isFull in
                    guard let shell, !isInSheet else { return }
                    if isFull {
                        model.orb.begin(shell, with: doors)
                    } else if model.orb.shell === shell {
                        model.orb.leave()
                    }
                }
                // The talk went with the page it was in.
                .onChange(of: shell.map { ObjectIdentifier($0) }) { old, _ in model.orb.forget(old) }
        }
    #else
        @Environment(AppPlaces.self) private var places
        @Environment(\.horizontalSizeClass) private var sizeClass
        @State private var fold: Fold?
        @State private var frame = CGRect.zero
        /// Whether the app has left the flat half to it.
        @State private var isAlone = false
        /// Whether it had the flat half when a sheet came over that.
        @State private var returns = false

        /// Whether the app stays in view beside it.
        @MainActor static var staysOpen: Bool { UIDevice.current.isRoomy }

        private var hasSheet: Bool { places.page != nil }
        /// The sheet's own has it while there is one.
        private var isInFront: Bool { hasSheet == isInSheet }
        /// Whether it has its place. Beside the app it's laid out before it shows, for the
        /// button's ground to know where to grow.
        private var isFull: Bool {
            isInFront && (shell?.talk.isFull == true || shell?.talk.flight.trip?.hasGround == true)
        }
        private var isShown: Bool { isInFront && shell?.talk.showsFull == true }
        /// What the button's ground has to know, of the talk that's here now.
        private var place: [AnyHashable] { [isInFront, spot, shell.map { ObjectIdentifier($0) }] }
        private var isGrowing: Bool { shell?.talk.flight.trip != nil }
        private var spot: TalkSpot {
            TalkSpot(
                pose: fold?.direction, isCompact: sizeClass == .compact, isRoomy: UIDevice.current.isRoomy,
                isInSheet: isInSheet)
        }

        /// Whether it has the left half of an open iPhone Duo.
        private var isHalf: Bool { isFull && spot == .half }
        /// Whether it has the flat half. The button's ground covers that before the app leaves it.
        private var isBelow: Bool { isShown && spot == .desk }
        private var deskHeight: Double { fold.map { frame.height - $0.frame.minY } ?? 0 }

        func body(content: Content) -> some View {
            content
                .background { about }
                // The other half is as wide as a closed one, and works like it.
                .environment(\.horizontalSizeClass, isHalf ? .compact : sizeClass)
                .padding(.leading, isHalf ? fold?.frame.maxX ?? frame.width / 2 : 0)
                .padding(.bottom, isBelow && isAlone ? deskHeight : 0)
                // The keyboard is on the other half, and takes nothing from this one.
                .ignoresSafeArea(isBelow && isAlone ? .keyboard : [])
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    // As it is without a keyboard.
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                        .ignoresSafeArea(.keyboard)
                }
                .onFoldChange {
                    fold = $0
                    if !isInSheet { places.pose = $0?.direction }
                }
                .onChange(of: isBelow, initial: true) {
                    if !isInSheet { places.hasTalkBelow = isBelow }
                    guard isBelow else { return isAlone = false }
                    // The tabs go first, or the app would make room for them on its half for a moment.
                    Task { isAlone = isBelow }
                }
                .overlay {
                    if let shell, isFull, spot != .cover {
                        beside(shell)
                            .onDisappear { shell.talk.flight.panel = nil }
                            .opacity(isShown ? 1 : 0)
                            .allowsHitTesting(isShown)
                            .accessibilityHidden(!isShown)
                    }
                }
                .animation(isGrowing ? nil : .unlessStill(.snappy), value: isFull)
                .onChange(of: place, initial: true) {
                    guard isInFront, let flight = shell?.talk.flight else { return }
                    (flight.isBeside, flight.isBelow) = (spot != .cover, spot == .desk)
                }
                // What's open over the thread would keep it from coming, or lie over it.
                .onChange(of: shell?.talk.isFull) {
                    guard let shell, shell.talk.isFull, !isInSheet else { return }
                    shell.closePanels()
                    if !places.hasRoomForDetails { places.showsDetails = false }
                }
                .presentsCover(isPresented: covering) {
                    if let shell { TalkCover(shell: shell) }
                }
                // Whoever has the voice open a page or a thread wants to see it.
                .onChange(of: hasSheet) {
                    guard !isInSheet else { return }
                    if hasSheet {
                        returns = shell?.talk.isFull == true && spot == .desk
                        makeSmall()
                    } else if returns, shell?.talk.call?.isLive == true {
                        shell?.talk.isFull = true
                    }
                }
                .onChange(of: shell?.thread?.threadID) {
                    if spot == .cover { makeSmall() }
                }
        }

        /// The window still opens the thread it had while the talk it was opened for is awaited.
        private func makeSmall() { if shell?.talk.isAwaited == false { shell?.talk.isFull = false } }

        private var covering: Binding<Bool> {
            // The system also lets it go when an iPhone Duo opens, and the talk is
            // beside the app then. What makes it small does so itself.
            Binding { isShown && spot == .cover } set: { _ in }
        }

        @ViewBuilder
        private func beside(_ shell: WebShell) -> some View {
            switch spot {
            case .cover:
                EmptyView()
            case .panel:
                let shape = RoundedRectangle(cornerRadius: OrbFlight.panelCorner, style: .continuous)
                TalkView(shell: shell, layout: .panel)
                    .frame(width: 440)
                    .background(Shade.talkGround, in: shape)
                    .tellsPlace(to: shell.talk.flight)
                    .shadow(color: .black.opacity(0.4), radius: 35, y: 12)
                    // Below the bar, whose buttons stay in use.
                    .padding(.top, max(60, places.barEnd - frame.minY + 8))
                    .padding([.trailing, .bottom], 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
            case .desk:
                VStack(spacing: 0) {
                    Color.clear.frame(height: fold?.frame.maxY).allowsHitTesting(false)
                    TalkView(shell: shell, layout: .desk)
                        .background {
                            // From the fold on, and under the keyboard, too.
                            Rectangle().fill(Shade.talkGround).tellsPlace(to: shell.talk.flight)
                                .padding(.top, -(fold?.frame.height ?? 0))
                                .ignoresSafeArea()
                        }
                }
                .transition(.opacity)
            case .half:
                TalkView(shell: shell, layout: .screen)
                    .frame(width: fold?.frame.minX ?? frame.width / 2)
                    .background {
                        Rectangle().fill(Shade.talkGround).tellsPlace(to: shell.talk.flight).ignoresSafeArea()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.move(edge: .leading))
            }
        }
    #endif
}

#if !os(visionOS)
    extension View {
        fileprivate func tellsPlace(to flight: OrbFlight) -> some View {
            onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { flight.panel = $0 }
        }
    }

    /// The whole display for the talk.
    private struct TalkCover: View {
        let shell: WebShell

        var body: some View {
            TalkCoverContent(shell: shell)
                .background { Rectangle().fill(Shade.talkGround).ignoresSafeArea() }
            // The page keeps its microphone only while it's in a window, and this
            // one takes the place of the one it's in.
            .background { PageParking(shell: shell) }
            .accessibilityAction(.escape) { shell.talk.show(full: false) }
            .readsBarDirection()
            .environment(shell.model)
            .preferredColorScheme(.dark)
        }
    }

    private struct TalkCoverContent: View {
        @Environment(\.barsRunDownSide) private var barsRunDownSide
        let shell: WebShell

        var body: some View { TalkView(shell: shell, layout: barsRunDownSide ? .sideBars : .screen) }
    }
#endif
