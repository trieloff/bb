import SwiftUI

/// What waits, as one card: sign and name, what, what's at stake, and the water.
/// The answers stand below it.
struct AttentionCard: View {
    enum Size {
        /// For the inbox on a phone.
        case regular
        /// For wide windows and Apple Vision Pro.
        case large
        /// For a strip or a menu: no water.
        case compact
    }

    let stop: Attention.Stop
    /// "1 of 7", if there are more.
    var place: String?
    /// Of the coordinator it's from.
    var water: WaterPart?
    var size = Size.regular
    /// `stop.kind.tone` fills the card with its colour. That's for the Home Screen,
    /// where it has to be found among others; in the app only its sign has it.
    var tone = Tone.plain
    /// The colour of the thread it's from, for a disc behind its sign.
    var disc: Shade?
    /// Opens the thread; the name shows that it can.
    var open: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                header
                if let title = stop.title {
                    Text(title)
                        .font(titleFont)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if case .one(let entry) = stop {
                    if entry.kind == .approval, let command = entry.detail {
                        Text(command)
                            .font(.code(.subheadline))
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(tone.words.opacity(0.12), in: .rect(cornerRadius: 9))
                            .padding(.top, 5)
                    }
                    TimelineView(.everyMinute) { time in
                        Text(entry.standing(at: time.date)).foregroundStyle(tone.softWords)
                            .accessibilityLabel(entry.spokenStanding(at: time.date))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 13)
            .accessibilityElement(children: .combine)
            if size != .compact, let water {
                WaterPiece(part: water).frame(height: size == .large ? 64 : 48).padding(.top, 6)
            } else {
                Color.clear.frame(height: 14)
            }
        }
        .foregroundStyle(tone.words)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.ground)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }

    private var titleFont: Font {
        switch size {
        case .regular: .title2.bold()
        case .large: .title.bold()
        case .compact: .title3.bold()
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: stop.kind.symbol)
                .foregroundStyle(tone == .plain ? stop.kind.shade : tone.words)
                .onDisc(disc)
                // The headline says the same.
                .accessibilityHidden(true)
            if let open {
                Button(action: open) {
                    HStack(spacing: 5) {
                        Text(stop.headline).lineLimit(1)
                        Image(systemName: "chevron.forward").font(.caption.bold())
                    }
                    // A finger needs more than a line of text.
                    .padding(.vertical, 11)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -11)
                .accessibilityLabel("\(stop.headline). Open thread")
            } else {
                Text(stop.headline).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let place {
                Text(place).font(.subheadline).monospacedDigit().foregroundStyle(tone.softWords)
                    .fixedSize()
            }
        }
        .font(.headline)
    }
}

extension View {
    /// A sign among words on a round ground, which takes no more height than they do.
    @ViewBuilder
    fileprivate func onDisc(_ ground: Shade?) -> some View {
        if let ground {
            imageScale(.small)
                .frame(width: 27, height: 27)
                .background(ground, in: .circle)
                .padding(.vertical, -3)
        } else {
            self
        }
    }
}

/// One of the things that wait, small, to go to it.
struct AttentionChip: View {
    let stop: Attention.Stop
    var water: WaterPart?
    /// The colour of the thread it's from, for a disc behind its sign.
    var disc: Shade?
    var isSelected = false

    static let height = 74.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: stop.kind.symbol)
                    .foregroundStyle(stop.kind.shade)
                    .onDisc(disc)
                    .accessibilityHidden(true)
                Text(stop.label).bold().frame(maxWidth: 150, alignment: .leading)
            }
            TimelineView(.everyMinute) { time in
                let brief = stop.brief(at: time.date)
                Text(brief)
                    .accessibilityLabel(brief == stop.kind.spoken || stop.kind == .loose ? brief : "\(stop.kind.spoken), \(brief)")
                    .foregroundStyle(Shade.softWords)
                    .frame(maxWidth: 170, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .font(.body)
        // Two lines and the drawing are all there's room for.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .lineLimit(1)
        .foregroundStyle(Shade.words)
        .padding(.horizontal, 11)
        .padding(.top, 8)
        .frame(minWidth: 96, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .background(alignment: .bottom) {
            if let water { WaterPiece(part: water).frame(height: 22) }
        }
        .background(Shade.paper)
        .clipShape(shape)
        .overlay { if isSelected { shape.strokeBorder(Shade.link, lineWidth: 2) } }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The coordinators that want nothing, all in one chip at the end.
struct OthersChip: View {
    let paces: [Pace]
    let water: WaterPart?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(paces.count == 1 ? "1 other" : "\(paces.count) others").bold()
            Text(Word.atWork(paces.count { $0.state == .working })).foregroundStyle(Shade.softWords)
            Spacer(minLength: 0)
        }
        .font(.body)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .lineLimit(1)
        .foregroundStyle(Shade.words)
        .padding(.horizontal, 11)
        .padding(.top, 8)
        .frame(width: 140, height: AttentionChip.height, alignment: .leading)
        .background(alignment: .bottom) {
            if let water { WaterPiece(part: water).frame(height: 24) }
        }
        .background(Shade.paper)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
