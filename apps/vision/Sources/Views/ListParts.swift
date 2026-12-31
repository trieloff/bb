import SwiftUI

/// The name of a list's section with how many it has, and to the right what can
/// be done with all of them.
struct ListHeading<Trailing: View>: View {
    let title: String
    let count: Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                #if targetEnvironment(macCatalyst)
                    Text(title).font(.subheadline.bold()).foregroundStyle(Shade.softWords)
                #else
                    Text(title).font(.title3.bold()).foregroundStyle(Shade.words)
                #endif
            }
            .accessibilityValue(count > 0 ? count.formatted() : "")
            .accessibilityAddTraits(.isHeader)
            if count > 0 {
                Text(count, format: .number)
                    .font(.subheadline)
                    .monospacedDigit()
                    .modifier(Rolls(value: count))
                    .foregroundStyle(Shade.softWords)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 8)
            trailing.font(.subheadline).foregroundStyle(Shade.link)
        }
        .textCase(nil)
        .accessibilityElement(children: .contain)
    }
}

extension ListHeading where Trailing == EmptyView {
    init(title: String, count: Int) { self.init(title: title, count: count) {} }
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
            PatientProgress()
        }
    }
}

/// A shade in a row that may be selected. On the accent colour the system gives
/// those beside a thread, only its own words' colour can be read. Names have one as well: a
/// Mac makes words without a colour pale while the window is in the background, but not the
/// numbers and signs beside them.
struct RowShade: ShapeStyle {
    let shade: Shade

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(shade)
    }
}

extension Shade {
    var inRow: RowShade { RowShade(shade: self) }
}

extension View {
    /// `signed(in:)` for a row that may be selected. A sign with a ground of its own stays as it is.
    @ViewBuilder
    func signedInRow(_ shade: Shade) -> some View {
        if shade.ink != nil { signed(in: shade) } else { foregroundStyle(shade.inRow) }
    }
}
