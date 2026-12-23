import QuickLook
import SwiftUI

/// A card's questions, next steps and loose ends, each with what the person
/// can do about it.
struct DecisionCardItems: View {
    let board: ThreadBoard
    let card: DecisionInbox.Card
    let present: (DecisionRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(card.items(.question)) { question($0) }
            group("Next step", card.items(.next)) { item in
                ItemRow(item: item) {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                } action: {
                    if item.state == .open {
                        SmallButton("Run", "play.fill", isBusy: isBusy(item)) { act(.run, item) }
                    } else {
                        SettledLabel("Sent")
                    }
                }
            }
            group("Loose end", card.items(.loose)) { item in
                ItemRow(item: item) {
                    Checkbox(item: item, isBusy: isBusy(item)) {
                        act(item.state == .done ? .reopen : .done, item)
                    }
                } action: {
                    switch item.state {
                    case .open:
                        SmallButton("Hand back", "arrow.uturn.backward") { act(.handBack, item) }
                    case .handedBack:
                        SettledLabel("Handed back")
                    default:
                        EmptyView()
                    }
                }
            }
            DecisionFailure(board: board, threadID: card.subject.id)
            Button("Clear card", systemImage: "xmark", role: .destructive) {
                Task { await board.decide(.clearCard(of: card.subject.id)) }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .tint(.red)
        }
        // In a list a label otherwise puts its icon where the list has them.
        .labelStyle(.titleAndIcon)
        .disabled(board.deciding[card.subject.id] != nil)
        .sensoryFeedback(.success, trigger: settledCount) { $1 > $0 }
    }

    private var settledCount: Int { card.items.count { $0.state != .open } }

    private func isBusy(_ item: DecisionInbox.Card.Item) -> Bool {
        board.deciding[card.subject.id] == item.id
    }

    private func act(_ action: DecisionCall.CardAction, _ item: DecisionInbox.Card.Item) {
        Task { await board.decide(.act(action, on: item, of: card.subject.id)) }
    }

    @ViewBuilder
    private func group(
        _ title: LocalizedStringKey, _ items: [DecisionInbox.Card.Item],
        @ViewBuilder row: @escaping (DecisionInbox.Card.Item) -> some View
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.footnote).foregroundStyle(.secondary)
                ForEach(items) { row($0) }
            }
        }
    }

    // MARK: - Questions

    @ViewBuilder
    private func question(_ item: DecisionInbox.Card.Item) -> some View {
        if item.state == .open {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.text)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if item.images != nil, let options = item.options {
                    OptionGallery(
                        board: board, card: card, item: item, options: options,
                        choose: { act(.answer($0), item) }, show: { present(.pictures($0, $1)) })
                    reply(to: item)
                } else {
                    FlowLayout {
                        ForEach(item.options ?? [], id: \.self) { option in
                            ChoiceButton(
                                title: option, isProminent: option == item.recommended
                            ) { act(.answer(option), item) }
                            .accessibilityHint(option == item.recommended ? "Recommended" : "")
                        }
                        reply(to: item)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text).font(.subheadline).foregroundStyle(.secondary)
                if let answer = item.answer { SettledLabel(answer) }
            }
        }
    }

    private func reply(to item: DecisionInbox.Card.Item) -> some View {
        Button("Reply…") {
            present(.reply(item.text) { act(.answer($0), item) })
        }
        .font(.subheadline)
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .frame(minHeight: 36)
    }
}

/// What a card asks the view around it to show, having no room itself.
enum DecisionRequest {
    /// A question, and what to do with the answer the person writes.
    case reply(String, (String) -> Void)
    /// Pictures to look at, and the one to begin with.
    case pictures([URL], URL)
    /// Something longer to read, with a title.
    case text(String, MessageText)
}

extension View {
    /// Shows what a card in this view asks for.
    func presentsDecisions(_ request: Binding<DecisionRequest?>) -> some View {
        modifier(DecisionPresenter(request: request))
    }
}

private struct DecisionPresenter: ViewModifier {
    @Binding var request: DecisionRequest?

    func body(content: Content) -> some View {
        content
            .sheet(item: reply) { reply in
                ReplySheet(question: reply.id, send: reply.send)
            }
            .sheet(item: reading) { ReadingSheet(title: $0.id, text: $0.text) }
            .quickLookPreview(shown, in: pictures)
    }

    private struct Reply: Identifiable {
        let id: String
        let send: (String) -> Void
    }

    private var reply: Binding<Reply?> {
        Binding {
            if case .reply(let question, let send) = request { Reply(id: question, send: send) } else { nil }
        } set: { if $0 == nil { request = nil } }
    }

    private struct Reading: Identifiable {
        let id: String
        let text: MessageText
    }

    private var reading: Binding<Reading?> {
        Binding {
            if case .text(let title, let text) = request { Reading(id: title, text: text) } else { nil }
        } set: { if $0 == nil { request = nil } }
    }

    private var pictures: [URL] {
        if case .pictures(let files, _) = request { files } else { [] }
    }

    private var shown: Binding<URL?> {
        Binding {
            if case .pictures(_, let shown) = request { shown } else { nil }
        } set: { file in request = file.map { .pictures(pictures, $0) } }
    }
}

/// The options of a question about looks: a picture to see up close, and the
/// button that picks it below.
private struct OptionGallery: View {
    let board: ThreadBoard
    let card: DecisionInbox.Card
    let item: DecisionInbox.Card.Item
    let options: [String]
    let choose: (String) -> Void
    let show: ([URL], URL) -> Void
    @State private var files: [Int: URL] = [:]
    @State private var hasLooked = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12, alignment: .top)], spacing: 14) {
            ForEach(options.indices, id: \.self) { index in
                VStack(spacing: 8) {
                    Button {
                        if let file = files[index] { show(files.sorted { $0.key < $1.key }.map(\.value), file) }
                    } label: {
                        PictureTile(file: files[index], isMissing: hasLooked && files[index] == nil)
                    }
                    .buttonStyle(.plain)
                    .disabled(files[index] == nil)
                    .accessibilityLabel("View \(options[index])")
                    ChoiceButton(
                        title: options[index], isProminent: options[index] == item.recommended
                    ) { choose(options[index]) }
                }
            }
        }
        .task(id: item) {
            for index in options.indices {
                files[index] = await board.picture(index, of: item, on: card)
            }
            hasLooked = true
        }
    }
}

private struct PictureTile: View {
    let file: URL?
    let isMissing: Bool
    @State private var picture: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                } else if isMissing {
                    Text("Picture unavailable").font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
            .task(id: file) {
                guard let file else { return }
                picture = await UIImage(contentsOfFile: file.path)?
                    .byPreparingThumbnail(ofSize: CGSize(width: 800, height: 600))
            }
    }
}

// MARK: - Rows

/// A step or an end: what it is, and its button beside it, or below where the
/// text is large.
private struct ItemRow<Mark: View, Action: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    let item: DecisionInbox.Card.Item
    @ViewBuilder let mark: Mark
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            mark.font(.subheadline).frame(width: 22)
            let layout =
                size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
            layout {
                Text(item.text)
                    .font(.subheadline)
                    .strikethrough(item.state == .done)
                    .foregroundStyle(item.state == .open ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                action.fixedSize()
            }
        }
    }
}

private struct SmallButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let isBusy: Bool
    let action: () -> Void

    init(
        _ title: LocalizedStringKey, _ symbol: String, isBusy: Bool = false,
        action: @escaping () -> Void
    ) {
        (self.title, self.symbol, self.isBusy, self.action) = (title, symbol, isBusy, action)
    }

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                if isBusy { ProgressView().controlSize(.mini) } else { Image(systemName: symbol) }
            }
            .font(.footnote.weight(.medium))
            .labelIconToTitleSpacing(5)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }
}

private struct Checkbox: View {
    let item: DecisionInbox.Card.Item
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isBusy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: item.state == .done ? "checkmark.circle.fill" : "circle")
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .font(.title3)
            .foregroundStyle(item.state == .done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
            .padding(11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-11)
        .disabled(item.state == .handedBack)
        .accessibilityLabel("Done: \(item.text)")
        .accessibilityAddTraits(item.state == .done ? [.isToggle, .isSelected] : .isToggle)
    }
}
