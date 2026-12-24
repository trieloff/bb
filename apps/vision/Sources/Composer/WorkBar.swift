import SwiftUI

/// What goes on in a thread besides its messages, and what the page has to say
/// about it, in a line above the message box. Each opens to tell more.
struct WorkBar: View {
    let shell: WebShell
    let conversation: Conversation?

    private var children: [ThreadSummary] {
        conversation.map { shell.model.board.threads.atWork(for: $0.threadID) } ?? []
    }

    var body: some View {
        let children = children
        let work = conversation?.work ?? []
        let chips = shell.notices.state.chips
        if !work.isEmpty || !children.isEmpty || !chips.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(work) { work in
                        chip(work.id, work.symbol, work.label, title: work.title)
                    }
                    if !children.isEmpty {
                        let needsYou = children.first?.state == .needsYou
                        chip(
                            .children, needsYou ? "questionmark.bubble" : "arrow.turn.down.right",
                            WorkPanel.count(children), title: "Threads", isUrgent: needsYou)
                    }
                    ForEach(chips) { ChipButton(notices: shell.notices, chip: $0) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func chip(
        _ section: ActiveWork.Section, _ symbol: String, _ label: String, title: String,
        isUrgent: Bool = false
    ) -> some View {
        Button {
            shell.composer.requestFocus(false)
            shell.shownWork = section
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(isUrgent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                Text(label).lineLimit(1).truncationMode(.middle).monospacedDigit()
            }
        }
        .buttonStyle(ChipStyle())
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            shell.composer.workFrames[section] = $0
        }
        .accessibilityLabel(title)
        .accessibilityValue(label)
        .accessibilityIdentifier("work-\(section.rawValue)")
    }
}

/// A small button in the line above the message box.
struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(maxWidth: 280)
            .frame(height: ButtonSize.side)
            .contentShape(.capsule)
            .fixedSize()
            .floats(in: .capsule, isButton: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Lies behind the page, as `ThreadDecisionPlace` does, and tells more where
/// the line above the message box is.
struct WorkPlace: View {
    @Bindable var shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let chip = shell.shownWork.flatMap { shell.composer.workFrames[$0] } ?? .zero
            Color.clear.popover(
                item: $shell.shownWork,
                attachmentAnchor: .rect(.rect(chip.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) { section in
                if let conversation = shell.conversation.current {
                    Group {
                        if section == .context {
                            ContextPanel()
                        } else {
                            WorkPanel(shell: shell, section: section)
                        }
                    }
                    .environment(conversation)
                }
            }
        }
    }
}

/// All there is to know about one kind of work.
private struct WorkPanel: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    let shell: WebShell
    let section: ActiveWork.Section

    private var work: ActiveWork? { conversation.work.first { $0.id == section } }
    private var children: [ThreadSummary] {
        section == .children ? shell.model.board.threads.atWork(for: conversation.threadID) : []
    }

    static func count(_ children: [ThreadSummary]) -> String {
        let count = children.count == 1 ? "1 thread" : "\(children.count) threads"
        let waiting = children.count { $0.state == .needsYou }
        return switch waiting {
        case 0: count
        case children.count: "\(count) waiting"
        default: "\(count), \(waiting) waiting"
        }
    }

    var body: some View {
        Panel(title: work?.title ?? "Threads at work", height: 320) {
            ForEach(work?.items ?? []) { WorkItem(item: $0) }
            ForEach(children) { child in
                ChildRow(thread: child) {
                    dismiss()
                    shell.open(threadID: child.id)
                }
            }
            if let failure = conversation.stopFailure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: work == nil && children.isEmpty) { _, isOver in
            if isOver { dismiss() }
        }
    }
}

/// What a popover or sheet from around the message box looks like.
struct Panel<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    /// How high the popover is.
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        #if os(visionOS)
            .frame(width: 480, height: height + 140)
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 380, idealHeight: height)
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        #endif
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
