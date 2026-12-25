import SwiftUI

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
