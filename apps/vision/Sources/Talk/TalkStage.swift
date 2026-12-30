import SwiftUI

/// Where a window shows all of the talk: over everything on a phone, in the
/// left half of an open iPhone Duo, in a panel at the top right on iPad, and as an
/// orb in the room on Apple Vision Pro (`OrbHost`). Where the app stays in view, it
/// also stays in use.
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

        /// Whether the app stays in view beside it.
        @MainActor static var staysOpen: Bool { UIDevice.current.isRoomy }

        private var isPad: Bool { UIDevice.current.isRoomy }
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
        private var place: [AnyHashable] { [isInFront, coversAll, shell.map { ObjectIdentifier($0) }] }
        private var isGrowing: Bool { shell?.talk.flight.trip != nil }
        private var isLaptop: Bool { fold?.direction == .across }
        /// Whether it takes the whole window.
        private var coversAll: Bool { isInSheet || sizeClass == .compact || isLaptop }

        /// Whether it has a half of an open iPhone Duo.
        private var isHalf: Bool { isFull && !coversAll && !isPad }

        func body(content: Content) -> some View {
            content
                .background { about }
                // The other half is as wide as a closed one, and works like it.
                .environment(\.horizontalSizeClass, isHalf ? .compact : sizeClass)
                .padding(.leading, isHalf ? fold?.frame.maxX ?? frame.width / 2 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                .onFoldChange { fold = $0 }
                .overlay {
                    if let shell, isFull, !coversAll {
                        beside(shell)
                            .onDisappear { shell.talk.flight.panel = nil }
                            .opacity(isShown ? 1 : 0)
                            .allowsHitTesting(isShown)
                            .accessibilityHidden(!isShown)
                    }
                }
                .animation(isGrowing ? nil : .unlessStill(.snappy), value: isFull)
                .onChange(of: place, initial: true) { if isInFront { shell?.talk.flight.isBeside = !coversAll } }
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
                .onChange(of: hasSheet) { if hasSheet, !isInSheet { makeSmall() } }
                .onChange(of: shell?.thread?.threadID) {
                    if coversAll { makeSmall() }
                }
        }

        /// The window still opens the thread it had while the talk it was opened for is awaited.
        private func makeSmall() { if shell?.talk.isAwaited == false { shell?.talk.isFull = false } }

        private var covering: Binding<Bool> {
            // The system also lets it go when an iPhone Duo opens, and the talk is
            // beside the app then. What makes it small does so itself.
            Binding { isShown && coversAll } set: { _ in }
        }

        @ViewBuilder
        private func beside(_ shell: WebShell) -> some View {
            if isPad {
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
            } else {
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
            GeometryReader { proxy in
                let fold = Fold.dividing(proxy).flatMap { $0.direction == .across ? $0 : nil }
                TalkCoverContent(shell: shell, fold: fold)
            }
            .background { Rectangle().fill(Shade.talkGround).ignoresSafeArea() }
            // The page keeps its microphone only while it's in a window, and this
            // one takes the place of the one it's in.
            .background { PageParking(shell: shell) }
            .accessibilityAction(.escape) { shell.talk.isFull = false }
            .readsBarDirection()
            .environment(shell.model)
            .preferredColorScheme(.dark)
        }
    }

    private struct TalkCoverContent: View {
        @Environment(\.barsRunDownSide) private var barsRunDownSide
        let shell: WebShell
        let fold: Fold?

        var body: some View {
            TalkView(
                shell: shell,
                layout: fold.map { .laptop($0.frame) } ?? (barsRunDownSide ? .sideBars : .screen))
        }
    }
#endif
