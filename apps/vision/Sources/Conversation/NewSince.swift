import SwiftUI

/// Where the person left off.
struct NewSince: View {
    let since: Date

    var body: some View {
        HStack(spacing: 12) {
            line
            TimelineView(.everyMinute) { time in
                Text("New since \(since.when(from: time.date, in: .sentence))")
                    .font(.subheadline.bold())
                    .foregroundStyle(Shade.link)
                    .multilineTextAlignment(.center)
            }
            .layoutPriority(1)
            line
        }
        .anchorPreference(key: NewSinceLine.self, value: .bounds) { $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHeading(.h1)
    }

    private var line: some View { Rectangle().fill(Shade.link.opacity(0.45)).frame(height: 1) }
}

/// Where the line is, for what floats over the messages to keep off it.
struct NewSinceLine: PreferenceKey {
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}
