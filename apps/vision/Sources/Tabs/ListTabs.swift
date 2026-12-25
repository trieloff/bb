import SwiftUI

/// The tabs over the list of an iPad, as they choose what's in it. Everywhere else
/// they have a place of the system's.
struct ListTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    /// How wide the list is. The bar itself offers less while it still changes, and
    /// doesn't ask again.
    let width: Double

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tabs { $0 == .search ? nil : Text($0.title) }
            // With large letters, only the one chosen has its name.
            tabs { $0 == places.tab ? Text($0.title) : nil }
            tabs { _ in nil }
        }
        .frame(width: max(0, width - 2 * Self.margin))
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private static let margin = 14.0

    private func tabs(name: @escaping (AppTab) -> Text?) -> some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button { places.choose(tab) } label: { label(tab, name: name(tab)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityValue(badge(of: tab).map { "\($0.count) \($0.says)" } ?? "")
                    .accessibilityAddTraits(tab == places.tab ? .isSelected : [])
                    .accessibilityIdentifier(tab.symbol)
                    // In the button it would be one of its own to VoiceOver.
                    .overlay(alignment: .topTrailing) { badge(on: tab) }
            }
        }
        .padding(3)
        .floats(in: .capsule)
    }

    private func label(_ tab: AppTab, name: Text?) -> some View {
        let isChosen = tab == places.tab
        return Group {
            if let name { name } else { Image(systemName: tab.symbol) }
        }
        .foregroundStyle(isChosen ? Shade.link : Shade.words)
        .padding(.horizontal, 9)
        .frame(minWidth: 36, minHeight: 38)
        .background(isChosen ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .capsule)
        .contentShape(.rect.inset(by: -3))
    }

    @ViewBuilder
    private func badge(on tab: AppTab) -> some View {
        if let badge = badge(of: tab) {
            Text(badge.count, format: .number)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(badge.shade, in: .capsule)
                .fixedSize()
                .offset(x: 2, y: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Only what waits for the person is red. What there is to read can wait.
    private func badge(of tab: AppTab) -> (count: Int, says: String, shade: AnyShapeStyle)? {
        let count =
            switch tab {
            case .inbox: model.board.desk.attention?.stops.count ?? 0
            case .coordinators: model.board.unreadCoordinators
            case .active, .search: 0
            }
        guard count > 0 else { return nil }
        return tab == .inbox
            ? (count, "waiting", AnyShapeStyle(.red))
            : (count, "unread", AnyShapeStyle(Shade.suggestion))
    }
}

/// Shows and hides the list with its tabs, from the bar beside it. While it's
/// hidden, the button tells how many things wait in the Inbox.
struct ListToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places

    var body: some View {
        Button(places.showsList ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.leading") {
            withAnimation { places.showsList.toggle() }
        }
        .badge(places.showsList ? 0 : model.board.desk.attention?.stops.count ?? 0)
    }
}
