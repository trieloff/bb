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

        var what: String {
            guard let card = state.card, let entry else { return "" }
            if state.isUnsent == true { return "Not sent" }
            if let things = card.things { return Attention.Stop.things(things) }
            return entry.text
        }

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

    /// The words and the counts on all lines.
    struct LockedFlock: View {
        let news: FlockNews

        static let ground = Shade(Color(hex: 0xF9F9FB), dark: Color(hex: 0x14161D))

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                if news.isOld {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").accessibilityHidden(true)
                        Text(news.heard)
                    }
                    .font(news.hasCard ? .subheadline : .headline)
                    .foregroundStyle(Shade.softWords)
                    .lineLimit(1)
                }
                if news.hasCard {
                    FlockWords(news: news)
                } else if !news.isOld {
                    CalmWords(news: news)
                }
                Spacer(minLength: 0)
                FlockCounts(news: news)
            }
            .foregroundStyle(Shade.words)
            .padding(.top, news.isOld && news.hasCard ? 8 : 12)
            .padding(.bottom, 13)
            .padding(.horizontal, 16)
            // iOS cuts off what's higher than 160 points.
            .frame(height: news.hasCard ? 160 : 132)
            .background { FlockField(news: news) }
            .clipped()
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    /// Nothing to answer.
    private struct CalmWords: View {
        let news: FlockNews

        var body: some View {
            HStack(spacing: 6) {
                Image(systemName: news.symbol).foregroundStyle(news.shade)
                    .accessibilityHidden(true)
                Text(news.headline)
                Spacer(minLength: 8)
                Text(news.work).font(.callout).foregroundStyle(Shade.softWords)
            }
            .font(.headline)
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }

    /// Who wants what, and the suggestion as the one button. Or what was answered, and the
    /// way back.
    struct FlockWords: View {
        let news: FlockNews
        var hasSign = true

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    if news.undo == nil, let since = news.stuckSince {
                        headline { SinceText(date: since).foregroundStyle(Shade.softWords) }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            headline { held.foregroundStyle(Shade.softWords) }
                            headline { EmptyView() }
                        }
                    }
                    Text(news.undo == nil ? news.what : news.next)
                        .lineLimit(news.isOld ? 1 : 2)
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                FlockButton(news: news)
            }
        }

        private func headline(@ViewBuilder _ more: () -> some View) -> some View {
            HStack(spacing: 6) {
                if hasSign {
                    Image(systemName: news.symbol).font(.headline).foregroundStyle(news.shade)
                        .accessibilityHidden(true)
                }
                // Only what fits is taken, so this shrinks the last one alone.
                Text(news.headline).font(.headline).minimumScaleFactor(0.8)
                more()
            }
            .lineLimit(1)
        }

        @ViewBuilder private var held: some View {
            if news.undo == nil, let held = news.held { Text(held) }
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
        /// On the watch, where the rest of the card opens the app.
        var isSmall = false

        /// From here on it takes two lines.
        private static let short = 12
        private static let low = 27.0

        /// Whether it does something right there.
        static func isThere(_ news: FlockNews) -> Bool {
            news.undo != nil || news.state.card?.choice != nil
        }

        var body: some View {
            Group {
                if let undo = news.undo {
                    Button(intent: TakeBackFromFlock(undo.answer)) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(style(.plain, isMain: false, height: 36))
                } else if let (choice, answer) = news.state.card?.choice {
                    Button(intent: AnswerFromFlock(answer, saying: receipt(choice))) {
                        HStack(spacing: 6) {
                            Swatch(code: choice.swatch)
                            title(choice)
                        }
                    }
                    .buttonStyle(style(news.tone, isMain: true, height: isLong(choice) ? 43 : 36))
                } else if let entry = news.entry {
                    Link(destination: AppLink.inbox(entry)) { Text(opens(entry)) }
                        .buttonStyle(style(news.tone, isMain: true, height: 36))
                }
            }
            .frame(maxWidth: isSmall ? .infinity : 158, alignment: .trailing)
            .fixedSize(horizontal: !isSmall, vertical: false)
        }

        /// On the watch it takes no touch that's meant for the words above it.
        private func style(_ tone: Tone, isMain: Bool, height: Double) -> AttentionButtonStyle {
            isSmall
                ? AttentionButtonStyle(
                    tone: tone, isMain: isMain, height: Self.low, fillsWidth: true, reach: Self.low)
                : AttentionButtonStyle(
                    tone: tone, isMain: isMain, ground: isMain ? news.shade : nil, height: height)
        }

        private func title(_ choice: AttentionChoice) -> some View {
            let isLong = isLong(choice) && !isSmall
            return Text(words(choice))
                .font(isLong ? .subheadline.weight(.semibold) : .callout.weight(.semibold))
                .lineLimit(isLong ? 2 : 1)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(isSmall ? 0.8 : 1)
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
            Group {
                if !news.isOld, FlockButton.isThere(news) {
                    // The smallest watch has room for the question or for who asks.
                    ViewThatFits(in: .vertical) {
                        answerable(namesWho: true, lines: 2)
                        answerable(namesWho: false, lines: 2)
                        answerable(namesWho: false, lines: 1)
                    }
                } else {
                    ViewThatFits(in: .vertical) {
                        words(namesWho: true, lines: 2, line.frame(height: 24))
                        words(namesWho: true, lines: 2, EmptyView())
                    }
                    .padding(.top, 3)
                }
            }
            .font(.callout)
            .foregroundStyle(tone.words)
            .padding(.top, 5)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .background(tone.ground)
        }

        private func answerable(namesWho: Bool, lines: Int) -> some View {
            words(
                namesWho: namesWho || news.undo != nil, lines: lines,
                FlockButton(news: news, isSmall: true).padding(.horizontal, 6).padding(.bottom, 6))
        }

        private func words(namesWho: Bool, lines: Int, _ foot: some View) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: news.isOld ? "clock.arrow.circlepath" : news.symbol)
                            .foregroundStyle(tone == .plain && !news.isOld ? news.shade : tone.words)
                            .accessibilityHidden(true)
                        if namesWho {
                            Text(title).fontWeight(.bold).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 4)
                            more.font(.subheadline).foregroundStyle(tone.softWords)
                        } else {
                            Text(below).lineLimit(lines)
                            Spacer(minLength: 0)
                        }
                    }
                    if namesWho { Text(below).lineLimit(lines) }
                }
                .padding(.horizontal, 11)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 2)
                foot
            }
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

        private var below: String {
            if news.undo != nil { return news.next }
            if news.entry == nil { return news.work }
            return news.isOld ? news.headline : news.what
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
                    context.draw(line.pace, in: days, color.opacity(0.8), width: 2.4, fill: 0.3)
                    let end = min(max(line.pace.end(in: days.height), 9), size.height - 10)
                    let place = CGPoint(x: days.width + 13, y: end)
                    if news.undo != nil {
                        context.fill(
                            Path(ellipseIn: CGRect(x: place.x - 5, y: place.y - 5, width: 10, height: 10)),
                            with: .color(color))
                    } else {
                        context.draw(
                            Text(Image(systemName: news.symbol))
                                .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(color),
                            at: place)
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

    /// Beside the camera, how long it takes. Where nothing is known yet, what there is.
    struct IslandSign: View {
        let news: FlockNews
        @Environment(\.self) private var environment

        var body: some View {
            let isNarrow = environment.hasNarrowIsland
            Group {
                if news.lead == nil {
                    IslandSymbol(news: news)
                } else {
                    FlockCourse(news: news, isSign: true)
                }
            }
            .frame(width: isNarrow ? 26 : 34, height: isNarrow ? 19 : 23)
            .opacity(news.isOld ? 0.5 : 1)
        }
    }

    struct IslandSymbol: View {
        let news: FlockNews

        var body: some View {
            Image(systemName: news.isOld ? "clock.arrow.circlepath" : news.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(news.isOld ? Shade.softWords.dark : news.shade.dark)
                .accessibilityHidden(true)
        }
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

    /// Held open, how many work is beside the camera, and all else below.
    struct IslandWork: View {
        let news: FlockNews

        var body: some View {
            HStack(spacing: 5) {
                Circle().frame(width: 7, height: 7)
                Text(news.state.working, format: .number).font(.callout.bold()).monospacedDigit()
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .fixedSize()
            .foregroundStyle(
                news.isOld || news.state.working == 0 ? Shade.softWords.dark : Shade.going.dark)
            .accessibilityElement()
            .accessibilityLabel(news.work)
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

    /// Held open: the words, and the counts on the same line, only larger.
    struct IslandCard: View {
        let news: FlockNews

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                if news.isOld {
                    Text(news.heard).font(.subheadline).foregroundStyle(Shade.softWords)
                }
                if news.hasCard {
                    FlockWords(news: news, hasSign: false)
                } else if !news.isOld {
                    Text(news.headline).font(.headline)
                }
                FlockCounts(news: news)
                    .padding(.top, 27)
                    .background {
                        FlockCourse(news: news, foot: 18)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0.45),
                                        .init(color: .black.opacity(0.35), location: 0.8),
                                    ], startPoint: .top, endPoint: .bottom)
                            )
                            .opacity(news.isOld ? 0.5 : 1)
                    }
            }
            .foregroundStyle(Shade.words)
            .padding(.horizontal, 8)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .environment(\.colorScheme, .dark)
        }
    }
#endif
