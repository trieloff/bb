import Observation
import SwiftUI

/// A talk asked for from outside of any window, by Siri or Shortcuts.
@MainActor
@Observable
final class TalkWish {
    static let shared = TalkWish()
    /// One more for each.
    fileprivate(set) var count = 0
    fileprivate var isOpen = false

    func ask() {
        isOpen = true
        count += 1
    }
}

/// Begins the talk in this window once its page can.
struct GrantsTalks: ViewModifier {
    let shell: WebShell?

    private struct Occasion: Equatable {
        let shell: ObjectIdentifier?
        let count: Int
    }

    func body(content: Content) -> some View {
        let wish = TalkWish.shared
        let occasion = Occasion(shell: shell.map { ObjectIdentifier($0) }, count: wish.count)
        return content
            // Before the window is drawn for the first time.
            .onChange(of: occasion, initial: true) { if wish.isOpen { shell?.talk.expect() } }
            .task(id: occasion) {
                guard wish.isOpen, let shell else { return }
                await shell.talk.begin()
                if !Task.isCancelled { wish.isOpen = false }
            }
    }
}
