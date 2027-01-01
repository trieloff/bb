import SwiftUI

/// The card in front with its answers, or that nothing waits.
struct InboxPage: View {
    /// Folded like a laptop, an iPhone Duo has the card on one half and the
    /// answers on the other.
    enum Part { case all, card, answers }

    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    var part = Part.all
    var hasPile = false
    let open: (Attention.Entry) -> Void
    @State private var place = PilePlace()

    private var board: ThreadBoard { model.board }
    /// Beside a list, what's chosen there is there at once.
    private var arrival: InboxFocus.Arrival? { places.isStacked ? focus.arrival : nil }

    var body: some View {
        let paces = board.paces
        Group {
            if let stop = focus.shown {
                StopView(
                    focus: focus, stop: stop, part: part,
                    pile: hasPile && !focus.stops.isEmpty
                        ? PileStrip(focus: focus, paces: paces, place: place, open: open) : nil,
                    open: open)
            } else if board.desk.attention != nil {
                if part != .answers { CalmView(focus: focus).modifier(Arrives(arrival)) }
            } else if part != .answers {
                unread
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Ground() }
        #if os(visionOS)
            // There's no bar above it to keep it off the window's edge.
            .safeAreaPadding(.top, 20)
        #endif
    }

    @ViewBuilder
    private var unread: some View {
        if let failure = board.failure {
            ContentUnavailableView {
                Label("Couldn't load the Inbox", systemImage: "wifi.exclamationmark")
            } description: {
                Text(failure)
            } actions: {
                Button("Try again") { Task { await board.refreshAll() } }
            }
        } else {
            PatientProgress()
        }
    }
}

/// One stop: its card, and below it all that can be done about it. The pile above
/// goes out of view with them.
private struct StopView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let stop: Attention.Stop
    let part: InboxPage.Part
    let pile: PileStrip?
    let open: (Attention.Entry) -> Void
    @State private var position = ScrollPosition()
    @State private var size = CGSize.zero
    @State private var recordingsHeight = 0.0
    /// Where the card ends, from the top of all that scrolls. Nothing below it moves that.
    @State private var cardEnd: Double?
    /// A design's name, which has two lines if it's long or large.
    @ScaledMetric(relativeTo: .body) private var nameHeight = InboxSize.target

    private var isDone: Bool { !focus.isWaiting(stop.id) }

    var body: some View {
        content.refreshedByPulling { await model.board.refreshAll() }
    }

    @ViewBuilder
    private var content: some View {
        switch stop {
        case .one(let entry):
            ScrollView {
                VStack(spacing: 0) {
                    pile
                    Swiped(focus: focus) {
                        VStack(alignment: .leading, spacing: InboxSize.gap) {
                            if part != .answers {
                                VStack(alignment: .leading, spacing: InboxSize.gap) { card(entry) }
                                    .onGeometryChange(for: Double.self) {
                                        $0.frame(in: .named(FittedQuestionGallery.space)).maxY.rounded()
                                    } action: { cardEnd = $0 }
                                let recordings = entry.questionRecordings
                                if let question = entry.questionPictures, size.height > 0 {
                                    let below = part == .card ? 16 : roomForAnswers(entry)
                                    FittedQuestionGallery(
                                        question: question,
                                        end: size.height - below - (recordings == nil ? 0 : recordingsHeight + InboxSize.gap),
                                        least: entry.hasPictures ? 64 : 100, alignment: .center)
                                }
                                if let recordings {
                                    QuestionRecordings(board: model.board, question: recordings)
                                        .onGeometryChange(for: Double.self) { $0.size.height } action: {
                                            recordingsHeight = $0
                                        }
                                }
                            }
                            if part != .card { answers(entry) }
                            if part != .answers, !places.isStacked, !places.answersInThreads {
                                LatestWords(entry: entry) { open(entry) }
                            }
                            if part == .all { after }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .frame(maxWidth: InboxSize.measure)
                        .frame(maxWidth: .infinity)
                    }
                    .restsRecordings(of: entry)
                    .modifier(Arrives(places.isStacked ? focus.arrival : nil))
                    .id(stop.id)
                    .disabled(isDone)
                    .opacity(isDone ? 0.45 : 1)
                    .colours(of: entry)
                    .environment(\.sideRoom, 16 + max(0, size.width - InboxSize.measure) / 2)
                    .environment(\.designHeight, designHeight(entry))
                    if part != .answers {
                        AheadBelow(focus: focus)
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                            .padding(.bottom, 12)
                            .frame(maxWidth: InboxSize.measure)
                            .frame(maxWidth: .infinity)
                    }
                }
                .coordinateSpace(.named(FittedQuestionGallery.space))
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            .scrollPutsKeyboardAway()
            .onChange(of: stop.id) { position.scrollTo(edge: .top) }
            .keepsFieldInView()
            .accessibilityIdentifier("inbox")
            .safeAreaBar(edge: .bottom, spacing: 0) { if hasBar(entry) { bar(entry) } }
        case .loose(let entries):
            LooseEnds(focus: focus, entries: entries, part: part, isDone: isDone, pile: pile) {
                Swiped(focus: focus) {
                    CardView(focus: focus, stop: stop, open: open)
                }
            }
        }
    }

    /// As high as leaves the name below it in view, which is what chooses it.
    private func designHeight(_ entry: Attention.Entry) -> Double {
        let hasQuestion = entry.questionPictures != nil
        // With pictures of the question above them, each gets a part of the room.
        let usual = hasQuestion ? max(130, size.height * 0.22) : max(200, size.height * 0.44)
        guard let cardEnd, part != .answers else { return usual }
        let recordings = entry.questionRecordings == nil ? 0 : recordingsHeight + InboxSize.gap
        let room = size.height - cardEnd - InboxSize.gap - recordings - belowDesign
        return max(64, min(usual, hasQuestion ? (room - InboxSize.gap) / 2 : room)).rounded(.down)
    }

    /// Its name, and what's around that.
    private var belowDesign: Double { nameHeight + 24 }

    /// For the first of them to be in view, or all that are recordings.
    private func roomForAnswers(_ entry: Attention.Entry) -> Double {
        if entry.hasRecordings {
            let row = RecordingRow.height(name: 20, line: 0, .large) + RecordingRow.gap
            return Double(entry.options.count(where: \.isRecording)) * row + 16
        }
        return entry.hasPictures ? designHeight(entry) + belowDesign + InboxSize.gap : 90
    }

    @ViewBuilder
    private func card(_ entry: Attention.Entry) -> some View {
        CardView(focus: focus, stop: stop, open: open)
        if entry.kind == .approval, let command = entry.detail {
            WholeCommand(command: command) { focus.sheet = .command(entry) }
        }
        if entry.kind == .stuck || entry.kind == .failed, let detail = entry.detail.flatMap(entry.detailLinks.trimming) {
            LinkedWords(detail.text, detail.links)
                .foregroundStyle(Shade.softWords)
                .lineLimit(6)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opensLinks(of: entry, shell: focus.shell)
        }
        if let explanation = entry.wayElsewhere {
            Text(explanation).foregroundStyle(Shade.softWords).padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func answers(_ entry: Attention.Entry) -> some View {
        if let form = entry.form {
            QuestionForm(focus: focus, entry: entry, questions: form)
        } else {
            Answers(focus: focus, entry: entry, open: open)
            if !hasBar(entry) { ReplyRow(focus: focus, entry: entry) }
        }
    }

    /// Whether the field for words stays in view below the page, over the keyboard. Each of
    /// several questions has its own on the page.
    private func hasBar(_ entry: Attention.Entry) -> Bool {
        part != .card && entry.form == nil && entry.replyAction != nil
    }

    private func bar(_ entry: Attention.Entry) -> some View {
        ReplyRow(focus: focus, entry: entry)
            .environment(\.isInBar, true)
            .colours(of: entry)
            .id(entry.id)
            .disabled(isDone)
            .opacity(isDone ? 0.45 : 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: InboxSize.measure)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var after: some View {
        if !places.isStacked, case .one(let entry) = stop {
            let others = focus.others(of: stop)
            if !others.isEmpty {
                MoreFrom(focus: focus, name: entry.name, others: others, open: open)
            }
        }
    }
}

/// What a swipe to the side goes on from.
private struct Swiped<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.layoutDirection) private var direction
    let focus: InboxFocus
    @ViewBuilder let content: Content
    @State private var offset = 0.0

    var body: some View {
        content.offset(x: offset).swipesSideways(moved: drag, ended: letGo)
    }

    private func drag(_ distance: Double) {
        // It gives way less where there's nothing on that side.
        let hasNext = focus.neighbour(steps(distance)) != nil
        offset = hasNext ? distance : distance / 4
    }

    private func letGo(_ distance: Double) {
        let next = abs(distance) > 90 ? focus.neighbour(steps(distance)) : nil
        withAnimation(reducesMotion ? nil : .snappy(duration: 0.25)) { offset = 0 }
        if let next { focus.go(to: next.id) }
    }

    /// The next one is where the pile goes on, which depends on how one reads.
    private func steps(_ distance: Double) -> Int { (distance < 0) == (direction == .leftToRight) ? 1 : -1 }
}

/// The card, read out as one with its answers as actions.
struct CardView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    let stop: Attention.Stop
    let open: (Attention.Entry) -> Void

    var body: some View {
        AttentionCard(
            stop: stop, water: model.board.water(of: stop),
            size: places.isStacked ? .regular : .large,
            open: opening
        )
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 22, style: .continuous))
        .holdsActions(of: stop, focus: focus, besideField: true, open: open)
        .accessibilityElement(children: .combine)
        .accessibilityValue(place ?? "")
        .accessibilityIdentifier("card")
        .accessibilityActions {
            if case .one(let entry) = stop, entry.form == nil {
                ForEach(entry.choices) { choice in
                    Button(choice.title) {
                        focus.take(choice, for: entry, on: model.board, open: open)
                    }
                }
            }
            if let next = focus.neighbour(1) { Button("Next: \(next.name)") { focus.move(by: 1) } }
            if let last = focus.neighbour(-1) { Button("Back: \(last.name)") { focus.move(by: -1) } }
        }
        .opensLinks(in: thread?.threadID, of: thread?.projectID, shell: focus.shell)
    }

    private var thread: Attention.Entry? { if case .one(let entry) = stop { entry } else { nil } }

    private var opening: (() -> Void)? {
        guard case .one(let entry) = stop else { return nil }
        return { open(entry) }
    }

    /// For VoiceOver. The chips above show it.
    private var place: String? {
        guard focus.stops.count > 1, let place = focus.place else { return nil }
        return "\(place) of \(focus.stops.count)"
    }
}

/// Offers a long command in full; the card has room for a few lines.
struct WholeCommand: View {
    let command: String
    /// How many of them show.
    var lines = 6
    /// From its edge to that of the command.
    var margin = 26.0
    let show: () -> Void
    @State private var whole = 0.0
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            if whole > shown + 1 {
                Button(action: show) {
                    Label("Show all", systemImage: "text.alignleft")
                        .font(.subheadline.bold())
                        .foregroundStyle(Shade.link)
                        .padding(.horizontal, margin - 10)
                        .frame(maxWidth: .infinity, minHeight: InboxSize.target, alignment: .leading)
                        .contentShape(.rect)
                        .lightsUp(in: .rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("whole-command")
            }
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            text(nil).onGeometryChange(for: Double.self) { $0.size.height } action: { whole = $0 }
        }
        .background(alignment: .top) {
            text(lines).onGeometryChange(for: Double.self) { $0.size.height } action: { shown = $0 }
        }
    }

    /// As the card has it, only to measure.
    private func text(_ lines: Int?) -> some View {
        Text(command)
            .font(.code(.subheadline))
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, margin)
            .hidden()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// What an agent asks to do, all of it.
struct CommandSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: Attention.Entry

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(entry.detail ?? "")
                    .font(.code(.subheadline))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .navigationTitle(entry.text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
        }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }
}

extension Attention.Entry {
    /// Says where the answer goes if it can't be given here.
    var wayElsewhere: String? {
        let known = Set(["allow", "allowAlways", "deny"])
        if isAnswerable, kind != .approval || options.contains(where: { known.contains($0.value) }) {
            return nil
        }
        return "Answer in the thread."
    }
}

/// What the thread said last, where the thread itself has no room.
private struct LatestWords: View {
    @Environment(AppModel.self) private var model
    let entry: Attention.Entry
    let open: () -> Void
    @State private var text: MessageText?
    @State private var conversation: Conversation?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let text, let conversation {
                // The card is by the coordinator, and names it.
                if entry.isWorkers {
                    HStack(spacing: 8) {
                        ThreadTile(id: entry.threadID, name: entry.title, side: 24)
                        Text("\(entry.title) writes")
                            .font(.headline)
                            .foregroundStyle(Shade.softWords)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                MessageTextView(text: text, isReport: true).environment(conversation)
                Button("Open thread", systemImage: "arrow.up.right", action: open)
                    .buttonStyle(AttentionButtonStyle(tone: .plain, height: InboxSize.target))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(entry.isWorkers ? entry.title : entry.name) writes")
        .task(id: entry.threadID) {
            conversation = model.board.session.map {
                Conversation(threadID: entry.threadID, projectID: entry.projectID, session: $0)
            }
            text = await model.board.latestAnswer(in: entry.threadID)
        }
    }
}

/// What else the same coordinator wants, below its card.
private struct MoreFrom: View {
    let focus: InboxFocus
    let name: String
    let others: [(entry: Attention.Entry, stop: Attention.Stop)]
    let open: (Attention.Entry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("More")
                .accessibilityLabel("More from \(name)")
                .font(.headline)
                .foregroundStyle(Shade.softWords)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(others, id: \.entry.id) { entry, stop in
                    Button { focus.go(to: stop.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.kind.symbol)
                                .signed(in: entry.kind.shade)
                                .frame(width: 22)
                                .accessibilityLabel(entry.kind.spoken)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.text).bold().lineLimit(2)
                                if let more = more(entry) {
                                    Text(more).foregroundStyle(Shade.softWords).lineLimit(1)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").font(.caption.bold())
                                .foregroundStyle(Shade.softWords)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(Shade.words)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: InboxSize.target + 8)
                        .contentShape(.rect)
                        .lightsUp(in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { EntryActions(focus: focus, entry: entry, open: open) }
                    if entry.id != others.last?.entry.id { Divider().padding(.leading, 50) }
                }
            }
            .background(Shade.paper, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .padding(.top, 10)
    }

    private func more(_ entry: Attention.Entry) -> String? {
        switch entry.kind {
        case .approval, .plan, .secret, .loose: nil
        default: entry.detail?.trimmed
        }
    }
}

/// When nothing waits: what goes on, and what comes.
struct CalmView: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(Word.nothing)
                    .font(.title.bold())
                    .foregroundStyle(Shade.words)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("nothing-waits")
                ElsewhereBelow(focus: focus)
                AheadBelow(focus: focus, place: .alone)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: InboxSize.measure)
            .frame(maxWidth: .infinity)
        }
        .animation(.unlessStill(), value: focus.elsewhere.map(\.id))
        .refreshedByPulling { await model.board.refreshAll() }
    }
}

extension View {
    /// Follows a finger that goes sideways, and at its end tells how far a flick
    /// would have gone.
    /// - Parameter isInner: for what lies on something else that follows a finger, and comes first.
    @ViewBuilder
    func swipesSideways(
        isInner: Bool = false, moved: @escaping (Double) -> Void, ended: @escaping (Double) -> Void
    ) -> some View {
        #if os(visionOS)
            gesture(
                DragGesture(minimumDistance: 30)
                    .onChanged { drag in
                        let way = drag.translation
                        if abs(way.width) > abs(way.height) { moved(way.width) }
                    }
                    .onEnded { drag in
                        let way = drag.predictedEndTranslation
                        ended(abs(way.width) > abs(way.height) ? way.width : 0)
                    })
        #else
            gesture(SidewaysPan(isInner: isInner, moved: moved, ended: ended))
        #endif
    }

    /// Where the keyboard covers what it's about.
    @ViewBuilder
    func scrollPutsKeyboardAway() -> some View {
        #if os(visionOS)
            self
        #else
            scrollDismissesKeyboard(.interactively)
        #endif
    }
}

#if os(iOS)
    /// Leaves a finger that goes up or down to the view around.
    private struct SidewaysPan: UIGestureRecognizerRepresentable {
        private static let inner = "inner"
        let isInner: Bool
        let moved: (Double) -> Void
        let ended: (Double) -> Void

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let pan = UIPanGestureRecognizer()
            pan.delegate = context.coordinator
            if isInner { pan.name = Self.inner }
            return pan
        }

        func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
            let distance = pan.translation(in: pan.view).x
            switch pan.state {
            case .changed: moved(distance)
            case .ended: ended(distance + pan.velocity(in: pan.view).x * 0.15)
            case .cancelled, .failed: ended(0)
            default: break
            }
        }

        final class Judge: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
                guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
                let speed = pan.velocity(in: pan.view)
                return abs(speed.x) > abs(speed.y) * 1.4
            }

            /// What goes sideways itself, such as a row of designs, comes first.
            func gestureRecognizer(
                _ recognizer: UIGestureRecognizer,
                shouldRequireFailureOf other: UIGestureRecognizer
            ) -> Bool {
                if other.name == SidewaysPan.inner { return recognizer.name != SidewaysPan.inner }
                guard let strip = other.view as? UIScrollView, other === strip.panGestureRecognizer
                else { return false }
                return strip.contentSize.width > strip.bounds.width + 1
            }
        }
    }
#endif
