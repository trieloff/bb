import SwiftUI

/// The rows of a section in Work.
struct WorkRows: View {
    @Environment(\.threadHand) private var hand
    @Environment(\.threadOrder) private var order
    let families: [ThreadFamily]
    let places: ThreadLists.Places
    /// Those that stay as they were, though they were read.
    let opened: Set<String>

    var body: some View {
        ForEach(families) { family in
            WorkRow(
                family: family, place: places.names[family.id] ?? family.thread.projectName,
                opened: family.contains(anyOf: opened) ? opened : []
            )
            .tag(family.id)
            #if os(visionOS)
                // The usual ones leave little room for a title.
                .listRowInsets(.leading, 30)
                .listRowInsets(.trailing, 16)
            #endif
            .modifier(RowPlace(id: family.id, isOnGround: true))
            .modifier(ThreadSwipeActions(family: family, hand: hand) { order.next(after: family.id) })
        }
    }
}

/// A thread as Mail lists a message: a dot for news, a picture, what it's called and
/// when it last had news, whom it works for with its key numbers, and two lines of how
/// it stands. Each has its room whether there's something to say or not, so that all
/// rows are as tall and none moves another.
private struct WorkRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let family: ThreadFamily
    let place: String
    let opened: Set<String>

    private var board: ThreadBoard { model.board }
    private var thread: ThreadSummary { family.thread }

    var body: some View {
        let figures = board.figures(of: thread)
        let words = state
        let state = words.map(board.told)
        HStack(alignment: .top, spacing: 12) {
            // Large words need all the room.
            if !typeSize.isAccessibilitySize {
                ThreadTile(
                    image: board.news.pictures.images[thread.id], place: place,
                    colours: board.colours(of: thread)
                )
                .padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 1) {
                heading
                FittingFigures(place: place, figures: figures)
                    .font(.subheadline)
                Text(state?.nonEmpty ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .learnsNames(in: words)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .overlay(alignment: .topLeading) { NewsDot(isOn: family.isUnread) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(thread.title)
        .accessibilityValue(spoken(state, figures))
        .task(id: Need(id: subject.id, date: subject.attentionAt, isOn: !tellsStep)) {
            if !tellsStep { await board.news.readAnswer(of: subject) }
        }
        .task(id: Need(id: thread.id, date: max(thread.attentionAt, thread.since))) {
            await board.news.readChanges(of: [thread])
            await board.news.readAppointments(of: thread.id)
        }
        .task(id: Need(id: thread.id, date: thread.attentionAt)) {
            await board.news.readPicture(of: thread)
        }
        .task(id: Need(id: subject.id, isOn: tellsStep)) {
            if tellsStep, subject.id == thread.id { await board.news.followStep(of: thread.id) }
        }
        .task(id: Need(id: thread.id, isOn: thread.hasQueue)) {
            if thread.hasQueue { await board.news.followQueue(of: thread.id) }
        }
    }

    /// What it asks for anew whenever this changes.
    private struct Need: Equatable {
        let id: String
        var date = Date.distantPast
        var isOn = true
    }

    // MARK: - What it's called and when

    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(thread.title).font(.headline).foregroundStyle(Shade.words.inRow).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(time)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(family.isWorking ? AnyShapeStyle(Shade.going.inRow) : AnyShapeStyle(.secondary))
                .fixedSize()
        }
    }

    /// For how long it has worked or waits, or when it last had news.
    private var time: String {
        let now = board.time
        return family.isWorking
            ? family.worker.since.howLong(until: max(now, .now))
            : stop?.time(at: now) ?? subject.time(at: now)
    }

    // MARK: - How it stands

    /// Whether its answer is what the person came for.
    private var tellsAnswer: Bool { family.isUnread || !opened.isEmpty }
    private var tellsStep: Bool { family.isWorking && !tellsAnswer && stop == nil }

    /// The one of the family the row tells of.
    private var subject: ThreadSummary {
        if tellsAnswer { return family.speaker(insteadOf: opened) }
        return family.isWorking ? family.worker : thread
    }

    /// What it can't go on without.
    private var stop: Attention.Entry? {
        board.waiting(in: thread.id).first { $0.kind != .loose && $0.kind != .ready }
    }

    /// Nil while that isn't known.
    private var state: String? {
        if let stop { return stop.text }
        guard tellsStep else { return board.news.answer(of: subject) }
        return subject.id == thread.id
            ? board.news.steps[thread.id] : subject.title
    }

    private func spoken(_ state: String?, _ figures: [ThreadFigure]) -> String {
        ([family.isUnread ? Word.unread : nil, family.isWorking ? Word.working : nil, state?.nonEmpty, place, time]
            + figures.map(\.spoken))
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// Says that a row has something new. In the middle of its first line, before all
/// that's in line.
struct NewsDot: View {
    let isOn: Bool

    var body: some View {
        Circle()
            .fill(Shade.inWords.inRow)
            .frame(width: 9, height: 9)
            .opacity(isOn ? 1 : 0)
            .offset(x: -13.5, y: 6)
    }
}

/// Whom a thread works for, and to the right as many of its numbers as there's room for.
private struct FittingFigures: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsMoreThanColour
    let place: String
    let figures: [ThreadFigure]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((0...figures.count).reversed(), id: \.self) { count in
                line(figures.prefix(count))
            }
        }
    }

    private func line(_ figures: ArraySlice<ThreadFigure>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(place)
                .foregroundStyle(Shade.words.inRow)
                .frame(minWidth: 0, idealWidth: 84, maxWidth: .infinity, alignment: .leading)
            ForEach(figures) { figure in
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    if let symbol = figure.symbol {
                        Image(sign: symbol).imageScale(.small)
                            .foregroundStyle(figure.shade.inRow)
                    }
                    if figure.isBroken, needsMoreThanColour {
                        Image(systemName: "xmark").imageScale(.small).foregroundStyle(figure.shade.inRow)
                    }
                    ForEach(Array(figure.pieces.enumerated()), id: \.offset) { _, piece in
                        Text(piece.text).foregroundStyle((piece.shade ?? .softWords).inRow)
                    }
                }
                .monospacedDigit()
                .fixedSize()
            }
        }
        .lineLimit(1)
    }
}

extension ThreadFamily {
    /// Its first thread and all below it.
    var everyone: [ThreadSummary] { [thread] + members.flatMap(\.everyone) }
}
