#if os(iOS) && !targetEnvironment(macCatalyst)
    import AppIntents
    import SwiftUI
    import WidgetKit

    /// What there is to show now. The app compiles these views as well, only for its
    /// tests to look at them.
    struct FlockNews: Equatable {
        let state: FlockState
        /// The answer that can be taken back.
        let undo: FlockState.Undo?
        /// Whether the server hasn't been heard of for a while.
        let isOld: Bool
        let entry: Attention.Entry?

        init(_ state: FlockState, isStale: Bool) {
            self.state = state
            // What can't be taken back any more makes room for the next card.
            undo = isStale ? nil : state.undo
            isOld = isStale && state.undo == nil
            entry = state.card?.entry
        }

        var heard: String {
            let time = Date(timeIntervalSince1970: Double(state.asOf))
            return "Last heard \(time.formatted(date: .omitted, time: .shortened))"
        }

        var work: String { state.working == 0 ? "Nobody at work" : "\(state.working) at work" }

        var headline: String {
            if let undo { return undo.text }
            return entry?.headline ?? (state.waiting > 0 ? "\(state.waiting) for you" : "Nothing for you")
        }

        /// "1 of 4", if there are more.
        var place: String? {
            undo == nil && entry != nil && state.waiting > 1 ? "1 of \(state.waiting)" : nil
        }

        var what: String {
            guard let card = state.card, let entry else { return "" }
            if state.isUnsent == true { return "Not sent" }
            if let things = card.things { return Attention.Stop.things(things) }
            return entry.text
        }

        /// Between what it's about and what follows; a question has its own mark.
        var pause: String { what.last.map { "?!.…".contains($0) } == true ? " " : ", " }

        /// How many it holds up.
        var held: String? {
            guard let entry, entry.waiting > 0, state.isUnsent != true else { return nil }
            return entry.waiting == 1 ? "1 waits" : "\(entry.waiting) wait"
        }

        /// Since when it stands still.
        var stuckSince: Date? { entry?.kind == .stuck && state.isUnsent != true ? entry?.since : nil }

        var next: String { entry.map { "\($0.kind == .loose ? "Yours" : $0.name) is next" } ?? "Nothing left" }

        var tone: Tone { undo == nil ? entry?.kind.tone ?? .plain : .plain }
        var symbol: String {
            if undo != nil { return AttentionSymbol.calm }
            return entry?.kind.symbol
                ?? (state.waiting > 0 ? AttentionSymbol.queue : AttentionSymbol.calm)
        }
        var shade: Shade { undo == nil ? entry?.kind.shade ?? .going : .going }

        var link: URL {
            if let entry { return AppLink.inbox(entry) }
            return state.waiting > 0 ? AppLink.inbox : AppLink.projects
        }

        /// The line that stands out, and in which colour.
        var front: (mark: Int, shade: Shade)? {
            if let undo { return undo.line.map { ($0, .going) } }
            return state.asking.map { ($0, shade) }
        }
    }

    // MARK: - Lock Screen

    /// The Lock Screen's, or the small one for the watch and the car.
    struct FlockPlace: View {
        let news: FlockNews
        @Environment(\.self) private var environment

        var body: some View {
            if environment.activityFamily == .small {
                SmallFlock(news: news)
                    .activityBackgroundTint(news.smallTone.ground.resolve(in: environment))
                    .widgetURL(news.link)
            } else {
                LockedFlock(news: news)
                    .activityBackgroundTint(
                        environment.isActivityFullscreen
                            ? .black : LockedFlock.ground.resolve(in: environment))
                    .activitySystemActionForegroundColor(Shade.words.resolve(in: environment))
                    .widgetURL(news.link)
            }
        }
    }

    struct LockedFlock: View {
        let news: FlockNews
        /// iOS cuts off what's higher than 160 points, so larger words take their room
        /// from the lines.
        @ScaledMetric(relativeTo: .headline) private var scale = 1.0

        static let ground = Shade(Color(hex: 0xF9F9FB), dark: Color(hex: 0x1C1D24))
        private static let words = 62.0

        var body: some View {
            VStack(spacing: 5) {
                if news.isOld || !hasCard { header }
                if hasCard { FlockCard(news: news).padding(.horizontal, -8) }
                FlockField(news: news, height: height)
                FlockCounts(news: news)
            }
            .foregroundStyle(Shade.words)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .padding(.horizontal, 16)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }

        private var hasCard: Bool { news.undo != nil || news.entry != nil }

        private var height: Double {
            let room = hasCard ? (news.isOld ? 32.0 : 56) : 82
            return max(16, room - Self.words * (scale - 1))
        }

        private var header: some View {
            HStack(spacing: 6) {
                Image(systemName: news.isOld ? "clock.arrow.circlepath" : news.symbol)
                    .foregroundStyle(news.isOld ? .softWords : news.shade)
                    .accessibilityHidden(true)
                Text(news.isOld ? news.heard : news.headline)
                Spacer(minLength: 8)
                if !news.isOld {
                    Text(news.work).font(.callout).foregroundStyle(Shade.softWords)
                }
            }
            .font(hasCard ? .subheadline.weight(.semibold) : .headline)
            .lineLimit(1)
            .frame(minHeight: hasCard ? 18 : 22)
            .padding(.top, hasCard ? 0 : 6)
            .accessibilityElement(children: .combine)
        }
    }

    /// Who wants what in two lines, and the suggestion as the one button. Or what was
    /// answered, and the way back.
    struct FlockCard: View {
        let news: FlockNews

        var body: some View {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    ViewThatFits(in: .horizontal) {
                        headline(news.place)
                        headline(nil)
                    }
                    if news.undo == nil { FlockWhat(news: news) } else { Text(news.next) }
                }
                .font(.callout)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                FlockButton(news: news)
            }
            .foregroundStyle(tone.words)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 52)
            .background(
                news.tone == .plain ? .hollow : tone.ground, in: .rect(cornerRadius: 18, style: .continuous))
        }

        private func headline(_ place: String?) -> some View {
            HStack(spacing: 5) {
                Image(systemName: news.symbol)
                    .foregroundStyle(news.undo == nil && tone != .plain ? tone.words : news.shade)
                    .accessibilityHidden(true)
                // Only what fits is taken, so this shrinks the last one alone.
                Text(news.headline).font(.headline.bold()).minimumScaleFactor(0.8)
                if let place { Text(place).foregroundStyle(tone.softWords) }
            }
        }

        private var tone: Tone { news.tone }
    }

    /// What it's about, with who waits or since when. Of the two the text gives way.
    private struct FlockWhat: View {
        let news: FlockNews
        var showsMore = true

        var body: some View {
            HStack(spacing: 0) {
                Text(news.what)
                if showsMore, let held = news.held { Text(news.pause + held).fixedSize() }
                if showsMore, let since = news.stuckSince {
                    Text(news.pause).fixedSize()
                    SinceText(date: since)
                }
            }
        }
    }

    /// "48 min", which iOS keeps right by itself.
    ///
    /// Such a text wants all the room there is. Were it to say how much it needs, by
    /// `fixedSize`, iOS would draw nothing of the whole activity.
    private struct SinceText: View {
        let date: Date
        var alignment = Alignment.leading
        @ScaledMetric(relativeTo: .callout) private var width = 56.0

        var body: some View {
            Text(
                .currentDate,
                format: .offset(
                    to: date, allowedFields: [.day, .hour, .minute], maxFieldCount: 1, sign: .never)
            )
            // "min" where "minutes" doesn't fit.
            .textVariant(.sizeDependent)
            .monospacedDigit()
            .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
            .frame(width: width, alignment: alignment)
        }
    }

    struct FlockButton: View {
        let news: FlockNews

        /// From here on it takes two lines.
        private static let short = 12

        var body: some View {
            Group {
                if let undo = news.undo {
                    Button(intent: TakeBackFromFlock(undo.answer)) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(AttentionButtonStyle(tone: .plain))
                } else if let (choice, answer) = news.state.card?.choice {
                    Button(intent: AnswerFromFlock(answer, saying: receipt(choice))) {
                        HStack(spacing: 6) {
                            Swatch(code: choice.swatch)
                            title(choice)
                        }
                    }
                    .buttonStyle(
                        AttentionButtonStyle(
                            tone: news.tone, isMain: true, height: isLong(choice) ? 43 : 36))
                } else if let entry = news.entry {
                    Link(destination: AppLink.inbox(entry)) { Text(opens(entry)) }
                        .buttonStyle(AttentionButtonStyle(tone: news.tone, isMain: true))
                }
            }
            .frame(maxWidth: 158, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
        }

        private func title(_ choice: AttentionChoice) -> some View {
            let isLong = isLong(choice)
            return Text(words(choice))
                .font(isLong ? .subheadline.weight(.semibold) : .callout.weight(.semibold))
                .lineLimit(isLong ? 2 : 1)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // Two lines have no room to grow.
                .dynamicTypeSize(...(isLong ? DynamicTypeSize.large : .xxLarge))
        }

        private func words(_ choice: AttentionChoice) -> String {
            (choice.short ?? choice.title).withoutColorCode
        }

        private func isLong(_ choice: AttentionChoice) -> Bool {
            words(choice).count > Self.short
        }

        private func receipt(_ choice: AttentionChoice) -> String {
            let label = choice.title.withoutColorCode
            return news.entry?.kind == .question && label.count <= 18
                ? "\(label) sent" : choice.receipt
        }

        /// What only the app can do.
        private func opens(_ entry: Attention.Entry) -> String {
            if news.state.card?.things != nil { return "Open" }
            if let main = entry.mainChoice { return main.short ?? main.title }
            return entry.kind == .question ? "Answer" : "Open"
        }
    }

    /// What there is of everything. What the server doesn't know isn't there.
    struct FlockCounts: View {
        let news: FlockNews

        private struct Count: Identifiable {
            let id: String
            let symbol: String
            let value: Int
            var shade: Shade?
        }

        private var counts: [Count] {
            let state = news.state
            let known: [(String, String, Int?, Shade?)] = [
                ("waiting", AttentionSymbol.queue, state.waiting, .asking),
                ("failing", "xmark", state.failing, .alarming),
                ("open", "arrow.triangle.pull", state.open, nil),
                ("in draft", "circle.dashed", state.draft, nil),
                ("issues", "smallcircle.filled.circle", state.issues, nil),
            ]
            return known.compactMap { id, symbol, value, shade in
                value.map { Count(id: id, symbol: symbol, value: $0, shade: $0 == 0 ? nil : shade) }
            }
        }

        var body: some View {
            HStack(spacing: 0) {
                ForEach(counts) { count in
                    if count.id != counts.first?.id { Spacer(minLength: 4) }
                    HStack(spacing: 4) {
                        Image(systemName: count.symbol)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(count.shade ?? .softWords)
                        Text(count.value, format: .number)
                            .foregroundStyle(count.shade ?? (count.value == 0 ? .softWords : .words))
                    }
                    .fixedSize()
                }
                if counts.count == 1 { Spacer(minLength: 0) }
            }
            .font(.callout.weight(.semibold))
            .frame(minHeight: 18)
            .opacity(news.isOld ? 0.6 : 1)
            .accessibilityElement()
            .accessibilityLabel(counts.map { "\($0.value) \($0.id)" }.formatted(.list(type: .and)))
        }
    }

    // MARK: - The flock

    /// All lines, with those that want something in their colour. They end in signs,
    /// and those at work in green dots.
    ///
    /// All of it is drawn, as the widgets quit over a `GeometryReader` when iOS asks
    /// them for more sizes than it shows.
    struct FlockField: View {
        let news: FlockNews
        let height: Double
        var mark = 17.0
        @Environment(\.self) private var environment

        var body: some View {
            let lines = news.state.flock
            let loud = loud(among: lines)
            let margin = loud.contains(where: \.asks) ? mark + 4 : 5
            Flock(paces: lines.filter { line in !loud.contains { $0.mark == line.mark } }.map(\.pace))
                .opacity(loud.isEmpty ? 1 : 0.6)
                .padding(.trailing, margin)
                .overlay {
                    Canvas { context, size in
                        guard size.width > margin else { return }
                        let days = CGSize(width: size.width - margin, height: size.height)
                        for line in lines where line.state == .working && line.pace.hasLine {
                            let y = min(max(line.pace.end(in: days.height), 3), days.height - 3)
                            context.fill(
                                Path(ellipseIn: CGRect(x: days.width - 3, y: y - 3, width: 6, height: 6)),
                                with: .color(Shade.going.resolve(in: environment)))
                        }
                        for line in loud.reversed() {
                            context.draw(
                                line, in: days, shade(line).resolve(in: environment),
                                width: isFront(line) ? 2.8 : 1.7)
                        }
                        drawSigns(of: loud, days, &context)
                    }
                }
                .frame(height: height)
                .opacity(news.isOld ? 0.5 : 1)
                .accessibilityElement()
                .accessibilityLabel("\(lines.count) coordinators, \(news.work)")
        }

        /// As many as there's room for signs, the one on the card first. More in colour
        /// would only be a tangle.
        private func loud(among lines: [FlockState.Line]) -> [FlockState.Line] {
            let loud = lines.filter {
                $0.pace.hasLine && ($0.asks || (news.undo != nil && isFront($0)))
            }
            let sorted = loud.filter(isFront) + loud.filter { !isFront($0) }
            return Array(sorted.prefix(max(1, Int(height / mark))))
        }

        private func shade(_ line: FlockState.Line) -> Shade {
            if case .waiting(let kind) = line.state { kind.shade } else { .going }
        }

        private func isFront(_ line: FlockState.Line) -> Bool { Int(line.mark) == news.front?.mark }

        /// Each at the end of its line, and none over another.
        private func drawSigns(
            of lines: [FlockState.Line], _ days: CGSize, _ context: inout GraphicsContext
        ) {
            var signs = lines.compactMap { line -> (kind: Attention.Entry.Kind, y: Double)? in
                guard case .waiting(let kind) = line.state else { return nil }
                return (kind, line.pace.end(in: days.height))
            }.sorted { $0.y < $1.y }
            for index in signs.indices {
                let above = index == 0 ? mark / 2 : signs[index - 1].y + mark
                signs[index].y = max(signs[index].y, above)
            }
            for index in signs.indices.reversed() {
                let below =
                    index == signs.count - 1 ? days.height - mark / 2 : signs[index + 1].y - mark
                signs[index].y = min(signs[index].y, below)
            }
            for sign in signs {
                context.draw(
                    sign.kind.symbol, at: CGPoint(x: days.width + 4 + mark / 2, y: sign.y), mark * 0.82,
                    sign.kind.shade.resolve(in: environment))
            }
        }
    }

    extension FlockState.Line {
        /// Small things aren't about how the coordinator does.
        fileprivate var asks: Bool {
            guard case .waiting(let kind) = state else { return false }
            return kind != .loose
        }
    }

    extension GraphicsContext {
        /// The 14 days of one. Those of one that stands still end early, and dots follow.
        fileprivate func draw(
            _ line: FlockState.Line, in days: CGSize, _ color: Color, width: Double, fill: Double = 0
        ) {
            guard line.pace.hasLine else { return }
            let isStuck = line.state == .waiting(.stuck)
            let known = CGSize(width: days.width * (isStuck ? 0.75 : 1), height: days.height)
            let (curve, assumed) = line.pace.curve(in: known)
            let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            if fill > 0, let end = curve.currentPoint {
                var area = curve
                area.addLine(to: CGPoint(x: end.x, y: days.height))
                area.addLine(to: CGPoint(x: curve.boundingRect.minX, y: days.height))
                area.closeSubpath()
                self.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(fill), color.opacity(fill * 0.1)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: days.height)))
            }
            stroke(curve, with: .color(color), style: style)
            stroke(assumed, with: .color(color.opacity(0.3)), style: style)
            guard isStuck else { return }
            let y = line.pace.end(in: days.height)
            stroke(
                Path { $0.addLines([.init(x: known.width + 8, y: y), .init(x: days.width - 2, y: y)]) },
                with: .color(color),
                style: StrokeStyle(lineWidth: width + 0.4, lineCap: .round, dash: [0.1, 7]))
        }

        fileprivate func draw(_ symbol: String, at place: CGPoint, _ size: Double, _ color: Color) {
            draw(
                Text(Image(systemName: symbol)).font(.system(size: size, weight: .semibold))
                    .foregroundStyle(color),
                at: place)
        }
    }

    // MARK: - Watch and car

    extension FlockNews {
        fileprivate var smallTone: Tone { isOld ? .plain : tone }
    }

    /// The card alone, at 194 by 80 points.
    struct SmallFlock: View {
        let news: FlockNews
        @Environment(\.self) private var environment

        /// For the sign at the end of the line.
        private static let margin = 32.0

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: news.isOld ? "clock.arrow.circlepath" : news.symbol)
                        .foregroundStyle(tone == .plain && !news.isOld ? news.shade : tone.words)
                        .accessibilityHidden(true)
                    Text(title).fontWeight(.bold).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    more.font(.subheadline).foregroundStyle(tone.softWords)
                }
                .padding(.horizontal, 11)
                below
                Spacer(minLength: 0)
                line.frame(height: 24)
            }
            .font(.callout)
            .lineLimit(1)
            .foregroundStyle(tone.words)
            .padding(.top, 8)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .background(tone.ground)
            .accessibilityElement(children: .combine)
        }

        private var tone: Tone { news.smallTone }

        /// Beside how long or who waits, the sign and the colour say what it is.
        private var title: String {
            if news.isOld { return news.heard }
            if news.undo == nil, news.stuckSince != nil || news.held != nil, let entry = news.entry {
                return entry.name
            }
            return news.headline
        }

        @ViewBuilder private var more: some View {
            if news.isOld || news.undo != nil {
                EmptyView()
            } else if let since = news.stuckSince {
                SinceText(date: since, alignment: .trailing)
            } else if let held = news.held {
                Text(held).fixedSize()
            }
        }

        @ViewBuilder private var below: some View {
            Group {
                if news.undo != nil {
                    Text(news.next)
                } else if news.entry == nil {
                    Text(news.work)
                } else if news.isOld {
                    Text(news.headline)
                } else {
                    Text(news.what)
                }
            }
            .padding(.horizontal, 11)
        }

        @ViewBuilder private var line: some View {
            if !news.isOld, let front = news.front,
                let line = news.state.flock.first(where: { Int($0.mark) == front.mark }),
                line.pace.hasLine
            {
                Canvas { context, size in
                    let days = CGSize(width: size.width - Self.margin, height: size.height - 3)
                    guard days.width > 0 else { return }
                    let shade = tone == .plain ? front.shade : tone.words
                    let color = shade.resolve(in: environment)
                    context.draw(line, in: days, color.opacity(0.8), width: 2.4, fill: 0.3)
                    let end = min(max(line.pace.end(in: days.height), 9), size.height - 10)
                    let place = CGPoint(x: days.width + 13, y: end)
                    if news.undo != nil {
                        context.fill(
                            Path(ellipseIn: CGRect(x: place.x - 5, y: place.y - 5, width: 10, height: 10)),
                            with: .color(color))
                    } else {
                        context.draw(news.symbol, at: place, 15.5, color)
                    }
                }
            } else if tone == .plain {
                Flock(paces: news.state.paces)
            } else {
                Color.clear
            }
        }
    }

    // MARK: - Dynamic Island

    extension EnvironmentValues {
        /// On an iPhone Duo, or on any iPhone held sideways.
        fileprivate var hasNarrowIsland: Bool {
            if #available(iOS 27, *) { isDynamicIslandLimitedInWidth } else { false }
        }
    }

    /// Three of the flock's lines. The one in front has the colour of what it wants.
    struct IslandSign: View {
        let news: FlockNews

        private static let lines: [[Double]] = [
            [0.8, 0.9, 0.78, 0.92, 0.88], [0.55, 0.7, 0.6, 0.8, 0.66], [0.3, 0.5, 0.25, 0.3, 0.16],
        ]
        @Environment(\.self) private var environment
        private var isNarrow: Bool { environment.hasNarrowIsland }

        var body: some View {
            Canvas { context, size in
                for (index, line) in Self.lines.enumerated() {
                    let isFront = index == 2 && !isCalm
                    let color =
                        isFront ? news.shade.dark : isCalm ? Shade.going.dark : .white.opacity(0.55)
                    var points = line.enumerated().map {
                        CGPoint(
                            x: 1.5 + Double($0.offset) / 4 * (size.width - 3), y: $0.element * size.height)
                    }
                    let width = isFront ? 3.2 : 1.8
                    if isFront, news.stuckSince != nil, news.undo == nil {
                        points.removeLast(2)
                        let end = points[2]
                        context.stroke(
                            Path {
                                $0.addLines([
                                    .init(x: end.x + 5, y: end.y), .init(x: size.width - 1, y: end.y),
                                ])
                            }, with: .color(color),
                            style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.1, 5]))
                    }
                    context.stroke(
                        Path { $0.addLines(points) }, with: .color(color),
                        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: isNarrow ? 26 : 32, height: isNarrow ? 19 : 23)
            .opacity(news.isOld ? 0.5 : 1)
            .accessibilityHidden(true)
        }

        private var isCalm: Bool { news.undo == nil && news.entry == nil }
    }

    /// How many wait, or at work if none does.
    struct IslandCount: View {
        let news: FlockNews
        @Environment(\.self) private var environment
        private var isNarrow: Bool { environment.hasNarrowIsland }

        var body: some View {
            HStack(spacing: 3) {
                if news.undo != nil {
                    Image(systemName: AttentionSymbol.calm).accessibilityLabel(news.headline)
                } else if news.entry?.kind.tone == .red {
                    Image(systemName: news.symbol).accessibilityLabel(news.headline)
                } else if news.state.waiting > 0 {
                    if !isNarrow {
                        Image(systemName: AttentionSymbol.queue).imageScale(.small)
                            .accessibilityHidden(true)
                    }
                    Text(news.state.waiting, format: .number)
                        .accessibilityLabel("\(news.state.waiting) waiting")
                } else {
                    if !isNarrow { Circle().frame(width: 7, height: 7).accessibilityHidden(true) }
                    Text(news.state.working, format: .number).accessibilityLabel(news.work)
                }
            }
            .font(.callout.bold())
            .monospacedDigit()
            .dynamicTypeSize(...DynamicTypeSize.large)
            .fixedSize()
            .foregroundStyle(color)
        }

        private var color: Color {
            if news.isOld { return Shade.softWords.dark }
            return news.entry == nil && news.undo == nil && news.state.waiting > 0
                ? Shade.asking.dark : news.shade.dark
        }
    }

    /// Beside another app's: the count under its sign, or the sign of the only one, or
    /// of one that's stuck.
    struct IslandMinimal: View {
        let news: FlockNews

        var body: some View {
            VStack(spacing: -1) {
                Image(systemName: isCalm ? "circle.fill" : number == nil ? news.symbol : AttentionSymbol.queue)
                    .font(.system(size: isCalm ? 7 : number == nil ? 17 : 11, weight: .bold))
                if let number {
                    Text(number, format: .number).font(.system(size: 13, weight: .bold))
                }
            }
            .foregroundStyle(news.isOld ? Shade.softWords.dark : news.shade.dark)
            .accessibilityElement()
            .accessibilityLabel(isCalm ? news.work : "\(news.headline), \(news.state.waiting) waiting")
        }

        private var isCalm: Bool { news.undo == nil && news.state.waiting == 0 }

        private var number: Int? {
            if news.undo != nil || news.entry?.kind.tone == .red { return nil }
            return isCalm ? news.state.working : news.state.waiting > 1 ? news.state.waiting : nil
        }
    }

    /// Held open: the card and the counts.
    struct IslandCard: View {
        let news: FlockNews

        var body: some View {
            VStack(spacing: 8) {
                if news.isOld {
                    Label(news.heard, systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Shade.softWords)
                }
                if news.undo != nil || news.entry != nil {
                    FlockCard(news: news)
                } else if !news.isOld {
                    HStack {
                        Text(news.headline).font(.headline)
                        Spacer()
                        Text(news.work).font(.callout).foregroundStyle(Shade.softWords)
                    }
                    .padding(.horizontal, 8)
                }
                FlockCounts(news: news).padding(.horizontal, 8)
            }
            .foregroundStyle(Shade.words)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .environment(\.colorScheme, .dark)
        }
    }
#endif
