import SwiftUI

/// The name of a list's section with how many it has, and to the right what can
/// be done with all of them.
struct ListHeading<Trailing: View>: View {
    let title: String
    let count: Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Shade.words)
            Text(count, format: .number)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Shade.softWords)
            Spacer(minLength: 8)
            trailing.font(.subheadline.weight(.medium)).foregroundStyle(Shade.link)
        }
        .textCase(nil)
        .accessibilityElement(children: .contain)
    }
}

extension ListHeading where Trailing == EmptyView {
    init(title: String, count: Int) { self.init(title: title, count: count) {} }
}

/// The last row of a section that begins with a few: the others fold out of it.
struct MoreRow: View {
    let count: Int
    @Binding var isOpen: Bool

    var body: some View {
        Button { withAnimation { isOpen.toggle() } } label: {
            HStack {
                Text(isOpen ? "Show less" : "\(count) more")
                Spacer()
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .font(.body.weight(.medium))
            .foregroundStyle(Shade.link)
            .frame(minHeight: RowSize.least)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(.vertical, 2)
        .selectionDisabled()
    }
}

/// Instead of an empty list: that it's loading, why it couldn't, or that there's
/// nothing in it.
struct ListStatus<Placeholder: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let placeholder: Placeholder

    var body: some View {
        if model.board.hasLoaded {
            placeholder
        } else if let failure = model.board.failure {
            ContentUnavailableView(
                "Couldn't load threads", systemImage: "wifi.exclamationmark",
                description: Text(failure))
        } else {
            ProgressView()
        }
    }
}

/// A shade in a row that may be selected. On the accent colour the system gives
/// those beside a thread, only its own words' colour can be read.
struct RowShade: ShapeStyle {
    let shade: Shade

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(shade)
    }
}

extension Shade {
    var inRow: RowShade { RowShade(shade: self) }
}
