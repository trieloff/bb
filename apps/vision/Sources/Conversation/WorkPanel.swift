import SwiftUI

/// All there is to know about what goes on for a thread: the to-do list, what
/// runs in the background, and the threads it started.
struct WorkPanel: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let children = model.board.threads.atWork(for: conversation.threadID)
        Panel(title: "At work", height: 360) {
            ForEach(conversation.work) { work in
                VStack(alignment: .leading, spacing: 12) {
                    heading(work.title, work.symbol)
                    ForEach(work.items) { WorkItem(item: $0) }
                }
            }
            if !children.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    heading("Workers", "arrow.turn.down.right")
                    ForEach(children) { child in
                        ChildRow(thread: child) {
                            dismiss()
                            if let url = MessageLink.thread(child.id).url { openURL(url) }
                        }
                    }
                }
            }
            if let failure = conversation.stopFailure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: conversation.work.isEmpty && children.isEmpty) { _, isOver in
            if isOver { dismiss() }
        }
    }

    private func heading(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct WorkItem: View {
    @Environment(Conversation.self) private var conversation
    let item: ActiveWork.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = item.title {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.medium))
                        HStack(spacing: 6) {
                            if let detail = item.detail { Text(detail) }
                            if let start = item.start {
                                Text(start, style: .timer).monospacedDigit()
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let id = item.stopId {
                        let isStopping = conversation.stopping.contains(id)
                        Button(isStopping ? "Stopping…" : "Stop", role: .destructive) {
                            Task { await conversation.stopBackground(id) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isStopping)
                        .accessibilityLabel("Stop \(title)")
                    }
                }
            }
            ForEach(item.notes, id: \.self) { note in
                Text(note).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
            }
            ForEach(Array(item.bodies.enumerated()), id: \.offset) { _, body in
                ActivityContent(content: body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ChildRow: View {
    let thread: ThreadSummary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(thread.title).font(.subheadline.weight(.medium)).lineLimit(2)
                    Text(thread.state.label)
                        .font(.footnote)
                        .foregroundStyle(
                            thread.state == .needsYou
                                ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .lightsUp(in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
