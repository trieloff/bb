import SwiftUI

/// Where a window shows all of the talk: over everything on a phone, in the
/// left half of an open iPhone Duo, in a panel at the top right on iPad, and in
/// a window of its own on Apple Vision Pro. Where the app stays in view, it also
/// stays in use.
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
        @Environment(\.openWindow) private var openWindow

        func body(content: Content) -> some View {
            content
                .background { about }
                .onChange(of: !isInSheet && shell?.talk.isFull == true) { _, isFull in
                    guard isFull else { return }
                    model.talking = shell
                    openWindow(id: WindowID.talk, value: RoomKey.only)
                }
                // The talk went with the page it was in.
                .onChange(of: shell.map { ObjectIdentifier($0) }) { old, _ in
                    if model.talking.map({ ObjectIdentifier($0) }) == old { model.talking = nil }
                }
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
        private var isFull: Bool { shell?.talk.isFull == true && hasSheet == isInSheet }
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
                .overlay { if let shell, isFull, !coversAll { beside(shell) } }
                .animation(.unlessStill(.snappy), value: isFull)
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
            Binding { isFull && coversAll } set: { _ in }
        }

        @ViewBuilder
        private func beside(_ shell: WebShell) -> some View {
            if isPad {
                let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
                TalkView(shell: shell, layout: .panel)
                    .frame(width: 440)
                    .background(Shade.talkGround, in: shape)
                    .shadow(color: .black.opacity(0.4), radius: 35, y: 12)
                    // Below the bar, whose buttons stay in use.
                    .padding(.top, max(60, places.barEnd - frame.minY + 8))
                    .padding([.trailing, .bottom], 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
            } else {
                TalkView(shell: shell, layout: .screen)
                    .frame(width: fold?.frame.minX ?? frame.width / 2)
                    .background { Rectangle().fill(Shade.talkGround).ignoresSafeArea() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.move(edge: .leading))
            }
        }
    #endif
}

#if !os(visionOS)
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
