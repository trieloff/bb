import SwiftUI

/// The messages still to be sent, in the order they go.
struct QueuePanel: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: QueueSheet?
    /// The order someone just dragged them into, until the server has it.
    @State private var order: [String]?

    var body: some View {
        let pending = conversation.pending
        PanelFrame(title: "Queued", height: 420) {
            List {
                Section {
                    ForEach(queue) { message in
                        QueuedMessageRow(message: message) { sheet = $0 }
                    }
                    .onMove(perform: move)
                } footer: {
                    // With a request in the box's place it shows there.
                    if let failure = pending.failure, pending.ask == nil {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
                .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .text(let message):
                    // It isn't sent in the meantime.
                    MessageEditSheet(
                        title: "Edit message", original: message.text ?? "",
                        canBeEmpty: message.attachments > 0
                    ) { text in
                        await conversation.edit(message, text)
                        return pending.failure
                    }
                    .task { await pending.hold(message) }
                case .time(let message): QueuedTimeSheet(message: message)
                }
            }
            .environment(conversation)
        }
        .onChange(of: queue.isEmpty) { _, isEmpty in
            if isEmpty, sheet == nil { dismiss() }
        }
        .onChange(of: sheet == nil) { _, isClosed in
            if isClosed, queue.isEmpty { dismiss() }
        }
    }

    private var queue: [QueuedMessage] {
        let queue = conversation.pending.queue ?? []
        guard let order else { return queue }
        return queue.sorted {
            (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max)
        }
    }

    private func move(_ rows: IndexSet, to place: Int) {
        guard let row = rows.first else { return }
        let message = queue[row]
        let steps = (place > row ? place - 1 : place) - row
        guard steps != 0 else { return }
        var ids = queue.map(\.id)
        ids.move(fromOffsets: rows, toOffset: place)
        order = ids
        Task {
            await conversation.pending.move(message, by: steps)
            order = nil
        }
    }
}

private enum QueueSheet: Identifiable {
    case text(QueuedMessage), time(QueuedMessage)

    var id: String {
        switch self {
        case .text(let message): "text " + message.id
        case .time(let message): "time " + message.id
        }
    }
}

private struct QueuedMessageRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    let message: QueuedMessage
    let present: (QueueSheet) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if let notice = message.notice {
                    LetterName(letter: notice)
                    if let words = Excerpt.lines(of: notice.text.source).nonEmpty {
                        Text(model.board.told(words)).font(.subheadline).lineLimit(3).learnsNames(in: words)
                    }
                } else {
                    Text(message.text ?? message.title).lineLimit(4)
                }
                HStack(spacing: 5) {
                    if let caption {
                        Image(systemName: message.reason.symbol).accessibilityHidden(true)
                        Text(caption)
                    }
                    if message.attachments > 0 {
                        Label("\(message.attachments)", systemImage: "paperclip")
                            .labelIconToTitleSpacing(2)
                            .accessibilityLabel("\(message.attachments) attachments")
                    }
                }
                .font(.footnote)
                .foregroundStyle(message.isBad ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: Reach.hand, height: Reach.hand)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .padding(.trailing, -12)
            .accessibilityLabel("Queued message")
            .accessibilityValue(caption ?? "")
        }
        .padding(.vertical, 4)
        .contextMenu { actions }
        .swipeActions(edge: .leading) {
            if message.canSend { sendNow.tint(Shade.suggestion) }
        }
        .swipeActions { delete }
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("queued-message")
    }

    private var caption: String? { message.cause ?? message.caption() }

    private var sendNow: some View {
        Button(
            conversation.pending.isRunning ? "Steer now" : "Send now",
            systemImage: conversation.pending.isRunning ? "arrow.turn.down.right" : "arrow.up"
        ) { Task { await conversation.pending.sendNow(message) } }
    }

    private var delete: some View {
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { await conversation.pending.remove(message) }
        }
    }

    @ViewBuilder
    private var actions: some View {
        let pending = conversation.pending
        if message.canSend { sendNow }
        if message.text != nil {
            Button("Edit…", systemImage: "pencil") { present(.text(message)) }
        }
        if message.canReschedule {
            Button(message.date == nil ? "Send later…" : "Change time…", systemImage: "clock") {
                present(.time(message))
            }
        }
        if let place = pending.queue?.firstIndex(where: { $0.id == message.id }), place > 0 {
            Section {
                Button("Send first", systemImage: "arrow.up.to.line") {
                    Task { await pending.move(message, by: -place) }
                }
                Toggle(
                    "Send together", systemImage: "square.stack.3d.up",
                    isOn: Binding(
                        get: { pending.isTogether(upTo: message) },
                        set: { isOn in Task { await pending.group(upTo: message, isOn) } }))
            }
        }
        delete
    }
}

/// Chooses when a queued message goes.
private struct QueuedTimeSheet: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    let message: QueuedMessage
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Send at", selection: $date, in: Date.now...)
                    .datePickerStyle(.graphical)
                if message.date != nil {
                    Button("As soon as possible", systemImage: "arrow.up") { schedule(nil) }
                }
            }
            .navigationTitle("Send later")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule", systemImage: "checkmark") { schedule(date) }
                        .disabled(date == message.date)
                }
            }
        }
        .onAppear { date = message.date ?? .now + 3600 }
        #if os(visionOS)
            .frame(width: 520, height: 620)
        #else
            .presentationDetents([.large])
        #endif
    }

    private func schedule(_ date: Date?) {
        Task { await conversation.pending.schedule(message, for: date) }
        dismiss()
    }
}
