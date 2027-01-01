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
            Date(timeIntervalSince1970: Double(state.asOf)).when(from: .now)
        }

        var work: String { Word.atWork(state.working) }

        var headline: String {
            if let undo { return undo.text }
            if entry?.kind == .loose { return forYou }
            return entry?.headline ?? (state.waiting > 0 ? Word.waiting(state.waiting) : Word.nothing)
        }

        /// "For you 2"
        private var forYou: String { Word.forYou(state.card?.things ?? 1) }

        var what: String {
            guard let entry else { return "" }
            if state.isUnsent == true { return "Not sent" }
            return entry.text
        }

        /// How many it holds up.
        var held: String? {
            guard let entry, entry.waiting > 0, state.isUnsent != true else { return nil }
            return entry.waiting == 1 ? "1 waits" : "\(entry.waiting) wait"
        }

        /// Since when it stands still.
        var stuckSince: Date? { entry?.kind == .stuck && state.isUnsent != true ? entry?.since : nil }

        var next: String {
            guard let entry else { return "Nothing left" }
            return entry.kind == .loose ? "Next: \(forYou)" : "\(entry.name) is next"
        }

        var tone: Tone { undo == nil ? entry?.kind.tone ?? .plain : .plain }
        var symbol: String {
            if undo != nil { return AttentionSymbol.calm }
            return entry?.kind.symbol
                ?? (state.waiting > 0 ? AttentionSymbol.queue : AttentionSymbol.calm)
        }
        var shade: Shade { undo == nil ? entry?.kind.shade ?? .going : .going }

        /// The thread's whose name the card has; nil for small things of several.
        var look: ThreadLook? {
            guard undo == nil, let entry, state.card?.things == nil else { return nil }
            return entry.shown
        }

        var link: URL {
            if let entry { return AppLink.inbox(entry) }
            return state.waiting > 0 ? AppLink.inbox : AppLink.projects
        }

        /// Whether something is asked, or was just answered.
        var hasCard: Bool { undo != nil || entry != nil }

        /// How many wait, where that stands first. Nil if none does, or if it's all there is to say.
        var number: Int? { hasCard && state.waiting > 0 ? state.waiting : nil }

        /// The number's colour. Once one is answered, it's about the next.
        var numberShade: Shade {
            if isOld { return .softWords }
            return (undo == nil ? shade : .asking).inWriting
        }

        /// The sign of what there is, or of how long nothing was heard.
        var sign: String { isOld ? Self.clock : symbol }
        var signShade: Shade { isOld ? .softWords : shade }
        static let clock = "clock.arrow.trianglehead.counterclockwise.rotate.90"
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
                LockedFlock(news: news, isFullscreen: environment.isActivityFullscreen)
                    .activityBackgroundTint(
                        environment.isActivityFullscreen
                            ? .black : LockedFlock.ground.resolve(in: environment))
                    .activitySystemActionForegroundColor(Shade.words.resolve(in: environment))
                    .widgetURL(news.link)
            }
        }
    }

    /// How many wait, as large as a score, and beside it what the first is about. Below are the
    /// counts, and at the foot the week's water from edge to edge. A tap anywhere opens the first.
    struct LockedFlock: View {
        let news: FlockNews
        /// In StandBy it's twice as large, black all around, and read from across the room.
        var isFullscreen = false

        static let ground = Shade(Color(hex: 0xF9F9FB), dark: Color(hex: 0x14161D))
        /// As notifications have it.
        private static let margin = 14.0
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if news.hasCard {
                        HStack(spacing: 14) {
                            FlockNumber(news: news, isFullscreen: isFullscreen)
                            VStack(alignment: .leading, spacing: 3) {
                                FlockAsker(news: news)
                                FlockQuestion(news: news)
                            }
                        }
                    } else {
                        CalmWords(news: news, isFullscreen: isFullscreen)
                    }
                    FlockCounts(news: news).padding(.top, 8)
                }
                .padding(.horizontal, Self.margin)
                if let layers = news.state.layers {
                    FlockWater(news: news, layers: layers)
                        .frame(height: height)
                        // Water may not end at an edge that isn't there.
                        .clipShape(.rect(cornerRadius: isFullscreen ? 8 : 0))
                        .padding(.horizontal, isFullscreen ? Self.margin : 0)
                        .padding(.top, 6)
                }
            }
            .foregroundStyle(Shade.words)
            .padding(.top, 12)
            .padding(.bottom, isFullscreen || news.state.layers == nil ? 12 : 0)
            // What's twice as large needs no larger words.
            .dynamicTypeSize(...(isFullscreen ? DynamicTypeSize.large : .xxLarge))
        }

        /// Of the water. iOS cuts off what's higher than 160 points, so larger words take theirs from it.
        private var height: Double {
            if isFullscreen { return 16 }
            if !news.hasCard { return 44 }
            return typeSize > .xLarge ? 26 : 34
        }
    }

    /// The week's water, as it was when the server was last heard of.
    private struct FlockWater: View {
        let news: FlockNews
        let layers: WaterLayers
        var tint: WaterTint?
        /// With the screen always on.
        @Environment(\.isLuminanceReduced) private var isDim

        var body: some View {
            LayeredWater(layers: layers, tint: tint)
                .opacity(news.isOld || isDim ? 0.5 : 1)
                .accessibilityElement()
                .accessibilityLabel(news.state.backlog.map { "\($0) open in all" } ?? "")
                .accessibilityHidden(news.state.backlog == nil)
        }
    }

    /// Nothing to answer.
    private struct CalmWords: View {
        let news: FlockNews
        var isFullscreen = false

        var body: some View {
            HStack(spacing: isFullscreen ? 16 : 10) {
                Image(systemName: news.sign)
                    .font(isFullscreen ? .system(size: 64, weight: .semibold) : .title.weight(.semibold))
                    .signed(in: news.signShade)
                    .accessibilityHidden(true)
                Text(news.isOld ? news.heard : news.headline)
                    .font(isFullscreen ? .title.weight(.semibold) : .title3.weight(.semibold))
                    .foregroundStyle(news.isOld ? .softWords : Shade.words)
                    .accessibilityLabel(news.isOld ? "Last heard \(news.heard)" : news.headline)
            }
            .lineLimit(1)
        }
    }

    /// How many wait, below their sign, as a team's name is above its score. Once the last is
    /// answered, a tick.
    private struct FlockNumber: View {
        let news: FlockNews
        let isFullscreen: Bool
        @ScaledMetric(relativeTo: .title) private var scale = 1.0

        var body: some View {
            if let number = news.number {
                // Of three digits each is smaller, or there'd be no room for the words.
                let size = (isFullscreen ? 84.0 : 46) * (number > 99 ? 0.7 : 1) * scale
                VStack(spacing: isFullscreen ? 5 : 3) {
                    Image(systemName: AttentionSymbol.queue)
                        .font(isFullscreen ? .title3.weight(.semibold) : .footnote.weight(.semibold))
                    Text(number, format: .number)
                        .font(.system(size: size, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        // As high as the digits are, without the room a line has around them.
                        .frame(height: size * 0.72)
                }
                .fixedSize()
                .frame(minWidth: 42)
                .foregroundStyle(news.numberShade)
                .accessibilityElement()
                .accessibilityLabel(Word.waiting(number))
            } else {
                Image(systemName: news.sign)
                    .font(.system(size: isFullscreen ? 64 : 34, weight: .semibold))
                    .signed(in: news.signShade)
                    .frame(minWidth: 42)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Who wants what, or what was answered. At the end is how long it stands still, or when the
    /// server was last heard of.
    private struct FlockAsker: View {
        let news: FlockNews

        var body: some View {
            HStack(spacing: 6) {
                FlockTile(news: news, side: 20)
                Text(news.asker)
                    .foregroundStyle(news.tone == .red && !news.isOld ? Shade.alarming : .softWords)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
                    .accessibilityLabel(news.headline)
                Spacer(minLength: 4)
                FlockTime(news: news)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }

    extension FlockNews {
        /// The headline without a number of its own, as it's beside one.
        fileprivate var asker: String { undo == nil && entry?.kind == .loose ? Word.forYou : headline }

        /// Whether there's a time to tell, rather than who asks.
        fileprivate var hasTime: Bool { isOld || stuckSince != nil }

        /// That time for VoiceOver, for which nothing counts on.
        fileprivate var spokenTime: String? {
            if isOld { return "Last heard \(heard)" }
            return stuckSince.map { "since \($0.when(from: .now, in: .sentence))" }
        }
    }

    /// The thread's picture with the sign of what it wants, or that sign alone.
    private struct FlockTile: View {
        let news: FlockNews
        let side: Double

        var body: some View {
            if let look = news.look {
                LookTile(look: look, side: side, sign: .init(symbol: news.symbol, shade: news.shade))
                    .padding(.trailing, 4)
            } else {
                Image(systemName: news.symbol).font(.headline).signed(in: news.shade).accessibilityHidden(true)
            }
        }
    }

    private struct FlockTime: View {
        let news: FlockNews

        var body: some View {
            Group {
                if news.isOld {
                    HStack(spacing: 4) {
                        Image(systemName: FlockNews.clock).imageScale(.small).accessibilityHidden(true)
                        Text(news.heard)
                    }
                    .fixedSize()
                } else if let since = news.stuckSince {
                    // iOS draws text that counts on by itself, at times in the colour for light on a
                    // dark card. So it's only the shape, and the colour lies behind.
                    HowLong(since: since, alignment: .trailing)
                        .opacity(0)
                        .overlay {
                            Rectangle().fill(Shade.softWords)
                                .mask { HowLong(since: since, alignment: .trailing) }
                        }
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Shade.softWords)
            // VoiceOver finds no text that can't be seen.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(news.spokenTime ?? "")
            .accessibilityHidden(!news.hasTime)
        }
    }

    /// What it's about, or who is next.
    private struct FlockQuestion: View {
        let news: FlockNews

        var body: some View {
            Text(news.undo == nil ? news.what : news.next)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(news.isOld ? .softWords : Shade.words)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// What there is of everything, as large as it fits. What the server doesn't know isn't there,
    /// and how many wait is only where that isn't the large number.
    struct FlockCounts: View {
        let news: FlockNews

        private struct Count: Identifiable {
            let id: String
            let image: Image
            let value: Int
            var shade: Shade?
        }

        private var counts: [Count] {
            let state = news.state
            let known: [(String, Image, Int?, Shade?)] = [
                ("waiting", Image(systemName: AttentionSymbol.queue), news.number == nil ? state.waiting : nil, nil),
                ("at work", Image(systemName: "gearshape.fill"), state.working, nil),
                ("failing", Image(systemName: ChecksSign.failed.symbol), state.failing, ChecksSign.failed.shade),
                ("open", Image(GitHubSign.pull), state.open, nil),
                ("in draft", Image(GitHubSign.pullDraft), state.draft, nil),
                ("issues", Image(GitHubSign.issue), state.issues, nil),
            ]
            return known.compactMap { id, image, value, shade in
                value.map { Count(id: id, image: image, value: $0, shade: $0 == 0 ? nil : shade) }
            }
        }

        var body: some View {
            ViewThatFits(in: .horizontal) {
                row(.callout, .footnote)
                row(.subheadline, .caption)
                row(.footnote, .caption2)
                row(.footnote, .caption2).dynamicTypeSize(...DynamicTypeSize.large)
            }
            .frame(minHeight: 18)
            .opacity(news.isOld ? 0.6 : 1)
            .accessibilityElement()
            .accessibilityLabel(counts.map { "\($0.value) \($0.id)" }.formatted(.list(type: .and)))
        }

        private func row(_ font: Font, _ sign: Font) -> some View {
            HStack(spacing: 0) {
                ForEach(counts) { count in
                    if count.id != counts.first?.id { Spacer(minLength: 7) }
                    HStack(spacing: 3) {
                        count.image
                            .font(sign.weight(.semibold))
                            .foregroundStyle(count.shade ?? .softWords)
                        Text(count.value, format: .number)
                            .foregroundStyle(count.shade ?? (count.value == 0 ? .softWords : .words))
                    }
                    .fixedSize()
                }
                if counts.count == 1 { Spacer(minLength: 0) }
            }
            .font(font.weight(.semibold))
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
                        if !news.isOld, tone == .plain, let layers = news.state.layers {
                            words(
                                namesWho: true, lines: 1,
                                LayeredWater(layers: layers, tail: 12).frame(minHeight: 24, maxHeight: 40))
                        }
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
                FlockButton(news: news).padding(.horizontal, 6).padding(.bottom, 6))
        }

        private func words(namesWho: Bool, lines: Int, _ foot: some View) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if !news.isOld, let look = news.look {
                            LookTile(look: look, side: 18, sign: .init(symbol: news.symbol, shade: news.shade))
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                                .padding(.trailing, 4)
                        } else {
                            Image(systemName: news.sign)
                                .signed(in: tone == .plain && !news.isOld ? news.shade : tone.words)
                                .accessibilityHidden(true)
                        }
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
                HowLong(since: since, alignment: .trailing)
            } else if let held = news.held {
                Text(held).fixedSize()
            }
        }

        private var below: String {
            if news.undo != nil { return news.next }
            if news.entry == nil { return news.work }
            return news.isOld ? news.headline : news.what
        }

    }

    /// The suggestion or Undo, on the watch. The rest of the card opens the app.
    private struct FlockButton: View {
        let news: FlockNews

        private static let height = 27.0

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
                    .buttonStyle(style(.plain, isMain: false))
                } else if let (choice, answer) = news.state.card?.choice {
                    Button(intent: AnswerFromFlock(answer, saying: receipt(choice))) {
                        HStack(spacing: 6) {
                            Swatch(code: choice.swatch)
                            Text((choice.short ?? choice.title).withoutColorCode)
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .buttonStyle(style(news.tone, isMain: true))
                }
            }
            .colours(of: news.entry?.asker.colours)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }

        /// It takes no touch that's meant for the words above it.
        private func style(_ tone: Tone, isMain: Bool) -> AttentionButtonStyle {
            AttentionButtonStyle(
                tone: tone, isMain: isMain, height: Self.height, fillsWidth: true, reach: Self.height)
        }

        private func receipt(_ choice: AttentionChoice) -> String {
            let label = choice.title.withoutColorCode
            return news.entry?.kind == .question && label.count <= 18
                ? "\(label) sent" : choice.receipt
        }
    }

    // MARK: - Dynamic Island

    extension EnvironmentValues {
        /// On an iPhone Duo, or on any iPhone held sideways.
        fileprivate var hasNarrowIsland: Bool {
            if #available(iOS 27, *) { isDynamicIslandLimitedInWidth } else { false }
        }
    }

    /// Beside the camera, a window on the water. Without any, what there is.
    struct IslandSign: View {
        let news: FlockNews
        @Environment(\.self) private var environment

        var body: some View {
            let isNarrow = environment.hasNarrowIsland
            Group {
                if let layers = news.state.layers {
                    LayeredWater(layers: layers, tint: .dark, tail: 2)
                        .background(.white.opacity(0.15))
                        .clipShape(.rect(cornerRadius: 6))
                } else {
                    IslandSymbol(news: news)
                }
            }
            .frame(width: isNarrow ? 26 : 34, height: isNarrow ? 19 : 23)
            .opacity(news.isOld ? 0.5 : 1)
        }
    }

    struct IslandSymbol: View {
        let news: FlockNews

        var body: some View {
            Image(systemName: news.sign)
                .font(.system(size: 19, weight: .semibold))
                .signed(in: news.isOld ? .softWords : news.shade)
                .environment(\.colorScheme, .dark)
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
                        .accessibilityLabel(Word.waiting(news.state.waiting))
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
                ? Shade.asking.dark : news.shade.inWriting.dark
        }
    }

    /// Held open, how many wait is left of the camera, or the sign that none does.
    struct IslandNumber: View {
        let news: FlockNews

        var body: some View {
            if let number = news.number {
                // There's no room above it here.
                HStack(spacing: 5) {
                    Image(systemName: AttentionSymbol.queue).font(.footnote.weight(.semibold))
                    Text(number, format: .number).font(.title.weight(.semibold)).monospacedDigit()
                }
                .dynamicTypeSize(...DynamicTypeSize.large)
                .fixedSize()
                .foregroundStyle(news.numberShade.dark)
                .accessibilityElement()
                .accessibilityLabel(Word.waiting(number))
            } else {
                IslandSymbol(news: news)
            }
        }
    }

    /// Right of the camera, who asks, or for how long it stands still.
    struct IslandAsker: View {
        let news: FlockNews

        var body: some View {
            HStack(spacing: 6) {
                // With nothing waiting, it's below, in place of the question.
                if news.hasTime, news.hasCard {
                    FlockTime(news: news)
                } else if news.undo == nil, news.entry != nil {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.softWords).lineLimit(1)
                }
                if news.undo == nil, news.entry != nil { FlockTile(news: news, side: 24) }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([news.headline, news.spokenTime].compactMap(\.self).joined(separator: ", "))
            .accessibilityHidden(news.entry == nil || news.undo != nil)
        }

        /// The sign says what it wants.
        private var name: String { news.state.card?.things == nil ? news.entry?.name ?? "" : Word.forYou }
    }

    /// Beside another app's: the count under its sign, or the sign of the only one, or
    /// of one that's stuck.
    struct IslandMinimal: View {
        let news: FlockNews

        var body: some View {
            VStack(spacing: -1) {
                Image(systemName: isCalm ? "circle.fill" : number == nil ? news.symbol : AttentionSymbol.queue)
                    .font(.system(size: isCalm ? 7 : number == nil ? 17 : 11, weight: .bold))
                    .signed(in: number == nil ? shade : shade.inWriting)
                if let number {
                    Text(number, format: .number).font(.system(size: 13, weight: .bold))
                }
            }
            .foregroundStyle(shade.inWriting)
            .environment(\.colorScheme, .dark)
            .accessibilityElement()
            .accessibilityLabel(isCalm ? news.work : "\(news.headline), \(Word.waiting(news.state.waiting))")
        }

        private var shade: Shade { news.isOld ? .softWords : news.shade }

        private var isCalm: Bool { news.undo == nil && news.state.waiting == 0 }

        private var number: Int? {
            if news.undo != nil || news.entry?.kind.tone == .red { return nil }
            return isCalm ? news.state.working : news.state.waiting > 1 ? news.state.waiting : nil
        }
    }

    /// Held open: what it's about, the counts, and the water at the foot of the island.
    struct IslandCard: View {
        let news: FlockNews

        /// What iOS leaves free around the rest.
        static let margin = 24.0

        var body: some View {
            let layers = news.state.layers
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    if let undo = news.undo {
                        Text(undo.text).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.softWords).lineLimit(1)
                    }
                    if news.hasCard {
                        FlockQuestion(news: news)
                    } else {
                        Text(news.isOld ? news.heard : news.headline).font(.headline).lineLimit(1)
                            .foregroundStyle(news.isOld ? .softWords : Shade.words)
                    }
                    FlockCounts(news: news).padding(.top, 6)
                }
                .padding(.horizontal, Self.margin)
                .padding(.bottom, layers == nil ? 16 : 6)
                if let layers { FlockWater(news: news, layers: layers, tint: .dark).frame(height: 28) }
            }
            .foregroundStyle(Shade.words)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .environment(\.colorScheme, .dark)
        }
    }
#endif
