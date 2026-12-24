import SwiftUI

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
            #if os(iOS)
                .toolbarBackgroundVisibility(
                    shell.conversation.current == nil ? .automatic : .hidden, for: .navigationBar)
                .background { if !isShown { SwipeBack() } }
            #endif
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

/// What the page has in its header, and what the app offers for any page.
struct PageControls: ToolbarContent {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    /// Nil where the button for a new thread is elsewhere.
    var onCompose: (() -> Void)?

    var body: some ToolbarContent {
        ForEach(controls) { control in
            ToolbarItem(placement: .topBarTrailing) { view(control) }
        }
        if shell.phase == .ready, shell.toolbar.header?.hasMenu == true {
            ToolbarItem(placement: .topBarTrailing) { ThreadMenuButton(shell: shell) }
                .runningDownSide()
        } else {
            moreMenu
        }
    }

    private enum Control: Identifiable {
        case item(PageToolbar.Item)
        case sections, compose, panel

        var id: String {
            switch self {
            case .item(let item): item.id
            case .sections: "sections"
            case .compose: "compose"
            case .panel: "panel"
            }
        }
    }

    /// What comes and goes with the page is on the left, or the others would
    /// move as someone reaches for them.
    private var controls: [Control] {
        let header = shell.phase == .ready ? shell.toolbar.header : nil
        var controls: [Control] = []
        if let header, header.isSimple, !barsRunDownSide {
            controls += header.items.map(Control.item)
        }
        if header != nil, shell.places.hasSections { controls.append(.sections) }
        if onCompose != nil { controls.append(.compose) }
        if header?.panel != nil || expectsPanel { controls.append(.panel) }
        return controls
    }

    /// Whether the page will have a panel once it is all there.
    private var expectsPanel: Bool {
        switch shell.phase {
        case .connecting, .loading: true
        case .ready: shell.thread != nil || shell.path == "/"
        default: false
        }
    }

    @ViewBuilder
    private func view(_ control: Control) -> some View {
        switch control {
        case .item(let item):
            AnchoredButton(
                shell: shell, title: item.title, symbol: item.image, isTitled: item.hasLabel
            ) {
                shell.pressHeader(item, at: $0)
            }
            .disabled(item.isDisabled)
        case .sections:
            SectionsButton(shell: shell)
        case .compose:
            if let onCompose { ComposeButton(action: onCompose) }
        case .panel:
            PanelButton(shell: shell)
        }
    }

    #if os(visionOS)
        /// The ornament has it.
        private var moreMenu: ToolbarItemGroup<EmptyView> {
            ToolbarItemGroup(placement: .topBarTrailing) { EmptyView() }
        }
    #else
        @ToolbarContentBuilder private var moreMenu: some ToolbarContent {
            if #available(iOS 27, *) {
                ToolbarOverflowMenu { PageMenuItems(shell: shell) }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") { PageMenuItems(shell: shell) }
                }
            }
        }
    #endif
}

struct ComposeButton: View {
    let action: () -> Void

    var body: some View {
        Button("New thread", systemImage: "square.and.pencil", action: action)
            .keyboardShortcut("n", modifiers: .command)
    }
}

/// Asks for itself what the page has to say: a bar isn't told when only what's
/// in an item changes.
private struct PanelButton: View {
    let shell: WebShell

    private var isOpen: Bool? {
        shell.phase == .ready ? shell.toolbar.header?.panel?.isOpen : nil
    }

    var body: some View {
        Button(
            isOpen.map { $0 ? "Hide right panel" : "Show right panel" } ?? "Right panel",
            systemImage: "sidebar.trailing", action: shell.togglePanel
        )
        .disabled(isOpen == nil)
    }
}

/// A button that tells where in the window it is, for the page's menu to open
/// from it.
private struct AnchoredButton: View {
    let shell: WebShell
    let title: String
    let symbol: String
    var isTitled = false
    let action: (CGRect) -> Void
    @State private var frame = CGRect.zero

    var body: some View {
        Button {
            action(shell.webView.window?.frameOfBarButton(titled: title) ?? frame)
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

extension UIWindow {
    /// Where the button of that title in a navigation bar is. SwiftUI only knows
    /// where in the bar's item it is.
    fileprivate func frameOfBarButton(titled title: String) -> CGRect? {
        var views: [UIView] = [self]
        while let view = views.popLast() {
            views += view.subviews
            guard let bar = view as? UINavigationBar, let shown = bar.topItem else { continue }
            let buttons = shown.trailingItemGroups.flatMap(\.barButtonItems)
            if let frame = buttons.first(where: { $0.title == title })?.frame(in: self) {
                return frame
            }
        }
        return nil
    }
}

/// bb's menu for the thread, with the app's own items below, so that a bar
/// doesn't have one of each.
private struct ThreadMenuButton: View {
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @AppStorage(Preference.webMessages) private var showsWebMessages = false
    let shell: WebShell

    var body: some View {
        AnchoredButton(shell: shell, title: "Thread actions", symbol: "ellipsis") { frame in
            shell.openThreadMenu(at: frame, adding: additions(frame))
        }
    }

    private func reload() { Task { await shell.reload() } }

    private func additions(_ frame: CGRect) -> [UIMenuElement] {
        let share = UIAction(title: "Share…", image: UIImage(systemName: "square.and.arrow.up")) {
            _ in shell.shareLink(from: frame)
        }
        #if os(visionOS)
            // The ornament's menu has the rest.
            return [share]
        #else
            return [share] + pageItems
        #endif
    }

    private var pageItems: [UIMenuElement] {
        let sizes = Preference.textScales.map { scale in
            UIAction(
                title: scale.formatted(.percent), state: scale == textScale ? .on : .off
            ) { _ in textScale = scale }
        }
        return [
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
