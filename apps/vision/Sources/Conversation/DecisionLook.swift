import SwiftUI

/// What an agent put before the person, in small, and what became of it.
struct DecisionLook: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.messageActions) private var actions
    let call: AgentCall
    let look: CallLook.Decision
    let scale: Double
    let open: () -> Void

    private typealias Item = CallLook.Decision.Item

    var body: some View {
        let card = model.board.card(of: conversation.threadID)
        let isCurrent = look.isCurrent(card, postedAt: call.endedAt ?? call.startedAt)
        let decision = isCurrent ? card.map(look.joined) ?? look : look
        let standing = decision.standing(isCurrent: isCurrent)
        LookFrame(
            call: call, symbol: "tray.full", title: standing == .nothing ? Word.nothing : title(decision),
            note: note(standing), spoken: spoken(decision),
            lead: standing == .open ? actions.card : nil, open: open
        ) {
            VStack(alignment: .leading, spacing: 7) {
                if let question = decision.question {
                    let shown = isCurrent ? card : nil
                    QuestionInSmall(item: question) {
                        await picture($0, of: question, on: shown)
                    } context: {
                        await context(of: question, on: shown)
                    }
                } else if decision.items.isEmpty {
                    Text(decision.summary).font(.subheadline).foregroundStyle(Shade.softWords)
                } else {
                    ForEach(decision.items.prefix(4).indices, id: \.self) { StepInSmall(item: decision.items[$0]) }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, GalleryCard.margin)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The board has those of the card that's up; of one before it, only the file is left.
    private func picture(_ index: Int, of question: Item, on card: DecisionInbox.Card?) async -> URL? {
        if let card, let item = card.items.first(where: { $0.kind == .question && $0.text == question.text }),
            let file = await model.board.picture(index, of: item, on: card)
        {
            return file
        }
        guard Showing(onCard: question.images[index]) == .picture else { return nil }
        return try? await conversation.fetchFile(question.images[index])
    }

    /// The first of what the question is about.
    private func context(of question: Item, on card: DecisionInbox.Card?) async -> URL? {
        if let card, let item = card.items.first(where: { $0.kind == .question && $0.text == question.text }),
            let pictures = card.questionPictures(of: item), let place = pictures.pictured.first,
            let first = ThreadBoard.item(place, of: pictures),
            let file = await model.board.still(of: first)?.file
        {
            return file
        }
        guard let first = question.pictures.first, Showing(first) == .picture else { return nil }
        return try? await conversation.fetchFile(first)
    }

    /// "2 questions, For you 1"
    private func title(_ decision: CallLook.Decision) -> String {
        func count(_ kind: DecisionInbox.Card.Item.Kind) -> Int { decision.items.count { $0.kind == kind } }
        return Word.parts(questions: count(.question), steps: count(.next), loose: count(.loose))
            .joined(separator: ", ")
    }

    private func note(_ standing: CallLook.Decision.Standing) -> LookNote? {
        switch standing {
        case .nothing: nil
        case .open: .init(text: "Open", shade: .asking)
        case .answered: .init(text: "Answered", shade: .going)
        case .done: .init(text: "Done", shade: .going)
        case .replaced: .init(text: "Replaced")
        case .closed: model.board.inbox == nil ? nil : .init(text: "Closed")
        }
    }

    private func spoken(_ decision: CallLook.Decision) -> String {
        guard let question = decision.question else {
            return decision.items.isEmpty ? decision.summary : decision.items.map(\.text).joined(separator: "; ")
        }
        return question.answer.map { "\(question.text) \($0)" } ?? question.text
    }
}

/// A question with its options or their pictures, and which it was.
private struct QuestionInSmall: View {
    let item: CallLook.Decision.Item
    let picture: (Int) async -> URL?
    let context: () async -> URL?

    /// As many as there's room for.
    private static let most = 3

    private var hasOwnAnswer: Bool { item.answer.map { !item.options.contains($0) } ?? false }

    var body: some View {
        Text(item.text)
            .font(.subheadline.bold())
            .lineLimit(item.options.isEmpty ? 4 : 2)
        if !item.recordings.isEmpty {
            Label(item.recordings.joined(separator: ", "), systemImage: Showing.recording.symbol)
                .font(.footnote)
                .foregroundStyle(Shade.softWords)
                .lineLimit(1)
        }
        if !item.hasPictures, !item.pictures.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) { choice }.frame(maxWidth: .infinity, alignment: .leading)
                OptionPicture(option: "", isRecording: false, isChosen: false, file: context)
                    .frame(maxWidth: 110)
                    .overlay(alignment: .bottomTrailing) {
                        if item.pictures.count > 1 {
                            Text(verbatim: "+\(item.pictures.count - 1)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 5)
                                .background(.regularMaterial, in: .capsule)
                                .padding(4)
                        }
                    }
            }
        } else {
            choice
        }
    }

    @ViewBuilder private var choice: some View {
        if let answer = item.answer, hasOwnAnswer {
            Label(answer, systemImage: "arrow.turn.down.right")
                .font(.footnote)
                .foregroundStyle(Shade.going)
                .lineLimit(item.options.isEmpty ? 3 : 2)
        }
        if item.hasPictures {
            HStack(spacing: 6) {
                ForEach(item.images.prefix(Self.most).indices, id: \.self) { index in
                    let option = item.options.indices.contains(index) ? item.options[index] : ""
                    OptionPicture(option: option, isRecording: item.isRecording(index), isChosen: isChosen(option)) {
                        await picture(index)
                    }
                        .opacity(item.answer == nil || isChosen(option) ? 1 : 0.45)
                }
            }
        } else if !hasOwnAnswer {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(shown, id: \.self) { option in
                    HStack(spacing: 6) {
                        Image(systemName: sign(of: option))
                            .foregroundStyle(isChosen(option) ? AnyShapeStyle(Shade.going) : AnyShapeStyle(.tertiary))
                        Text(option)
                            .foregroundStyle(isChosen(option) || item.answer == nil ? Shade.words : .softWords)
                        if option == item.recommended {
                            Image(systemName: "star.fill").imageScale(.small).foregroundStyle(.tertiary)
                        }
                    }
                    .lineLimit(1)
                }
                if item.options.count > shown.count {
                    Text("\(item.options.count - shown.count) more").foregroundStyle(Shade.softWords)
                }
            }
            .font(.footnote)
        }
    }

    /// The one it was is always among them.
    private var shown: [String] {
        guard item.options.count > Self.most else { return item.options }
        let first = item.options.prefix(Self.most - 1)
        guard let answer = item.answer, item.options.contains(answer), !first.contains(answer) else {
            return Array(first)
        }
        return first.dropLast() + [answer]
    }

    private func sign(of option: String) -> String {
        if isChosen(option) { return "checkmark.circle.fill" }
        let isRecording = item.options.firstIndex(of: option).map(item.isRecording) ?? false
        return isRecording ? Showing.recording.symbol : "circle"
    }

    private func isChosen(_ option: String) -> Bool { !option.isEmpty && option == item.answer }
}

private struct OptionPicture: View {
    @Environment(\.displayScale) private var displayScale
    let option: String
    /// Then its sign stands for it.
    let isRecording: Bool
    let isChosen: Bool
    let file: () async -> URL?
    @State private var image: UIImage?

    private static var shape: RoundedRectangle { .init(cornerRadius: 7, style: .continuous) }

    var body: some View {
        Rectangle().fill(.fill.quaternary)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        if isRecording { Image(systemName: Showing.recording.symbol).foregroundStyle(.secondary) }
                        Text(option).font(.caption).foregroundStyle(Shade.softWords)
                    }
                    .padding(4)
                }
            }
            .lightbox(image)
            .boxCorners(7)
            .clipShape(Self.shape)
            .overlay {
                Self.shape.strokeBorder(
                    isChosen ? Shade.going : Shade.hairline, lineWidth: isChosen ? 2 : 0.5
                )
                .inFront(isChosen ? 3 : 0)
            }
            .task {
                guard let file = await file() else { return }
                image = await PictureReader.image(in: file, fitting: 160 * displayScale)
            }
    }
}

/// Something to start or to accept.
private struct StepInSmall: View {
    let item: CallLook.Decision.Item

    /// The signs differ in width, and the words below each other begin and end at the same place.
    @ScaledMetric(relativeTo: .footnote) private var signWidth = 17.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(item.state == .open ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Shade.going))
                .frame(minWidth: signWidth)
            Text(item.text)
                .foregroundStyle(item.state == .open ? Shade.words : .softWords)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            DeviceSigns(devices: item.devices)
        }
        .font(.footnote)
    }

    private var kind: Attention.Entry.Kind {
        switch item.kind {
        case .question: .question
        case .next: .ready
        case .loose: .loose
        }
    }

    private var symbol: String {
        switch item.state {
        case .open: kind.bareSymbol
        case .handedBack: "arrow.uturn.backward.circle.fill"
        case .answered, .sent, .done: "checkmark.circle.fill"
        }
    }
}
