import SwiftUI

/// The measures of the band and of the strip it becomes.
struct WaterMeasures: Equatable, Sendable {
    var water = 72.0
    var bars = 18.0
    var strip = 30.0
    var names = 16.0
    static let gap = 2.0

    init(scaledBy scale: Double = 1) {
        water *= scale
        bars *= scale
        strip *= scale
        names *= scale
    }

    /// The water with what hangs below it.
    var whole: Double { water + Self.gap + bars }
    var bandHeight: Double { whole + Self.gap + names }
    var stripHeight: Double { strip + Self.gap + names }

    /// How the band gives way once its top has gone `past` the upper edge.
    func squeezed(past: Double) -> (water: Double, bars: Double, share: Double) {
        let height = min(whole, max(strip, whole - max(0, past)))
        let share = (whole - height) / (whole - strip)
        let bars = bars * pow(1 - share, 1.5)
        return (height - bars - Self.gap * (1 - share), bars, share)
    }
}

/// All that was open in the last week, and what landed. As the list goes up under the
/// title, it gets lower until it's as high as the strip that stays.
struct WaterBand: View {
    let band: WaterPictures.Band?
    let strip: WaterPictures.Strip?
    let measures: WaterMeasures
    /// How many rows are above it already.
    let above: Int
    /// Where the title ends.
    let top: Double
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let measures = measures
        let top = top
        VStack(alignment: .leading, spacing: WaterMeasures.gap) {
            if reducesMotion {
                WaterImage(image: band?.water).frame(height: measures.water)
                WaterImage(image: band?.landed).frame(height: measures.bars)
            } else {
                ZStack {
                    WaterImage(image: band?.water).visualEffect { view, place in
                        Self.water(view, place, measures, top) { 1 - $0 }
                    }
                    WaterFill(strip: strip, count: above).visualEffect { view, place in
                        Self.water(view, place, measures, top) { $0 }
                    }
                }
                .frame(height: measures.water)
                WaterImage(image: band?.landed).frame(height: measures.bars).visualEffect { view, place in
                    let before = measures.water + WaterMeasures.gap
                    let past = max(0, top + before - place.frame(in: .scrollView).minY)
                    let now = measures.squeezed(past: past)
                    let y = past + now.water + WaterMeasures.gap * (1 - now.share)
                    return view.scaleEffect(y: now.bars / measures.bars, anchor: .top)
                        .offset(y: y - before)
                        .opacity(1 - now.share)
                }
            }
            WaterDays(days: band?.days ?? [], height: measures.names)
        }
        .accessibilityHidden(true)
    }

    /// Low enough for the room that's left below the title.
    nonisolated private static func water(
        _ view: EmptyVisualEffect, _ place: GeometryProxy, _ measures: WaterMeasures,
        _ top: Double, opacity: (Double) -> Double
    ) -> some VisualEffect {
        let past = max(0, top - place.frame(in: .scrollView).minY)
        let now = measures.squeezed(past: past)
        return view.scaleEffect(y: now.water / measures.water, anchor: .top)
            .offset(y: past)
            .opacity(opacity(turned(now.share)))
    }

    /// How far the band has turned into the strip's water, which is grey at first.
    nonisolated private static func turned(_ share: Double) -> Double {
        min(1, max(0, (share - 0.15) / 0.75))
    }
}

/// A finished picture, as wide as there's room.
struct WaterImage: View {
    let image: CGImage?

    var body: some View {
        if let image { Image(decorative: image, scale: 1).resizable() } else { Color.clear }
    }
}

/// The water of the rows one has been through, in front of all the other in grey.
struct WaterFill: View {
    let strip: WaterPictures.Strip?
    let count: Int
    /// Whether the next row comes before this one could fill in.
    var isQuick = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ZStack {
            WaterImage(image: strip?.empty)
            WaterImage(image: strip?.full)
                .clipShape(Level(levels: strip?.levels ?? [], count: Double(count)))
                .animation(reducesMotion || isQuick ? nil : .smooth(duration: 0.25), value: count)
        }
    }

    private struct Level: Shape {
        let levels: [[Double]]
        var count: Double

        var animatableData: Double {
            get { count }
            set { count = newValue }
        }

        func path(in rect: CGRect) -> Path {
            guard let last = levels.indices.last else { return Path() }
            let low = levels[min(last, max(0, Int(count)))]
            let high = levels[min(last, max(0, Int(count) + 1))]
            let share = count - count.rounded(.down)
            return Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                for place in low.indices {
                    let level = low[place] + (high[place] - low[place]) * share
                    path.addLine(
                        to: CGPoint(
                            x: rect.minX + rect.width * Double(place) / Double(max(1, low.count - 1)),
                            y: rect.maxY - rect.height * level))
                }
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

struct WaterDays: View {
    let days: [WaterDay]
    let height: Double

    var body: some View {
        ZStack {
            ForEach(days) { day in
                Text(day.name).fixedSize().position(x: day.x, y: height / 2)
            }
        }
        .font(.system(size: height * 0.69, weight: .medium))
        .foregroundStyle(Shade.softWords)
        .frame(height: height)
        .frame(maxWidth: .infinity)
    }
}

/// What stays of the band at the top: the week, and how much of what's open one has been
/// through.
struct WaterStrip: View {
    let pictures: WaterPictures
    let measures: WaterMeasures
    /// The water goes on beside the list, the numbers don't.
    let sides: Sides
    let count: Int
    let isQuick: Bool

    var body: some View {
        let strip = pictures.strip
        let open = strip.map { $0.open[min(count, $0.open.count - 1)] } ?? 0
        let all = strip?.open.last ?? 0
        let isBelow = hasNoRoomAbove
        VStack(alignment: .leading, spacing: WaterMeasures.gap) {
            WaterFill(strip: strip, count: count, isQuick: isQuick)
                .frame(height: measures.strip)
                .overlay(alignment: .topTrailing) { if !isBelow { tally(open, all) } }
            WaterDays(
                days: isBelow ? days.filter { $0.x < edge } : days, height: measures.names
            )
            .overlay(alignment: .trailing) { if isBelow { tally(open, all) } }
        }
        .background(alignment: .top) {
            VStack(spacing: 0) {
                Shade.ground.color(in: scheme)
                LinearGradient(
                    colors: [Shade.ground.color(in: scheme), Shade.ground.color(in: scheme).opacity(0)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 14)
            }
            .padding(.bottom, -14)
            .ignoresSafeArea(edges: .top)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(open) of \(all) open, down to here")
        .accessibilityIdentifier("water-strip")
        .padding(.leading, -sides.leading)
        .padding(.trailing, -sides.trailing)
    }

    @Environment(\.colorScheme) private var scheme
    private var days: [WaterDay] { pictures.band?.days ?? [] }
    /// What the numbers need, and where they begin.
    private var room: Double { measures.names * 5.5 }
    private var edge: Double {
        (pictures.band?.time.end ?? 0) - sides.trailing - room
    }

    private func tally(_ open: Int, _ all: Int) -> some View {
        Text("\(open) of \(all)")
            .font(.system(size: measures.names * 0.69, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Shade.words)
            .padding(.trailing, WaterPictures.tail + sides.trailing)
    }

    /// Whether the water would stand behind the numbers.
    private var hasNoRoomAbove: Bool {
        guard let last = pictures.strip?.levels.last, let end = pictures.band?.time.end else { return false }
        let share = Double(last.count) / (end + WaterPictures.tail)
        let level = last.dropFirst(max(0, Int(edge * share))).prefix(Int(room * share) + 1).max() ?? 0
        return (1 - level) * measures.strip < measures.names * 0.9
    }
}
