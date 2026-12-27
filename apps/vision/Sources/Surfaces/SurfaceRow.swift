import SwiftUI

/// Parts side by side where there's room for them. Those with a weight share it, the others
/// are as wide as they'd like to be. On a phone they stand below each other rather than
/// being squeezed.
struct SurfaceRow: Layout {
    enum Along: String { case start, center, end, spaceBetween, spaceAround, spaceEvenly, stretch }
    enum Across: String { case start, center, end, stretch }

    struct Weight: LayoutValueKey { static let defaultValue: Double? = nil }
    typealias Cache = [Double: Plan]

    struct Plan {
        var size = CGSize.zero
        var frames: [CGRect] = []
    }

    var along = Along.start
    var across = Across.stretch
    var spacing = 10.0
    /// What a part has at least, if it wants that much.
    var least = 140.0

    /// Laying out the same room twice is what SwiftUI does all the time. A change of the
    /// parts makes a new one of these.
    func makeCache(subviews: Subviews) -> Cache { [:] }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        plan(proposal.width.map(Double.init), subviews, &cache).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        for (view, frame) in zip(subviews, plan(bounds.width, subviews, &cache).frames) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func plan(_ width: Double?, _ views: Subviews, _ cache: inout Cache) -> Plan {
        let key = width.flatMap { $0.isFinite ? $0 : nil } ?? -1
        if let known = cache[key] { return known }
        let plan = makePlan(key < 0 ? nil : key, views)
        cache[key] = plan
        return plan
    }

    private func makePlan(_ width: Double?, _ views: Subviews) -> Plan {
        let wishes = views.map { Double($0.sizeThatFits(.unspecified).width) }
        let weights = views.map { max(0, $0[Weight.self] ?? 0) }
        guard let width else { return line(views, wishes, 0, wishes.reduce(0, +) + gaps(views.count)) }
        if let widths = Self.widths(wishes, weights, in: width - gaps(views.count), least: least) {
            return line(views, widths, 0, width)
        }
        guard !weights.contains(where: { $0 > 0 }) else {
            // All below each other, as wide as there's room.
            return stack(views.map { line([$0], [width], 0, width) }, width)
        }
        var lines: [Plan] = []
        var start = 0
        while start < views.count {
            var end = start
            var used = 0.0
            while end < views.count, end == start || used + min(wishes[end], width) <= width {
                used += min(wishes[end], width) + spacing
                end += 1
            }
            lines.append(line(Array(views[start..<end]), wishes[start..<end].map { min($0, width) }, 0, width))
            start = end
        }
        return stack(lines, width)
    }

    private func gaps(_ count: Int) -> Double { spacing * Double(max(0, count - 1)) }

    /// How wide each is in one line, or nil if that would be too narrow for one of them.
    static func widths(_ wishes: [Double], _ weights: [Double], in room: Double, least: Double) -> [Double]? {
        let shares = weights.reduce(0, +)
        guard shares > 0 else {
            guard wishes.reduce(0, +) > room else { return wishes }
            // The widest give way first.
            var left = room
            var count = wishes.count
            for wish in wishes.sorted() where wish * Double(count) <= left {
                left -= wish
                count -= 1
            }
            guard count > 0 else { return wishes }
            let most = left / Double(count)
            return most >= least ? wishes.map { min($0, most) } : nil
        }
        let fixed = zip(wishes, weights).reduce(0) { $0 + ($1.1 > 0 ? 0 : $1.0) }
        let widths = zip(wishes, weights).map { $1 > 0 ? (room - fixed) * $1 / shares : $0 }
        let isRoomy = zip(widths, wishes).allSatisfy { $0 >= min($1, least) }
        return isRoomy ? widths : nil
    }

    private func line(_ views: [LayoutSubview], _ widths: [Double], _ y: Double, _ width: Double) -> Plan {
        let heights = zip(views, widths).map { Double($0.sizeThatFits(.init(width: $1, height: nil)).height) }
        let height = heights.max() ?? 0
        let used = widths.reduce(0, +) + gaps(widths.count)
        let left = max(0, width - used)
        let count = Double(widths.count)
        var (x, gap) = (0.0, spacing)
        switch along {
        case .start, .stretch: break
        case .center: x = left / 2
        case .end: x = left
        case .spaceBetween: gap += count > 1 ? left / (count - 1) : 0
        case .spaceAround:
            x = left / count / 2
            gap += left / count
        case .spaceEvenly:
            x = left / (count + 1)
            gap += left / (count + 1)
        }
        var frames: [CGRect] = []
        for (own, wide) in zip(heights, widths) {
            let top =
                switch across {
                case .start, .stretch: 0.0
                case .center: (height - own) / 2
                case .end: height - own
                }
            frames.append(CGRect(x: x, y: y + top, width: wide, height: across == .stretch ? height : own))
            x += wide + gap
        }
        let isWide = along != .start && along != .stretch
        return Plan(size: CGSize(width: isWide ? max(width, used) : used, height: height), frames: frames)
    }

    private func line(_ views: Subviews, _ widths: [Double], _ y: Double, _ width: Double) -> Plan {
        line(Array(views), widths, y, width)
    }

    private func stack(_ lines: [Plan], _ width: Double) -> Plan {
        var plan = Plan()
        for line in lines {
            let y = plan.frames.isEmpty ? 0 : Double(plan.size.height) + spacing
            plan.frames += line.frames.map { $0.offsetBy(dx: 0, dy: y) }
            plan.size = CGSize(width: max(plan.size.width, line.size.width), height: y + line.size.height)
        }
        return plan
    }
}
