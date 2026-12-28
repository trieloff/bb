import SwiftUI

/// Lays a page out for an iPhone Duo standing like a laptop: it keeps to the
/// upright half, and the flat one holds what's for touching. That is
/// also where the keyboard opens, so writing leaves the conversation in view.
struct DeskLayout<Page: View, Desk: View>: View {
    @ViewBuilder let page: Page
    @ViewBuilder let desk: Desk
    @State private var fold: Fold?
    /// In the window.
    @State private var keyboardTop = Double.infinity

    var body: some View {
        GeometryReader { proxy in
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
                        .background(Shade.ground)
                        .ignoresSafeArea(.keyboard)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.unlessStill(), value: fold)
        }
        // The flat half has the keyboard. Without one, the page makes room for it.
        .ignoresSafeArea(fold == nil ? [] : .keyboard)
        .onFoldChange { fold = $0?.direction == .across ? $0 : nil }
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
