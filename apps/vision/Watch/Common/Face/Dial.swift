import SwiftUI

/// All coordinators once around, a mark for each: first those that wait for the person,
/// then those at work, then the others.
struct Dial: View {
    let paces: [Pace]
    var width = 7.0
    /// In place of the colours of the states, on a ground of one or where the system
    /// paints. They differ by their strength then.
    var only: Shade?

    @Environment(\.colorScheme) private var scheme

    /// Shorter marks than that are only a pattern. Those alike become one.
    private static let shortest = 4.5

    var body: some View {
        Canvas { context, size in
            let radius = (min(size.width, size.height) - width) / 2
            guard radius > 0 else { return }
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            for mark in Self.marks(of: paces, around: 2 * .pi * radius) {
                var path = Path()
                path.addArc(
                    center: centre, radius: radius, startAngle: .radians(mark.from - .pi / 2),
                    endAngle: .radians(mark.to - .pi / 2), clockwise: false)
                if mark.isWhole { path.closeSubpath() }
                context.stroke(
                    path,
                    with: .color(
                        (only?.opacity(mark.state.strength) ?? mark.state.shade).color(in: scheme)),
                    style: StrokeStyle(lineWidth: width))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let working = paces.count { $0.state == .working }
        return "\(paces.count) coordinators, \(working) at work"
    }

    enum State: Int, Comparable {
        case stands, asks, works, rests

        init(_ pace: Pace) {
            self =
                switch pace.state {
                case .waiting(let kind): kind.tone == .red ? .stands : .asks
                case .working: .works
                case .resting: .rests
                }
        }

        static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }

        fileprivate var strength: Double {
            switch self {
            case .stands, .asks: 1
            case .works: 0.6
            case .rests: 0.25
            }
        }

        fileprivate var shade: Shade {
            switch self {
            case .stands: .alarming
            case .asks: .asking
            case .works: .going
            case .rests: Shade(.white.opacity(0.24))
            }
        }
    }

    struct Mark: Equatable {
        let state: State
        /// Both in radians from the top.
        let from: Double
        let to: Double

        var isWhole: Bool { to - from >= 2 * .pi }
    }

    /// Where the marks lie on a circle that's so long.
    static func marks(of paces: [Pace], around length: Double) -> [Mark] {
        guard !paces.isEmpty else { return [Mark(state: .rests, from: 0, to: 2 * .pi)] }
        let states = paces.map(State.init).sorted()
        let step = 2 * .pi / Double(states.count)
        let isFine = length / Double(states.count) < shortest
        var groups: [(state: State, first: Int, count: Int)] = []
        for (index, state) in states.enumerated() {
            if isFine, groups.last?.state == state {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((state, index, 1))
            }
        }
        guard groups.count > 1 else { return [Mark(state: groups[0].state, from: 0, to: 2 * .pi)] }
        let gap = isFine ? min(step, 2.4 / length * 2 * .pi) : step * 0.28
        return groups.map { group in
            let from = Double(group.first) * step
            return Mark(
                state: group.state, from: from + gap / 2,
                to: from + Double(group.count) * step - gap / 2)
        }
    }
}
