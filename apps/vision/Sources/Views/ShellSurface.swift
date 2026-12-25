import SwiftUI
import WebKit

struct ShellWebView: UIViewRepresentable {
    let shell: WebShell

    func makeUIView(context: Context) -> ComposerHost { ComposerHost() }

    func updateUIView(_ view: ComposerHost, context: Context) {
        view.hold(shell)
        shell.webView.isTopClear = context.environment.barsRunDownSide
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

/// Has the page from the beginning, so that it loads at about its size. What
/// covers all of a window takes the window's own out of it, and has another: the
/// last one to get into a window is the one to use.
final class ParkingView: UIView {
    weak var shell: WebShell? { didSet { takeIn() } }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let shell else { return }
        if window != nil {
            shell.parking = self
            takeIn()
        } else if shell.webView.superview === self, shell.parking !== self {
            shell.park()
        }
    }

    private func takeIn() {
        guard let window, let shell else { return }
        if shell.parking?.window == nil { shell.parking = self }
        switch shell.webView.superview {
        case nil:
            shell.webView.frame.size = window.bounds.size
            shell.park()
        case let other as ParkingView where other !== shell.parking:
            shell.park()
        default:
            break
        }
    }
}

/// A window's page, or what keeps it from showing.
struct ShellSurface: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @AppStorage(Preference.webMessages) private var showsWebMessages = false

    let shell: WebShell

    var body: some View {
        ZStack {
            if shell.phase == .ready {
                ConversationLayer(shell: shell).zIndex(isInFront ? 1 : 0)
            }
            page
                .opacity(shell.phase == .ready ? 1 : 0)
                .accessibilityHidden(shell.phase != .ready)
            if shell.phase == .ready {
                ThreadContextLayer(shell: shell).zIndex(2)
                NoticeLayer(shell: shell).zIndex(2)
                // The page may still tell of it on its way to a thread.
                if shell.thread == nil { HomeLayer(shell: shell).zIndex(2) }
                ToastLayer(notices: shell.notices).zIndex(3)
            }
            TalkBarLayer(shell: shell).zIndex(3)
            status
        }
        .background { ThreadDecisionPlace(shell: shell) }
        .background { WorkPlace(shell: shell) }
        .background { ChoicesPlace(shell: shell) }
        .background { ThreadContextPlace(shell: shell) }
        .background { ChipPlace(notices: shell.notices) }
        .background { backdrop.ignoresSafeArea(edges: Self.backdropEdges) }
        .task(id: ObjectIdentifier(shell)) { await shell.startOnce() }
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
        .onChange(of: showsWebMessages) { shell.conversation.want(!showsWebMessages) }
        .onChange(of: model.profiles) { shell.sendServers() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await shell.resume() } }
        }
    }

    #if os(visionOS)
        /// The list has lighter glass of its own.
        private static let backdropEdges: Edge.Set = [.vertical, .trailing]
    #else
        private static let backdropEdges: Edge.Set = .all
    #endif

    private var backdrop: Color {
        #if os(visionOS)
            // Text on plain glass is hard to read in a bright room.
            if usesGlass { return Color(red: 0.06, green: 0.06, blue: 0.08).opacity(0.55) }
            return shell.conversation.color ?? Color(white: 0.08)
        #else
            return Self.backdrop(of: shell)
        #endif
    }

    #if os(iOS)
        /// What the page would paint itself, if the messages didn't show through.
        static func backdrop(of shell: WebShell) -> Color {
            (shell.conversation.current == nil ? nil : shell.conversation.color)
                ?? shell.pageColor ?? Color(uiColor: .systemBackground)
        }
    #endif

    /// The messages make way for something of the page's over them, where they
    /// aren't behind the page anyway.
    private var isInFront: Bool {
        ConversationLayer.isOnTop && shell.conversation.place?.covers.isEmpty == true
            && shell.composer.suggestions == nil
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

    private func apply() {
        shell.apply(style: PageStyle(usesGlass: usesGlass), textScale: textScale)
    }

    @ViewBuilder
    private var status: some View {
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
                Text("bb connect no longer accepts this device for \(shell.profile.label).")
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
            .onChange(of: shell.conversation.current?.threadID) { shell.shownWork = nil }
    }

    private var takesAsks: Bool { shell.conversation.current?.pending.asks != nil }
    private var takesForms: Bool { shell.conversation.current?.pending.takesForms == true }
    private func takeAsks() { shell.composer.takeAsks(takesAsks, hasForms: takesForms) }
}

/// Settings kept in UserDefaults, by key.
enum Preference {
    /// Whether the page shows a thread's messages instead of the app.
    static let webMessages = "webMessages"
    static var showsOwnMessages: Bool { !UserDefaults.standard.bool(forKey: webMessages) }
    static let glass = "glassBackground"
    static let textScale = "textScale"
    static let textScales: [Double] = [0.85, 1, 1.15, 1.3, 1.5]
}

/// How a window looks, for its More menu.
struct AppearanceMenuItems: View {
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @AppStorage(Preference.webMessages) private var showsWebMessages = false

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
        Toggle("Messages as a web page", systemImage: "globe", isOn: $showsWebMessages)
    }
}
