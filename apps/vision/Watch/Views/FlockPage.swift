import SwiftUI

/// All coordinators together: what there is to see when nothing waits, and after the
/// last card.
struct FlockPage: View {
    @Environment(WristDesk.self) private var desk
    let paces: [Pace]

    var body: some View {
        let isCalm = desk.stops.isEmpty
        Dial(paces: paces, width: 9)
            .overlay { middle.padding(16) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                [isCalm ? "Nothing for you" : nil, desk.attention?.calm].compactMap(\.self)
                    .joined(separator: ". ")
            )
            .accessibilityIdentifier(isCalm ? "nothing-waits" : "flock")
    }

    @ViewBuilder
    private var middle: some View {
        let working = desk.attention?.coordinators.working ?? 0
        let merged = desk.attention?.mergedLastHour ?? 0
        VStack(spacing: 0) {
            if working > 0 {
                Text("\(working)").font(.system(.largeTitle, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Shade.going)
                Text("at work").wristFont(.small)
            } else {
                Image(systemName: "checkmark").font(.title2.weight(.semibold))
                    .foregroundStyle(Shade.going)
                Text("Nobody at work").wristFont(.small).multilineTextAlignment(.center)
            }
            if merged > 0 { Text("\(merged) merged").wristFont(.small) }
        }
        .foregroundStyle(Shade.softWords)
    }
}

/// From when it is, and the coordinators one by one.
struct FlockBar: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        ReadAt(always: true).fixedSize()
        Spacer()
        let count = max(desk.attention?.coordinators.total ?? 0, desk.paces.count)
        if !desk.paces.isEmpty {
            NavigationLink(value: WristDesk.Place.mates) { Image(systemName: "list.bullet") }
                .accessibilityLabel(count == 1 ? "1 coordinator" : "\(count) coordinators")
                .accessibilityIdentifier("coordinators")
        }
    }
}

/// The coordinators, those that want something first.
struct MatesPage: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        List(desk.mates) { mate in
            NavigationLink(value: WristDesk.Place.mate(mate.id)) {
                HStack(spacing: 9) {
                    sign(mate.pace).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mate.name).wristFont(.title).lineLimit(1)
                        if let headline = mate.headline {
                            Text(headline).wristFont(.small).foregroundStyle(Shade.softWords)
                                .lineLimit(2)
                                .privacySensitive()
                        }
                        if mate.pace.hasLine {
                            PaceLine(
                                pace: mate.pace, width: 1.7, mark: 0, fill: 0.14, margin: 2,
                                saysTime: false
                            )
                            .frame(height: 18)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .accessibilityElement(children: .combine)
        }
        .navigationTitle("Coordinators")
    }

    @ViewBuilder
    private func sign(_ pace: Pace) -> some View {
        switch pace.state {
        case .waiting(let kind):
            Image(systemName: kind.symbol).font(.title3).foregroundStyle(kind.shade)
                .accessibilityLabel(kind.spoken)
        case .working: Circle().fill(Shade.going).frame(width: 9)
        case .resting: Circle().fill(Shade.hollow).frame(width: 9)
        }
    }
}

/// One coordinator, to say something to.
struct MatePage: View {
    @Environment(WristDesk.self) private var desk
    let id: String

    var body: some View {
        if let mate = desk.mates.first(where: { $0.id == id }) {
            ScrollView {
                WristCard(pace: mate.pace) {
                    VStack(spacing: 4) {
                        Text(mate.headline ?? mate.name).wristFont(.question).privacySensitive()
                        if let caption = mate.pace.caption {
                            // The line says it as well.
                            Text(caption).wristFont(.small).foregroundStyle(Shade.softWords)
                                .accessibilityHidden(mate.pace.hasLine)
                        }
                    }
                }
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .endsAboveBar()
            .navigationTitle(mate.name)
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    WriteLink(name: mate.name) { words in
                        Task { await desk.say(words, to: mate.id, called: mate.name) }
                    }
                    TalkButton(name: mate.name, subject: .init(threadID: mate.id)) {
                        Image(systemName: "waveform")
                    }
                    .mainBarButton()
                    if let stop = desk.stop(for: id) {
                        Button {
                            desk.go(to: stop)
                        } label: {
                            Image(systemName: stop.kind.bareSymbol).foregroundStyle(stop.kind.shade)
                        }
                        .accessibilityLabel(stop.kind.spoken)
                    } else {
                        Spacer()
                    }
                }
            }
        }
    }
}
