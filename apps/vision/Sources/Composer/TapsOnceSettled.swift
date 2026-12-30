import SwiftUI

/// Takes no tap for what the agent asks until the box has stopped growing for it. The choices
/// are still on their way until then, so a tap for one could land on another, and what was
/// allowed can't be taken back. It doesn't look switched off, as it's over so soon.
struct TapsOnceSettled: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    private let ask: String
    /// The question the box has its height for.
    @State private var settled: String?

    /// The box's animation is a spring, and takes a little longer than it says.
    private static let growing = Duration.seconds(0.4)

    /// - Parameter isNew: false for what was there already, for which nothing grows.
    init(for ask: String, isNew: Bool) {
        self.ask = ask
        _settled = State(initialValue: isNew ? nil : ask)
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if Self.waits(for: ask, settled: settled, reducesMotion: reducesMotion) {
                    // It keeps the tap, which would go to the thread behind the box otherwise.
                    Color.clear.contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                }
            }
            .task(id: ask) {
                guard settled != ask else { return }
                try? await Task.sleep(for: Self.growing)
                if !Task.isCancelled { settled = ask }
            }
    }

    nonisolated static func waits(for ask: String, settled: String?, reducesMotion: Bool) -> Bool {
        !reducesMotion && settled != ask
    }
}
