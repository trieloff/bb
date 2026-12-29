import SwiftUI

/// The week's water once around: what there is to see when nothing waits, and after the
/// last card.
struct FlockPage: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        let isCalm = desk.stops.isEmpty
        ZStack {
            if let water = desk.water { WaterRing(layers: water.all, width: 14.5) }
            middle.padding(16)
        }
        .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                [isCalm ? "Nothing for you" : nil, desk.attention?.calm, desk.water?.spoken]
                    .compactMap(\.self).joined(separator: ". ")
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
                    LookTile(look: mate.look, side: 26, sign: sign(mate.pace)).padding(.trailing, 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mate.name).wristFont(.title).lineLimit(1)
                        if let headline = mate.headline {
                            Text(headline).wristFont(.small).foregroundStyle(Shade.softWords)
                                .lineLimit(2)
                                .privacySensitive()
                        }
                        if let water = mate.water {
                            LayeredWater(layers: water, tail: 3).frame(height: 18)
                                .clipShape(.rect(cornerRadius: 3))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(spoken(mate.pace))
        }
        .navigationTitle("Coordinators")
    }

    private func spoken(_ pace: Pace) -> String {
        switch pace.state {
        case .waiting(let kind): kind.spoken
        case .working: "Working"
        case .resting: ""
        }
    }

    private func sign(_ pace: Pace) -> TileSign? {
        switch pace.state {
        case .waiting(let kind): TileSign(symbol: kind.symbol, shade: kind.shade)
        case .working: TileSign(symbol: "circle.dotted")
        case .resting: nil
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
                WristCard(water: mate.water) {
                    VStack(spacing: 4) {
                        Text(mate.headline ?? mate.name).wristFont(.question).privacySensitive()
                        if let caption = mate.pace.caption {
                            Text(caption).wristFont(.small).foregroundStyle(Shade.softWords)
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
