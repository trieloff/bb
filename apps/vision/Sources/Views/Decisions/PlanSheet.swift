import SwiftUI

/// A plan taken apart, so that the person can say something about one step.
struct PlanText {
    enum Part: Identifiable {
        case text(Int, MessageText)
        /// `number` is nil for a step without one.
        case step(Int, MessageText.Item)

        var id: Int {
            switch self {
            case .text(let id, _), .step(let id, _): id
            }
        }
    }

    let parts: [Part]

    init(_ source: String) {
        var parts: [Part] = []
        for block in MessageText(source).blocks {
            // A list with numbers is what's to be done, one after the other.
            if case .list(let items) = block, case .number = items.first?.marker {
                for item in items { parts.append(.step(parts.count, item)) }
            } else {
                parts.append(.text(parts.count, MessageText(blocks: [block], id: parts.count)))
            }
        }
        self.parts = parts
    }

    /// What goes back to the agent: each wish below the step it's about.
    func words(wishes: [Int: String], more: String?) -> String? {
        let notes = parts.compactMap { part -> String? in
            guard case .step(let id, let item) = part, let wish = wishes[id]?.trimmed else {
                return nil
            }
            return "> \(item.words.shortened(to: 160))\n\(wish)"
        }
        let all = notes + [more?.trimmed].compactMap(\.self)
        return all.isEmpty ? nil : all.joined(separator: "\n\n")
    }
}

extension MessageText {
    /// Some blocks of a longer text.
    init(blocks: [Block], id: Int) {
        source = "\(id)/\(blocks.count)"
        self.blocks = blocks
    }
}

extension MessageText.Item {
    /// Its first line, as plain text with its number.
    var words: String {
        let line = blocks.lazy.compactMap { block -> String? in
            if case .paragraph(let text) = block { String(text.characters) } else { nil }
        }.first ?? ""
        if case .number(let number) = marker { return "\(number). \(line)" }
        return line
    }
}

extension String {
    fileprivate func shortened(to length: Int) -> String {
        let line = replacing("\n", with: " ")
        return line.count > length ? line.prefix(length) + "…" : line
    }
}

/// A plan to read, to start, or to send back with wishes.
struct PlanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    /// Where the answer goes; nil for the Inbox's way.
    let answer: ((AttentionAnswer) -> Void)?
    @State private var plan: PlanText
    @State private var conversation: Conversation?
    /// The step the person writes about.
    @State private var step: Int?
    @FocusState private var isWriting: Bool
    @FocusState private var isWishing: Bool

    init(focus: InboxFocus, entry: Attention.Entry, answer: ((AttentionAnswer) -> Void)? = nil) {
        self.focus = focus
        self.answer = answer
        self.entry = entry
        _plan = State(initialValue: PlanText(entry.detail ?? entry.text))
    }

    private var accepts: Set<String> { Set(entry.options.map(\.value)) }
    private var words: String? {
        let draft = focus.draft(of: entry)
        return plan.words(wishes: draft.wishes, more: draft.text)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let conversation {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(plan.parts) { part in
                            switch part {
                            case .text(_, let text): MessageTextView(text: text)
                            case .step(let id, let item): row(id, item)
                            }
                        }
                    }
                    .environment(conversation)
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
            }
            .keepsFieldInView()
            .scrollPutsKeyboardAway()
            .safeAreaInset(edge: .bottom, spacing: 0) { if step == nil { ways } }
            .navigationTitle("\(entry.name)’s plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationSizing(.page)
        .task {
            conversation = model.board.session.map {
                Conversation(threadID: entry.threadID, projectID: entry.projectID, session: $0)
            }
        }
    }

    private func row(_ id: Int, _ item: MessageText.Item) -> some View {
        let wish = focus.draft(of: entry).wishes[id]
        let number = if case .number(let number) = item.marker { "\(number)" } else { "•" }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(number)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Shade.link)
                    .frame(minWidth: 22, alignment: .leading)
                MessageTextView(text: MessageText(blocks: item.blocks, id: id))
                if accepts.contains("deny") {
                    Button("Comment on step \(number)", systemImage: "text.bubble") {
                        step = id
                        isWishing = true
                    }
                    .buttonStyle(RoundButtonStyle(ground: .clear))
                    .symbolVariant(wish?.trimmed == nil ? .none : .fill)
                }
            }
            if step == id {
                HStack(alignment: .bottom, spacing: 8) {
                    WordsField(
                        prompt: "What should change here?", text: wishes(id),
                        isWriting: $isWishing)
                    Button("Done", systemImage: "checkmark") {
                        isWishing = false
                        step = nil
                    }
                    .buttonStyle(RoundButtonStyle())
                }
            } else if let wish = wish?.trimmed {
                Button { step = id } label: {
                    Label(wish, systemImage: "text.bubble.fill")
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(Shade.words)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Shade.linkGround, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes your comment")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .background(Shade.hollow, in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func wishes(_ id: Int) -> Binding<String> {
        Binding {
            focus.draft(of: entry).wishes[id] ?? ""
        } set: { text in
            focus.change(entry) { $0.wishes[id] = text }
        }
    }

    private var ways: some View {
        VStack(spacing: 10) {
            if accepts.contains("deny") {
                WordsField(
                    prompt: "What should change?", text: focus.words(for: entry),
                    isWriting: $isWriting)
            }
            let words = words
            HStack(spacing: 10) {
                if accepts.contains("deny") {
                    // Once something's written, that's what it's for.
                    let change = AnswerWords.changePlan
                    WideButton(title: change.short ?? change.title, isMain: words != nil) {
                        give(entry.act(.deny, text: words), change.receipt)
                    }
                    .accessibilityIdentifier("change-plan")
                }
                if accepts.contains("allow") {
                    let start = AnswerWords.startPlan
                    WideButton(title: start.title, isMain: words == nil) {
                        give(entry.act(.allow), start.receipt)
                    }
                    .accessibilityIdentifier("start-plan")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 800)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func give(_ answer: AttentionAnswer, _ receipt: String) {
        if let send = self.answer { send(answer) } else {
            focus.give(answer, to: entry, saying: receipt, on: model.board)
        }
        dismiss()
    }
}
