import AppIntents
import SwiftUI
import WidgetKit

/// One card: who wants what, the answers, and the coordinator's last 14 days.
struct OneCardView: View {
    let entry: OneCardEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasGround
    @Environment(\.isLuminanceReduced) private var isDim
    #if !targetEnvironment(macCatalyst)
        @Environment(\.levelOfDetail) private var detail
    #endif

    var body: some View {
        OneCardBody(entry: entry, isSmall: family == .systemSmall, look: look, reach: reach)
            // Each card takes the place of the last at once. Left to the system, the old
            // words stay on the new card's ground after a tap more often, in the Simulator.
            .id(entry.date)
            .transition(.identity)
            .containerBackground(for: .widget) { Rectangle().fill(entry.face.ground) }
            .widgetURL(entry.face.link)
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
    enum Look { case colored, tinted }

    enum Reach {
        case near
        /// Across a room, on Apple Vision Pro: less, but large.
        case afar
        /// Where others see it: a sign and a number.
        case anyone
    }

    let entry: OneCardEntry
    var isSmall = true
    var look = Look.colored
    var reach = Reach.near

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Without a ground of its own it stands on black.
            .foregroundStyle(reach == .anyone ? Shade(.white) : tone.words)
            // The design's sizes and what still fits above them.
            .dynamicTypeSize(.large ... (isSmall ? .xLarge : .xxLarge))
    }

    private var tone: Tone { look == .tinted ? .tinted : entry.face.tone }
    private var margin: Double { isSmall ? 14 : 16 }

    @ViewBuilder private var content: some View {
        switch reach {
        case .anyone: SignAndNumber(face: entry.face)
        case .afar: AfarCard(face: entry.face, isSmall: isSmall)
        case .near:
            switch entry.face {
            case .card(let stop, let count, let pace, let asOf):
                question(stop, count, pace, asOf)
            case .sent(let given, let next, let left, let pace):
                sent(given, next, left, pace)
            case .trouble(let trouble):
                notice(
                    "exclamationmark.triangle.fill", .alarming, trouble.name, trouble.words,
                    trouble.reason)
            case .calm(let calm): self.calm(calm)
            case .silent(let since):
                notice(
                    "wifi.slash", .softWords, "bb",
                    since.map { "No news since \($0.moment(from: entry.date))" } ?? "No news", nil
                ) {
                    Button(intent: LookAgain()) { OneCardLabel(title: "Look again") }
                        .buttonStyle(OneCardButtonStyle(tone: tone, isMain: true))
                }
            case .needs(let need):
                notice(need.symbol, .softWords, "bb", need.words, nil) {
                    opening(need.action, AppLink.inbox)
                }
            }
        }
    }

    // MARK: - What waits

    @ViewBuilder private func question(
        _ stop: Attention.Stop, _ count: Int, _ pace: Pace?, _ asOf: Date?
    ) -> some View {
        let offers = isSmall ? [OneCardOffer.one(for: stop)] : OneCardOffer.all(for: stop)
        if case .one(let one) = stop, one.kind == .approval, let command = one.detail,
            one.showsCommand
        {
            // Allowed is only what one can see to the end, whatever the size of the text.
            ViewThatFits(in: .vertical) {
                question(stop, count, pace, asOf, offers) { Command(text: command, lines: nil) }
                question(stop, count, pace, asOf, [.link("Read it", to: stop)]) {
                    Command(text: command, lines: 2)
                }
            }
        } else {
            question(stop, count, pace, asOf, offers) {
                StopWords(stop: stop, date: entry.date, tone: tone)
            }
        }
    }

    private func question(
        _ stop: Attention.Stop, _ count: Int, _ pace: Pace?, _ asOf: Date?,
        _ offers: [OneCardOffer], @ViewBuilder words: () -> some View
    ) -> some View {
        Frame(margin: margin, line: pace, tone: tone, lineHeight: lineHeight) {
            Header(
                symbol: stop.kind.symbol,
                shade: tone == .plain ? stop.kind.shade : tone.words,
                name: stop.name, headline: stop.headline,
                places: asOf.map { [$0.moment(from: entry.date)] }
                    ?? (count > 1 ? ["1 of \(count)", "1/\(count)"] : []),
                tone: tone)
            words().padding(.top, 2).invalidatableContent()
        } spoken: {
            [
                stop.headline, stop.title,
                { if case .one(let one) = stop { one.standing(at: entry.date) } else { nil } }(),
                count > 1 ? "1 of \(count)" : nil,
                asOf.map { "As of \($0.moment(from: entry.date))" },
            ]
        } buttons: {
            Offers(offers: offers, others: .link("Answer", to: stop), tone: tone)
        }
    }

    private var lineHeight: Double { isSmall ? 26 : 30 }

    private func sent(
        _ given: OneCardMemory.Given, _ next: Attention.Stop?, _ left: Int, _ pace: Pace?
    ) -> some View {
        var following: String?
        if case .one(let entry) = next { following = "\(entry.name) is next" }
        let words = [given.words, following].compactMap(\.self).joined(separator: ", ")
        return Frame(
            margin: margin, line: pace, tone: tone, shade: look == .tinted ? nil : .going,
            lineHeight: lineHeight
        ) {
            Header(
                symbol: AttentionSymbol.calm, shade: look == .tinted ? tone.words : .going,
                name: given.name, headline: given.name, places: left > 0 ? ["\(left) left"] : [],
                tone: tone)
            ViewThatFits(in: .vertical) {
                Words(title: words, more: isSmall ? nil : next?.title, lines: nil, tone: tone)
                Words(title: words, more: nil, lines: nil, tone: tone)
                Words(title: given.words, more: nil, lines: 1, tone: tone)
            }
            .padding(.top, 2)
        } spoken: {
            [given.name, words]
        } buttons: {
            Button(intent: TakeBackCard(answerID: given.answerID)) {
                OneCardLabel(title: "Undo", symbol: "arrow.uturn.backward")
            }
            .buttonStyle(OneCardButtonStyle(tone: tone))
        }
    }

    // MARK: - Nothing waits

    private func calm(_ calm: OneCardFace.Calm) -> some View {
        let time = calm.at.moment(from: entry.date)
        let more =
            calm.name == nil
            ? "\(calm.coordinators) coordinator\(calm.coordinators == 1 ? "" : "s")"
            : calm.headline ?? calm.paces.first?.caption
        return VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .vertical) {
                ForEach([2, 1], id: \.self) { lines in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(calm.name ?? "Nothing for you").font(.callout.bold())
                                .minimumScaleFactor(0.9).privacySensitive(calm.name != nil)
                            Spacer(minLength: 8)
                            if !isSmall {
                                Text(time).font(.subheadline).monospacedDigit()
                                    .foregroundStyle(tone.softWords)
                            }
                        }
                        Group {
                            if calm.name != nil { Text("Nothing for you") }
                            if let more { Text(more).lineLimit(lines).privacySensitive() }
                            if isSmall { Text("At \(time)").monospacedDigit() }
                        }
                        .font(.subheadline)
                        .foregroundStyle(tone.softWords)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, 13)
            .layoutPriority(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            lines(calm)
        }
    }

    @ViewBuilder private func lines(_ calm: OneCardFace.Calm) -> some View {
        if calm.name != nil, let pace = calm.paces.first, pace.hasLine {
            PaceLine(pace: pace, tone: tone, width: 2.4, mark: 0, fill: 0.14, margin: 14)
                .frame(minHeight: 26, maxHeight: 46).accessibilityHidden(true)
        } else if calm.paces.contains(where: \.hasLine) {
            Flock(paces: calm.paces, strength: 0.4, width: 1.1)
                .frame(minHeight: 40, maxHeight: isSmall ? 72 : 88).accessibilityHidden(true)
        }
    }

    // MARK: - No card to show

    private func notice(
        _ symbol: String, _ shade: Shade, _ name: String, _ words: String, _ more: String?,
        @ViewBuilder button: () -> some View = { EmptyView() }
    ) -> some View {
        Frame(margin: margin, line: nil, tone: tone, lineHeight: 0) {
            Header(
                symbol: symbol, shade: look == .tinted ? tone.words : shade, name: name,
                headline: name, places: [], tone: tone)
            Words(title: words, more: more, moreLines: 3, lines: 3, tone: tone).padding(.top, 2)
        } spoken: {
            [name, words, more]
        } buttons: {
            button()
        }
    }

    private func opening(_ title: String, _ url: URL) -> some View {
        Offers(
            offers: [.init(id: "open", title: title, isMain: true, way: .open(url))], others: nil,
            tone: tone)
    }
}

// MARK: - Parts

/// Words on top, buttons below them, and the line along the bottom edge.
private struct Frame<Top: View, Buttons: View>: View {
    let margin: Double
    let line: Pace?
    let tone: Tone
    var shade: Shade?
    let lineHeight: Double
    @ViewBuilder let top: Top
    /// One sentence for all of it.
    let spoken: () -> [String?]
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) { top }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    spoken().compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ". "))
                .privacySensitive()
            Spacer(minLength: 4)
            buttons.layoutPriority(1)
        }
        .padding(.horizontal, margin)
        .padding(.top, 11)
        .padding(.bottom, line == nil ? margin : lineHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .bottom) {
            if let line {
                PaceLine(
                    pace: line, tone: tone, shade: shade, mark: 17,
                    fill: tone == .plain ? 0.3 : 0.5, margin: 12, foot: 3, saysTime: false)
                    .frame(height: lineHeight)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct Header: View {
    let symbol: String
    let shade: Shade
    let name: String
    let headline: String
    /// Which of how many it is, the shorter one for where there's no room.
    let places: [String]
    let tone: Tone

    /// Some signs are taller than others, and would push down what's below.
    @ScaledMetric(relativeTo: .subheadline) private var height = 18

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(headline, places.first)
            row(name, places.first)
            row(name, places.last)
            row(name, places.last, isCut: true)
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .frame(height: height)
    }

    private func row(_ name: String, _ place: String?, isCut: Bool = false) -> some View {
        HStack(spacing: 5) {
            // The sign stays while the device is locked.
            Image(systemName: symbol).foregroundStyle(shade).privacySensitive(false)
            Text(name).fixedSize(horizontal: !isCut, vertical: false)
            Spacer(minLength: 4)
            if let place {
                Text(place).fontWeight(.regular).monospacedDigit()
                    .foregroundStyle(tone.softWords).fixedSize().privacySensitive(false)
            }
        }
    }
}

/// What an agent wants to run.
private struct Command: View {
    let text: String
    let lines: Int?

    var body: some View {
        Text(text).font(.subheadline.monospaced().bold()).lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What's asked, in as many words as there's room for.
private struct StopWords: View {
    let stop: Attention.Stop
    let date: Date
    let tone: Tone

    var body: some View {
        switch stop {
        case .loose(let entries) where entries.count > 1: list(entries)
        case .loose(let entries): one(entries[0], standing: nil)
        case .one(let entry): one(entry, standing: entry.standing(at: date))
        }
    }

    private func one(_ entry: Attention.Entry, standing: String?) -> some View {
        ViewThatFits(in: .vertical) {
            Words(title: entry.text, more: standing, moreLines: 2, lines: nil, tone: tone)
            Words(title: entry.text, more: nil, lines: nil, tone: tone)
            if let short = entry.short {
                Words(title: short, more: standing, moreLines: 2, lines: nil, tone: tone)
                Words(title: short, more: nil, lines: nil, tone: tone)
            }
            Words(title: entry.text, more: nil, lines: 3, tone: tone)
            Words(title: entry.text, more: nil, lines: 2, tone: tone)
            Words(title: entry.text, more: nil, lines: 1, tone: tone)
        }
    }

    private func list(_ entries: [Attention.Entry]) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach([3, 2, 1, 0], id: \.self) { count in
                VStack(alignment: .leading, spacing: 1) {
                    Text(stop.title).font(.callout.bold())
                    ForEach(entries.prefix(count)) { entry in
                        Text(entry.short ?? entry.text).font(.subheadline)
                            .foregroundStyle(tone.softWords)
                    }
                }
                .lineLimit(1)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Words: View {
    let title: String
    let more: String?
    var moreLines = 1
    /// Nil for all of them.
    let lines: Int?
    let tone: Tone

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout.bold()).lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
            if let more, !more.isEmpty {
                Text(more).font(.subheadline).foregroundStyle(tone.softWords)
                    .lineLimit(moreLines).minimumScaleFactor(moreLines == 1 ? 0.8 : 1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// As many of them as fit side by side, the suggested one in any case. The app has all.
private struct Offers: View {
    let offers: [OneCardOffer]
    /// Leads to them where none of them is suggested and they don't fit.
    let others: OneCardOffer?
    let tone: Tone

    private var main: OneCardOffer? { offers.first(where: \.isMain) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(offers, isShort: false)
            row(offers, isShort: true)
            if offers.count > 2, let main, let other = offers.first(where: { !$0.isMain }) {
                row(offers.filter { $0 == main || $0 == other }, isShort: true)
            }
            if let last = main ?? others {
                row([last], isShort: true)
                // Nobody should tap what they can't read to the end.
                row([last], isShort: true, isTall: true)
            }
        }
    }

    private func row(
        _ offers: [OneCardOffer], isShort: Bool, isTall: Bool = false
    ) -> some View {
        SideBySide(spacing: 8) {
            ForEach(offers) { offer in
                button(offer, isShort ? offer.short ?? offer.title : offer.title, isTall)
            }
        }
    }

    @ViewBuilder private func button(
        _ offer: OneCardOffer, _ title: String, _ isTall: Bool
    ) -> some View {
        let label = OneCardLabel(title: title, swatch: tone == .tinted ? nil : offer.swatch)
        let style = OneCardButtonStyle(tone: tone, isMain: offer.isMain, isTall: isTall)
        switch offer.way {
        case .answer(let entryID, let choiceID):
            Button(intent: AnswerCard(entryID: entryID, choiceID: choiceID)) { label }
                .buttonStyle(style)
                .accessibilityHint(offer.isMain ? "Suggested" : "")
        case .open(let url):
            Link(destination: url) { style.face(label) }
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
        HStack(spacing: 6) {
            Swatch(code: swatch)
            if let symbol { Image(systemName: symbol).fontWeight(.bold) }
            Text(title).privacySensitive()
        }
    }
}

/// A capsule of 32 points in an area of 44 for the finger.
private struct OneCardButtonStyle: ButtonStyle {
    let tone: Tone
    var isMain = false
    /// With two lines, for a long answer.
    var isTall = false

    func makeBody(configuration: Configuration) -> some View {
        face(configuration.label).opacity(configuration.isPressed ? 0.7 : 1)
    }

    /// Without colours all is white: words on a filled button would be gone.
    private var isFilled: Bool { isMain && tone != .tinted }
    private var shape: RoundedRectangle { .rect(cornerRadius: isTall ? 14 : 16) }

    func face(_ label: some View) -> some View {
        label
            .font((isTall ? Font.subheadline : .callout).weight(.semibold))
            .lineLimit(isTall ? 2 : 1)
            .multilineTextAlignment(.center)
            .foregroundStyle(isFilled ? tone.mainWords : tone == .plain ? .link : tone.words)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: isTall ? 42 : 32)
            .background(isFilled ? tone.mainGround : tone.otherGround, in: shape)
            .overlay {
                if isMain, !isFilled { shape.strokeBorder(tone.words, lineWidth: 2) }
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
            .padding(.vertical, -6)
    }
}

// MARK: - Elsewhere

private struct SignAndNumber: View {
    let face: OneCardFace

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 44, weight: .semibold))
            if let count {
                Text("\(count)").font(.system(size: 54, weight: .bold))
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\($0) waiting" } ?? face.spoken)
    }

    private var count: Int? {
        switch face {
        case .card(_, let count, _, _): count
        case .sent(_, _, let left, _): left > 0 ? left : nil
        case .calm, .silent, .trouble, .needs: nil
        }
    }

    private var symbol: String { count == nil ? face.symbol : AttentionSymbol.queue }
}

private struct AfarCard: View {
    let face: OneCardFace
    let isSmall: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: face.symbol).font(.system(size: isSmall ? 40 : 46, weight: .semibold))
                Spacer()
                if case .card(_, let count, _, _) = face, count > 1 {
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

    var action: String {
        switch self {
        case .server: "Add one"
        case .signIn: "Sign in"
        case .plugin: "Open bb"
        }
    }
}

extension OneCardFace {
    var tone: Tone { if case .card(let stop, _, _, _) = self { stop.kind.tone } else { .plain } }

    var ground: Shade {
        #if os(visionOS)
            // The app's paper is made for a window's glass, not for a wall.
            if tone == .plain { return Shade(Color(hex: 0x26272F)) }
        #endif
        return tone.ground
    }

    /// Where a tap beside the buttons leads.
    var link: URL {
        switch self {
        case .card(let stop, _, _, _): stop.entries.first.map(AppLink.inbox) ?? AppLink.inbox
        case .calm: AppLink.projects
        case .sent, .trouble, .silent, .needs: AppLink.inbox
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .card(let stop, _, _, _): stop.kind.symbol
        case .sent, .calm: AttentionSymbol.calm
        case .trouble: "exclamationmark.triangle.fill"
        case .silent: "wifi.slash"
        case .needs(let need): need.symbol
        }
    }

    /// In as few words as there are.
    fileprivate var spoken: String {
        switch self {
        case .card(let stop, _, _, _): stop.headline
        case .sent(let given, _, _, _): given.words
        case .trouble(let trouble): trouble.words
        case .calm: "Nothing for you"
        case .silent: "No news"
        case .needs(let need): need.words
        }
    }
}
