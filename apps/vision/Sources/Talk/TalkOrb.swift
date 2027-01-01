import SwiftUI

extension OrbState {
    init(_ call: TalkCall?) {
        self.init(
            isLive: call?.isLive == true, isConnected: call?.isConnected == true,
            isSpeaking: call?.state == .speaking, isWorking: call?.state == .thinking,
            isMuted: call?.muted == true)
    }
}

extension PageTalk {
    /// Of whoever is heard.
    var level: Double { call?.state == .speaking ? levels.output : levels.input }

    /// Goes from the bar to the full view, or back.
    func show(full isWanted: Bool) {
        guard isWanted != isFull else { return }
        if !flight.goes(toFull: isWanted, also: { isFull = isWanted }) {
            withAnimation(.unlessStill(.snappy)) { isFull = isWanted }
        }
    }
}

/// The orb where a talk is shown. While it's on its way from the button or back, this keeps
/// its place free.
struct TalkSign: View {
    @Environment(\.colorScheme) private var scheme
    let talk: PageTalk
    let side: Double
    @State private var id = UUID()

    private var flight: OrbFlight { talk.flight }

    var body: some View {
        OrbView(
            state: OrbState(talk.call), side: side, subject: talk.mirrored, arrival: flight.inPlace,
            memory: talk.orb
        ) { talk.level }
        .frame(width: side, height: side)
        // It takes over at once, whatever moves around it.
        .transaction { $0.animation = nil } body: { $0.opacity(flight.trip?.hasLanded == false ? 0 : 1) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            flight.sit(id, at: .init(frame: $0, isLight: scheme == .light))
        }
        .onDisappear { flight.rise(id) }
    }
}

/// The orb, as large as `TalkRoom` lets it be, or nothing without room. It shows by itself what the
/// talk does.
struct TalkOrb: View {
    let talk: PageTalk
    /// Whether that's also in a word below it.
    var hasWord = false

    var body: some View {
        GeometryReader { room in
            if room.size.height >= 1 {
                VStack(spacing: TalkRoom.gap) {
                    GeometryReader { place in
                        let side = min(place.size.width, place.size.height)
                        TalkSign(talk: talk, side: side)
                            .playsWithOrb(of: talk, side: side)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityHidden(hasWord)
                    .accessibilityLabel(OrbState(talk.staged).title)
                    .accessibilityAddTraits(.updatesFrequently)
                    if hasWord {
                        Text(OrbState(talk.staged).title)
                            .font(.title3.bold())
                            .fixedSize()
                    }
                }
                .animation(.unlessStill(.snappy), value: room.size)
            }
        }
    }
}

/// The orb, and below it the card and what's said. Those get what they need, and the orb what
/// they leave. If that's too little it gets nothing, and the talk has a small one at its head.
struct TalkRoom: Layout {
    static let gap = 6.0
    private static let spacing = 16.0
    private static let least = 44.0

    /// How high it is at least, with the last of its parts at the bottom. Without that it's as
    /// high as its parts are.
    var height: Double?
    var most = 250.0

    /// Where the orb is, and how much of the top it has to itself.
    struct Place: Equatable {
        var top = 0.0
        var height = 0.0
        var end = 0.0
    }

    func place(width: Double, room: Double, rest: Double) -> Place {
        let free = room - rest - (rest > 0 ? Self.spacing : 0)
        let own = min(free, min(width * 0.8, most))
        guard own >= Self.least else { return Place() }
        // In the middle of the upper half, if there's nothing in its way.
        let end = height == nil ? own : max(own, min(free, room / 2))
        return Place(top: (end - own) / 2, height: own, end: end + (rest > 0 ? Self.spacing : 0))
    }

    private struct Plan {
        let place: Place
        let sizes: [CGSize]
        /// Of all but the orb, with what's between them.
        let rest: Double
    }

    private func plan(_ proposal: ProposedViewSize, _ subviews: Subviews) -> Plan {
        let sizes = subviews.dropFirst().map {
            $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        }
        let heights = sizes.map { Double($0.height) }.filter { $0 > 0 }
        let rest = heights.reduce(0, +) + Self.spacing * Double(max(0, heights.count - 1))
        let width = proposal.width.map { Double($0) } ?? sizes.map { Double($0.width) }.max() ?? 0
        let room = height ?? proposal.height.map { Double($0) } ?? 0
        return Plan(place: place(width: width, room: room, rest: rest), sizes: sizes, rest: rest)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let plan = plan(proposal, subviews)
        return CGSize(
            width: proposal.width ?? plan.sizes.map(\.width).max() ?? 0,
            height: max(height ?? 0, plan.place.end + plan.rest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(.init(width: bounds.width, height: proposal.height), subviews)
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + plan.place.top),
            proposal: .init(width: bounds.width, height: plan.place.height))
        var top = bounds.minY + plan.place.end
        for (index, (view, size)) in zip(subviews.dropFirst(), plan.sizes).enumerated() {
            if height != nil, index > 0, index == plan.sizes.count - 1 { top = bounds.maxY - size.height }
            view.place(
                at: CGPoint(x: bounds.minX, y: top), proposal: .init(width: bounds.width, height: size.height))
            if size.height > 0 { top += size.height + Self.spacing }
        }
    }
}
