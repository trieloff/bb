import SwiftUI
import WebKit

private struct ShellWebView: UIViewRepresentable {
    let shell: WebShell
    func makeUIView(context: Context) -> WKWebView { shell.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// A window's page, or what keeps it from showing.
struct ShellSurface: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0

    let shell: WebShell

    var body: some View {
        ZStack {
            ShellWebView(shell: shell)
                .opacity(shell.phase == .ready ? 1 : 0)
                .accessibilityHidden(shell.phase != .ready)
            status
        }
        .task(id: ObjectIdentifier(shell)) { await shell.start() }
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
    static let glass = "glassBackground"
    static let textScale = "textScale"
    static let textScales: [Double] = [0.85, 1, 1.15, 1.3, 1.5]
}

/// How a window looks, for the More menu under it.
struct AppearanceMenuItems: View {
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0

    var body: some View {
        Toggle("Glass background", systemImage: "square.on.square.dashed", isOn: $usesGlass)
        Picker("Text size", systemImage: "textformat.size", selection: $textScale) {
            ForEach(Preference.textScales, id: \.self) { scale in
                Text(scale, format: .percent).tag(scale)
            }
        }
        .pickerStyle(.menu)
    }
}
