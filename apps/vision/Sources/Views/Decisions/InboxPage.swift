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
                if part != .answers { CalmView(focus: focus, paces: paces) }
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
            ProgressView()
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
                            if part != .answers { card(entry) }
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
                    .id(stop.id)
                    .disabled(isDone)
                    .opacity(isDone ? 0.45 : 1)
                    .environment(\.sideRoom, 16 + max(0, size.width - InboxSize.measure) / 2)
                    .environment(\.designHeight, max(200, size.height * 0.44))
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            .scrollPutsKeyboardAway()
            .onChange(of: stop.id) { position.scrollTo(edge: .top) }
            .accessibilityIdentifier("inbox")
        case .loose(let entries):
            LooseEnds(focus: focus, entries: entries, part: part, isDone: isDone, pile: pile) {
                Swiped(focus: focus) {
                    CardView(focus: focus, stop: stop, open: open)
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ entry: Attention.Entry) -> some View {
        CardView(focus: focus, stop: stop, open: open)
        if entry.kind == .approval, let command = entry.detail {
            WholeCommand(command: command) { focus.sheet = .command(entry) }
        }
        if entry.kind == .stuck || entry.kind == .failed, let detail = entry.detail?.trimmed {
            Text(detail)
                .foregroundStyle(Shade.softWords)
                .lineLimit(6)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let explanation = entry.wayElsewhere {
            Text(explanation).foregroundStyle(Shade.softWords).padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func answers(_ entry: Attention.Entry) -> some View {
        if let form = entry.form {
            QuestionForm(focus: focus, entry: entry, questions: form, open: open)
        } else {
            if !entry.actsFromMenu { Answers(focus: focus, entry: entry, open: open) }
            ReplyRow(focus: focus, entry: entry, open: open)
        }
    }

    @ViewBuilder
    private var after: some View {
        if places.isStacked {
            SnoozedLine(focus: focus)
        } else if case .one(let entry) = stop {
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
    let focus: InboxFocus
    @ViewBuilder let content: Content
    @State private var offset = 0.0

    var body: some View {
        content.offset(x: offset).swipesSideways(moved: drag, ended: letGo)
    }

    private func drag(_ distance: Double) {
        // It gives way less where there's nothing on that side.
        let hasNext = focus.neighbour(distance < 0 ? 1 : -1) != nil
        offset = hasNext ? distance : distance / 4
    }

    private func letGo(_ distance: Double) {
        let steps = distance < 0 ? 1 : -1
        let next = abs(distance) > 90 ? focus.neighbour(steps) : nil
        withAnimation(reducesMotion ? nil : .snappy(duration: 0.25)) { offset = 0 }
        if let next { focus.go(to: next.id) }
    }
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
            disc: model.board.colours(of: stop)?.tile, open: opening
        )
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 22, style: .continuous))
        .holdsActions(of: stop, focus: focus, open: open)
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
    }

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
                    Text("\(entry.title) writes")
                        .font(.headline)
                        .foregroundStyle(Shade.softWords)
                        .accessibilityAddTraits(.isHeader)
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
                                .foregroundStyle(entry.kind.shade)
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

/// When nothing waits: how it goes with all of them.
struct CalmView: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let paces: [Pace]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        let attention = model.board.desk.attention.flatMap { $0.coordinators.total > 0 ? $0 : nil }
                        Text("Nothing for you").font(.title.bold())
                            .accessibilityLabel(["Nothing for you", attention?.calm].compactMap(\.self).joined(separator: ", "))
                        // Who works is listed below.
                        if let merged = attention?.merged {
                            Text(merged).foregroundStyle(Shade.softWords).accessibilityHidden(true)
                        }
                    }
                    .padding(16)
                    if let water = model.board.water() { WaterPiece(part: water).frame(height: 120) }
                }
                .foregroundStyle(Shade.words)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Shade.paper)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("nothing-waits")
                AtWork(paces: paces.filter { $0.state == .working })
                SnoozedLine(focus: focus)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: InboxSize.measure)
            .frame(maxWidth: .infinity)
        }
        .refreshedByPulling { await model.board.refreshAll() }
    }
}

/// Who works while nothing waits, each with what it says it's about.
private struct AtWork: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let paces: [Pace]

    /// As many as leave room for the rest of the page.
    private static let limit = 3

    var body: some View {
        if !paces.isEmpty {
            VStack(alignment: .leading, spacing: InboxSize.gap) {
                Text("At work")
                    .font(.title3.bold())
                    .foregroundStyle(Shade.words)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(paces.prefix(Self.limit)) { pace in
                    if let thread = thread(pace.id) {
                        row(
                            (model.board.title(of: thread) ?? "Coordinator").withoutCoordinator,
                            model.board.decisions?.coordinators[pace.id]?.headline,
                            model.board.water(of: [pace.id])
                        ) { places.open(thread) }
                    }
                }
                let others = paces.count - Self.limit
                if others > 0 {
                    row(others == 1 ? "1 other" : "\(others) others", nil, nil) {
                        places.choose(.projects)
                    }
                }
            }
        }
    }

    private func row(
        _ name: String, _ headline: String?, _ water: WaterPart?, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).bold().foregroundStyle(Shade.words)
                    if let headline {
                        Text(headline).foregroundStyle(Shade.softWords).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                if let water {
                    SmallWater(part: water, width: 88, height: 30)
                } else {
                    Image(systemName: "chevron.forward").font(.caption.bold())
                        .foregroundStyle(Shade.softWords)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: InboxSize.target + 10)
            .background(Shade.paper, in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect(cornerRadius: 18))
            .lightsUp(in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func thread(_ id: String) -> ThreadReference? {
        guard let profile = model.activeProfileID,
            let thread = model.board.threads.first(where: { $0.id == id })
        else { return nil }
        return ThreadReference(profileID: profile, threadID: id, projectID: thread.projectID)
    }
}

extension View {
    /// Follows a finger that goes sideways, and at its end tells how far a flick
    /// would have gone.
    @ViewBuilder
    func swipesSideways(
        moved: @escaping (Double) -> Void, ended: @escaping (Double) -> Void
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
            gesture(SidewaysPan(moved: moved, ended: ended))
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
        let moved: (Double) -> Void
        let ended: (Double) -> Void

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let pan = UIPanGestureRecognizer()
            pan.delegate = context.coordinator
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
                guard let strip = other.view as? UIScrollView, other === strip.panGestureRecognizer
                else { return false }
                return strip.contentSize.width > strip.bounds.width + 1
            }
        }
    }
#endif
