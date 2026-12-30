import SwiftUI

extension EnvironmentValues {
    /// Where the small copies are that a picture grows out of.
    @Entry var pictureSpace: Namespace.ID?
    /// The entry of a thread that a picture is in.
    @Entry var picturePlace = ""
    /// Whose page has to stay in a window while a picture covers its place, for its sound.
    @Entry var soundingShell: WebShell?
}

extension View {
    /// Has the pictures in it open in this show, over all of the window.
    func opensPictures(in show: PictureShow) -> some View { modifier(OpensPictures(show: show)) }

    /// The small copy of a picture, which the large one comes from and goes back to.
    func grows(_ id: PictureShow.Slide.ID) -> some View { modifier(Grows(id: id)) }
}

private struct OpensPictures: ViewModifier {
    @Environment(\.soundingShell) private var shell
    @Bindable var show: PictureShow
    @Namespace private var space

    func body(content: Content) -> some View {
        content
            .environment(show)
            .environment(\.pictureSpace, space)
            .presentsCover(isPresented: $show.isOpen) {
                PictureScreen(show: show, space: space)
                    .background { if let shell { PageParking(shell: shell) } }
            }
    }
}

private struct Grows: ViewModifier {
    @Environment(\.pictureSpace) private var space
    let id: PictureShow.Slide.ID

    func body(content: Content) -> some View {
        if let space { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}

/// What's opened large comes from its small copy and goes back to it, with a flick too.
struct GrowsOut: ViewModifier {
    let id: PictureShow.Slide.ID?
    let space: Namespace.ID?

    func body(content: Content) -> some View {
        if let space, let id { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}

/// One picture, film or model as large as the window. A swipe goes to the next, two taps go closer, and a
/// flick down puts it away.
private struct PictureScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    let show: PictureShow
    let space: Namespace.ID
    /// Whether there's nothing but the picture.
    @State private var isBare = false
    /// Which ones have words to choose, and whether the person wants to.
    @State private var worded: Set<PictureShow.Slide.ID> = []
    @State private var readsWords = false
    /// Whether somebody went closer to it. A move is for looking around, then.
    @State private var isClose = false

    /// What the bars take at each edge.
    @State private var edges = EdgeInsets()

    /// The last one gets a neighbour once another picture is found.
    private struct Need: Equatable {
        let id: PictureShow.Slide.ID?
        let isLast: Bool
    }

    /// Between one and the next.
    private static let gap = 20.0

    var body: some View {
        NavigationStack {
            GeometryReader { pages(in: $0.size) }
                .clipped()
                .ignoresSafeArea()
                .background {
                    Color.clear.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { edges = $0 }
                }
                .background { ground.ignoresSafeArea() }
                .navigationTitle(show.slide?.title ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { buttons }
                #if os(iOS)
                    .navigationSubtitle(show.count ?? "")
                    .toolbarVisibility(isBare ? .hidden : .automatic, for: .navigationBar, .bottomBar)
                    .toolbarColorScheme(isFilm ? .dark : nil, for: .navigationBar)
                    .statusBarHidden(isBare)
                    .persistentSystemOverlays(isBare ? .hidden : .automatic)
                #endif
        }
        // The buttons in the bar have the colours for that, too.
        .environment(\.colorScheme, isFilm ? .dark : colorScheme)
        .background { keys }
        .task(id: Need(id: show.current, isLast: show.left == 0)) { await show.prepare() }
        .onChange(of: show.current) { (readsWords, isClose) = (false, false) }
        .interactiveDismissDisabled(isClose || readsWords)
        .modifier(GrowsOut(id: show.current, space: space))
        .accessibilityIdentifier("picture-screen")
    }

    /// A film is in the dark, as the system's buttons for it are made for that.
    private var isFilm: Bool { show.slide?.showing == .film }

    private var ground: some View {
        #if os(visionOS)
            Color.clear
        #else
            ZStack { if isBare || isFilm { Color.black } else { Rectangle().fill(Shade.ground) } }
        #endif
    }

    private func pages(in room: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(show.slides) { slide in
                    page(slide)
                        .frame(width: room.width, height: room.height)
                        .padding(.horizontal, Self.gap / 2)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        // Close to one, a move looks around in it.
        .scrollDisabled(isClose)
        .scrollIndicators(.hidden)
        .scrollPosition(id: Binding { show.current } set: { if let id = $0 { show.current = id } })
        .frame(width: room.width + Self.gap, height: room.height)
        .padding(.horizontal, -Self.gap / 2)
        #if os(iOS)
            .scrollEdgeEffectHidden(true, for: .all)
        #endif
    }

    private func page(_ slide: PictureShow.Slide) -> some View {
        ZStack {
            if slide.showing != .picture {
                MovingPage(
                    showing: slide.showing, file: show.files[slide.id], state: state(of: slide),
                    isInFront: slide.id == show.current
                ) {
                    withAnimation(.easeOut(duration: 0.2)) { isBare.toggle() }
                } onZoom: { isClose in
                    if slide.id == show.current { self.isClose = isClose }
                } load: {
                    Task { await show.ask() }
                }
                // The system's buttons for it aren't to lie below the bar.
                .padding(slide.showing == .film ? edges : EdgeInsets())
            } else if let look = show.looks[slide.id] {
                ZoomingPicture(
                    picture: look, isInFront: slide.id == show.current,
                    readsWords: readsWords && slide.id == show.current
                ) {
                    withAnimation(.easeOut(duration: 0.2)) { isBare.toggle() }
                } onZoom: { isClose in
                    guard slide.id == show.current else { return }
                    self.isClose = isClose
                    if isClose { Task { await show.sharpen() } }
                } onWords: { hasWords in
                    if hasWords { worded.insert(slide.id) } else { worded.remove(slide.id) }
                }
            } else if show.missing.contains(slide.id) {
                Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                    .foregroundStyle(Shade.softWords)
                    .accessibilityLabel("Picture unavailable")
            } else {
                ProgressView()
            }
        }
        // A film has the system's buttons in it.
        .accessibilityElement(children: slide.showing == .picture ? .ignore : .contain)
        .accessibilityLabel(slide.spoken)
        .accessibilityAddTraits(slide.showing == .picture ? .isImage : [])
        .accessibilityIdentifier("large-picture")
        .accessibilityAction(.escape) { show.close() }
        .accessibilityScrollAction { edge in
            if edge == .trailing { show.go(1) } else if edge == .leading { show.go(-1) }
        }
    }

    private func state(of slide: PictureShow.Slide) -> MovingPage.State {
        if let bytes = show.waiting[slide.id] { return .waits(bytes) }
        return show.missing.contains(slide.id) ? .missing : .loading
    }

    @ToolbarContentBuilder
    private var buttons: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", role: .cancel) { show.close() }
                .accessibilityIdentifier("close-picture")
        }
        #if os(visionOS)
            ToolbarItem(placement: .principal) {
                VStack {
                    Text(show.slide?.title ?? "").font(.headline).lineLimit(1)
                    if let count = show.count {
                        Text(count).font(.caption).foregroundStyle(Shade.softWords)
                    }
                }
            }
        #endif
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let id = show.current, worded.contains(id) {
                Toggle("Select text", systemImage: "text.viewfinder", isOn: $readsWords)
            }
            if let id = show.current, let file = show.files[id] {
                ShareLink(item: file).accessibilityIdentifier("share-picture")
            }
        }
    }

    /// For a keyboard, which the buttons say nothing of.
    private var keys: some View {
        ZStack {
            Button("Previous") { withAnimation(.unlessStill()) { show.go(-1) } }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { withAnimation(.unlessStill()) { show.go(1) } }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Close") { show.close() }.keyboardShortcut(.space, modifiers: [])
        }
        .opacity(0)
        .isSilent()
    }
}
