import SwiftUI

/// The bar over a page that isn't a thread's. It takes over the page's own
/// header, unless that has more than a bar can show.
struct PageBar: ViewModifier {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // Beside the camera of an iPhone Duo a title would add a band across the
            // top, higher than the page's header, so there that keeps the title.
            .modifier(TakesHeader(shell: shell, isOnShow: true, takesTitle: !barsRunDownSide))
    }

    private var title: String {
        guard shell.phase == .ready, !barsRunDownSide, let header = shell.toolbar.header,
            header.isSimple
        else { return "" }
        return header.title.isEmpty && shell.path == "/" ? "New thread" : header.title
    }
}

/// What such a page has in its header, and what the app offers for any page.
struct PageControls: ToolbarContent {
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell

    var body: some ToolbarContent {
        ForEach(controls) { control in
            ToolbarItem(placement: .topBarTrailing) { view(control) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") { PageMenuItems(shell: shell) }
        }
    }

    private enum Control: Identifiable {
        case item(PageToolbar.Item)
        case sections, panel

        var id: String {
            switch self {
            case .item(let item): item.id
            case .sections: "sections"
            case .panel: "panel"
            }
        }
    }

    /// What comes and goes with the page is on the left, or the others would
    /// move as someone reaches for them.
    private var controls: [Control] {
        guard shell.phase == .ready, let header = shell.toolbar.header else { return [] }
        var controls: [Control] = []
        if header.isSimple, !barsRunDownSide { controls += header.items.map(Control.item) }
        if shell.places.hasSections { controls.append(.sections) }
        if header.panel != nil { controls.append(.panel) }
        return controls
    }

    @ViewBuilder
    private func view(_ control: Control) -> some View {
        switch control {
        case .item(let item): HeaderButton(shell: shell, item: item)
        case .sections: SectionsButton(shell: shell)
        case .panel: PanelButton(shell: shell)
        }
    }
}

/// One of the buttons the page has in its header.
struct HeaderButton: View {
    let shell: WebShell
    let item: PageToolbar.Item

    var body: some View {
        AnchoredButton { frame in
            shell.pressHeader(item, at: frame)
        } label: {
            if item.hasLabel { Text(item.title) } else { Label(item.title, systemImage: item.image) }
        }
        .disabled(item.isDisabled)
    }
}

/// Asks for itself what the page has to say: a bar isn't told when only what's
/// in an item changes.
struct PanelButton: View {
    let shell: WebShell

    private var isOpen: Bool? {
        shell.phase == .ready ? shell.toolbar.header?.panel?.isOpen : nil
    }

    var body: some View {
        Button(
            isOpen.map { $0 ? "Hide right panel" : "Show right panel" } ?? "Right panel",
            systemImage: "sidebar.trailing"
        ) { shell.togglePanel() }
        .disabled(isOpen == nil)
    }
}

/// A button that tells where in the window it is, for the page's menu to open
/// from it.
struct AnchoredButton<Label: View>: View {
    let action: (CGRect) -> Void
    @ViewBuilder let label: Label
    @State private var anchor = Anchor()

    /// SwiftUI only knows where in a bar's item something is.
    private final class Anchor {
        weak var view: UIView?
        @MainActor var frame: CGRect { view.map { $0.convert($0.bounds, to: nil) } ?? .zero }
    }

    private struct Mark: UIViewRepresentable {
        let anchor: Anchor

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            anchor.view = view
            return view
        }

        func updateUIView(_ view: UIView, context: Context) { anchor.view = view }
    }

    var body: some View {
        Button { action(anchor.frame) } label: { label.background { Mark(anchor: anchor) } }
    }
}

/// Opens bb's menu for the thread, with the app's own items below.
struct ThreadMenuButton<Label: View>: View {
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @AppStorage(Preference.webMessages) private var showsWebMessages = false
    let shell: WebShell
    @ViewBuilder let label: Label

    var body: some View {
        AnchoredButton { frame in
            shell.openThreadMenu(at: frame, adding: additions(frame))
        } label: {
            label
        }
        .disabled(shell.phase != .ready)
        .accessibilityIdentifier("thread-actions")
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
                title: "Web messages", image: UIImage(systemName: "globe"),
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
