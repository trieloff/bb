import SwiftUI

/// What the talk is about right now: the card that waits with its answers, a
/// thread, or how things are. The same card as in the inbox, and an answer
/// here counts as one there.
struct TalkSubject: View {
    @Environment(AppModel.self) private var model
    #if os(visionOS)
        @Environment(\.openWindow) private var openWindow
    #endif
    let shell: WebShell
    /// The compact one goes without the answers.
    var size = AttentionCard.Size.regular
    /// Whether it says how things are while it's about nothing.
    var showsCalm = true
    /// Whether the pictures of a question are there to be shown.
    var showsPictures = true
    /// How high the pictures of a question may be.
    var picturesHeight = 150.0
    /// Whether the talk has the flat half of a folded iPhone Duo, with the app above it.
    var isBelow = false
    @State private var request: DecisionRequest?

    private var talk: PageTalk { shell.talk }
    private var board: ThreadBoard { model.board }
    /// The board only knows what waits at the active server.
    private var attention: Attention? {
        shell.profile.id == model.activeProfileID ? board.desk.attention : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let entry = talk.staged?.entry(in: attention) {
                AttentionCard(
                    stop: .one(entry), water: board.water(of: .one(entry)), size: isBelow ? .low : size,
                    open: { open(entry.threadID) }
                )
                .opensLinks(of: entry, shell: shell)
                .restsRecordings(of: entry)
                if size != .compact {
                    if showsPictures, let question = entry.questionPictures {
                        WideQuestionGallery(board: board, question: question, most: picturesHeight)
                            .environment(\.soundingShell, shell)
                    }
                    if let question = entry.questionRecordings {
                        QuestionRecordings(board: board, question: question).environment(\.isInPanel, true)
                            .colours(of: entry)
                    }
                    TalkChoices(entry: entry, board: board, pictureHeight: isBelow ? 66 : 104) { act($0, on: entry) }.colours(of: entry)
                }
            } else if let id = talk.staged?.subject?.threadId, let thread = board.thread(id) {
                Button {
                    open(id)
                } label: {
                    TalkCalmCard(
                        thread: thread, title: thread.title, detail: board.standing(of: thread).spoken, isLink: true)
                }
                .buttonStyle(.plain)
            } else if showsCalm, let attention {
                TalkCalmCard(
                    title: attention.calm,
                    detail: attention.stops.isEmpty
                        ? Word.nothing
                        : attention.stops.count == 1 ? "1 waits" : "\(attention.stops.count) wait",
                    water: board.water())
            }
        }
        .background { Color.clear.presentsDecisions($request) }
    }

    private func open(_ threadID: String, showsCard: Bool = false) {
        #if os(visionOS)
            // The window the talk began in may be closed, or be a thread's own.
            model.request(
                threadID, at: shell.profile.id, showsCard: showsCard && board.card(of: threadID)?.isOpen == true)
            openWindow(id: WindowID.main)
        #else
            if !TalkStage.staysOpen, !isBelow { talk.isFull = false }
            shell.open(threadID: threadID)
            if showsCard { shell.isShowingCard = shell.hasOpenCard }
        #endif
    }

    private func act(_ choice: AttentionChoice, on entry: Attention.Entry) {
        switch choice.effect {
        case .answer(let answer):
            Task {
                if await board.answer(answer, to: entry, saying: choice.receipt) {
                    talk.note(choice.nameOfColor, for: entry.id)
                }
            }
        case .enterSecret:
            Task {
                if let (ask, pending) = await board.secrets(askedIn: entry.threadID) {
                    request = .secrets(ask, pending)
                } else {
                    open(entry.threadID)
                }
            }
        case .readPlan, .answerQuestions, .write, .openThread:
            // The thread has the room for it, or above the fold the Inbox.
            if isBelow, let show = shell.onShowInbox {
                let thread = ThreadReference(
                    profileID: shell.profile.id, threadID: entry.threadID, projectID: entry.projectID)
                show(thread, entry.id)
            } else {
                open(entry.threadID, showsCard: true)
            }
        }
    }
}

/// What to show when nothing on the card waits for an answer.
private struct TalkCalmCard: View {
    /// The one it's about; nil for how things are.
    var thread: ThreadSummary?
    let title: String
    let detail: String
    var water: WaterPart?
    var isLink = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let thread {
                    ThreadTile(id: thread.id, name: thread.title, side: 27).padding(.trailing, 4)
                }
                Text(title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                if isLink {
                    Image(systemName: "chevron.forward").font(.caption.bold()).accessibilityHidden(true)
                }
            }
            Text(detail).foregroundStyle(Shade.softWords)
        }
        .foregroundStyle(Shade.words)
        .padding(16)
        .padding(.bottom, water == nil ? 0 : 52)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            if let water { WaterPiece(part: water).frame(height: 56) }
        }
        .background(Shade.hollow)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .contentShape(.rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The answers to what the talk is about, smaller than in the inbox: saying
/// one is the way here.
private struct TalkChoices: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let entry: Attention.Entry
    let board: ThreadBoard
    let pictureHeight: Double
    let act: (AttentionChoice) -> Void
    @State private var pictures: [Attention.Entry.Option.ID: UIImage] = [:]

    /// The name on the card opens the thread already.
    private var choices: [AttentionChoice] {
        let all = entry.choices
        let others = all.filter { $0.effect != .openThread }
        return others.isEmpty ? all : others
    }

    /// Those that aren't recordings.
    private var unheard: [AttentionChoice] {
        guard entry.hasRecordings else { return choices }
        let heard = Set(entry.options.filter(\.isRecording).map(\.id))
        return choices.filter { !heard.contains($0.id) }
    }

    private var hasPictures: Bool { choices.contains { $0.picture != nil } }

    private var columns: Int {
        if textSize.isAccessibilitySize { return 1 }
        if hasPictures { return min(3, unheard.count) }
        return unheard.contains { $0.title.count > 20 } ? 1 : min(2, unheard.count)
    }

    var body: some View {
        if entry.hasRecordings {
            RecordedAnswers(board: board, entry: entry, hasShortcut: false, take: act).environment(\.isInPanel, true)
        }
        if !unheard.isEmpty { grid }
    }

    private var grid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(spacing: 8, alignment: .top), count: max(1, columns)),
            spacing: 8
        ) {
            ForEach(unheard) { choice in
                Button {
                    act(choice)
                } label: {
                    label(choice)
                }
                .buttonStyle(TalkChoiceStyle(isMain: choice.isMain, radius: hasPictures ? 20 : 25))
                .accessibilityIdentifier("answer-\(choice.id)")
                .accessibilityHint(choice.isMain ? "Suggested" : "")
            }
        }
        .task(id: entry.id) {
            guard hasPictures, case .card(let itemID) = entry.source,
                let card = board.card(of: entry.threadID),
                let item = card.items.first(where: { $0.id == itemID })
            else { return }
            for (index, option) in entry.options.enumerated() where option.isPictured {
                guard let file = await board.picture(index, of: item, on: card) else { continue }
                pictures[option.id] = await UIImage(contentsOfFile: file.path)?
                    .byPreparingThumbnail(ofSize: CGSize(width: 480, height: 320))
            }
        }
    }

    private func label(_ choice: AttentionChoice) -> some View {
        VStack(spacing: 8) {
            if hasPictures {
                Color.clear.frame(height: pictureHeight)
                    .overlay {
                        if let picture = pictures[choice.id] {
                            Image(uiImage: picture).resizable().scaledToFill()
                        }
                    }
                    .background(Shade.hollow)
                    .clipShape(.rect(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)
            }
            HStack(spacing: 7) {
                Swatch(code: choice.swatch)
                Text(choice.nameOfColor)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .combine)
        }
        .font(.body.bold())
        .multilineTextAlignment(.center)
        .padding(hasPictures ? 7 : 8)
        .padding(.bottom, hasPictures ? 3 : 0)
        .frame(maxWidth: .infinity, minHeight: Self.height)
    }

    #if os(visionOS)
        private static let height = 60.0
    #else
        private static let height = 50.0
    #endif
}

extension AttentionChoice {
    /// "Teal" for "Teal #12A594", with the colour beside it.
    fileprivate var nameOfColor: String {
        guard swatch != nil else { return title }
        let name = title.replacing(/\s*\(?#[0-9A-Fa-f]{6}\b\)?/, with: "")
        return name.isEmpty ? title : name
    }
}

private struct TalkChoiceStyle: ButtonStyle {
    let isMain: Bool
    let radius: Double

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .foregroundStyle(.white)
            .background(isMain ? .suggestion : Shade.hollow, in: shape)
            .givesWay(configuration.isPressed)
            .contentShape(shape)
            .lightsUp(in: shape)
    }
}

extension ThreadBoard {
    /// What a thread needs entered, for a place that doesn't show the thread.
    func secrets(askedIn threadID: String) async -> (ThreadAsk.Secrets, Pending)? {
        guard let session, let engine = try? TimelineEngine() else { return nil }
        let pending = Pending(threadID: threadID, session: session)
        pending.reload = { [weak pending, weak self] in
            guard let pending else { return }
            await pending.show(
                await pending.fetch(), status: "", displayStatus: "", with: engine)
            await self?.refreshInbox()
        }
        await pending.reload?()
        for case .secrets(let ask) in pending.asks ?? [] where !ask.isAnswered {
            return (ask, pending)
        }
        return nil
    }
}
