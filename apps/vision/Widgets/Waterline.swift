import SwiftUI
import WidgetKit

/// The week's open work as water, with what waits, who's at work and the pull requests in
/// numbers.
struct Waterline: Widget {
    nonisolated static let kind = "Waterline"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind, intent: OneCardChoice.self, provider: WaterlineTimeline()
        ) { entry in
            OneCardView(entry: entry, isWaterline: true)
        }
        .configurationDisplayName("Waterline")
        .description("The week’s open work, and how it stands.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // The water goes from edge to edge.
        .contentMarginsDisabled()
        .pushHandler(OneCardPush.self)
    }
}

struct WaterlineTimeline: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OneCardEntry { .waterline }

    func snapshot(for choice: OneCardChoice, in context: Context) async -> OneCardEntry {
        if context.isPreview { return .waterline }
        return await plan(choice).entries.first ?? .waterline
    }

    func timeline(for choice: OneCardChoice, in context: Context) async -> Timeline<OneCardEntry> {
        let plan = await plan(choice)
        await OneCardReader.shared.shows(plan, for: choice.coordinatorID)
        return Timeline(entries: Self.entries(plan), policy: .after(plan.asksAgain))
    }

    private func plan(_ choice: OneCardChoice) async -> OneCardPlan {
        let memory = await OneCardReader.shared.read(for: choice.coordinatorID)
        return OneCardPlan(memory, only: choice.coordinatorID, at: .now, isWaterline: true)
    }

    /// It stays the same until it's all too old, whatever the cards do meanwhile.
    static func entries(_ plan: OneCardPlan) -> [OneCardEntry] {
        guard let first = plan.entries.first else { return [] }
        return [first] + plan.entries.dropFirst().filter(\.face.isNotice)
    }
}

/// The widget without what only WidgetKit knows, so that tests can draw it.
struct WaterlineBody: View {
    let entry: OneCardEntry
    var size = OneCardBody.Size.small
    var look = OneCardBody.Look.colored
    var reach = OneCardBody.Reach.near
    var margins = OneCardBody.margins

    @Environment(\.locale) private var locale

    private var tone: Tone { look == .tinted ? .tinted : .plain }
    private var numbers: [OneCardNumber: Int] { entry.desk.numbers }

    var body: some View {
        if reach == .anyone || entry.face.isNotice {
            OneCardBody(entry: entry, size: size, look: look, reach: reach, margins: margins)
        } else {
            Group {
                switch reach == .afar ? .small : size {
                case .small: small
                case .medium: medium
                case .large: large
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(tone.words)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    // MARK: - The sizes

    private var small: some View {
        VStack(alignment: .leading, spacing: 10) {
            waiting(isSmall: true).padding([.leading, .top, .trailing], margins.leading)
            water(tone).frame(maxHeight: .infinity)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                waiting(isSmall: true)
                Spacer(minLength: 4)
                if knows([.active, .unread, .passing, .red]) {
                    Rectangle().fill(hairline).frame(height: 0.5)
                    Spacer(minLength: 4)
                    VStack(spacing: 8) {
                        NumberRow(kinds: OneCardNumber.ofThreads, numbers: numbers, tone: tone)
                        NumberRow(kinds: [.passing, .red], numbers: numbers, tone: tone)
                    }
                }
            }
            .padding([.leading, .top, .bottom], margins.leading)
            .frame(width: 132, alignment: .leading)
            water(tone)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 34)
                .background(sky)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .padding([.top, .bottom, .trailing], 10)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                waiting(isSmall: false)
                Spacer(minLength: 8)
                if let active = numbers[.active] {
                    BigNumber(
                        kind: .active, count: active, name: Word.atWork, isSmall: false, tone: tone,
                        beside: numbers[.unread].map { (.unread, $0) })
                }
            }
            .padding([.leading, .top, .trailing], margins.leading)
            water(tone).frame(maxHeight: .infinity).padding(.top, 16)
            if knows([.passing, .red, .draft, .merged, .issues]) {
                PullBar(desk: entry.desk, tone: tone)
                    .padding([.leading, .trailing, .bottom], margins.leading)
            }
        }
    }

    /// Whether the server says any of these.
    private func knows(_ kinds: [OneCardNumber]) -> Bool { kinds.contains { numbers[$0] != nil } }

    // MARK: - Its parts

    private func waiting(isSmall: Bool) -> some View {
        BigNumber(
            kind: .forYou, count: numbers[.forYou] ?? 0, name: Word.forYou, isSmall: isSmall, tone: tone,
            beside: numbers[.failing].map { (.failing, $0) },
            asOf: entry.desk.asOf?.moment(from: entry.date, for: locale))
    }

    @ViewBuilder private func water(_ tone: Tone) -> some View {
        if let layers = entry.desk.water {
            LayeredWater(layers: layers, only: tone == .tinted ? tone.words : nil)
        } else {
            Color.clear
        }
    }

    private var hairline: Shade { tone == .tinted ? Shade(.white.opacity(0.3)) : .hairline }

    /// Above the water on its tile.
    private var sky: Shade {
        tone == .tinted
            ? Shade(.white.opacity(0.12))
            : Shade(Color(hex: 0xEDF2F6), dark: Color(hex: 0x2A2D33), glass: Color(hex: 0x343741))
    }
}

/// A number to see from afar, with its name and one that belongs to it.
private struct BigNumber: View {
    let kind: OneCardNumber
    let count: Int
    let name: String
    let isSmall: Bool
    let tone: Tone
    /// Not there if there's none of it.
    var beside: (kind: OneCardNumber, count: Int)?
    var asOf: String?

    var body: some View {
        // The one beside it is found in the same place.
        Link(destination: kind.link) {
            HStack(spacing: 8) {
                Text(count, format: .number)
                    .font(.system(size: isSmall ? 44 : 54, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(count == 0 ? tone.softWords : tone.words)
                    // As high as the digits, which have nothing below the line.
                    .padding(.vertical, isSmall ? -7 : -9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.subheadline.weight(.medium)).foregroundStyle(tone.words)
                    if let beside, beside.count > 0 {
                        HStack(spacing: 2) {
                            if !isSmall {
                                NumberSign(kind: beside.kind, tone: tone).imageScale(.small).padding(.leading, -3)
                            }
                            Text(beside.kind.spoken(beside.count))
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(
                            tone == .tinted
                                ? tone.words : beside.kind == .failing ? .alarming : tone.softWords)
                    }
                    if let asOf { Text(asOf).font(.footnote).foregroundStyle(tone.softWords) }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [kind.spoken(count), beside.flatMap { $0.count > 0 ? $0.kind.spoken($0.count) : nil }, asOf]
                .compactMap(\.self).joined(separator: ", "))
    }
}

/// One part of the bar of pull requests.
struct PullPart: Identifiable, Equatable {
    let kind: OneCardNumber
    let name: String
    let count: Int
    /// Of the bar, where each pull request is once.
    let share: Int
    let shade: Shade
    /// Where there are no colours.
    let strength: Double
    var id: OneCardNumber { kind }

    /// Those there are any of.
    static func all(_ desk: OneCardDesk) -> [Self] {
        // A draft whose checks failed is in the red part.
        let drafts = max(0, (desk.numbers[.draft] ?? 0) - (desk.draftFailing ?? 0))
        let all: [(OneCardNumber, String, Int?, Shade, Double)] = [
            (.passing, "Green", nil, .pullOpen, 1), (.red, "Red", nil, .alarming, 0.75),
            (.draft, GitHubSign.pullDraft.word, drafts, .pullDraft, 0.4),
            (.merged, GitHubSign.pullMerged.word, nil, .pullMerged, 0.6),
        ]
        return all.compactMap { kind, name, share, shade, strength in
            guard let count = desk.numbers[kind], count > 0 else { return nil }
            return Self(kind: kind, name: name, count: count, share: share ?? count, shade: shade, strength: strength)
        }
    }
}

/// The pull requests as one bar in GitHub's colours, each part with its number and name, and
/// the open issues beside it.
private struct PullBar: View {
    let desk: OneCardDesk
    let tone: Tone

    private var parts: [PullPart] { PullPart.all(desk) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            if !parts.isEmpty {
                InShares(spacing: 3) {
                    ForEach(parts) { part in
                        column(part.kind, part.name, part.count) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(tone == .tinted ? tone.words.opacity(part.strength) : part.shade)
                                .frame(height: 11).widgetAccentable()
                        }
                        .layoutValue(key: InShares.Share.self, value: Double(part.share))
                    }
                }
            }
            if let issues = desk.numbers[.issues] {
                if !parts.isEmpty {
                    Rectangle().fill(tone == .tinted ? Shade(.white.opacity(0.3)) : .hairline)
                        .frame(width: 0.5).frame(maxHeight: 52)
                }
                column(.issues, "Issues", issues) { NumberSign(kind: .issues, tone: tone) }
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func column(
        _ kind: OneCardNumber, _ name: String, _ count: Int, @ViewBuilder top: () -> some View
    ) -> some View {
        Link(destination: kind.link) {
            VStack(alignment: .leading, spacing: 3) {
                top()
                Text(count, format: .number).font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(tone.words)
                Text(name).font(.caption2).foregroundStyle(tone.softWords)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.spoken(count))
    }
}

/// Side by side, each as wide as its words, and what's left by their shares.
private struct InShares: Layout {
    struct Share: LayoutValueKey { static let defaultValue = 0.0 }
    let spacing: Double

    private func widths(_ subviews: Subviews, in width: Double) -> [Double] {
        let ideals = subviews.map { Double($0.sizeThatFits(.unspecified).width) }
        let shares = subviews.map { $0[Share.self] }
        let (room, all) = (width - spacing * Double(subviews.count - 1), shares.reduce(0, +))
        let spare = room - ideals.reduce(0, +)
        guard spare > 0, all > 0 else { return ideals.map { $0 * room / max(1, ideals.reduce(0, +)) } }
        return zip(ideals, shares).map { $0 + spare * $1 / all }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let ideal = sizes.reduce(0) { $0 + $1.width } + spacing * Double(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? ideal, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = Double(bounds.minX)
        for (subview, width) in zip(subviews, widths(subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

extension OneCardEntry {
    /// For the gallery, where nobody's own things belong.
    static let waterline: Self = {
        var entry = sample
        // Things of all ages that come and go through the week.
        let lines = (0..<140).map { index -> Water.Line in
            let opened = 60 * Double(index * 97 % 500) + Double(index % 7) * 10
            let time = [90.0, 700, 2600, 5200, 9000, 18000, .infinity][index * 5 % 7]
            return Water.Line(opened: opened, closed: opened + time)
        }
        entry.desk.water = WaterLayers(lines, at: 500 * 60)
        return entry
    }()
}
