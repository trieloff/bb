import SwiftUI

/// Time from left to right: a bar in its colour for each thread at work, which fades until
/// it's expected to be done, and below them what comes, in circles.
struct TimeLine: View {
    enum Size {
        /// For the small widget: only the bars.
        case small
        case usual
        /// Where there's nothing else.
        case large
    }

    let next: UpNext
    let now: Date
    let size: Size
    let tone: Tone
    /// How many threads it may show, if that's settled.
    var most: Int?

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .caption) private var bar = 15

    private var axis: OneCardAxis { OneCardAxis(next.marks, at: now) }

    var body: some View {
        // No more rows than there's room for.
        ViewThatFits(in: .vertical) {
            ForEach(rooms, id: \.self) { rows in line(rows) }
        }
    }

    private var rooms: [Int] {
        if let most { return [most] }
        let most = min(next.runs.count, size == .large ? 8 : 4)
        return Array((min(1, most)...most).reversed())
    }

    private func line(_ rows: Int) -> some View {
        let axis = axis
        let marks = size == .small ? [] : rowsOfMarks(axis)
        return VStack(alignment: .leading, spacing: 3) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(next.runs.prefix(rows)) { run in
                    row(run, axis)
                        .frame(minHeight: pitch, idealHeight: pitch, maxHeight: size == .large ? pitch * 1.6 : pitch)
                }
                ForEach(marks.indices, id: \.self) { MarkRow(marks: marks[$0], now: now, tone: tone, size: bar + 2) }
                    .padding(.top, 3)
            }
            .background {
                if size != .small {
                    Lines(places: (1..<OneCardAxis.columns).map(axis.line)).stroke(hairline, lineWidth: 0.5)
                }
            }
            .overlay { if size != .small { Lines(places: [axis.place(now)]).stroke(tone.words, lineWidth: 1.5) } }
            if size != .small { hours(axis) }
        }
    }

    private var pitch: Double { size == .small ? 8 : size == .large ? bar + 6 : bar + 4 }
    private var hairline: Shade { tone == .tinted ? Shade(.white.opacity(0.3)) : .hairline }

    /// In one row, or each in one of its own where there's room for all of its name.
    private func rowsOfMarks(_ axis: OneCardAxis) -> [[OneCardMark]] {
        if size == .large { return axis.marks.prefix(4).map { [.init(marks: [$0], place: axis.place(of: $0))] } }
        let all = OneCardMark.gathered(axis)
        return all.isEmpty ? [] : [all]
    }

    // MARK: - At work

    private func row(_ run: UpNext.Run, _ axis: OneCardAxis) -> some View {
        let end = Lindy.end(since: run.since, now: now)
        // One that has only begun has no end yet, but it goes on.
        let bounds = (
            from: axis.place(run.since), now: axis.place(now),
            to: axis.place(end ?? now + axis.step * 0.1))
        return Link(destination: AppLink.thread(run.id)) {
            ZStack(alignment: .leading) {
                RunBar(from: bounds.from, to: bounds.to, height: size == .small ? 6 : bar)
                    .fill(Fade(shade: shade(of: run), now: bounds.now, end: bounds.to))
                    .widgetAccentable()
                if size != .small {
                    BesideBar(now: bounds.now, end: bounds.to) {
                        Text(run.name).font(.caption.weight(.medium)).foregroundStyle(tone.words)
                            .lineLimit(1).privacySensitive()
                    }
                }
            }
            .contentShape(.rect)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(run.name), at work for \(run.since.howLong(until: now, for: locale))"
                + (end.map { ", maybe done around \($0.when(from: now, in: .sentence, hasClock: false, for: locale))" } ?? ""))
    }

    /// Without colours, only their names tell them apart.
    private func shade(of run: UpNext.Run) -> Shade {
        if tone == .tinted { return tone.words }
        let look = run.hue.map { ThreadLook(threadID: run.id, hue: $0) }
            ?? ThreadLook(threadID: run.id, name: run.name, isAlone: true)
        return look.colours.strip
    }

    // MARK: - The hours

    private func hours(_ axis: OneCardAxis) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<OneCardAxis.columns, id: \.self) { column in
                let far = axis.hasGap && column == OneCardAxis.columns - 1 ? axis.marks.first : nil
                Text(
                    far?.date.when(from: now, for: locale)
                        ?? axis.time(column).formatted(
                            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
                )
                .foregroundStyle(far == nil ? tone.softWords : tone.words)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.caption2.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }
}

/// Upright lines at shares of the width.
private struct Lines: Shape {
    let places: [Double]

    func path(in rect: CGRect) -> Path {
        Path { path in
            for place in places {
                path.move(to: CGPoint(x: rect.minX + place * rect.width, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + place * rect.width, y: rect.maxY))
            }
        }
    }
}

private struct RunBar: Shape {
    let from: Double
    let to: Double
    let height: Double

    func path(in rect: CGRect) -> Path {
        let width = max(height, (to - from) * rect.width)
        return Path(
            roundedRect: CGRect(
                x: rect.minX + from * rect.width, y: rect.midY - height / 2, width: width, height: height),
            cornerRadius: height * 0.35, style: .continuous)
    }
}

/// The colour up to now, and less and less of it from there to the end.
private struct Fade: ShapeStyle {
    let shade: Shade
    let now: Double
    let end: Double

    func resolve(in environment: EnvironmentValues) -> LinearGradient {
        let colour = shade.resolve(in: environment)
        return LinearGradient(
            stops: [
                .init(color: colour, location: now),
                .init(color: colour.opacity(0.14), location: max(now + 0.001, end)),
            ], startPoint: .leading, endPoint: .trailing)
    }
}

/// Puts a name to the right of a bar, or in the part that fades if there's too little room.
private struct BesideBar: Layout {
    let now: Double
    let end: Double
    private static let gap = 6.0
    /// With less than that beside the bar, there's more in it.
    private static let least = 72.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? ideal.width, height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let name = subviews.first else { return }
        let ideal = Double(name.sizeThatFits(.unspecified).width)
        let beside = (1 - end) * bounds.width - Self.gap
        let isBeside = beside >= min(ideal, Self.least)
        let width = max(0, min(ideal, isBeside ? beside : (end - now) * bounds.width - 2 * Self.gap))
        name.place(
            at: CGPoint(
                x: bounds.minX + end * bounds.width + (isBeside ? Self.gap : -Self.gap), y: bounds.midY),
            anchor: isBeside ? .leading : .trailing, proposal: ProposedViewSize(width: width, height: nil))
    }
}

/// What comes, each at its time with its name beside it.
private struct MarkRow: View {
    let marks: [OneCardMark]
    let now: Date
    let tone: Tone
    let size: Double

    var body: some View {
        AtTheirTimes(places: marks.map(\.place)) {
            ForEach(marks) { mark in
                Image(systemName: mark.symbol).font(.system(size: size * 0.55, weight: .semibold))
                    .foregroundStyle(tone.softWords)
                    .frame(width: size, height: size)
                    .background(ground, in: .circle)
                    .accessibilityHidden(true)
                Group {
                    if let id = mark.threadID {
                        Link(destination: AppLink.thread(id)) { name(mark) }
                    } else {
                        name(mark)
                    }
                }
                .accessibilityLabel(mark.marks.map { $0.spoken(from: now) }.joined(separator: ". "))
            }
        }
    }

    /// Nothing shows through, as a line goes right behind it.
    private var ground: Shade {
        tone == .tinted
            ? Shade(.white.opacity(0.25))
            : Shade(Color(hex: 0xE9E9EB), dark: Color(hex: 0x3A3A3C), glass: Color(hex: 0x44464F))
    }

    private func name(_ mark: OneCardMark) -> some View {
        Text(mark.name).font(.caption2.weight(.medium)).foregroundStyle(tone.words).lineLimit(1)
            .privacySensitive()
    }
}

/// For a sign and a name of each: the sign's middle is at its place, and the name is right of
/// it, or left where there's more room.
private struct AtTheirTimes: Layout {
    let places: [Double]
    private static let gap = 4.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(
            width: proposal.width ?? sizes.reduce(0) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let signs = places.indices.map { index in
            let half = Double(subviews[2 * index].sizeThatFits(.unspecified).width) / 2
            let middle = min(bounds.maxX - half, max(bounds.minX + half, bounds.minX + places[index] * bounds.width))
            return (from: middle - half, middle: middle, to: middle + half)
        }
        var taken = Double(bounds.minX)
        for (index, sign) in signs.enumerated() {
            subviews[2 * index].place(
                at: CGPoint(x: sign.middle, y: bounds.midY), anchor: .center, proposal: .unspecified)
            let name = subviews[2 * index + 1]
            let ideal = Double(name.sizeThatFits(.unspecified).width)
            let right = (index + 1 < signs.count ? signs[index + 1].from : bounds.maxX + 2) - sign.to - Self.gap - 2
            let left = sign.from - taken - 2 * Self.gap
            let isRight = right >= ideal || right >= left
            let width = max(0, min(ideal, isRight ? right : left))
            name.place(
                at: CGPoint(x: isRight ? sign.to + Self.gap : sign.from - Self.gap, y: bounds.midY),
                anchor: isRight ? .leading : .trailing, proposal: ProposedViewSize(width: width, height: nil))
            taken = isRight ? sign.to + Self.gap + width : sign.to
        }
    }
}
