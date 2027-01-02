import SwiftUI

/// Places views in lines, like words. One too wide for a line gets all of it
/// and wraps within.
struct FlowLayout: Layout {
    #if os(visionOS)
        /// Eyes need more than fingers do between two things.
        var spacing = 14.0
    #else
        var spacing = 8.0
    #endif
    /// Between two lines; nil for as much as between two things.
    var lineSpacing: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: proposal.width ?? frames.map(\.maxX).max() ?? 0,
            height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width)) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ subviews: Subviews, width: Double) -> [CGRect] {
        var frames: [CGRect] = []
        var line = CGRect.zero
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width {
                size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if line.maxX > 0, line.maxX + size.width > width {
                line = CGRect(x: 0, y: line.maxY + (lineSpacing ?? spacing), width: 0, height: 0)
            }
            frames.append(CGRect(origin: CGPoint(x: line.maxX, y: line.minY), size: size))
            line.size = CGSize(
                width: line.width + size.width + spacing, height: max(line.height, size.height))
        }
        // In the middle of their line.
        let heights = Dictionary(frames.map { ($0.minY, $0.height) }, uniquingKeysWith: max)
        return frames.map { $0.offsetBy(dx: 0, dy: ((heights[$0.minY] ?? $0.height) - $0.height) / 2) }
    }
}

/// One of several answers. The one the agent recommends stands out.
struct ChoiceButton: View {
    let title: String
    var symbol: String?
    var isProminent = false
    var isChosen = false
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button { if !isBusy { action() } } label: {
            HStack(spacing: 6) {
                if isChosen {
                    Image(systemName: "checkmark").imageScale(.small)
                } else if let symbol {
                    Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
                }
                Text(title).multilineTextAlignment(.leading)
            }
            .font(.subheadline)
            .modifier(Waits(isBusy: isBusy, tint: isProminent ? .white : nil))
        }
        .accessibilityLabel(title)
        .modifier(Style(isProminent: isProminent))
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .waits(isBusy)
    }

    private struct Style: ViewModifier {
        let isProminent: Bool

        func body(content: Content) -> some View {
            if isProminent {
                content.buttonStyle(.borderedProminent)
                    #if os(visionOS)
                        // The glass of the others is as light as the accent.
                        .tint(Shade.suggestion.glass)
                    #endif
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

extension ChoiceButton {
    init(_ words: AnswerWords, isBusy: Bool = false, action: @escaping () -> Void) {
        self.init(
            title: words.title, symbol: words.symbol, isProminent: words.isMain, isBusy: isBusy,
            action: action)
    }
}

/// What took the place of buttons that did their work.
struct SettledLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: "checkmark").foregroundStyle(.green)
        }
        .font(.subheadline)
        .foregroundStyle(Shade.softWords)
        .labelIconToTitleSpacing(5)
    }
}

/// Asks for an answer in the person's own words.
struct ReplySheet: View {
    @Environment(\.dismiss) private var dismiss
    let question: String
    let send: (String) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your answer", text: $text, axis: .vertical)
                        .lineLimit(3...12)
                        .focused($isFocused)
                        .accessibilityIdentifier("decision-reply")
                } header: {
                    Text(question)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                        .textCase(nil)
                        .padding(.bottom, 4)
                }
            }
            .navigationTitle("Reply")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", systemImage: "arrow.up") {
                        send(answer)
                        dismiss()
                    }
                    .disabled(answer.isEmpty)
                }
            }
        }
        .onAppear { isFocused = true }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    private var answer: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Something with more to it than its place has room for. It's handed what its parts read,
/// such as pictures and pages: a Mac's sheet gets nothing of what's around the thread.
struct ReadingSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let text: MessageText
    let model: AppModel
    let conversation: Conversation

    var body: some View {
        NavigationStack {
            ScrollView {
                MessageTextView(text: text)
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity)
            }
            .environment(model)
            .environment(conversation)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .close) { dismiss() }
                }
            }
        }
    }
}

/// Why the server didn't do the last thing asked of it here.
struct DecisionFailure: View {
    let board: ThreadBoard
    let threadID: String

    var body: some View {
        if let failure = board.cardFailure(of: threadID) {
            Label(failure, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }
}

extension View {
    /// Buttons of a size for what the person points with: eyes, or a finger.
    func sizesDecisions() -> some View {
        #if os(visionOS)
            controlSize(.large)
        #else
            self
        #endif
    }
}
