import SwiftUI

/// What goes on and what comes. Each thread at work has a strip in its colour, which goes
/// down the page past what's ahead and fades as it gets less likely to be still at it.
struct UpNextView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var clock = 58.0
    let focus: InboxFocus
    var place = Place.alone

    enum Place {
        /// Nothing else is on the page, or next to nothing.
        case alone
        /// Below what waits, which comes first and needs the room.
        case below
        /// The same in the list, which is no wider than a phone.
        case list
    }

    private var board: ThreadBoard { model.board }

    var body: some View {
        TimelineView(.everyMinute) { time in
            let next = UpNext(
                threads: board.threads, decisions: board.decisions, agenda: board.agenda.items,
                later: board.desk.attention?.later ?? [], at: time.date)
            if !next.isEmpty { page(next, at: time.date) }
        }
        .task(id: Moment(time: board.time, changes: board.agenda.changes)) { await board.agenda.read() }
    }

    /// When to see if there's something new.
    private struct Moment: Equatable {
        let time: Date
        let changes: Int
    }

    // MARK: - Its measures

    private var isNarrow: Bool { places.isStacked || place == .list }
    /// How many threads at work have a row; a phone has room for fewer strips.
    private var limit: Int {
        let isShort = place != .alone
        if typeSize.isAccessibilitySize { return isShort ? 2 : 3 }
        return isNarrow ? (isShort ? 3 : 4) : (isShort ? 4 : 6)
    }
    private var pitch: Double { isNarrow ? 9 : 13 }
    private var strip: Double { isNarrow ? 6 : 8 }
    private var margin: Double { isNarrow ? 10 : 14 }
    private var clockWidth: Double { min(clock, 96) }

    private func lane(_ runs: Int) -> Double { runs == 0 ? 0 : Double(runs) * pitch }

    // MARK: - What's on it

    private func page(_ next: UpNext, at now: Date) -> some View {
        let runs = Array(next.runs.prefix(limit))
        let others = Array(next.runs.dropFirst(limit))
        return VStack(alignment: .leading, spacing: 10) {
            Text(runs.isEmpty ? "Up next" : Word.atWork)
                .font(.title3.bold())
                .foregroundStyle(Shade.words)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                if !runs.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(runs) { run in
                            row(run, lane: lane(runs.count), at: now)
                            if run.id != runs.last?.id || !others.isEmpty { line(lane(runs.count)) }
                        }
                        if !others.isEmpty { more(others, lane: lane(runs.count)) }
                    }
                    .background(Shade.paper, in: .rect(cornerRadius: 18, style: .continuous))
                    .transformAnchorPreference(key: Spots.self, value: .bounds) { $0[.now] = $1 }
                }
                ForEach(Array(next.marks.enumerated()), id: \.element.id) { index, mark in
                    let before = index == 0 ? now : next.marks[index - 1].date
                    if !Calendar.current.isDate(mark.date, inSameDayAs: before) {
                        Text(ThreadDays.title(of: Calendar.current.startOfDay(for: mark.date), from: now))
                            .font(.headline)
                            .foregroundStyle(Shade.words)
                            .padding(.leading, start(runs.count))
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                    }
                    self.mark(mark, lane: lane(runs.count))
                        .anchorPreference(key: Spots.self, value: .bounds) { [.mark(index): $0] }
                }
            }
            .overlayPreferenceValue(Spots.self) { spots in
                GeometryReader { space in
                    strips(runs, next.marks, spots.mapValues { space[$0] }, at: now)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("up-next")
    }

    /// Where the words begin, right of the times and the strips.
    private func start(_ runs: Int) -> Double { margin + clockWidth + 8 + lane(runs) + 6 }

    private func line(_ lane: Double) -> some View {
        Divider().padding(.leading, margin + clockWidth + 14 + lane)
    }

    private func row(_ run: UpNext.Run, lane: Double, at now: Date) -> some View {
        let end = Lindy.end(since: run.since, now: now)
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 10))
        return Button { open(run.id) } label: {
            HStack(spacing: 0) {
                time(Text(run.since.howLong(until: now)))
                Color.clear.frame(width: lane + 14, height: 1)
                    .anchorPreference(key: Spots.self, value: .bounds) { [.run(run.id): $0] }
                // Large words need all the room.
                if !typeSize.isAccessibilitySize {
                    ThreadTile(id: run.id, name: run.name, side: 24).padding(.trailing, 10)
                }
                layout {
                    Text(run.name).foregroundStyle(Shade.words)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(end.map { "~\($0.when(from: now, hasClock: false))" } ?? "Soon")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Shade.softWords)
                        .fixedSize()
                }
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
            .padding(.leading, margin)
            .padding(.trailing, 16)
            .frame(minHeight: InboxSize.target + 6)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            "\(run.name), \(Word.working.lowercased()) for \(run.since.howLong(until: now)), "
                + (end.map { "maybe done around \($0.when(from: now, in: .sentence, hasClock: false))" } ?? "just started"))
        .accessibilityIdentifier("up-next-run")
        .readiesThread(run.id)
    }

    private func more(_ others: [UpNext.Run], lane: Double) -> some View {
        Button { places.choose(.work) } label: {
            TileLine(threads: others.map { .init(id: $0.id, name: $0.name) })
                .padding(.leading, margin + clockWidth + 14 + lane)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, minHeight: InboxSize.target, alignment: .leading)
                .contentShape(.rect)
                .lightsUp(in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(others.count == 1 ? "1 other" : "\(others.count) others")
        .accessibilityHint("Shows them in Work")
        .accessibilityIdentifier("up-next-others")
    }

    @ViewBuilder
    private func mark(_ mark: UpNext.Mark, lane: Double) -> some View {
        let clock = mark.date.when(from: mark.date)
        HStack(spacing: 0) {
            switch mark.kind {
            case .automation(let item):
                time(Text(clock).bold().foregroundStyle(Shade.words)).padding(.leading, margin)
                Color.clear.frame(width: lane + 14, height: 1)
                automation(item, at: clock)
            case .waking(let sleepers):
                time(Text(clock)).padding(.leading, margin)
                Color.clear.frame(width: lane + 14, height: 1)
                waking(sleepers, by: clock)
            case .returning(let things):
                time(Text(clock).bold().foregroundStyle(Shade.words)).padding(.leading, margin)
                Color.clear.frame(width: lane + 14, height: 1)
                returning(things, at: mark.date)
            }
        }
    }

    private func automation(_ item: Agenda.Item, at clock: String) -> some View {
        let thread = item.threadID.flatMap(board.anyThread)
        let place = thread?.title.withoutCoordinator ?? item.projectName
        let name = board.told(item.name)
        return Button { item.threadID.map(open) } label: {
            HStack(spacing: 12) {
                // Large words need all the room.
                if !typeSize.isAccessibilitySize {
                    let sign = TileSign(symbol: Agenda.symbol)
                    if let thread {
                        ThreadTile(id: thread.id, name: thread.title, side: 30, sign: sign)
                    } else {
                        EventDisc(sign: sign)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).foregroundStyle(Shade.words).learnsNames(in: item.name)
                    Text(place).font(.subheadline).foregroundStyle(Shade.softWords)
                }
            }
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: InboxSize.target + 8, alignment: .leading)
            .background(Shade.paper, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16))
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        // One that begins a thread of its own leads nowhere yet, nor does one whose thread is gone.
        .allowsHitTesting(thread != nil)
        .accessibilityRemoveTraits(thread == nil ? .isButton : [])
        .task(id: board.hasLoaded && thread == nil ? item.threadID : nil) {
            if let id = item.threadID { board.readThreads([id]) }
        }
        .accessibilityLabel("\(name), \(place), at \(clock)")
        .accessibilityIdentifier("up-next-automation")
    }

    private func waking(_ sleepers: [UpNext.Sleeper], by clock: String) -> some View {
        Button {
            if sleepers.count == 1, let one = sleepers.first { open(one.id) } else { places.search(.snoozed) }
        } label: {
            HStack(spacing: 10) {
                if sleepers.count > 1 {
                    TileLine(threads: sleepers)
                } else if let one = sleepers.first {
                    // Large words need all the room.
                    if !typeSize.isAccessibilitySize {
                        ThreadTile(id: one.id, name: one.name, side: TileLine.side)
                    }
                    Text(one.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let snooze = sleepers.first.flatMap({ board.decisions?.snoozes[$0.id] }) {
                    ProgressRing(sign: .snooze(since: snooze.since, until: snooze.until))
                }
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 16)
            .frame(minHeight: InboxSize.target)
            .contentShape(.rect(cornerRadius: 16))
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(sleepers.map(\.name).formatted()) \(sleepers.count == 1 ? "wakes" : "wake") by \(clock)")
        .accessibilityIdentifier("up-next-waking")
    }

    /// What the person put off alone. It leads to all of it, where one has it back sooner.
    private func returning(_ things: [Attention.PutOff], at date: Date) -> some View {
        Button { focus.sheet = .later } label: {
            HStack(spacing: 12) {
                if things.count > 1 {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(Self.parts(of: things)).bold().foregroundStyle(Shade.words)
                        TileLine(threads: Self.threads(of: things))
                    }
                    .padding(.vertical, 3)
                } else if let entry = things.first?.entry {
                    // Large words need all the room.
                    if !typeSize.isAccessibilitySize {
                        ThreadTile(
                            id: entry.paceID, name: entry.name, side: 30,
                            sign: TileSign(symbol: entry.kind.symbol, shade: entry.kind.shade))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.text).foregroundStyle(Shade.words)
                        Text(entry.name).font(.subheadline).foregroundStyle(Shade.softWords)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "moon.zzz").foregroundStyle(Shade.softWords)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: InboxSize.target + 8, alignment: .leading)
            .background(Shade.paper, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16))
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(SnoozedLine.decisions(things.count)) until \(date.when(from: .now, in: .sentence)): "
                + things.map(\.entry.text).formatted())
        .accessibilityIdentifier("up-next-returning")
    }

    /// "1 question, For you 3"
    private static func parts(of things: [Attention.PutOff]) -> String {
        let ranks = things.map(\.entry.rank)
        let (questions, steps) = (ranks.count { $0 < 3 }, ranks.count { $0 == 3 })
        return Word.parts(questions: questions, steps: steps, loose: ranks.count - questions - steps)
            .joined(separator: ", ")
    }

    /// Each once, the one with the most urgent first.
    private static func threads(of things: [Attention.PutOff]) -> [UpNext.Sleeper] {
        var seen: Set<String> = []
        return things.map(\.entry).filter { seen.insert($0.paceID).inserted }
            .map { .init(id: $0.paceID, name: $0.name) }
    }

    private func time(_ text: Text) -> some View {
        text.font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Shade.softWords)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: clockWidth, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func open(_ id: String) {
        guard let profile = model.activeProfileID, let thread = board.anyThread(id) else { return }
        places.open(ThreadReference(profileID: profile, threadID: id, projectID: thread.projectID))
    }

    // MARK: - The strips

    private func strips(
        _ runs: [UpNext.Run], _ marks: [UpNext.Mark], _ spots: [Spot: CGRect], at now: Date
    ) -> some View {
        let nowY = Double(spots[.now]?.maxY ?? 0)
        var points = [TimeScale.Point(y: nowY, date: now)]
        var end = nowY - 10
        for (index, mark) in marks.enumerated() {
            guard let spot = spots[.mark(index)] else { continue }
            points.append(.init(y: spot.midY, date: mark.date))
            end = spot.maxY
        }
        let scale = TimeScale(points: points)
        let bottom = end
        return ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
            if let spot = spots[.run(run.id)] {
                let top = Double(spot.midY) - strip
                Strip(
                    since: run.since, now: now, scale: scale, top: top,
                    bottom: max(bottom, top + strip),
                    shade: (board.colours(of: run.id) ?? SkyColours(hue: 230)).strip
                )
                .frame(width: strip)
                .offset(x: spot.minX + 6 + Double(index) * pitch, y: top)
            }
        }
    }
}

/// As the page goes down, so does time: it's known at each mark, and even in between.
private struct TimeScale {
    struct Point {
        let y: Double
        let date: Date
    }
    let points: [Point]

    func date(at y: Double) -> Date {
        guard let next = points.firstIndex(where: { $0.y >= y }) else { return points[points.count - 1].date }
        guard next > 0 else { return points[0].date }
        let (above, below) = (points[next - 1], points[next])
        let share = (y - above.y) / (below.y - above.y)
        return above.date + below.date.timeIntervalSince(above.date) * share
    }
}

/// How likely a thread is still at work, all the way down.
private struct Strip: View {
    @Environment(\.self) private var environment
    let since: Date
    let now: Date
    let scale: TimeScale
    let top: Double
    let bottom: Double
    let shade: Shade

    private static let steps = 40

    var body: some View {
        Capsule()
            .fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .frame(height: bottom - top)
    }

    private var stops: [Gradient.Stop] {
        let colour = shade.resolve(in: environment)
        return (0...Self.steps).map { step in
            let place = Double(step) / Double(Self.steps)
            let date = scale.date(at: top + (bottom - top) * place)
            // The last bit of a chance would only look like dirt.
            let shown = max(0, Lindy.chance(since: since, now: now, at: date) - 0.03) / 0.97
            return .init(color: colour.opacity(shown), location: place)
        }
    }
}

/// The pictures of as many threads as fit, and how many more there are in a box of the same size.
private struct TileLine: View {
    static let side = 24.0
    private static let gap = 7.0
    private static let most = 12

    /// As a tile has it.
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    let threads: [UpNext.Sleeper]

    var body: some View {
        let side = (Self.side * min(scale, 1.6)).rounded()
        // Only as wide as they'd be: those that don't fit draw no pictures.
        ViewThatFits(in: .horizontal) {
            ForEach((1...max(1, min(Self.most, threads.count))).reversed(), id: \.self) { places in
                Color.clear
                    .frame(width: Double(places) * (side + Self.gap) - Self.gap, height: side)
                    .overlay(alignment: .leading) { line(places, side) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ places: Int, _ side: Double) -> some View {
        let shown = threads.count > places ? places - 1 : threads.count
        return HStack(spacing: Self.gap) {
            ForEach(threads.prefix(shown)) { ThreadTile(id: $0.id, name: $0.name, side: Self.side) }
            if shown < threads.count {
                Text("+\(threads.count - shown)")
                    .font(.system(size: side * 0.46, weight: .semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Shade.softWords)
                    .frame(width: side, height: side)
                    .background(Shade.hollow, in: .rect(cornerRadius: side * TileSign.corner, style: .continuous))
            }
        }
        .lineLimit(1)
    }
}

/// What goes on and what comes, below what waits.
struct AheadBelow: View {
    @Environment(AppPlaces.self) private var places
    let focus: InboxFocus
    var place = UpNextView.Place.below

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            UpNextView(focus: focus, place: place)
            // Beside a list, that has it.
            if places.isStacked || place == .alone { SnoozedLine(focus: focus, hasTimeline: true) }
        }
    }
}

private enum Spot: Hashable {
    /// All rows of what's at work, below which the future begins.
    case now
    case run(String)
    case mark(Int)
}

private struct Spots: PreferenceKey {
    static var defaultValue: [Spot: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [Spot: Anchor<CGRect>], nextValue: () -> [Spot: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}
