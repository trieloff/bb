import SwiftUI

/// What waits next in the Inbox stands behind the one to answer, one further back than the other.
/// Once that's answered, they all come a place forward.
struct NextBehind: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    /// Whether the message box has the one in front, with all there is to answer.
    let isUnfolded: Bool

    private static let most = 2
    /// From one to the next: how much higher it is, for its name to look out, and how much further back.
    private static let step = (up: 36.0, back: 24.0, smaller: 0.04)
    /// For each of them the one in front is closer. Seen from above, it would lie over the window's bar.
    private static let raise = 10.0

    /// How many places further back they all still are, and how much of the one in front shows.
    private struct Way {
        var places = 0.0
        var shown = 1.0
    }

    /// How high the box is.
    @State private var height = 0.0

    private struct Front: Equatable {
        let id: Attention.Stop.ID?
        let isUnfolded: Bool
    }

    private var focus: InboxFocus { shell.inbox }

    /// Until the next one's thread is there, the box has none.
    private var isOnItsWay: Bool {
        guard focus.bringsNext, let unfolded = focus.unfolded else { return false }
        return unfolded.threadID != shell.thread?.threadID
    }

    func body(content: Content) -> some View {
        let next = focus.isInFront && (isUnfolded || isOnItsWay) ? focus.next(Self.most) : []
        content
            .onGeometryChange(for: Double.self) { $0.size.height } action: {
                height = $0
                focus.boxHeight.now = $0
            }
            .keyframeAnimator(
                initialValue: Way(), trigger: Front(id: focus.shown?.id, isUnfolded: isUnfolded)
            ) { box, way in
                // The box stands on its foot, and they would all jump with its height.
                let before = focus.boxHeight.before
                let rise = before > 0 && height > 0 ? (before - height) * abs(way.places) : 0
                box.opacity(way.shown)
                    .modifier(Place(behind: way.places, of: next.count, rise: rise))
                    .background {
                        Cards(focus: focus, next: next, way: way, rise: rise)
                    }
            } keyframes: { _ in
                let side = focus.bringsNext && isUnfolded ? focus.arrival?.side : nil
                let places = reducesMotion ? 0 : side == .after ? 1.0 : side == .before ? -1 : 0
                KeyframeTrack(\.places) {
                    MoveKeyframe(places)
                    CubicKeyframe(0, duration: Tempo.large)
                }
                KeyframeTrack(\.shown) {
                    MoveKeyframe(side == nil ? 1 : reducesMotion ? 0.5 : 0)
                    LinearKeyframe(1, duration: Tempo.swap)
                }
            }
            .padding(.top, Double(next.count) * Self.step.up)
            .padding(.bottom, Double(next.count) * Self.raise)
            .animation(focus.bringsNext ? nil : .unlessStill(), value: next.count)
    }

    private struct Place: ViewModifier {
        let behind: Double
        /// How many there are behind the first.
        let count: Int
        let rise: Double

        init(behind: Double, of count: Int, rise: Double) {
            (self.behind, self.count, self.rise) = (behind, count, rise)
        }

        func body(content: Content) -> some View {
            content
                // First, or what's moved would be cut off. Behind the glass it couldn't be seen.
                .offset(z: max(0, Double(count) - behind) * step.back)
                .scaleEffect(1 - behind * step.smaller, anchor: .top)
                .offset(y: -behind * step.up - rise)
        }
    }

    private struct Cards: View {
        let focus: InboxFocus
        let next: [Attention.Stop]
        let way: Way
        let rise: Double

        /// On its way, the one in front still is one of them.
        private var front: Attention.Stop? { way.places == 0 ? nil : focus.shown }

        var body: some View {
            ForEach((([front].compactMap(\.self)) + next).reversed()) { stop in
                let index = next.firstIndex { $0.id == stop.id }
                let place = Double((index ?? -1) + 1) + way.places
                Card(focus: focus, stop: stop, name: index == nil ? max(0, 1 - 2 * way.shown) : 1)
                    .modifier(Place(behind: place, of: next.count, rise: rise))
                    // The last one comes out of nowhere.
                    .opacity(min(1, max(0, Double(next.count) + 1 - place)))
            }
            // The list beside it has them all.
            .accessibilityHidden(true)
        }
    }

    /// Its head; of the rest only the edges are to be seen.
    private struct Card: View {
        @Environment(AppModel.self) private var model
        let focus: InboxFocus
        let stop: Attention.Stop
        /// How much of its name shows.
        let name: Double

        var body: some View {
            let radius = BoxSize.radius
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let head = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous)
            shape.fill(ground)
                .overlay { shape.strokeBorder(.white.opacity(0.14)) }
                .allowsHitTesting(false)
                .overlay(alignment: .top) {
                    Button { focus.go(to: stop.id) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: stop.kind.symbol).signed(in: stop.kind.shade)
                            Text(stop.label).bold().lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .opacity(name)
                        .padding(.horizontal, 18)
                        .frame(height: step.up)
                        .contentShape(head)
                        .lightsUp(in: head)
                    }
                    .buttonStyle(.plain)
                }
        }

        private var ground: AnyShapeStyle {
            guard case .one(let entry) = stop else { return AnyShapeStyle(Color(white: 0.2)) }
            return AnyShapeStyle(model.board.colours(of: entry).hills[2])
        }
    }
}

extension InboxFocus {
    /// Whether the next one is just coming forward.
    var bringsNext: Bool { isInFront && unfolds && arrival?.side != nil && arrival?.isFresh == true }
}
