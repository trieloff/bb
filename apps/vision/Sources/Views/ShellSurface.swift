import SwiftUI
import WebKit

struct ShellWebView: UIViewRepresentable {
    let shell: WebShell
    /// Whether the app draws all there is to see, and the page only has what lies
    /// over that.
    var isBehind = false

    func makeUIView(context: Context) -> ComposerHost { ComposerHost() }

    func updateUIView(_ view: ComposerHost, context: Context) {
        view.isBehind = isBehind
        view.hold(shell)
        let environment = context.environment
        shell.webView.titleHeight = environment.barsRunDownSide ? environment.titleHeight : nil
    }
}

/// Holds a window's page while something else has its place.
struct PageParking: UIViewRepresentable {
    let shell: WebShell

    func makeUIView(context: Context) -> ParkingView {
        let view = ParkingView()
        view.alpha = 0
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: ParkingView, context: Context) {
        view.shell = shell
    }
}

/// Has the page from the beginning, so that it loads at about its size.
final class ParkingView: UIView {
    weak var shell: WebShell? {
        didSet {
            guard shell !== oldValue else { return }
            oldValue?.parkings.remove(self)
            shell?.parkings.add(self)
            takeIn()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            takeIn()
        } else if let shell {
            if shell.webView.superview === self { shell.park() }
            shell.side.pages.leave(self)
        }
    }

    private func takeIn() {
        guard let window, let shell, shell.webView.window == nil else { return }
        if shell.webView.superview == nil { shell.webView.frame.size = window.bounds.size }
        shell.park()
    }
}

/// A window's page, or what keeps it from showing.
struct ShellSurface: View {
    let shell: WebShell

    var body: some View {
        ZStack {
            page
                .opacity(shell.phase == .ready ? 1 : 0)
                .accessibilityHidden(shell.phase != .ready)
            if shell.phase == .ready {
                NewThreadLayer(shell: shell).zIndex(1)
                NoticeLayer(shell: shell).zIndex(2)
                ToastLayer(notices: shell.notices).zIndex(3)
            }
            PanelLayer(shell: shell).zIndex(2)
            TalkBarLayer(shell: shell).zIndex(3)
            ShellStatus(shell: shell)
        }
        .modifier(PageServices(shell: shell))
        .background { ShellBackdrop(shell: shell) }
    }

    /// On iPhone and iPad the page runs under the bars, and says how far below
    /// them something is.
    static func inset(_ proxy: GeometryProxy) -> Double {
        #if os(visionOS)
            0
        #else
            proxy.safeAreaInsets.top
        #endif
    }

    @ViewBuilder
    private var page: some View {
        #if os(visionOS)
            ShellWebView(shell: shell)
        #else
            // The page runs under the bars above and below and keeps clear of
            // them itself. Beside it the window takes over: that's where an
            // iPhone Duo has its camera, clock and controls.
            ShellWebView(shell: shell)
                .ignoresSafeArea(.container, edges: .vertical)
                .ignoresSafeArea(.keyboard)
        #endif
    }
}

/// What a window's page needs around it, wherever that is: the panels it asks for,
/// what it's told of the app, and that it's loaded.
struct PageServices: ViewModifier {
    @Environment(AppModel.self) private var model
    /// Nil in a window that has no Inbox of its own.
    @Environment(AppPlaces.self) private var places: AppPlaces?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let shell: WebShell

    func body(content: Content) -> some View {
        content
            .background { ThreadDecisionPlace(shell: shell) }
            .background { WorkPlace(shell: shell) }
            .background { PillPlace(shell: shell) }
            .background { ChoicesPlace(shell: shell) }
            .background { SendLaterPlace(shell: shell) }
            .background { ChipPlace(notices: shell.notices) }
            .task(id: ObjectIdentifier(shell)) {
                shell.onShowInbox = places.map { places in
                    { places.showInbox(first: $0, entry: $1) }
                }
                shell.side.onOpen = places.map { places in { places.showsDetails = true } }
                await shell.startOnce()
            }
            .task { await model.board.watchInbox() }
            .task(id: shell.takesInbox ? shell.thread : nil) {
                guard shell.takesInbox, let thread = shell.thread else { return }
                await model.board.watchCard(of: thread)
            }
            .modifier(AskPresenter(shell: shell))
            .modifier(DialogPresenter(dialogs: shell.dialogs))
            .onChange(of: shell.takesCards) { shell.applyBar() }
            .onChange(of: shell.takesInbox) { shell.applyBar() }
            .onChange(of: usesGlass) { apply() }
            .onChange(of: textScale) { apply() }
            .onChange(of: model.profiles) { shell.sendServers() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await shell.resume() } }
            }
    }

    private func apply() {
        shell.apply(style: PageStyle(usesGlass: usesGlass), textScale: textScale)
    }
}

/// What's behind a page, or behind a thread's messages.
struct ShellBackdrop: View {
    @AppStorage(Preference.glass) private var usesGlass = true
    let shell: WebShell

    var body: some View { color.ignoresSafeArea(edges: Self.edges) }

    #if os(visionOS)
        /// The list has lighter glass of its own.
        private static let edges: Edge.Set = [.vertical, .trailing]
    #else
        private static let edges: Edge.Set = .all
    #endif

    private var color: Color {
        #if os(visionOS)
            // Text on plain glass is hard to read in a bright room.
            if usesGlass { return Color(red: 0.06, green: 0.06, blue: 0.08).opacity(0.55) }
            return shell.conversation.color ?? Color(white: 0.08)
        #else
            return Self.color(of: shell)
        #endif
    }

    #if os(iOS)
        /// What the page would paint itself.
        static func color(of shell: WebShell) -> Color {
            (shell.conversation.current == nil ? nil : shell.conversation.color)
                ?? shell.pageColor ?? Color(uiColor: .systemBackground)
        }
    #endif
}

/// Why there's no page yet, and what can be done about it.
struct ShellStatus: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell

    var body: some View {
        switch shell.phase {
        case .ready:
            EmptyView()
        case .connecting:
            ProgressView("Connecting to \(shell.profile.label)…")
        case .loading:
            ProgressView("Opening bb…")
        case .needsPairing:
            ContentUnavailableView {
                Label("Pair this device again", systemImage: "link.badge.plus")
            } description: {
                Text(shell.profile.label)
            } actions: {
                Button("Pair again") { model.isShowingServers = true }
            }
        case .failed(let detail):
            ContentUnavailableView {
                Label("Couldn't open \(shell.profile.label)", systemImage: "wifi.exclamationmark")
            } description: {
                Text(detail)
            } actions: {
                Button("Try again") { Task { await shell.reload() } }
                Button("Servers") { model.isShowingServers = true }
            }
        }
    }
}

/// Shows what the place of the message box has no room for.
private struct AskPresenter: ViewModifier {
    @Bindable var shell: WebShell

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.presentsDecisions($shell.request)
                    .environment(shell.conversation.current)
            }
            .onChange(of: takesAsks, initial: true) { takeAsks() }
            .onChange(of: takesForms) { takeAsks() }
            .onChange(of: shell.conversation.current?.pending.queue != nil, initial: true) { _, isTaken in
                shell.conversation.takeQueue(isTaken)
            }
            .onChange(of: shell.conversation.current?.phase == .ready, initial: true) { _, isTaken in
                shell.composer.takeWork(isTaken)
            }
            .onChange(of: shell.conversation.current?.threadID) { shell.showsContext = false }
    }

    private var takesAsks: Bool { shell.conversation.current?.pending.asks != nil }
    private var takesForms: Bool { shell.conversation.current?.pending.takesForms == true }
    private func takeAsks() { shell.composer.takeAsks(takesAsks, hasForms: takesForms) }
}

/// Settings kept in UserDefaults, by key.
enum Preference {
    static let glass = "glassBackground"
    static let textScale = "textScale"
    static let textScales: [Double] = [0.85, 1, 1.15, 1.3, 1.5]
}

/// How a window looks, for its More menu.
struct AppearanceMenuItems: View {
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0

    var body: some View {
        #if os(visionOS)
            Toggle("Glass background", systemImage: "square.on.square.dashed", isOn: $usesGlass)
        #endif
        Picker("Text size", systemImage: "textformat.size", selection: $textScale) {
            ForEach(Preference.textScales, id: \.self) { scale in
                Text(scale, format: .percent).tag(scale)
            }
        }
        .pickerStyle(.menu)
    }
}
