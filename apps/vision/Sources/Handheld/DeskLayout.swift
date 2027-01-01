import SwiftUI

/// Lays a page out for an iPhone Duo standing like a laptop: it keeps to the
/// upright half, and the flat one holds what's for touching. That is
/// also where the keyboard opens, so writing leaves the conversation in view. A talk
/// has the flat half to itself (`TalkStage`), and the page stays as it is meanwhile.
struct DeskLayout<Page: View, Desk: View>: View {
    @Environment(AppPlaces.self) private var places
    @ViewBuilder let page: Page
    @ViewBuilder let desk: Desk
    @State private var fold: Fold?
    /// The one before the talk. With that the page never has another height, not for a moment.
    @State private var last: Fold?
    /// In the window.
    @State private var keyboardTop = Double.infinity

    var body: some View {
        let fold = fold ?? (places.pose == .across ? last : nil)
        GeometryReader { proxy in
            VStack(spacing: 0) {
                page.frame(height: fold?.frame.minY)
                if let fold, !places.hasTalkBelow {
                    // The threads would only shine through between the keys.
                    let isTyping = keyboardTop < proxy.frame(in: .global).maxY - fold.frame.height
                    desk
                        .opacity(isTyping ? 0 : 1)
                        .accessibilityHidden(isTyping)
                        .animation(.swap, value: isTyping)
                        .padding(.top, fold.frame.height)
                        .background(Shade.ground)
                        .ignoresSafeArea(.keyboard)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        // The flat half has the keyboard. Without one, the page makes room for it.
        .ignoresSafeArea(fold == nil ? [] : .keyboard)
        .onFoldChange { next in
            let next = next?.direction == .across ? next : nil
            // One that comes while the window is folded already comes from the end of a talk.
            withAnimation(places.pose == .across ? nil : .unlessStill(.large)) { self.fold = next }
            if let next { last = next }
        }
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
