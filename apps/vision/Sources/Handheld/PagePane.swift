import SwiftUI

/// The page beside or after the list, under a bar with what the page would
/// have in a header of its own.
struct PagePane: View {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    @Binding var selection: String?
    let isCompact: Bool
    let onCompose: () -> Void

    var body: some View {
        DeskLayout {
            ShellSurface(shell: shell)
        } desk: {
            ThreadSidebar(selection: $selection, isDesk: true)
        }
        .modifier(PageBar(shell: shell))
        .toolbar { controls }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        PluginToolbarItems(shell: shell, placement: .topBarTrailing)
        // Beside the camera there's room for it. In a bar on a phone it would
        // only crowd the title, and the list has the button too.
        if !isCompact || barsRunDownSide {
            ToolbarItem(placement: .topBarTrailing) { ComposeButton(action: onCompose) }
        }
        PageControls(shell: shell)
    }
}

/// The bar over a page, or beside it.
///
/// It takes over the page's own header, which then gives its height to the
/// page. Beside the camera of an iPhone Duo a title would add a band across the
/// top, higher than that header, so there the page keeps a header with only the
/// title. A header with more than a bar can show stays as it is, and the bar
/// goes unless the camera takes its room anyway.
struct PageBar: ViewModifier {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    @Environment(\.barsJoinCamera) private var barsJoinCamera
    let shell: WebShell

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(isShown ? .visible : .hidden, for: .navigationBar)
            .toolbarBackgroundVisibility(
                shell.conversation.current == nil ? .automatic : .hidden, for: .navigationBar)
            .background { if !isShown { SwipeBack() } }
            .background {
                // The menu it is in is only made once it opens.
                if shell.toolbar.header?.hasMenu == true { ReloadButton(shell: shell).hidden() }
            }
            .onChange(of: parts, initial: true) { shell.take(parts) }
    }

    private var header: PageToolbar.Header? { shell.toolbar.header }

    private var isShown: Bool {
        barsJoinCamera || shell.phase != .ready || header?.isSimple != false
    }

    private var title: String {
        guard shell.phase == .ready, !barsRunDownSide, let header else { return "" }
        return header.title.isEmpty && shell.path == "/" ? "New thread" : header.title
    }

    private var parts: [WebShell.BarPart] {
        guard isShown, let header else { return [] }
        var parts: [WebShell.BarPart] = [.list]
        if header.panel != nil { parts.append(.panel) }
        if header.hasMenu { parts.append(.menu) }
        if header.isSimple, !barsRunDownSide { parts.append(.header) }
        return parts
    }
}

/// Lays a page out for an iPhone Duo standing like a laptop: it keeps to the
/// upright half, and the flat one holds what's for touching. That is
/// also where the keyboard opens, so writing leaves the conversation in view.
struct DeskLayout<Page: View, Desk: View>: View {
    @ViewBuilder let page: Page
    @ViewBuilder let desk: Desk

    var body: some View {
        GeometryReader { proxy in
            let fold = Fold.dividing(proxy).flatMap { $0.direction == .across ? $0 : nil }
            VStack(spacing: 0) {
                page.frame(height: fold?.frame.minY)
                if let fold {
                    desk
                        .padding(.top, fold.frame.height)
                        .ignoresSafeArea(.keyboard)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: fold)
        }
        .ignoresSafeArea(.keyboard)
    }
}

/// What the page has in its header, and what the app offers for any page.
struct PageControls: ToolbarContent {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell

    var body: some ToolbarContent {
        if let header = shell.toolbar.header, shell.phase == .ready {
            if header.isSimple, !barsRunDownSide {
                ForEach(header.items) { item in
                    ToolbarItem(placement: .topBarTrailing) {
                        AnchoredButton(title: item.title, symbol: item.image, isTitled: item.hasLabel) {
                            shell.pressHeader(item, at: $0)
                        }
                        .disabled(item.isDisabled)
                    }
                }
            }
            if shell.places.hasSections {
                ToolbarItem(placement: .topBarTrailing) { SectionsButton(shell: shell) }
            }
            if let panel = header.panel {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(
                        panel.isOpen ? "Hide right panel" : "Show right panel",
                        systemImage: "sidebar.trailing", action: shell.togglePanel)
                }
            }
        }
        if shell.phase == .ready, shell.toolbar.header?.hasMenu == true {
            ToolbarItem(placement: .topBarTrailing) { ThreadMenuButton(shell: shell) }
                .runningDownSide()
        } else if #available(iOS 27, *) {
            ToolbarOverflowMenu { PageMenuItems(shell: shell) }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") { PageMenuItems(shell: shell) }
            }
        }
    }
}

/// A button that tells where in the window it is, for the page's menu to open
/// from it.
private struct AnchoredButton: View {
    let title: String
    let symbol: String
    var isTitled = false
    let action: (CGRect) -> Void
    @State private var frame = CGRect.zero

    var body: some View {
        Button {
            action(frame)
        } label: {
            Group {
                if isTitled {
                    Text(title)
                } else {
                    Label(title, systemImage: symbol)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        }
    }
}

/// bb's menu for the thread, with the app's own items below, so that a bar
/// doesn't have one of each.
private struct ThreadMenuButton: View {
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @AppStorage(Preference.webMessages) private var showsWebMessages = false
    let shell: WebShell

    var body: some View {
        AnchoredButton(title: "Thread actions", symbol: "ellipsis") { frame in
            shell.openThreadMenu(at: frame, adding: additions(frame))
        }
    }

    private func reload() { Task { await shell.reload() } }

    private func additions(_ frame: CGRect) -> [UIMenuElement] {
        let share = UIAction(title: "Share…", image: UIImage(systemName: "square.and.arrow.up")) {
            _ in shell.shareLink(from: frame)
        }
        let sizes = Preference.textScales.map { scale in
            UIAction(
                title: scale.formatted(.percent), state: scale == textScale ? .on : .off
            ) { _ in textScale = scale }
        }
        return [
            share,
            UIAction(title: "Reload", image: UIImage(systemName: "arrow.clockwise")) { _ in
                reload()
            },
            UIMenu(
                title: "Text size", image: UIImage(systemName: "textformat.size"),
                options: .singleSelection, children: sizes),
            UIAction(
                title: "Messages as a web page", image: UIImage(systemName: "globe"),
                state: showsWebMessages ? .on : .off
            ) { _ in showsWebMessages.toggle() },
        ]
    }
}

/// What the app offers for any page.
struct PageMenuItems: View {
    let shell: WebShell

    var body: some View {
        if let link = shell.link { ShareLink(item: link) }
        ReloadButton(shell: shell)
        AppearanceMenuItems()
    }
}

struct ReloadButton: View {
    let shell: WebShell

    var body: some View {
        Button("Reload", systemImage: "arrow.clockwise") { Task { await shell.reload() } }
            .keyboardShortcut("r", modifiers: .command)
    }
}

/// Keeps the swipe back to the list, which the system drops along with a
/// hidden navigation bar.
private struct SwipeBack: UIViewControllerRepresentable {
    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            guard let gesture = navigationController?.interactivePopGestureRecognizer else { return }
            gesture.delegate = self
            gesture.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}
