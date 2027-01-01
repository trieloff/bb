import SwiftUI

/// Has a list keep its place while a thread covers it. The tab bar goes meanwhile, and beside the
/// camera of a closed iPhone Duo the bar at the top goes for a moment on the way back. A list that
/// stands at its very end can't move along with either, and would be too low once both are there.
struct KeepsEnd: ViewModifier {
    let isCovered: Bool
    /// Returns once the bars are sure to be back.
    var barsAreBack: @MainActor () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }
    /// What the bars took last while nothing covered it.
    @State private var last = Bars()
    /// The bars only come back once the list does.
    @State private var isComingBack = false

    private struct Bars: Equatable {
        var top = 0.0
        var bottom = 0.0
    }

    func body(content: Content) -> some View {
        // In here the list gets both in one go: that a bar is gone, and what stands for it.
        GeometryReader { proxy in
            let now = Bars(top: proxy.safeAreaInsets.top, bottom: proxy.safeAreaInsets.bottom)
            let holds = isCovered || isComingBack
            content
                .safeAreaPadding(.top, holds ? max(0, last.top - now.top) : 0)
                .safeAreaPadding(.bottom, holds ? max(0, last.bottom - now.bottom) : 0)
                .onChange(of: holds ? nil : now, initial: true) { _, now in
                    if let now { last = now }
                }
        }
        .onChange(of: isCovered) { isComingBack = true }
        .task(id: isCovered) {
            guard !isCovered else { return }
            do { try await barsAreBack() } catch { return }
            isComingBack = false
        }
    }
}
