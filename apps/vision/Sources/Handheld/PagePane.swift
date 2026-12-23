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

/// Keeps the swipe back to the list, which the system drops along with a
/// hidden navigation bar.
struct SwipeBack: UIViewControllerRepresentable {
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
