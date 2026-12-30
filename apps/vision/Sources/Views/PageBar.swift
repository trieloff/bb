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
            if item.hasLabel { Text(item.title) } else { Label(item.title, sign: item.image) }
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

/// Opens bb's menu for the thread, with the app's own items around it. Until the page is
/// there it has what the lists offer for the thread.
struct ThreadMenuButton<Label: View>: View {
    @Environment(\.openURL) private var openURL
    let shell: WebShell
    let thread: ThreadReference
    let hand: ThreadHand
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
        .disabledInBar(!hasPage && family == nil)
        .accessibilityIdentifier(hasPage ? "thread-actions" : "thread-actions-own")
    }

    private var hasPage: Bool { shell.phase == .ready }
    private var family: ThreadFamily? { hand.board.family(of: thread.threadID) }

    private func open(at frame: CGRect) {
        let exits = ThreadExits(link: shell.link, openURL: { openURL($0) }, openInWindow: nil)
        var parts = family.map { hand.menu(for: $0, exits, select: nil) { nil } } ?? []
        parts.append(.section(beside.map(MenuPart.deed)))
        #if !os(visionOS)
            parts.append(
                .section([.deed(Deed(title: "Reload", symbol: "arrow.clockwise") { reload() })]))
        #endif
        shell.openThreadMenu(
            at: frame, after: first,
            adding: UIMenu([.section(beside.map(MenuPart.deed))]) { _ in }.children + additions(frame),
            otherwise: parts)
    }

    /// What opens beside the thread and has no place of its own there.
    private var beside: [Deed] {
        let side = shell.side
        var deeds: [Deed] = []
        if side.room(for: thread).plugins["side-chat"] != nil {
            deeds.append(
                Deed(title: "Side chat", symbol: "bubble.left.and.text.bubble.right") {
                    side.open(.sideChat(about: nil), in: thread)
                })
        }
        deeds.append(
            Deed(title: "Open…", symbol: "square.grid.2x2") { side.open(.more, in: thread) })
        return deeds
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
            let reload = UIAction(title: "Reload", image: UIImage(systemName: "arrow.clockwise")) {
                _ in reload()
            }
            return [share, reload]
        #endif
    }
}

/// What the app offers for any page.
struct PageMenuItems: View {
    let shell: WebShell

    var body: some View {
        if let link = shell.link { ShareLink(item: link) }
        ReloadButton(shell: shell)
        #if os(visionOS)
            GlassToggle()
        #endif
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
