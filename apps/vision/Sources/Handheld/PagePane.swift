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
        DeskLayout(backdrop: ShellSurface.backdrop(of: shell)) {
            ShellSurface(shell: shell)
        } desk: {
            ThreadSidebar(selection: $selection, isDesk: true)
        }
        .onFoldChange { shell.composer.isFoldedAcross = $0?.direction == .across }
        .modifier(PageBar(shell: shell))
        .toolbar { controls }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        PluginToolbarItems(shell: shell, placement: .topBarTrailing)
        // Beside the camera there's room for a new thread. In a bar on a phone it
        // would only crowd the title, and the list has the button too.
        PageControls(shell: shell, onCompose: !isCompact || barsRunDownSide ? onCompose : nil)
    }
}

/// Lays a page out for an iPhone Duo standing like a laptop: it keeps to the
/// upright half, and the flat one holds what's for touching. That is
/// also where the keyboard opens, so writing leaves the conversation in view.
struct DeskLayout<Page: View, Desk: View>: View {
    /// What the flat half has while the keyboard is on it.
    let backdrop: Color
    /// Whether the keyboard takes room from the page, which bb's own page sees to
    /// itself.
    var yieldsToKeyboard = false
    @ViewBuilder let page: Page
    @ViewBuilder let desk: Desk
    /// In the window.
    @State private var keyboardTop = Double.infinity

    var body: some View {
        GeometryReader { proxy in
            let fold = Fold.dividing(proxy).flatMap { $0.direction == .across ? $0 : nil }
            VStack(spacing: 0) {
                page.frame(height: fold?.frame.minY)
                if let fold {
                    // The threads would only shine through between the keys.
                    let isTyping = keyboardTop < proxy.frame(in: .global).maxY - fold.frame.height
                    desk
                        .opacity(isTyping ? 0 : 1)
                        .accessibilityHidden(isTyping)
                        .animation(.default, value: isTyping)
                        .padding(.top, fold.frame.height)
                        .background(backdrop)
                        .ignoresSafeArea(.keyboard)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: fold)
        }
        .ignoresSafeArea(yieldsToKeyboard ? [] : .keyboard)
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIResponder.keyboardWillChangeFrameNotification)
        ) { note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            // A real keyboard leaves only a bar at the edge.
            keyboardTop = frame.map { $0.height > 150 ? $0.minY : .infinity } ?? .infinity
        }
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
