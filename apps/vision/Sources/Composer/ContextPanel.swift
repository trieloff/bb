import SwiftUI

/// What the ring in the message box opens: how full the agent's memory is, and
/// what of, if its provider tells. Compacting makes room in it.
struct ContextPanel: View {
    @Environment(Conversation.self) private var conversation

    private static let colours: [Color] = [
        .blue, .orange, .green, .purple, .pink, .teal, .yellow, .indigo,
    ]

    var body: some View {
        let hasCategories = conversation.context?.snapshot?.categories.isEmpty == false
        Panel(title: "Memory", height: hasCategories ? 520 : 260) {
            if let usage = conversation.context { content(usage) }
        }
    }

    @ViewBuilder
    private func content(_ usage: ContextUsage) -> some View {
        let used = usage.categories(.used)
        VStack(alignment: .leading, spacing: 8) {
            Text("\(usage.share, format: .percent.precision(.fractionLength(0))) full")
                .font(.title3.weight(.semibold))
            bar(usage, used)
            Text(
                "\(Self.short(usage.usedTokens)) of \(Self.short(usage.modelContextWindow)) tokens, "
                    + (usage.estimated ? "as last estimated" : "as last reported")
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        CompactButton(conversation: conversation)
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
                    Rectangle().fill(ContextUsage.shade(for: usage.share))
                        .frame(width: width * usage.share)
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

/// Has the agent sum up what it has read and written so far, and go on from there.
private struct CompactButton: View {
    @Environment(\.dismiss) private var dismiss
    let conversation: Conversation
    @State private var isAsking = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await compact() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Compact").fontWeight(.semibold)
                        Text("The agent goes on from a summary").font(.footnote)
                    }
                    Spacer(minLength: 0)
                    if isAsking { ProgressView() }
                }
                .foregroundStyle(Shade.link)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: BoxSize.target)
                .background(Shade.linkGround, in: .rect(cornerRadius: 16))
                .contentShape(.rect)
                .lightsUp(in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .disabled(isAsking)
            .accessibilityIdentifier("compact")
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Shade.alarming)
            }
        }
    }

    private func compact() async {
        isAsking = true
        failure = nil
        defer { isAsking = false }
        do {
            _ = try await ThreadBoard.send(
                .init(method: "POST", path: "threads/\(conversation.threadID)/compact"),
                conversation.session)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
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
