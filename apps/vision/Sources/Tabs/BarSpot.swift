import SwiftUI

/// A button in the bar over a tab's list that a sheet can grow out of. Each tab has its own.
struct BarSpot: Hashable, Sendable {
    enum Button: Hashable, Sendable { case new, settings }

    let tab: AppTab
    let button: Button
}

/// The one pressed last.
struct BarPress: Equatable {
    let spot: BarSpot
    let time: ContinuousClock.Instant

    /// A menu goes back into its button before what was chosen in it opens. Later than this,
    /// something else opened the sheet: the keyboard, a link, or a page.
    private static let patience = Duration.seconds(2)

    func isFresh(at now: ContinuousClock.Instant = .now) -> Bool { time.duration(to: now) < Self.patience }
}

extension AppPlaces {
    /// Notes what a sheet about to open comes from. Beside a list, sheets stand in the middle.
    func press(_ button: BarSpot.Button, at time: ContinuousClock.Instant = .now) {
        pressed = isStacked ? BarPress(spot: BarSpot(tab: tab, button: button), time: time) : nil
    }
}

extension EnvironmentValues {
    /// Where the bars' buttons are for the window's sheets.
    @Entry var barSpace: Namespace.ID?
}

extension ToolbarContent {
    /// Has sheets grow out of this button.
    @ToolbarContentBuilder
    func isSpot(_ button: BarSpot.Button, in tab: AppTab, _ space: Namespace.ID?) -> some ToolbarContent {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            if let space {
                matchedTransitionSource(id: BarSpot(tab: tab, button: button), in: space)
            } else {
                self
            }
        #else
            self
        #endif
    }
}

extension View {
    /// Has all of a sheet grow out of the button that opened it, if one did, and go back there.
    func grownFromBar(_ places: AppPlaces, in space: Namespace.ID?) -> some View {
        modifier(GrownFromBar(press: places.pressed, space: space))
    }
}

private struct GrownFromBar: ViewModifier {
    let space: Namespace.ID?
    /// As it was when the sheet opened: with another transition its content would begin anew.
    @State private var spot: BarSpot?

    init(press: BarPress?, space: Namespace.ID?) {
        self.space = space
        _spot = State(initialValue: press.flatMap { $0.isFresh() ? $0.spot : nil })
    }

    func body(content: Content) -> some View {
        if let spot, let space { content.grown(from: spot, in: space) } else { content }
    }
}
