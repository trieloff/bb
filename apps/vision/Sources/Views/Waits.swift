import SwiftUI

/// What was tapped waits right there: once it takes long enough to wonder, a spinner stands where
/// the words were. They keep their room, so nothing beside them moves.
struct Waits: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let isBusy: Bool
    var tint: Color?
    @State private var spins = false

    func body(content: Content) -> some View {
        content
            .opacity(spins ? 0 : 1)
            .blur(radius: spins && !reducesMotion ? Tempo.blur : 0)
            .overlay {
                if spins {
                    ProgressView().controlSize(.small).tint(tint)
                        .transition(reducesMotion ? .opacity : .scale(scale: Tempo.signScale).combined(with: .opacity))
                }
            }
            .animation(.swap, value: spins)
            .task(id: isBusy) {
                guard isBusy else { return spins = false }
                guard (try? await Task.sleep(for: Tempo.patience)) != nil else { return }
                spins = true
                AccessibilityNotification.Announcement(Word.sending).post()
            }
    }
}

extension View {
    /// Around a button that waits, or whose neighbour does: it keeps its colours while the others
    /// step back, and takes no second tap.
    func waits(_ isBusy: Bool) -> some View {
        transformEnvironment(\.isEnabled) { if isBusy { $0 = true } }
            .allowsHitTesting(!isBusy)
            .accessibilityValue(isBusy ? Word.sending : "")
    }
}
