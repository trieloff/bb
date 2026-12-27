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
        case sections

        var id: String {
            switch self {
            case .item(let item): item.id
            case .sections: "sections"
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
        return controls
    }

    @ViewBuilder
    private func view(_ control: Control) -> some View {
        switch control {
        case .item(let item): HeaderButton(shell: shell, item: item)
        case .sections: SectionsButton(shell: shell)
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

/// Opens bb's menu for the thread, with the app's own items around it.
struct ThreadMenuButton<Label: View>: View {
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let shell: WebShell
    /// What comes first in it.
    var first: [UIAction] = []
    /// Where the button is, if that's known without looking.
    var place: (() -> CGRect)?
    @ViewBuilder let label: Label

    var body: some View {
        Group {
            if let place {
                Button { open(at: place()) } label: { label }
            } else {
                AnchoredButton(action: open) { label }
            }
        }
        .disabledInBar(shell.phase != .ready)
        .accessibilityIdentifier("thread-actions")
    }

    private func open(at frame: CGRect) {
        guard shell.phase == .ready else { return }
        shell.openThreadMenu(at: frame, after: first, adding: additions(frame))
    }

    private func reload() { shell.reloadAll() }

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
        Button("Reload", systemImage: "arrow.clockwise") { shell.reloadAll() }
            .keyboardShortcut("r", modifiers: .command)
    }
}

extension WebShell {
    /// The page, and on a Mac also the lists, which can't be pulled there.
    func reloadAll() {
        Task { await reload() }
        #if targetEnvironment(macCatalyst)
            Task { await model.board.refreshAll() }
        #endif
    }
}
