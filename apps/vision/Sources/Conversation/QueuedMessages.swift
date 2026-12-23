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
                    Button(showsAll ? "Show less" : "\(queue.count - Self.few) more queued") {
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
                case .text(let message): QueuedTextSheet(message: message)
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
                if !message.isOwn {
                    Image(systemName: message.senderThreadId == nil ? "clock" : "envelope")
                        .foregroundStyle(.secondary)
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
                HStack(spacing: 4) {
                    Text(caption).multilineTextAlignment(.trailing)
                    Image(systemName: "ellipsis.circle").imageScale(.medium)
                }
                .font(.caption)
                .foregroundStyle(message.isBad ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .frame(minHeight: 32)
                .contentShape(.rect)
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
        return [sender.map { "From \($0)" }, message.caption() ?? "Queued"]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var actions: some View {
        let pending = conversation.pending
        if message.canSend {
            Button("Send now", systemImage: "arrow.up") { Task { await pending.sendNow(message) } }
        }
        if message.text != nil {
            Button("Edit…", systemImage: "pencil") { present(.text(message)) }
        }
        if message.canReschedule {
            Button(message.date == nil ? "Send later…" : "Change time…", systemImage: "clock") {
                present(.time(message))
            }
        }
        if pending.canMove(message, by: -1) || pending.canMove(message, by: 1) {
            Section {
                Button("Move up", systemImage: "arrow.up.to.line") {
                    Task { await pending.move(message, by: -1) }
                }
                .disabled(!pending.canMove(message, by: -1))
                Button("Move down", systemImage: "arrow.down.to.line") {
                    Task { await pending.move(message, by: 1) }
                }
                .disabled(!pending.canMove(message, by: 1))
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { await pending.remove(message) }
        }
    }
}

/// Changes what a queued message says. It isn't sent in the meantime.
private struct QueuedTextSheet: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    let message: QueuedMessage
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("queued-text")
                .navigationTitle("Edit message")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", systemImage: "checkmark") {
                            Task { await conversation.edit(message, text) }
                            dismiss()
                        }
                        .disabled(isUnfinished)
                    }
                }
        }
        .onAppear {
            text = message.text ?? ""
            isFocused = true
        }
        .task { await conversation.pending.hold(message) }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    private var isUnfinished: Bool {
        text == message.text
            || (message.attachments == 0
                && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
