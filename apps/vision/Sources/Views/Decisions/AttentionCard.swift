import SwiftUI

/// What waits, as one card: sign and name, what, what's at stake, and the water.
/// The answers stand below it. Its links open with `opensLinks` around it.
struct AttentionCard: View {
    @Environment(AppModel.self) private var model

    enum Size {
        /// For the inbox on a phone.
        case regular
        /// For wide windows and Apple Vision Pro.
        case large
        /// For a strip or a menu: no water.
        case compact
        /// For a talk on the flat half of a folded iPhone Duo, where there's little height.
        case low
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
    /// Opens the thread; the name shows that it can.
    var open: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: isLow ? 4 : 8) {
                header
                if let title = stop.title {
                    if let band {
                        AskedText(title, stop.links ?? CardLinks(), band: band)
                    } else {
                        LinkedWords(title, stop.links)
                            .font(size == .compact ? .title3.bold() : .title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
            .padding(.top, isLow ? 13 : 16)
            .accessibilityElement(children: .combine)
            if size != .compact, let water {
                WaterPiece(part: water).frame(height: waterHeight).padding(.top, isLow ? 6 : 8)
            } else {
                Color.clear.frame(height: isLow ? 14 : 16)
            }
        }
        .foregroundStyle(tone.words)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.ground)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }

    private var isLow: Bool { size == .low }

    /// What there is to look at needs the room more than the water does.
    private var waterHeight: Double {
        if isLow { return 48 }
        guard size == .large, case .one(let entry) = stop else { return 32 }
        return entry.hasPictures || entry.questionPictures != nil ? 32 : 64
    }

    /// For the question, in the colour of the thread whose name it has. Nil where there's only room
    /// for all of it in one size.
    private var band: Shade? {
        guard size == .regular || size == .large, let id = stop.paceID else { return nil }
        return SkyColours(hue: model.board.cover(of: id, named: stop.name).hue).band
    }

    private var header: some View {
        HStack(spacing: 10) {
            // The headline says the same.
            StopTile(stop: stop, side: 27).padding(.top, -3)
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
        .font(isLow ? .headline : .subheadline.bold())
    }
}

/// Whose it is, with what it is at the corner. What's of several threads is only a sign.
struct StopTile: View {
    let stop: Attention.Stop
    let side: Double

    var body: some View {
        let sign = TileSign(symbol: stop.kind.symbol, shade: stop.kind.shade)
        if case .one(let entry) = stop, let id = stop.paceID {
            ThreadTile(id: id, name: entry.name, side: side, sign: sign)
        } else {
            EventDisc(sign: sign, side: side)
        }
    }
}

/// One of the things that wait, small, to go to it.
struct AttentionChip: View {
    let stop: Attention.Stop
    var isSelected = false

    static let height = 56.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            // Beside both lines, for the sign at its corner to cover neither.
            HStack(spacing: 12) {
                StopTile(stop: stop, side: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(stop.label).bold(isSelected).frame(maxWidth: 150, alignment: .leading)
                    TimelineView(.everyMinute) { time in
                        let brief = stop.brief(at: time.date)
                        Text(brief)
                            .accessibilityLabel(
                                brief == stop.kind.spoken || stop.kind == .loose
                                    ? brief : "\(stop.kind.spoken), \(brief)")
                            .foregroundStyle(Shade.softWords)
                            .frame(maxWidth: 170, alignment: .leading)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .font(.body)
        // Two lines are all there's room for.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .lineLimit(1)
        .foregroundStyle(Shade.words)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(minWidth: 96, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(paces.count == 1 ? "1 other" : "\(paces.count) others")
            Text(Word.atWork(paces.count { $0.state == .working })).foregroundStyle(Shade.softWords)
            Spacer(minLength: 0)
        }
        .font(.body)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .lineLimit(1)
        .foregroundStyle(Shade.words)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(width: 140, height: AttentionChip.height, alignment: .leading)
        .background(Shade.paper)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
