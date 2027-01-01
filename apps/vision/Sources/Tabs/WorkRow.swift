import SwiftUI

/// The rows of a section in Work while several are selected.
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
            .edge(ofThread: family.id, named: family.thread.title, inList: true)
            .modifier(RowPlace(id: family.id))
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
        let stands = WorkState(board: board, family: family, opened: opened)
        let subject = stands.subject
        let tellsStep = stands.tellsStep
        let words = stands.words
        let state = words.map(board.told)
        HStack(alignment: .top, spacing: 12) {
            // Large words need all the room.
            if !typeSize.isAccessibilitySize {
                ThreadTile(id: thread.id, name: thread.title)
                .padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 1) {
                heading(stands.time)
                FittingFigures(place: place, figures: figures)
                    .font(.subheadline)
                Text(state?.nonEmpty ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(Shade.softWords.inRow)
                    .lineLimit(2, reservesSpace: true)
                    .learnsNames(in: words)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .marksNews(family.isUnread, y: 10.5)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(thread.title)
        .accessibilityValue(stands.spoken(state, at: place, figures.map(\.spoken)))
        .task(id: Need(id: subject.id, date: subject.attentionAt, isOn: !tellsStep)) {
            if !tellsStep { await board.news.readAnswer(of: subject) }
        }
        .task(id: Need(id: thread.id, date: max(thread.attentionAt, thread.since))) {
            await board.news.readChanges(of: [thread])
            await board.news.readAppointments(of: thread.id)
        }
        // Only once it's known that the server has none.
        .task(id: Need(id: thread.id, date: thread.attentionAt, isOn: board.covers.isMissing)) {
            await board.findPicture(of: thread)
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

    private func heading(_ time: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(thread.title).font(.headline).foregroundStyle(Shade.words.inRow).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(time)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(family.isWorking ? AnyShapeStyle(Shade.going.inRow) : AnyShapeStyle(Shade.softWords.inRow))
                .fixedSize()
        }
    }
}

/// Whom a thread works for, and to the right as many of its numbers as there's room for.
private struct FittingFigures: View {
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
                            .signedInRow(figure.shade)
                    }
                    if let checks = figure.checks { ChecksBadge(sign: checks, progress: figure.progress) }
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
