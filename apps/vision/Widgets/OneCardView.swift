import AppIntents
import SwiftUI
import WidgetKit

/// One card: who wants what, and the answers, or if nothing waits who's at work and what comes.
/// Beside it are the numbers. A tap leads to each in the app.
struct OneCardView: View {
    let entry: OneCardEntry
    var isWaterline = false

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.showsWidgetContainerBackground) private var hasGround
    @Environment(\.isLuminanceReduced) private var isDim
    #if !targetEnvironment(macCatalyst)
        @Environment(\.levelOfDetail) private var detail
    #endif

    var body: some View {
        Group {
            if isWaterline {
                WaterlineBody(entry: entry, size: size, look: look, reach: reach, margins: margins)
            } else {
                OneCardBody(entry: entry, size: size, look: look, reach: reach, margins: margins)
            }
        }
        // Each card takes the place of the last at once. Left to the system, the old
        // words stay on the new card's ground after a tap more often, in the Simulator.
        .id(entry.date)
        .transition(.identity)
        .containerBackground(for: .widget) { Rectangle().fill(OneCardFace.ground) }
        .widgetURL(isWaterline && !entry.face.isNotice ? AppLink.projects : entry.link)
    }

    private var size: OneCardBody.Size {
        switch family {
        case .systemSmall: .small
        case .systemLarge: .large
        default: .medium
        }
    }

    private var look: OneCardBody.Look { mode == .fullColor ? .colored : .tinted }

    private var reach: OneCardBody.Reach {
        // StandBy, an Apple Home display and the Lock Screen stand where others look.
        if isDim || mode == .vibrant || (mode == .fullColor && !hasGround) { return .anyone }
        #if targetEnvironment(macCatalyst)
            return .near
        #else
            return detail == .simplified ? .afar : .near
        #endif
    }
}

/// The card without what only WidgetKit knows, so that tests can draw it.
struct OneCardBody: View {
    enum Size: CaseIterable { case small, medium, large }

    enum Look { case colored, tinted }

    enum Reach {
        case near
        /// Across a room, on Apple Vision Pro: less, but large.
        case afar
        /// Where others see it: a sign and a number.
        case anyone
    }

    static let margins = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: OneCardEntry
    var size = Size.small
    var look = Look.colored
    var reach = Reach.near
    var margins = Self.margins

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Without a ground of its own it stands on black.
            .foregroundStyle(reach == .anyone ? Shade(.white) : tone.words)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var isSmall: Bool { size == .small }

    private var tone: Tone { look == .tinted ? .tinted : .plain }

    private func shade(_ shade: Shade) -> Shade { look == .tinted ? tone.words : shade }

    @ViewBuilder private var content: some View {
        switch reach {
        case .anyone: SignAndNumber(face: entry.face)
        case .afar: AfarCard(face: entry.face, isSmall: isSmall, shade: shade(entry.face.shade))
        case .near: page
        }
    }

    // MARK: - The card and what's beside it

    private var page: some View {
        VStack(alignment: .leading, spacing: size == .large ? 12 : 8) {
            if let next, case .calm = entry.face {
                if isSmall {
                    SmallNext(next: next, desk: entry.desk, now: entry.date, tone: tone)
                        .padding(margins)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if isLarge {
                            VStack(alignment: .leading, spacing: 6) {
                                NextTime(next: next, now: entry.date, tone: tone)
                                Beyond(next: next, now: entry.date, tone: tone)
                            }
                            .layoutPriority(1)
                        }
                        timeLine(next, isAlone: true)
                            .frame(maxHeight: .infinity, alignment: isLarge ? .bottom : .top)
                    }
                    .padding(cardMargins)
                }
            } else {
                card.frame(maxHeight: .infinity, alignment: .top)
                if isLarge, !entry.face.isNotice {
                    if let next {
                        timeLine(next, isAlone: false).padding([.leading, .trailing], margins.leading)
                    } else if let water = entry.desk.water, !entry.face.isCalm {
                        self.water(water, atMost: 110)
                    }
                }
            }
            if showsNumbers {
                numbers.padding([.leading, .trailing], margins.leading).padding(.bottom, margins.bottom)
            }
        }
    }

    /// Nil if nobody works and nothing comes.
    private var next: UpNext? {
        entry.desk.next.map { $0.upNext(at: entry.date) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func timeLine(_ next: UpNext, isAlone: Bool) -> some View {
        TimeLine(
            next: next, now: entry.date, size: size == .large && isAlone ? .large : .usual, tone: tone)
    }

    private var showsNumbers: Bool {
        guard !isSmall, !entry.face.isNotice, !entry.desk.numbers.isEmpty else { return false }
        // A question in large letters needs all the room there is.
        return size == .large || typeSize < .xxLarge
    }

    private var cardMargins: EdgeInsets {
        var margins = margins
        if showsNumbers || size == .large { margins.bottom = 0 }
        return margins
    }

    @ViewBuilder private var numbers: some View {
        if size == .large {
            VStack(spacing: 10) {
                ForEach(OneCardNumber.rows.filter { $0.contains { entry.desk.numbers[$0] != nil } }, id: \.self) {
                    NumberRow(
                        kinds: $0, numbers: entry.desk.numbers, columns: OneCardNumber.rows[0].count,
                        tone: tone, font: .title3)
                }
            }
        } else {
            NumberRow(kinds: OneCardNumber.few, numbers: entry.desk.numbers, tone: tone)
        }
    }

    @ViewBuilder private var card: some View {
            switch entry.face {
            case .card(.loose(let entries), _, let asOf): things(OneCardThing.list(entries), asOf)
            case .card(.one(let one), let count, let asOf): question(one, count, asOf)
            case .ticked(let given, let rest):
                things(OneCardThing.list(rest, ticked: given), nil)
            case .sent(let given, let next, let left): sent(given, next, left)
            case .trouble(let trouble): notice(trouble.name, trouble.words, trouble.reason, of: trouble.look)
            case .calm(let calm): self.calm(calm)
            case .silent(let since):
                notice(
                    Word.app, "No news", since.map { "Since \($0.when(from: entry.date, in: .sentence, for: locale))" }
                ) {
                    Button(intent: LookAgain()) { OneCardLabel(title: "Look again") }
                        .buttonStyle(OneCardButtonStyle(tone: tone))
                }
            case .needs(let need): notice(Word.app, need.words, need.way)
            }
    }

    // MARK: - What waits

    @ViewBuilder private func question(
        _ one: Attention.Entry, _ count: Int, _ asOf: Date?
    ) -> some View {
        let stop = Attention.Stop.one(one)
        let offers = isSmall ? OneCardOffer.one(for: stop) : OneCardOffer.all(for: stop)
        if one.kind == .approval, let command = one.detail, one.showsCommand {
            // Allowed is only what one can see to the end, whatever the size of the text.
            ViewThatFits(in: .vertical) {
                question(one, count, asOf, offers) { Command(text: command, isWhole: true) }
                question(one, count, asOf, []) { Command(text: command, isWhole: false) }
            }
        } else {
            question(one, count, asOf, offers) {
                Asked(entry: one, standing: isSmall ? one.lastingStanding(at: entry.date) : one.whoWaits.map { Text($0) }, tone: tone)
            }
        }
    }

    private func question(
        _ one: Attention.Entry, _ count: Int, _ asOf: Date?, _ offers: [OneCardOffer],
        @ViewBuilder words: () -> some View
    ) -> some View {
        Frame(margins: cardMargins, isAlone: !isLarge) {
            Header(
                symbol: one.kind.symbol, shade: shade(one.kind.shade), isLoud: one.kind.isAlarming,
                look: one.shown, name: one.name,
                // The sign says what it's about, but trouble gets a word, too.
                headline: one.kind.isAlarming ? one.headline : one.name,
                place: (asOf ?? (isSmall ? nil : one.since))?.when(from: entry.date, for: locale), tone: tone)
            words().invalidatableContent()
        } spoken: {
            [
                one.headline, one.text, one.lastingSpokenStanding(at: entry.date),
                count > 1 ? "1 of \(count)" : nil,
                asOf.map { "As of \($0.when(from: entry.date, in: .sentence, for: locale))" },
            ]
        } buttons: {
            if !offers.isEmpty { Offers(offers: offers, tone: tone).colours(of: one.asker.colours) }
        }
        .threadEdge(edge(of: one.shown))
    }

    /// Small things to tick off, as in Reminders.
    private func things(_ things: [OneCardThing], _ asOf: Date?) -> some View {
        let left = things.count { !$0.isTicked }
        return VStack(alignment: .leading, spacing: 5) {
            Header(
                symbol: Attention.Entry.Kind.loose.symbol, shade: shade(Attention.Entry.Kind.loose.shade), isLoud: true,
                name: Word.forYou(left), headline: Word.forYou(left),
                place: asOf?.when(from: entry.date, for: locale), tone: tone
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Word.forYou(left))
            Things(things: things, isSmall: isSmall, tone: tone)
        }
        .padding(cardMargins)
    }

    private func sent(
        _ given: OneCardMemory.Given, _ next: Attention.Stop?, _ left: Int
    ) -> some View {
        var following: String?
        if case .one(let entry) = next { following = "\(entry.name) is next" }
        return Frame(margins: cardMargins, isAlone: !isLarge) {
            Header(
                symbol: AttentionSymbol.calm, shade: shade(.going), look: given.look, name: given.name,
                headline: given.name, place: left > 0 ? "\(left) left" : nil, tone: tone)
            words(given.words, following)
        } spoken: {
            [given.name, given.words, following]
        } buttons: {
            Button(intent: TakeBackCard(answerID: given.answerID)) {
                OneCardLabel(title: "Undo", symbol: "arrow.uturn.backward")
            }
            .buttonStyle(OneCardButtonStyle(tone: tone))
        }
        .threadEdge(edge(of: given.look))
    }

    /// A tinted Home Screen has no thread's colour.
    private func edge(of thread: ThreadLook?) -> SkyColours? { look == .tinted ? nil : thread?.colours }

    private func words(_ title: String, _ more: String?) -> some View {
        ViewThatFits(in: .vertical) {
            Words(title: title, more: more.map { Text($0) }, moreLines: 3, lines: 3, tone: tone)
            Words(title: title, more: nil, lines: 3, tone: tone)
        }
    }

    // MARK: - Nothing waits

    private func calm(_ calm: OneCardFace.Calm) -> some View {
        let time = calm.at.when(from: entry.date, for: locale)
        let more = calm.name == nil ? nil : calm.headline ?? calm.caption
        return VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .vertical) {
                ForEach([2, 1], id: \.self) { lines in
                    VStack(alignment: .leading, spacing: 4) {
                        Header(
                            symbol: AttentionSymbol.calm, shade: shade(.going),
                            name: calm.name ?? Word.nothing,
                            headline: calm.name ?? Word.nothing,
                            place: isSmall ? nil : time, tone: tone)
                        VStack(alignment: .leading, spacing: 1) {
                            if calm.name != nil { Text(Word.nothing).lineLimit(1) }
                            if let more { Text(more).lineLimit(lines).privacySensitive() }
                            if isSmall { Text(time).monospacedDigit().lineLimit(1) }
                        }
                        .font(.footnote)
                        .foregroundStyle(tone.softWords)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding([.horizontal, .top], margins.leading)
            .layoutPriority(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let layers = calm.water {
                water(layers, atMost: calm.name != nil && !isLarge ? 46 : isSmall ? 72 : isLarge ? 200 : 88)
            }
        }
    }

    private var isLarge: Bool { size == .large }

    /// From one edge to the other.
    private func water(_ layers: WaterLayers, atMost height: Double) -> some View {
        LayeredWater(layers: layers, only: look == .tinted ? tone.words : nil)
            .frame(minHeight: 26, maxHeight: height)
    }

    // MARK: - No card to show

    private func notice(
        _ name: String, _ words: String, _ more: String?, of thread: ThreadLook? = nil,
        @ViewBuilder button: () -> some View = { EmptyView() }
    ) -> some View {
        Frame(margins: cardMargins, isAlone: !isLarge) {
            Header(
                symbol: entry.face.symbol, shade: shade(entry.face.shade), look: thread, name: name,
                headline: name, place: nil, tone: tone)
            self.words(words, more)
        } spoken: {
            [name, words, more]
        } buttons: {
            button()
        }
        .threadEdge(edge(of: thread))
    }
}

// MARK: - Parts

/// Words on top, buttons below them.
private struct Frame<Top: View, Buttons: View>: View {
    let margins: EdgeInsets
    /// Whether the buttons are at the foot, or right below the words where more comes below.
    var isAlone = true
    @ViewBuilder let top: Top
    /// One sentence for all of it.
    let spoken: () -> [String?]
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) { top }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    spoken().compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ". "))
                .privacySensitive()
            if isAlone { Spacer(minLength: 6) } else { Color.clear.frame(height: 12) }
            buttons.layoutPriority(1)
        }
        .padding(margins)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct Header: View {
    let symbol: String
    let shade: Shade
    /// Whether the name has the sign's colour, for what waits.
    var isLoud = false
    /// The thread's, with the sign at its corner.
    var look: ThreadLook?
    let name: String
    let headline: String
    /// Which of how many it is, or from when.
    let place: String?
    let tone: Tone

    /// Some signs are taller than others, and would push down what's below.
    @ScaledMetric(relativeTo: .footnote) private var height = 16

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(headline)
            row(name)
            row(name, isCut: true).minimumScaleFactor(0.9)
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .frame(height: height)
    }

    private func row(_ name: String, isCut: Bool = false) -> some View {
        HStack(spacing: 5) {
            // A tinted Home Screen has only light and dark.
            if let look, tone != .tinted {
                LookTile(look: look, side: height * 1.3, sign: .init(symbol: symbol, shade: shade))
                    .padding(.vertical, -height * 0.15)
                    .padding(.trailing, 4)
            } else {
                // The sign stays while the device is locked.
                Image(systemName: symbol).signed(in: shade).widgetAccentable()
                    .privacySensitive(false)
            }
            Text(name).foregroundStyle(isLoud ? shade.inWriting : tone.words).widgetAccentable(isLoud)
                .fixedSize(horizontal: !isCut, vertical: false)
            Spacer(minLength: 4)
            if let place {
                Text(place).fontWeight(.regular).monospacedDigit()
                    .foregroundStyle(tone.softWords).fixedSize().privacySensitive(false)
            }
        }
    }
}

/// As many of the small things as there's room for, each with a line between it and
/// the next.
private struct Things: View {
    let things: [OneCardThing]
    let isSmall: Bool
    let tone: Tone

    @ScaledMetric(relativeTo: .subheadline) private var tick = 16

    private struct Room: Hashable {
        let rows: Int
        /// How many of them may have a second line, from the first on.
        let tall: Int
    }

    /// From the most to the least.
    private var rooms: [Room] {
        let all = min(max(things.count, 1), 4)
        guard isSmall, all > 2 else {
            return (1...all).reversed().flatMap { rows in
                (0...rows).reversed().map { Room(rows: rows, tall: $0) }
            }
        }
        // There, two lines of a few say more than the first words of many.
        return (all > 3 ? [Room(rows: 4, tall: 4)] : []) + [
            Room(rows: 3, tall: 3), Room(rows: 3, tall: 2), Room(rows: 2, tall: 2),
            Room(rows: 3, tall: 0), Room(rows: 2, tall: 0), Room(rows: 1, tall: 0),
        ]
    }

    private func lines(_ place: Int, in room: Room) -> Int {
        if place >= room.tall { return 1 }
        return things.count == 1 ? 4 : 2
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(rooms, id: \.self) { room in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(things.prefix(room.rows).enumerated()), id: \.element.id) {
                        place, thing in
                        if place > 0 {
                            Rectangle().fill(tone == .tinted ? Shade(.white.opacity(0.3)) : .hairline)
                                .frame(height: 0.5)
                                .padding(.leading, tick + ThingRow.gap).padding(.vertical, 4)
                        }
                        ThingRow(
                            thing: thing, lines: lines(place, in: room), hasLink: !isSmall,
                            tone: tone, tick: tick)
                    }
                }
            }
        }
    }
}

private struct ThingRow: View {
    let thing: OneCardThing
    let lines: Int
    /// The small size has one place to go for all of it.
    let hasLink: Bool
    let tone: Tone
    let tick: Double

    static let gap = 7.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.gap) {
            if thing.canTick {
                Toggle(isOn: thing.isTicked, intent: TickThing(entryID: thing.id)) {
                    Text(thing.text)
                }
                .toggleStyle(TickStyle(tone: tone, width: tick))
                // The Home Screen drops the one in the toggle.
                .accessibilityLabel(thing.text)
            } else {
                Tick(isOn: false, tone: tone, width: tick)
            }
            if hasLink, let link = thing.link {
                Link(destination: link) { words }
            } else {
                words
            }
        }
    }

    private var words: some View {
        Text(thing.text)
            .font(.footnote)
            .strikethrough(thing.isTicked)
            .foregroundStyle(thing.isTicked ? tone.softWords : tone.words)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .privacySensitive()
            // The circle says it already.
            .accessibilityHidden(thing.canTick && !hasLink)
    }
}

private struct Tick: View {
    let isOn: Bool
    let tone: Tone
    let width: Double

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.subheadline)
            .foregroundStyle(tone == .tinted ? tone.words : isOn ? .going : .softWords)
            .frame(width: width)
            .widgetAccentable()
    }
}

/// The circle, in an area that reaches to the widget's edge for the finger.
private struct TickStyle: ToggleStyle {
    let tone: Tone
    let width: Double

    func makeBody(configuration: Configuration) -> some View {
        Tick(isOn: configuration.isOn, tone: tone, width: width)
            .padding(EdgeInsets(top: 8, leading: 14, bottom: 14, trailing: 6))
            .contentShape(.rect)
            .padding(EdgeInsets(top: -8, leading: -14, bottom: -14, trailing: -6))
    }
}

/// What an agent wants to run.
private struct Command: View {
    let text: String
    let isWhole: Bool

    var body: some View {
        Text(text).font(.code(.footnote)).lineLimit(isWhole ? nil : 4)
            .fixedSize(horizontal: false, vertical: isWhole)
    }
}

/// What's asked, in as many words as there's room for.
private struct Asked: View {
    let entry: Attention.Entry
    let standing: Text?
    let tone: Tone

    var body: some View {
        ViewThatFits(in: .vertical) {
            Words(title: entry.text, more: standing, moreLines: 2, lines: nil, tone: tone)
            Words(title: entry.text, more: nil, lines: nil, tone: tone)
            if let short = entry.short {
                Words(title: short, more: standing, moreLines: 2, lines: nil, tone: tone)
                Words(title: short, more: nil, lines: nil, tone: tone)
            }
            ForEach([4, 3, 2, 1], id: \.self) {
                Words(title: entry.text, more: nil, lines: $0, tone: tone)
            }
        }
    }
}

private struct Words: View {
    let title: String
    let more: Text?
    var moreLines = 1
    /// Nil for all of them.
    let lines: Int?
    let tone: Tone

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
            if let more {
                more.font(.footnote).foregroundStyle(tone.softWords)
                    .lineLimit(moreLines).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// As many of them as fit side by side, the suggested one in any case. The app has all.
private struct Offers: View {
    let offers: [OneCardOffer]
    let tone: Tone

    private var main: OneCardOffer? { offers.first(where: \.isMain) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(offers, isShort: false)
            row(offers, isShort: true)
            if offers.count > 2, let main, let other = offers.first(where: { !$0.isMain }) {
                row(offers.filter { $0 == main || $0 == other }, isShort: true)
            }
            if let main {
                row([main], isShort: true)
                // Nobody should tap what they can't read to the end.
                row([main], isShort: true, isTall: true)
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }

    private func row(
        _ offers: [OneCardOffer], isShort: Bool, isTall: Bool = false
    ) -> some View {
        SideBySide(spacing: 8) {
            ForEach(offers) { offer in
                Button(intent: AnswerCard(entryID: offer.entryID, choiceID: offer.id)) {
                    OneCardLabel(
                        title: isShort ? offer.short ?? offer.title : offer.title,
                        swatch: tone == .tinted ? nil : offer.swatch)
                }
                .buttonStyle(OneCardButtonStyle(tone: tone, isMain: offer.isMain, isTall: isTall))
                .accessibilityHint(offer.isMain ? "Suggested" : "")
            }
        }
    }
}

/// All as wide as each other, unless one needs more.
private struct SideBySide: Layout {
    let spacing: Double

    private func ideals(_ subviews: Subviews) -> [Double] {
        subviews.map { Double($0.sizeThatFits(.unspecified).width) }
    }

    private func shares(of width: Double, among ideals: [Double]) -> [Double] {
        guard !ideals.isEmpty else { return [] }
        let room = width - spacing * Double(ideals.count - 1)
        let share = room / Double(ideals.count)
        if ideals.allSatisfy({ $0 <= share }) { return ideals.map { _ in share } }
        let spare = (room - ideals.reduce(0, +)) / Double(ideals.count)
        return ideals.map { max(0, $0 + spare) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = ideals(subviews)
        let needed = ideals.reduce(0, +) + spacing * Double(max(0, ideals.count - 1))
        let width = proposal.width.map(Double.init) ?? needed
        var height = 0.0
        for (subview, share) in zip(subviews, shares(of: width, among: ideals)) {
            let size = subview.sizeThatFits(ProposedViewSize(width: share, height: nil))
            height = max(height, Double(size.height))
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = Double(bounds.minX)
        for (subview, share) in zip(subviews, shares(of: bounds.width, among: ideals(subviews))) {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                proposal: ProposedViewSize(width: share, height: bounds.height))
            x += share + spacing
        }
    }
}

private struct OneCardLabel: View {
    let title: String
    var symbol: String?
    var swatch: String?

    var body: some View {
        HStack(spacing: 5) {
            Swatch(code: swatch)
            if let symbol { Image(systemName: symbol).fontWeight(.bold) }
            Text(title).privacySensitive()
        }
    }
}

/// A capsule of 30 points in an area of 44 for the finger.
private struct OneCardButtonStyle: ButtonStyle {
    let tone: Tone
    var isMain = false
    /// With two lines, for a long answer.
    var isTall = false

    /// Without colours all is white, so a filled button is only a little less clear.
    private var ground: Shade {
        if tone == .tinted { return Shade(.white.opacity(isMain ? 0.36 : 0.16)) }
        return isMain ? tone.mainGround : tone.otherGround
    }

    private var words: Shade {
        if tone == .tinted { return tone.words }
        return isMain ? tone.mainWords : .link
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .lineLimit(isTall ? 2 : 1)
            .multilineTextAlignment(.center)
            .foregroundStyle(words)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: isTall ? 40 : 30)
            .background(ground, in: .rect(cornerRadius: isTall ? 14 : 15))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .padding(.vertical, 7)
            .contentShape(.rect)
            .padding(.vertical, -7)
    }
}

// MARK: - What comes, in small

/// When the next thing comes and what it is, above the threads at work.
private struct SmallNext: View {
    let next: UpNext
    let desk: OneCardDesk
    let now: Date
    let tone: Tone

    var body: some View {
        // As many bars as there's room for; large letters take all of it.
        ViewThatFits(in: .vertical) {
            ForEach((0...min(4, next.runs.count)).reversed(), id: \.self) { bars in
                VStack(alignment: .leading, spacing: bars > 0 ? 6 : 2) {
                    NextTime(next: next, now: now, tone: tone)
                    if bars > 0 { TimeLine(next: next, now: now, size: .small, tone: tone, most: bars) }
                    Spacer(minLength: 0)
                    NumberRow(kinds: OneCardNumber.ofThreads, numbers: desk.numbers, tone: tone)
                }
            }
        }
    }
}

/// When the next thing comes, and what it is. If nothing does, that some are at work.
private struct NextTime: View {
    let next: UpNext
    let now: Date
    let tone: Tone

    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if let mark = next.marks.first {
                VStack(alignment: .leading, spacing: 0) {
                    Text(time(mark.date)).font(.largeTitle.weight(.semibold)).monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        // Digits have nothing below the line.
                        .padding(.vertical, -4)
                        .accessibilityHidden(true)
                    Text(mark.names.joined(separator: ", ")).font(.footnote)
                        .foregroundStyle(tone.softWords)
                        .privacySensitive()
                        .accessibilityLabel(mark.spoken(from: now))
                }
            } else {
                Text(Word.atWork).font(.headline)
            }
        }
        .lineLimit(1)
    }

    /// Within a day, the time alone says which one.
    private func time(_ date: Date) -> String {
        date.timeIntervalSince(now) < 86400
            ? date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
            : date.when(from: now, for: locale)
    }
}

/// The next things that the line of time doesn't reach, where few threads leave room for them.
private struct Beyond: View {
    let next: UpNext
    let now: Date
    let tone: Tone

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let most = next.runs.count > 3 ? 0 : typeSize >= .xxLarge ? 1 : 3
        let shown = OneCardAxis(next.marks, at: now).marks
        let others = next.marks.dropFirst().filter { !shown.contains($0) }.prefix(most)
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 3) {
            ForEach(others) { mark in
                GridRow {
                    Text(mark.date.when(from: now, for: locale)).monospacedDigit()
                        .foregroundStyle(tone.softWords)
                    Text(mark.names.joined(separator: ", ")).foregroundStyle(tone.words).privacySensitive()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(mark.spoken(from: now))
            }
        }
        .font(.footnote)
        .lineLimit(1)
    }
}

// MARK: - Elsewhere

private struct SignAndNumber: View {
    let face: OneCardFace

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 44, weight: .semibold))
            if let count = face.count {
                Text("\(count)").font(.system(size: 54, weight: .bold))
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.count.map { Word.waiting($0) } ?? face.spoken)
    }

    private var symbol: String { face.count == nil ? face.symbol : AttentionSymbol.queue }
}

private struct AfarCard: View {
    let face: OneCardFace
    let isSmall: Bool
    let shade: Shade

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: face.symbol).font(.system(size: isSmall ? 40 : 46, weight: .semibold))
                    .signed(in: shade)
                Spacer()
                if let count = face.count, count > 1 {
                    Text("\(count)").font(.system(size: 40, weight: .bold)).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
            Text(face.spoken).font(.system(size: isSmall ? 24 : 32, weight: .bold))
                .lineLimit(isSmall ? 2 : 1).minimumScaleFactor(0.7).privacySensitive()
        }
        .padding(18)
        .accessibilityElement(children: .combine)
    }
}

extension OneCardMemory.Need {
    var symbol: String {
        switch self {
        case .server: "server.rack"
        case .signIn: "person.crop.circle.badge.exclamationmark"
        case .plugin: "puzzlepiece.extension.fill"
        }
    }

    var words: String {
        switch self {
        case .server: "No server yet"
        case .signIn: "Signed out"
        case .plugin: "Needs bb-decisions"
        }
    }

    /// What a tap leads to.
    var way: String? {
        switch self {
        case .server: "Tap to add one"
        case .signIn: "Tap to sign in"
        case .plugin: nil
        }
    }
}

extension OneCardFace {
    static var ground: Shade {
        #if os(visionOS)
            // The app's paper is made for a window's glass, not for a wall.
            Shade(Color(hex: 0x26272F))
        #else
            .paper
        #endif
    }

    /// The sign's.
    var shade: Shade {
        switch self {
        case .card(let stop, _, _): stop.kind.shade
        case .sent, .ticked, .calm: .going
        case .trouble: .alarming
        case .silent, .needs: .softWords
        }
    }

    /// Whether it only says that there's nothing to show.
    var isNotice: Bool {
        switch self {
        case .silent, .needs: true
        case .card, .sent, .ticked, .trouble, .calm: false
        }
    }

    fileprivate var isCalm: Bool { if case .calm = self { true } else { false } }

    /// How many wait, if any do.
    fileprivate var count: Int? {
        switch self {
        case .card(.loose(let entries), _, _): entries.count
        case .card(.one, let count, _): count
        case .sent(_, _, let left): left > 0 ? left : nil
        case .ticked(_, let rest): rest.isEmpty ? nil : rest.count
        case .calm, .silent, .trouble, .needs: nil
        }
    }

    /// Where a tap beside the buttons leads.
    var link: URL {
        switch self {
        case .card(let stop, _, _): stop.entries.first.map(AppLink.inbox) ?? AppLink.inbox
        case .calm: AppLink.projects
        case .sent, .ticked, .trouble, .silent, .needs: AppLink.inbox
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .card(let stop, _, _): stop.kind.symbol
        case .sent, .ticked, .calm: AttentionSymbol.calm
        case .trouble: "exclamationmark.triangle.fill"
        case .silent: "wifi.exclamationmark"
        case .needs(let need): need.symbol
        }
    }

    /// In as few words as there are.
    fileprivate var spoken: String {
        switch self {
        case .card(let stop, _, _): stop.headline
        case .sent(let given, _, _): given.words
        case .ticked: "Done"
        case .trouble(let trouble): trouble.words
        case .calm: Word.nothing
        case .silent: "No news"
        case .needs(let need): need.words
        }
    }
}

extension OneCardEntry {
    /// Where a tap beside all that has a place of its own leads.
    fileprivate var link: URL {
        // The empty Inbox has the same line of time.
        if case .calm = face, desk.next?.upNext(at: date).isEmpty == false { return AppLink.inbox }
        return face.link
    }
}

extension Attention.Entry {
    /// What's said beside the time.
    fileprivate var whoWaits: String? { waiting > 0 ? Word.waiting(waiting) : isWorkers ? title : nil }
}

extension Attention.Entry.Kind {
    fileprivate var isAlarming: Bool { tone == .red }
}
