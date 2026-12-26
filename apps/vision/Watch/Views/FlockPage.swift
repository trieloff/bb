import SwiftUI

/// All coordinators together: what there is to see when nothing waits, and after the
/// last card.
struct FlockPage: View {
    @Environment(WristDesk.self) private var desk
    let paces: [Pace]
    @State private var offersTrial = false

    var body: some View {
        let isCalm = desk.stops.isEmpty
        let count = desk.attention?.coordinators.total ?? 0
        ScrollView {
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        if isCalm { Text("Nothing for you").wristFont(.title) }
                        if count > 0, let calm = desk.attention?.calm {
                            Text(calm).wristFont(isCalm ? .body : .title)
                        }
                        ReadAt(always: true)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.top, 7)
                    if paces.contains(where: \.hasLine) {
                        Flock(paces: paces, strength: 0.4, width: 1).frame(height: 36)
                    } else {
                        Color.clear.frame(height: 3)
                    }
                }
                .foregroundStyle(Shade.words)
                .background(Shade.paper)
                .clipShape(.rect(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(isCalm ? "nothing-waits" : "flock")
                if !paces.isEmpty {
                    NavigationLink(value: WristDesk.Place.mates) {
                        WristLabel(title: count == 1 ? "1 coordinator" : "\(max(count, paces.count)) coordinators")
                    }
                    .wristButton()
                    .accessibilityIdentifier("coordinators")
                }
                if offersTrial {
                    NavigationLink(value: WristDesk.Place.line) {
                        WristLabel(title: "Open line", symbol: "waveform")
                    }
                    .wristButton()
                    .accessibilityIdentifier("open-line")
                }
            }
            .belowWristTitle()
        }
        .task { offersTrial = await Trial.isOffered() }
    }
}

/// The coordinators, those that want something first.
struct MatesPage: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        List(desk.mates) { mate in
            NavigationLink(value: WristDesk.Place.mate(mate.id)) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if case .waiting(let kind) = mate.pace.state {
                            Image(systemName: kind.symbol).foregroundStyle(kind.shade)
                                .accessibilityLabel(kind.spoken)
                        }
                        Text(mate.name).lineLimit(1)
                    }
                    .wristFont(.body)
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
                .padding(.vertical, 4)
            }
            .accessibilityElement(children: .combine)
        }
        .navigationTitle("Coordinators")
    }
}

/// One coordinator, to say something to.
struct MatePage: View {
    @Environment(WristDesk.self) private var desk
    let id: String

    var body: some View {
        if let mate = desk.mates.first(where: { $0.id == id }) {
            ScrollView {
                VStack(spacing: 6) {
                    WristCard(pace: mate.pace) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mate.headline ?? mate.name).wristFont(.title).privacySensitive()
                            if let caption = mate.pace.caption {
                                // The line says it as well.
                                Text(caption).wristFont(.small).foregroundStyle(Shade.softWords)
                                    .accessibilityHidden(mate.pace.hasLine)
                            }
                        }
                    }
                    SayLink(name: mate.name, isMain: true) { words in
                        Task { await desk.say(words, to: mate.id, called: mate.name) }
                    }
                    if let stop = desk.stop(for: id) {
                        Button {
                            desk.go(to: stop)
                        } label: {
                            WristLabel(title: stop.kind.spoken, symbol: stop.kind.symbol)
                        }
                        .wristButton()
                    }
                }
            }
            .navigationTitle(mate.name)
        }
    }
}
