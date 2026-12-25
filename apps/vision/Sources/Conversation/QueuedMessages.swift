import SwiftUI

/// What is still to be sent, after all that was.
struct QueuedMessages: View {
    @Environment(Conversation.self) private var conversation
    @State private var showsAll = false
    @State private var sheet: QueueSheet?

    private static let few = 3

    var body: some View {
        let pending = conversation.pending
        if let queue = pending.queue, !queue.isEmpty {
            let shown = showsAll ? queue : Array(queue.prefix(Self.few))
            VStack(alignment: .trailing, spacing: 12) {
                ForEach(shown) { message in
                    QueuedMessageRow(message: message) { sheet = $0 }
                }
                if queue.count > Self.few {
                    Button(showsAll ? "Show less" : "\(queue.count - Self.few) more waiting") {
                        conversation.willUnfold()
                        showsAll.toggle()
                    }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .frame(minHeight: 28)
                }
                // With a request in the box's place it shows there.
                if let failure = pending.failure, pending.ask == nil {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 20)
            .sheet(item: $sheet) { sheet in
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

    private static let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                if !message.isOwn, message.senderThreadId != nil {
                    Image(systemName: "envelope").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(message.text ?? message.title).lineLimit(6)
                if message.attachments > 0 {
                    Label("\(message.attachments)", systemImage: "paperclip")
                        .labelIconToTitleSpacing(2)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(message.attachments) attachments")
                }
            }
            .foregroundStyle(message.isOwn ? .primary : .secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .overlay {
                Self.shape.strokeBorder(
                    message.isBad ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary),
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(.contextMenuPreview, Self.shape)
            .contextMenu { actions }
            Menu {
                actions
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: message.reason.symbol)
                    Text(caption).multilineTextAlignment(.trailing)
                    Image(systemName: "ellipsis.circle").imageScale(.medium)
                }
                .font(.subheadline)
                .foregroundStyle(message.isBad ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .frame(minHeight: 32)
                .contentShape(.rect.inset(by: -6))
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel("Queued message")
            .accessibilityValue(caption)
        }
        .padding(.leading, 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("queued-message")
    }

    private var caption: String {
        let sender = message.senderThreadId.map { model.board.thread($0)?.title ?? "another thread" }
        return [sender.map { "From \($0)" }, message.caption()]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var actions: some View {
        let pending = conversation.pending
        if message.canSend {
            Button(
                pending.isRunning ? "Steer now" : "Send now",
                systemImage: pending.isRunning ? "arrow.turn.down.right" : "arrow.up"
            ) { Task { await pending.sendNow(message) } }
        }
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
                    "Send together with those above", systemImage: "square.stack.3d.up",
                    isOn: Binding(
                        get: { pending.isTogether(upTo: message) },
                        set: { isOn in Task { await pending.group(upTo: message, isOn) } }))
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { await pending.remove(message) }
        }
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
                    Button("Send as soon as possible", systemImage: "arrow.up") { schedule(nil) }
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
