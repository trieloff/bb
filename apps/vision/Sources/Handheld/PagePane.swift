import SwiftUI

/// The page beside or after the list.
struct PagePane: View {
    let shell: WebShell
    @Binding var selection: String?
    /// Whether the list, which has the button too, shows beside the page.
    let isBesideList: Bool
    let onCompose: () -> Void

    var body: some View {
        DeskLayout {
            ShellSurface(shell: shell)
        } desk: {
            ThreadSidebar(selection: $selection, isDesk: true)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { controls }
        .modifier(PageBar(shell: shell))
        .background { SwipeBack() }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        if !isBesideList {
            ToolbarItem(placement: .topBarTrailing) { ComposeButton(action: onCompose) }
        }
        PageMenuItems(shell: shell)
    }
}

/// The bar over a page.
///
/// Where it fits beside the camera of an iPhone Duo, down the side or across the
/// top, the page's controls go there. Elsewhere a bar would only take height from
/// the page, whose own header has a button for the list. Without a page there is
/// no such header, and the bar has the way back.
struct PageBar: ViewModifier {
    @Environment(\.barsJoinCamera) private var barsJoinCamera
    let shell: WebShell

    func body(content: Content) -> some View {
        content.toolbarVisibility(
            barsJoinCamera || shell.phase != .ready ? .visible : .hidden, for: .navigationBar)
    }
}

/// Lays the page out for an iPhone Duo standing like a laptop: the page keeps
/// to the upright half, and the flat one holds what's for touching. That is
/// also where the keyboard opens, so writing leaves the conversation in view.
private struct DeskLayout<Page: View, Desk: View>: View {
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

/// What the page's bar offers less often, in the system's own overflow menu.
struct PageMenuItems: ToolbarContent {
    let shell: WebShell

    var body: some ToolbarContent {
        if #available(iOS 27, *) {
            ToolbarOverflowMenu { items }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") { items }
            }
        }
    }

    @ViewBuilder
    private var items: some View {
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
