import SwiftUI

/// A card's questions, next steps and loose ends, each a row of a list with what
/// the person can do about it.
struct DecisionCardItems: View {
    let board: ThreadBoard
    let card: DecisionInbox.Card
    /// Whether the steps and the ends have a heading each, on a list of their own.
    var hasHeadings = false
    /// Of a row.
    var width = 320.0
    /// To pass one of them on.
    var shell: WebShell?
    let present: (DecisionRequest) -> Void
    /// The answer that was tapped last, which waits in its place.
    @State private var chosen: (item: String, option: String)?

    var body: some View {
        Group {
            ForEach(card.items(.question)) { question($0).padding(.vertical, 4) }
            let steps = card.items(.next)
            if hasHeadings, !steps.isEmpty {
                heading(steps.count == 1 ? "Next step" : "Next steps")
            }
            ForEach(steps) { item in
                NextStep(item: item, isBusy: isBusy(item), passing: passing(item)) { act($0, item) }
            }
            let ends = card.items(.loose)
            if hasHeadings, !ends.isEmpty {
                let count = ends.count { $0.state == .open }
                heading(Word.forYou(count)).modifier(Rolls(value: count))
            }
            ForEach(ends) { item in
                LooseEnd(item: item, passing: passing(item)) { act($0, item) }
            }
            if board.cardFailure(of: card.subject.id) != nil {
                DecisionFailure(board: board, threadID: card.subject.id)
            }
        }
        // In a list a label otherwise puts its icon where the list has them.
        .labelStyle(.titleAndIcon)
        .sizesDecisions()
        .disabled(board.cardCalls.deciding(in: card.subject.id) != nil)
    }

    /// Without Reply: the message box is right beside the card.
    private func passing(_ item: DecisionInbox.Card.Item) -> PassingItems {
        PassingItems(parcel: Parcel(item, of: card, on: board), shell: shell, hasReply: false)
    }

    private func isBusy(_ item: DecisionInbox.Card.Item) -> Bool {
        board.cardCalls.deciding(in: card.subject.id) == item.id
    }

    private func act(_ action: DecisionCall.CardAction, _ item: DecisionInbox.Card.Item) {
        let threadID = card.subject.id
        // As in the Inbox, where the server has it there as well.
        if action == .done, let focus = shell?.inbox, let entry = board.desk.waiting(item.id, on: threadID) {
            focus.tick(entry, on: board)
        } else if action == .reopen, let focus = shell?.inbox, let entry = board.desk.ticked(item.id, on: threadID) {
            focus.untick(entry, on: board)
        } else if action == .done, board.desk.tickAgain(item.id, on: threadID) {
            return
        } else {
            Task { await board.decide(.act(action, on: item, of: threadID)) }
        }
    }

    private func answer(_ option: String, to item: DecisionInbox.Card.Item) {
        chosen = (item.id, option)
        act(.answer(option), item)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .padding(.top, 12)
            .listRowSeparator(.hidden, edges: .top)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Questions

    @ViewBuilder
    private func question(_ item: DecisionInbox.Card.Item) -> some View {
        if item.state == .open {
            let entry = card.entry(for: item)
            let hasGallery = item.options != nil && (entry.hasPictures || item.images != nil && !entry.hasRecordings)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    LinkedWords(item.text, item.links)
                        .font(.body.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opensLinks(in: card.subject.id, of: card.subject.projectID, shell: shell)
                    DeviceSigns(devices: item.devices ?? [])
                }
                if let question = card.questionPictures(of: item) {
                    QuestionGallery(board: board, question: question, width: width, most: 220)
                }
                if let question = card.questionRecordings(of: item) {
                    QuestionRecordings(board: board, question: question).environment(\.isInPanel, true)
                }
                if entry.hasRecordings {
                    RecordedAnswers(board: board, entry: entry, hasShortcut: false) { act(.answer($0.id), item) }
                        .environment(\.isInPanel, true)
                }
                if hasGallery, let options = item.options {
                    OptionGallery(
                        board: board, card: card, item: item, options: options,
                        shown: entry.pictured,
                        choose: { act(.answer($0), item) }, show: { present(.pictures($0, $1)) })
                    if !entry.hasRecordings { reply(to: item) }
                }
                if !hasGallery || entry.hasRecordings {
                    FlowLayout {
                        ForEach(entry.hasRecordings ? entry.plainChoices.map(\.id) : item.options ?? [], id: \.self) { option in
                            ChoiceButton(
                                title: option, isProminent: option == item.recommended,
                                isBusy: isBusy(item) && chosen?.item == item.id && chosen?.option == option
                            ) { answer(option, to: item) }
                            .accessibilityHint(option == item.recommended ? "Recommended" : "")
                        }
                        reply(to: item)
                    }
                }
            }
            .contentShape(.rect)
            .contextMenu { passing(item) }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                LinkedWords(item.text, item.links).font(.subheadline).foregroundStyle(Shade.softWords)
                    .opensLinks(in: card.subject.id, of: card.subject.projectID, shell: shell)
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
    /// Something longer to read from a thread, with a title.
    case text(String, MessageText, AppModel, Conversation)
    /// A plan to change, and what to do with the answer.
    case plan(Attention.Entry, InboxFocus, AppModel, (AttentionAnswer) -> Void)
    /// What an agent needs entered, and the thread that waits for it.
    case secrets(ThreadAsk.Secrets, Pending)
}

extension View {
    /// Shows what a card in this view asks for.
    func presentsDecisions(_ request: Binding<DecisionRequest?>) -> some View {
        modifier(DecisionPresenter(request: request))
    }
}

private struct DecisionPresenter: ViewModifier {
    @Binding var request: DecisionRequest?
    @State private var show = PictureShow()

    func body(content: Content) -> some View {
        content
            .presentsSheet(item: reply) { reply in
                ReplySheet(question: reply.id, send: reply.send)
            }
            .presentsSheet(item: reading) {
                ReadingSheet(title: $0.id, text: $0.text, model: $0.model, conversation: $0.conversation)
            }
            .presentsSheet(item: plan) { plan in
                PlanSheet(focus: plan.focus, entry: plan.entry, answer: plan.answer).environment(plan.model)
            }
            .presentsSheet(item: entry) { SecretSheet(ask: $0.ask, pending: $0.pending) }
            .opensPictures(in: show)
            .onChange(of: isShowing) { if isShowing { look() } }
            .onChange(of: show.isOpen) { if !show.isOpen, isShowing { request = nil } }
    }

    private var isShowing: Bool { if case .pictures = request { true } else { false } }

    private func look() {
        if case .pictures(let files, let file) = request { show.open(file, among: files) }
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
        let model: AppModel
        let conversation: Conversation
    }

    private var reading: Binding<Reading?> {
        Binding {
            if case .text(let title, let text, let model, let conversation) = request {
                Reading(id: title, text: text, model: model, conversation: conversation)
            } else {
                nil
            }
        } set: { if $0 == nil { request = nil } }
    }

    private struct Plan: Identifiable {
        let entry: Attention.Entry
        let focus: InboxFocus
        let model: AppModel
        let answer: (AttentionAnswer) -> Void
        var id: String { entry.id }
    }

    private var plan: Binding<Plan?> {
        Binding {
            if case .plan(let entry, let focus, let model, let answer) = request {
                Plan(entry: entry, focus: focus, model: model, answer: answer)
            } else {
                nil
            }
        } set: { if $0 == nil { request = nil } }
    }

    private struct Entry: Identifiable {
        let ask: ThreadAsk.Secrets
        let pending: Pending
        var id: String { ask.id }
    }

    private var entry: Binding<Entry?> {
        Binding {
            if case .secrets(let ask, let pending) = request {
                Entry(ask: ask, pending: pending)
            } else {
                nil
            }
        } set: { if $0 == nil { request = nil } }
    }
}

/// The options of a question about looks: a picture to see up close, and the
/// button that picks it below.
private struct OptionGallery: View {
    let board: ThreadBoard
    let card: DecisionInbox.Card
    let item: DecisionInbox.Card.Item
    let options: [String]
    /// The places of those that aren't recordings.
    let shown: [Int]
    let choose: (String) -> Void
    let show: ([URL], URL) -> Void
    /// How each looks in small.
    @State private var stills: [Int: Still] = [:]
    @State private var hasLooked = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12, alignment: .top)], spacing: 14) {
            ForEach(shown, id: \.self) { index in
                VStack(spacing: 8) {
                    Button {
                        Task { await open(index) }
                    } label: {
                        PictureTile(
                            file: stills[index]?.file, isMissing: hasLooked && stills[index] == nil,
                            showing: showing(index), still: stills[index],
                            model: board.model(ThreadBoard.item(index, of: item, on: card), stills[index]))
                    }
                    .buttonStyle(.plain)
                    .disabled(stills[index] == nil)
                    .accessibilityLabel("View \(showing(index).spoken(options[index], seconds: stills[index]?.seconds))")
                    ChoiceButton(
                        title: options[index], isProminent: options[index] == item.recommended
                    ) { choose(options[index]) }
                }
            }
        }
        .task(id: item) {
            for index in shown {
                if let one = ThreadBoard.item(index, of: item, on: card) { stills[index] = await board.still(of: one) }
            }
            hasLooked = true
        }
    }

    private func showing(_ index: Int) -> Showing {
        ThreadBoard.item(index, of: item, on: card)?.showing ?? .picture
    }

    /// With the pictures beside it. A film or a model only comes once it's asked for.
    private func open(_ index: Int) async {
        guard let file = await board.file(of: ThreadBoard.item(index, of: item, on: card)) else { return }
        var files = stills.filter { showing($0.key) == .picture }.compactMapValues(\.file)
        files[index] = file
        show(files.sorted { $0.key < $1.key }.map(\.value), file)
    }
}

private struct PictureTile: View {
    let file: URL?
    let isMissing: Bool
    let showing: Showing
    let still: Still?
    let model: (() async -> URL?)?
    @State private var picture: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .lightbox(picture, model: model)
                        .boxCorners(10)
                        .overlay { ShowingSign(showing: showing, seconds: still?.seconds, hasStill: true).inFront() }
                } else if showing != .picture, let still, still.file == nil {
                    ShowingSign(showing: showing, seconds: still.seconds, hasStill: false)
                } else if isMissing {
                    Text("Picture unavailable").font(.caption).foregroundStyle(Shade.softWords)
                } else {
                    PatientProgress()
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

/// Something the agent will start on once it's told to, or not at all. Both are in
/// a menu, so that it doesn't start by a tap in passing.
private struct NextStep: View {
    let item: DecisionInbox.Card.Item
    let isBusy: Bool
    let passing: PassingItems
    let act: (DecisionCall.CardAction) -> Void

    var body: some View {
        ItemRow(item: item) {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                ItemText(item: item, passing: passing)
                switch item.state {
                case .open:
                    if isBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Menu("Actions", systemImage: "ellipsis") { actions }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.circle)
                    }
                case .handedBack: SettledLabel("Dismissed").fixedSize()
                default: SettledLabel("Sent").fixedSize()
                }
            }
        }
        .contentShape(.rect)
        .swipeActions(edge: .trailing) { if item.state == .open { dismissal } }
        .contextMenu {
            if item.state == .open {
                actions
                passing
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Run", systemImage: "play.fill") { act(.run) }
        dismissal
    }

    private var dismissal: some View {
        Button("Dismiss", systemImage: "xmark") { act(.notNow) }
    }
}

/// Something only the person can do, to tick off as in Reminders, or to give
/// back to the agent with a swipe.
private struct LooseEnd: View {
    let item: DecisionInbox.Card.Item
    let passing: PassingItems
    let act: (DecisionCall.CardAction) -> Void

    var body: some View {
        ItemRow(item: item) {
            Checkbox(item: item, action: toggle)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                ItemText(item: item, passing: passing)
                if item.state == .handedBack {
                    Text("Handed back").font(.footnote).foregroundStyle(Shade.softWords)
                }
            }
        }
        .contentShape(.rect)
        .swipeActions(edge: .trailing) { if item.state == .open { handBack.tint(.orange) } }
        .contextMenu {
            if item.state != .handedBack {
                Button(
                    item.state == .done ? "Mark as not done" : "Mark as done",
                    systemImage: item.state == .done ? "circle" : "checkmark.circle", action: toggle)
            }
            if item.state == .open {
                handBack
                passing
            }
        }
    }

    private var handBack: some View {
        Button("Hand back", systemImage: "arrow.uturn.backward") { act(.handBack) }
    }

    private func toggle() { act(item.state == .done ? .reopen : .done) }
}

/// A mark, and what it is about, lined up with those above and below.
private struct ItemRow<Mark: View, Content: View>: View {
    let item: DecisionInbox.Card.Item
    @ViewBuilder let mark: Mark
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            mark.frame(width: 24)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 2)
        .sensoryFeedback(.success, trigger: item.state) { $0 == .open && $1 != .open }
    }
}

private struct ItemText: View {
    let item: DecisionInbox.Card.Item
    let passing: PassingItems

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            LinkedWords(item.text, item.links)
                .foregroundStyle(item.state == .open ? Shade.words : .softWords)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opensLinks(in: passing.parcel.threadID, of: passing.parcel.projectID, shell: passing.shell)
            DeviceSigns(devices: item.devices ?? [])
        }
    }
}

private struct Checkbox: View {
    let item: DecisionInbox.Card.Item
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .font(.title2)
                .foregroundStyle(item.state == .done ? AnyShapeStyle(Shade.link) : AnyShapeStyle(.secondary))
                .padding(10)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-10)
        .disabled(item.state == .handedBack)
        .accessibilityLabel("Done: \(item.text)")
        .accessibilityAddTraits(item.state == .done ? [.isToggle, .isSelected] : .isToggle)
    }

    private var symbol: String {
        switch item.state {
        case .done: "checkmark.circle.fill"
        case .handedBack: "arrow.uturn.backward.circle.fill"
        default: "circle"
        }
    }
}

/// Takes the whole card away.
struct ClearCardButton: View {
    let board: ThreadBoard
    let card: DecisionInbox.Card
    @State private var isAsking = false

    var body: some View {
        Button("Clear card", systemImage: "trash") {
            if card.isOpen { isAsking = true } else { clear() }
        }
        .disabled(board.cardCalls.deciding(in: card.subject.id) != nil)
        .alert("Clear this card?", isPresented: $isAsking) {
            Button("Clear", role: .destructive, action: clear)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Open items go unanswered.")
        }
    }

    private func clear() { Task { await board.decide(.clearCard(of: card.subject.id)) } }
}
