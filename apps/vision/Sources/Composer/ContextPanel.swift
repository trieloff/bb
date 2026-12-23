import SwiftUI

/// What the ring under the message box opens: how full the agent's context is,
/// and what of, if its provider tells.
struct ContextPanel: View {
    @Environment(Conversation.self) private var conversation

    private static let colours: [Color] = [
        .blue, .orange, .green, .purple, .pink, .teal, .yellow, .indigo,
    ]

    var body: some View {
        let hasCategories = conversation.context?.snapshot?.categories.isEmpty == false
        Panel(title: "Context window", height: hasCategories ? 460 : 180) {
            if let usage = conversation.context { content(usage) }
        }
    }

    @ViewBuilder
    private func content(_ usage: ContextUsage) -> some View {
        let used = usage.categories(.used)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(usage.share, format: .percent.precision(.fractionLength(0))) used")
                    .font(.title3.weight(.semibold))
                Spacer()
                Text("\(Self.short(usage.usedTokens)) of \(Self.short(usage.modelContextWindow)) tokens")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            bar(usage, used)
            Text(usage.estimated ? "As last estimated" : "As last reported")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if let cost = usage.cost {
            LabeledContent("Session cost", value: cost.text).font(.subheadline)
        }
        if !used.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(used.enumerated()), id: \.element.id) { index, category in
                    CategoryRow(
                        category: category, capacity: usage.modelContextWindow,
                        colour: Self.colour(index))
                }
                ForEach(usage.categories(.free, .reserved)) {
                    CategoryRow(
                        category: $0, capacity: usage.modelContextWindow,
                        colour: Color(uiColor: .tertiaryLabel))
                }
            }
        }
        let deferred = usage.categories(.deferred)
        if !deferred.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Available on demand").font(.subheadline.weight(.semibold))
                Text("Loaded when needed, and not counted above.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                ForEach(deferred) { CategoryRow(category: $0, capacity: nil, colour: nil) }
            }
        }
    }

    private func bar(_ usage: ContextUsage, _ used: [ContextUsage.Category]) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 0) {
                if used.isEmpty {
                    ContextUsage.tint(for: usage.share).frame(width: width * usage.share)
                } else {
                    ForEach(Array(used.enumerated()), id: \.element.id) { index, category in
                        Self.colour(index).frame(
                            width: width * Double(category.tokens)
                                / Double(max(1, usage.modelContextWindow)))
                    }
                }
            }
        }
        .frame(height: used.isEmpty ? 8 : 14)
        .background(.quaternary)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }

    private static func colour(_ index: Int) -> Color { colours[index % colours.count] }

    private static func short(_ tokens: Int) -> String {
        tokens.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }
}

private struct CategoryRow: View {
    let category: ContextUsage.Category
    /// Nil for what doesn't take any of it yet.
    let capacity: Int?
    let colour: Color?

    var body: some View {
        if category.entries.isEmpty {
            summary.padding(.vertical, 8)
        } else {
            DisclosureGroup {
                VStack(spacing: 6) {
                    ForEach(category.entries) { entry in
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.label)
                            Spacer()
                            Text(entry.tokens, format: .number).monospacedDigit()
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 20)
                .padding(.vertical, 6)
            } label: {
                summary.padding(.vertical, 4)
            }
            .tint(Color(uiColor: .secondaryLabel))
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            if let colour {
                RoundedRectangle(cornerRadius: 3).fill(colour).frame(width: 10, height: 10)
            }
            Text(category.label).foregroundStyle(.primary)
            Spacer()
            Text(category.tokens, format: .number)
            if let capacity {
                Text(
                    Double(category.tokens) / Double(max(1, capacity)),
                    format: .percent.precision(.fractionLength(1))
                )
                .foregroundStyle(.secondary)
                .frame(minWidth: 48, alignment: .trailing)
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}
