import SwiftUI

/// Some of the water as of some time: what a few coordinators look after, or all of it.
struct WaterPart: Sendable {
    let water: Water
    /// Which water it is.
    let count: Int
    let date: Date
    /// Nil for all of it.
    var coordinators: [String]?

    var lines: [Water.Line] {
        guard let coordinators else { return water.lines }
        let groups = coordinators.reduce(into: Set<Int>()) { $0.formUnion(water.groups[$1] ?? []) }
        return water.lines.filter { groups.contains($0.group) }
    }

    var spoken: String? { lines.spoken(at: water.minutes(at: date)) }
}

extension WaterPart: Hashable {
    static func == (one: WaterPart, other: WaterPart) -> Bool {
        one.count == other.count && one.date == other.date && one.coordinators == other.coordinators
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(count)
        hasher.combine(date)
        hasher.combine(coordinators)
    }
}

extension ThreadBoard {
    /// What these coordinators look after, or all there is; nil if they have none.
    func water(of coordinators: [String]? = nil) -> WaterPart? {
        guard let all = water.water else { return nil }
        let own = coordinators?.filter(all.isThere)
        if let own, own.isEmpty { return nil }
        return WaterPart(water: all, count: water.count, date: water.date(at: time), coordinators: own)
    }
}

/// A part of the water in a size, for its picture and its surface to be the same.
struct WaterCut: Hashable, Sendable {
    let part: WaterPart
    let size: CGSize
    var scale = 1.0
    var tint = WaterTint.light
    /// How far now is from the right edge.
    var tail = 20.0

    func painter(for lines: [Water.Line]) -> WaterPainter {
        let time = WaterTime(
            now: part.water.minutes(at: part.date), end: size.width - min(tail, size.width * 0.08))
        // One is as high as it's large among all others, as in the list.
        let height =
            part.coordinators?.count == 1
            ? WaterHeight.root(most: Double(part.water.largest))
            : .even(most: Double(time.peak(of: lines) + 1))
        return WaterPainter(
            size: size, scale: scale, time: time, height: height, tint: tint, fades: false,
            soft: max(1.5, min(5, size.width / 40)))
    }

    /// How high the water is at every few points, from 0 to 1.
    func levels(every step: Double) -> [Double] {
        let lines = part.lines
        return painter(for: lines).levels(
            of: lines, owners: [Int](repeating: 0, count: lines.count), among: 1, every: step)[1]
    }
}

/// The pictures of all pieces of water, each made once and away from the main thread.
@MainActor
final class WaterPieces {
    static let shared = WaterPieces()

    struct Made: Sendable {
        let image: CGImage?
        let spoken: String?
    }

    private static let most = 60
    private var made: [WaterCut: Made] = [:]
    /// The oldest first.
    private var order: [WaterCut] = []

    func known(_ cut: WaterCut) -> Made? { made[cut] }

    func make(_ cut: WaterCut) async -> Made {
        if let known = made[cut] { return known }
        let new = await Self.drawn(cut)
        if made.updateValue(new, forKey: cut) == nil { order.append(cut) }
        if order.count > Self.most { made[order.removeFirst()] = nil }
        return new
    }

    @concurrent
    nonisolated private static func drawn(_ cut: WaterCut) async -> Made {
        let lines = cut.part.lines
        return Made(
            image: cut.painter(for: lines).picture(of: lines),
            spoken: lines.spoken(at: cut.part.water.minutes(at: cut.part.date)))
    }
}

/// Water in a place of any size, from edge to edge and up from its foot.
struct WaterPiece: View {
    /// How far now is from the right edge.
    static let tail = 20.0

    let part: WaterPart
    /// Instead of the one for the ground it's usually on.
    var tint: WaterTint?
    var tail = Self.tail
    /// How far it goes on to both sides as it is at its edges.
    var sides = 0.0

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    /// To show until the next one is there.
    @State private var last: WaterPieces.Made?

    var body: some View {
        GeometryReader { place in
            let cut = WaterCut(
                part: part,
                size: CGSize(width: max(0, place.size.width - 2 * sides), height: place.size.height),
                scale: scale, tint: tint ?? WaterTint(in: scheme), tail: tail)
            let made = WaterPieces.shared.known(cut) ?? last
            HStack(spacing: 0) {
                if sides > 0 { edge(of: made?.image, isLast: false) }
                WaterImage(image: made?.image)
                if sides > 0 { edge(of: made?.image, isLast: true) }
            }
            .task(id: cut) {
                guard cut.size.width > 0, cut.size.height > 0 else { return }
                let made = await WaterPieces.shared.make(cut)
                if !Task.isCancelled { last = made }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(made?.spoken ?? "")
            .accessibilityHidden(made?.spoken == nil)
        }
        .allowsHitTesting(false)
    }

    private func edge(of image: CGImage?, isLast: Bool) -> some View {
        WaterImage(
            image: image.flatMap {
                $0.cropping(to: CGRect(x: isLast ? $0.width - 1 : 0, y: 0, width: 1, height: $0.height))
            }
        )
        .frame(width: sides)
    }
}

/// A little water beside words, on nothing of its own.
struct SmallWater: View {
    let part: WaterPart
    let width: Double
    let height: Double

    var body: some View {
        WaterPiece(part: part, tail: 0).frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: 4))
    }
}
