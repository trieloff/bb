import SwiftUI

/// All there is to know about something that goes on for a thread: its to-do list,
/// what runs in the background, or the agents that work for its own.
struct WorkPanel: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let part: ActiveWork.Part
    /// Opens a thread that works for this one.
    var open: (String) -> Void = { _ in }

    var body: some View {
        let children =
            part == .agents ? model.board.threads.atWork(for: conversation.threadID) : []
        let works = conversation.work.part(part)
        if part == .jobs {
            JobsPanel(works: works)
        } else {
            panel(works, children)
        }
    }

    private func panel(_ works: [ActiveWork], _ children: [ThreadSummary]) -> some View {
        let hasHeadings = works.count + (children.isEmpty ? 0 : 1) > 1
        return Panel(title: title, height: 360) {
            if !children.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if hasHeadings { heading("Threads", "bubble.left.and.bubble.right") }
                    ForEach(children) { child in ChildRow(thread: child) { open(child.id) } }
                }
            }
            ForEach(works) { work in
                VStack(alignment: .leading, spacing: 12) {
                    if hasHeadings { heading(work.title, work.symbol) }
                    ForEach(work.items) { WorkItem(item: $0) }
                }
            }
            if let failure = conversation.stopFailure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: works.isEmpty && children.isEmpty) { _, isOver in
            if isOver { dismiss() }
        }
    }

    private var title: String {
        switch part {
        case .todos: "To-do"
        case .jobs: "Jobs"
        case .agents: "Sub-agents"
        }
    }

    private func heading(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.footnote.bold())
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct WorkItem: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    let item: ActiveWork.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = item.title.map(model.board.told) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline).learnsNames(in: item.title)
                        HStack(spacing: 6) {
                            if let detail = item.detail { Text(detail) }
                            if let start = item.start {
                                Text(start, style: .timer).monospacedDigit()
                                    .accessibilityLabel("since \(start.moment(from: .now))")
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
                Text(model.board.told(note)).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                    .learnsNames(in: note)
            }
            ForEach(Array(item.bodies.enumerated()), id: \.offset) { _, body in
                ActivityContent(content: body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ChildRow: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                let colours = model.board.colours(of: thread)
                ThreadDisc(colours: colours) {
                    Image(systemName: thread.state.symbolOnDisc)
                        .signed(in: thread.state.shadeOnDisc ?? colours.onTile)
                }
                .accessibilityHidden(true)
                if thread.isUnread { NewsDot().accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(thread.title).font(.subheadline).lineLimit(2)
                        .accessibilityLabel("\(thread.title), \(thread.state.label)")
                    if thread.state.wantsWord {
                        Text(thread.state.label)
                            .font(.footnote)
                            .foregroundStyle(
                                thread.state == .needsYou
                                    ? AnyShapeStyle(Shade.words) : AnyShapeStyle(.secondary))
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Reach.hand)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .lightsUp(in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
