import SwiftUI
import WebKit

#if os(iOS)
    typealias PageHolder = ComposerHost
#else
    /// Holds the web view rather than being it: the shell outlives any one
    /// view of its page, and an old one going away mustn't take the page along.
    final class PageHolder: UIView {
        private var shell: WebShell?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let shell else { return }
            if window != nil {
                hold(shell)
            } else if shell.webView.superview === self {
                shell.park()
            }
        }

        /// The app's messages lie in front or behind.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            super.point(inside: point, with: event) && shell?.conversation.takes(point) != true
        }

        func hold(_ shell: WebShell) {
            self.shell = shell
            let page = shell.webView
            guard page.superview !== self else { return }
            page.frame = bounds
            page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(page)
        }
    }
#endif

struct ShellWebView: UIViewRepresentable {
    let shell: WebShell

    func makeUIView(context: Context) -> PageHolder { PageHolder() }

    func updateUIView(_ view: PageHolder, context: Context) {
        view.hold(shell)
        shell.webView.isTopClear = context.environment.barsRunDownSide
    }
}

/// Holds a window's page while something else has its place.
struct PageParking: UIViewRepresentable {
    let shell: WebShell

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.alpha = 0
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { shell.parking = view }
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
                ConversationLayer(shell: shell)
                    .zIndex(isInFront ? 1 : 0)
                    .opacity(ConversationLayer.isOnTop && !isInFront ? 0 : 1)
            }
            page
                .opacity(shell.phase == .ready ? 1 : 0)
                .accessibilityHidden(shell.phase != .ready)
            status
        }
        #if !os(visionOS)
            .background { ThreadDecisionPlace(shell: shell) }
            .background { backdrop.ignoresSafeArea() }
        #endif
        .task(id: ObjectIdentifier(shell)) { await shell.startOnce() }
        .task { await model.board.watchInbox() }
        .onChange(of: shell.takesCards) { shell.applyBar() }
        .onChange(of: usesGlass) { apply() }
        .onChange(of: textScale) { apply() }
        .onChange(of: showsWebMessages) { shell.conversation.want(!showsWebMessages) }
        .onChange(of: model.profiles) { shell.sendServers() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await shell.resume() } }
        }
    }

    #if !os(visionOS)
        /// What the page would paint itself, if the messages didn't show through.
        private var backdrop: Color {
            (shell.conversation.current == nil ? nil : shell.conversation.color)
                ?? shell.pageColor ?? Color(uiColor: .systemBackground)
        }
    #endif

    /// Something of the page's over the messages takes their place, where they
    /// aren't behind the page anyway.
    private var isInFront: Bool {
        ConversationLayer.isOnTop && shell.conversation.place?.covers.isEmpty == true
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
