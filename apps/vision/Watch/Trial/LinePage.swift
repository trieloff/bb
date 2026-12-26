import SwiftUI

/// A trial: talk with bb over a line that stays open, and see how it held.
struct LinePage: View {
    @Environment(\.scenePhase) private var phase
    @State private var line = OpenLine()

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                switch line.state {
                case .idle, .over:
                    if let log = line.log { result(log) }
                    ForEach(LineLog.Way.allCases, id: \.self) { way in
                        Button {
                            Task { await line.start(way) }
                        } label: {
                            WristLabel(
                                title: way.rawValue,
                                symbol: way == .sound ? "waveform" : "phone.fill")
                        }
                        .wristButton()
                        .accessibilityIdentifier("line-\(way.rawValue)")
                    }
                case .connecting, .open, .broken: talk
                }
            }
        }
        .navigationTitle("Open line")
        .onChange(of: phase, initial: true) {
            line.isLowered(phase != .active)
            if phase == .background { line.note("In the background") }
        }
        .onDisappear { line.hangUp() }
    }

    @ViewBuilder
    private var talk: some View {
        WristCard {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(state)
                    Spacer(minLength: 4)
                    if let began = line.log?.began { Text(began, style: .timer).monospacedDigit() }
                }
                .wristFont(.title)
                if let breaks = line.log?.breaks, breaks > 0 {
                    Text("Broke \(LineLog.times(breaks))").wristFont(.small).foregroundStyle(Shade.softWords)
                }
                if let words = line.words {
                    Text(words.text).wristFont(.small).lineLimit(5)
                        .foregroundStyle(words.isTheirs ? Shade.words : .softWords)
                        .privacySensitive()
                }
            }
        }
        .accessibilityIdentifier("line")
        HStack(spacing: 6) {
            Button {
                line.setMuted(!line.isMuted)
            } label: {
                Image(systemName: line.isMuted ? "mic.slash.fill" : "mic.fill")
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .wristButton()
            .accessibilityLabel(line.isMuted ? "Unmute" : "Mute")
            Button {
                line.hangUp()
            } label: {
                Image(systemName: "phone.down.fill").frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .buttonBorderShape(.roundedRectangle(radius: 20))
            .accessibilityLabel("Hang up")
            .accessibilityIdentifier("hang-up")
        }
    }

    private var state: String {
        switch line.state {
        case .open: "Open"
        case .broken: "Reconnecting"
        default: "Connecting"
        }
    }

    @ViewBuilder
    private func result(_ log: LineLog) -> some View {
        WristCard {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(log.summary.enumerated()), id: \.offset) { place, words in
                    Text(words).wristFont(place == 0 ? .title : .small)
                }
                if let last = log.events.last {
                    Text(last.what).wristFont(.small).foregroundStyle(Shade.softWords)
                }
            }
        }
        .accessibilityIdentifier("line-result")
        ShareLink(item: log.text) { WristLabel(title: "Share", symbol: "square.and.arrow.up") }
            .wristButton(isMain: true)
    }
}
