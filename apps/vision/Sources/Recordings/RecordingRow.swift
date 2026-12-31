import SwiftUI

/// Recordings below each other, equally wide.
struct RecordingRows: View {
    @Environment(Conversation.self) private var conversation: Conversation?
    let recordings: [Recording]
    var alignment = HorizontalAlignment.leading

    var body: some View {
        if !recordings.isEmpty {
            VStack(alignment: alignment, spacing: RecordingRow.gap) {
                ForEach(Array(recordings.enumerated()), id: \.offset) { _, recording in
                    if let conversation {
                        RecordingRow(from: conversation, recording: recording)
                    } else {
                        InlineText(text: recording.link)
                    }
                }
            }
        }
    }
}

/// Plays a recording where it stands.
struct RecordingRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.groupsForVoiceOver) private var groups
    @Environment(\.messageActions) private var actions
    @Environment(\.isInPanel) private var isInPanel
    let source: any RecordingSource
    let recording: Recording
    /// What else is said of it, below its name.
    var detail: String?
    /// For one that's an answer.
    var taking: Taking?
    var widest = usualWidest
    @State private var nearness = Nearness.far
    @State private var width = 0.0
    /// Where a finger has it, in seconds.
    @State private var held: Double?
    /// Counts how often VoiceOver moved it, to say where it is then.
    @State private var moves = 0

    /// How one takes it as an answer. Playing it doesn't.
    struct Taking {
        let choice: AttentionChoice
        var hasShortcut = true
        let action: () -> Void
    }

    init(
        from source: any RecordingSource, recording: Recording, detail: String? = nil, taking: Taking? = nil,
        widest: Double = usualWidest
    ) {
        (self.source, self.recording, self.detail) = (source, recording, detail)
        (self.taking, self.widest) = (taking, widest)
    }

    static let gap = 8.0
    private static let margin = 12.0
    private static let above = 10.0
    private static let below = 2.0
    private static let usualWidest = 420.0
    /// How far VoiceOver goes at a time.
    private static let step = 5.0
    #if os(visionOS)
        private static let reach = 60.0
    #else
        private static let reach = 44.0
    #endif

    // MARK: - How high it is

    /// What its name has of the width.
    static func room(in width: Double) -> Double { min(width, usualWidest) - reach - 3 * margin }

    /// - Parameters:
    ///   - name: how high its name is.
    ///   - line: how high the time is, which is below the wave if it's large.
    static func height(name: Double, line: Double, _ size: DynamicTypeSize) -> Double {
        above + name + reach + below + (size.isAccessibilitySize ? line + above : 0)
    }

    // MARK: - What's known

    private var player: RecordingPlayer { .shared }
    private var piece: RecordingPlayer.Piece { source.piece(recording) }
    private var wave: Wave? { source.recordings.waves[recording.source] }
    private var fault: Recordings.Fault? { source.recordings.faults[recording.source] }
    private var seconds: Double? { wave?.seconds ?? recording.seconds }
    private var isPlaying: Bool { player.playing == piece }
    private var time: Double { min(held ?? player.time(of: piece), wave?.seconds ?? .infinity) }
    private var canPlay: Bool { fault != .unplayable && !WebShell.isTalking }

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: Self.margin))
        layout {
            HStack(spacing: Self.margin) {
                playButton
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        Text(recording.name).font(.subheadline.weight(.medium))
                        if let detail { Text(detail).font(.subheadline).foregroundStyle(Shade.softWords) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying || nearness == .far)) { _ in
                        progress
                    }
                }
                .padding(.top, Self.above)
                .padding(.bottom, Self.below)
            }
            if let taking { takeButton(taking) }
        }
        .padding(.horizontal, Self.margin)
        .frame(maxWidth: widest)
        .background(isInPanel ? .hollow : Shade.paper, in: GalleryCard.shape)
        .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
        .contentShape(.contextMenuPreview, GalleryCard.shape)
        .contextMenu { menu }
        .isOneStop(card)
        .tellsNearness { nearness = $0 }
        .task(id: nearness == .far) {
            if nearness != .far { await source.findWave(of: recording.source) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording")
    }

    private var playButton: some View {
        Button(action: toggle) {
            ZStack {
                if player.awaited == piece {
                    ProgressView().controlSize(.small).tint(Shade.onWords)
                } else {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Shade.onWords)
                }
            }
            .frame(width: 38, height: 38)
            .background(Shade.inWords, in: .circle)
            .frame(width: Self.reach, height: Self.reach)
            .contentShape(.circle)
            .lightsUp(in: .circle)
        }
        .buttonStyle(.plain)
        .opacity(canPlay ? 1 : 0.4)
        .disabled(!canPlay)
        .accessibilityLabel("\(isPlaying ? "Pause" : "Play") \(recording.name)")
        .accessibilityIdentifier("play")
    }

    private func takeButton(_ taking: Taking) -> some View {
        let isMain = taking.choice.isMain
        return Button(action: taking.action) {
            Text("Take")
                .font(.subheadline.bold())
                .foregroundStyle(isMain ? Shade(.white) : .link)
                .padding(.horizontal, 15)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: Self.reach)
                .background(isMain ? Shade.suggestion : .linkGround, in: .capsule)
                .contentShape(.capsule)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        .padding(.bottom, typeSize.isAccessibilitySize ? Self.above : 0)
        .keyboardShortcut(isMain && taking.hasShortcut ? .init(.return, modifiers: .command) : nil)
        .accessibilityLabel("Take \(recording.name)")
        .accessibilityHint(isMain ? "Suggested" : "")
        .accessibilityIdentifier("answer-\(taking.choice.id)")
    }

    private var progress: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout =
            isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Group {
                if let words = faultWords {
                    Text(words)
                        .font(.footnote)
                        .foregroundStyle(Shade.softWords)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    WaveLine(wave: wave, part: wave.map { time / max($0.seconds, 0.01) } ?? 0)
                }
            }
            .frame(height: Self.reach)
            .contentShape(.rect)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onTapGesture { place in
                guard let wave, width > 0 else { return }
                player.go(to: place.x / width * wave.seconds, in: piece)
            }
            .swipesSideways(isInner: true) {
                guard let wave, width > 0 else { return }
                held = min(max(0, player.time(of: piece) + $0 / width * wave.seconds), wave.seconds)
            } ended: { _ in
                if let held { player.go(to: held, in: piece) }
                held = nil
            }
            .accessibilityElement()
            .accessibilityLabel(spoken)
            .accessibilityValue(spokenPlace)
            .accessibilityAdjustableAction { go(isOn: $0 == .increment) }
            // As wide as its length needs, for the wave not to move while it counts.
            Text(length ?? "0:00").hidden()
                .overlay(alignment: isLarge ? .leading : .trailing) {
                    if let length { Text(time > 0 || isPlaying ? ShowingSign.length(Int(time)) : length) }
                }
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Shade.softWords)
                .padding(.bottom, isLarge ? Self.above : 0)
                .accessibilityHidden(true)
        }
    }

    private var length: String? { seconds.map { ShowingSign.length(Recording.whole($0)) } }

    private var faultWords: String? {
        guard player.awaited != piece else { return nil }
        return switch fault {
        case .gone, .unreachable: "Unavailable"
        case .unplayable: "Can’t be played"
        // The way one plays it is the way to get it.
        case .waits(let bytes?) where wave == nil: Int64(bytes).formatted(.byteCount(style: .file))
        case .waits, nil: nil
        }
    }

    // MARK: - What it does

    private func toggle() {
        if isPlaying { return player.pause() }
        if player.awaited == piece { return player.giveWay() }
        guard canPlay else { return }
        Task { await source.play(recording) }
    }

    private func go(isOn: Bool) {
        guard let wave else { return }
        moves += 1
        player.go(to: min(player.time(of: piece) + (isOn ? Self.step : -Self.step), wave.seconds), in: piece)
    }

    private func copy() {
        Task {
            guard let file = await source.recording(recording.source, isAsked: true),
                let copy = NSItemProvider(contentsOf: file)
            else { return }
            UIPasteboard.general.itemProviders = [copy]
        }
    }

    private var shared: RecordingFile {
        RecordingFile { [source, address = recording.source] in
            await source.recording(address, isAsked: true)
        }
    }

    private var quote: String {
        recording.link.characters.isEmpty ? recording.name : "[\(recording.name)](\(recording.source))"
    }

    @ViewBuilder
    private var menu: some View {
        if let reply = actions.reply {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(quote) }
        }
        Button("Copy", systemImage: "document.on.document", action: copy)
        ShareLink(item: shared, preview: SharePreview(recording.name)) {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
    }

    // MARK: - What's said of it

    private var spoken: String { recording.spoken(seconds: seconds) }

    private var spokenPlace: String {
        _ = moves
        return faultWords ?? (time >= 1 ? Recording.spokenLength(time) : "")
    }

    private var card: SpokenCard {
        var others = [SpokenCard.Other(name: isPlaying ? "Pause" : "Play") { toggle() }]
        if let taking { others.insert(.init(name: "Take", action: taking.action), at: 0) }
        if let reply = actions.reply { others.append(.init(name: "Reply") { reply(quote) }) }
        others.append(.init(name: "Copy") { copy() })
        let value = [detail ?? "", taking?.choice.isMain == true ? "Suggested" : "", spokenPlace]
        var card = SpokenCard(label: spoken, value: value.filter { !$0.isEmpty }.joined(separator: ", "), others: others)
        card.traits = [.isButton, .startsMediaSession]
        if canPlay { card.open = { toggle() } }
        card.adjust = { go(isOn: $0) }
        return card
    }
}

/// A wave in bars, of which those that were played have the thread's colour. A line as long as
/// it isn't known.
private struct WaveLine: View {
    let wave: Wave?
    /// How much of it was played.
    let part: Double

    var body: some View {
        let bars = Bars(wave: wave)
        bars.fill(.tertiary)
            .overlay {
                if part > 0 {
                    bars.fill(Shade.inWords)
                        .mask { Rectangle().scaleEffect(x: min(part, 1), anchor: .leading) }
                }
            }
            .frame(height: 28)
            .frame(maxHeight: .infinity)
    }

    private struct Bars: Shape {
        let wave: Wave?
        private static let wide = 2.5
        private static let gap = 2.0

        func path(in frame: CGRect) -> Path {
            guard let wave else {
                return Path(CGRect(x: frame.minX, y: frame.midY - 0.75, width: frame.width, height: 1.5))
            }
            let step = Self.wide + Self.gap
            let levels = wave.bars(Int((frame.width + Self.gap) / step))
            return Path { path in
                for (index, level) in levels.enumerated() {
                    let height = max(Self.wide, level * frame.height)
                    path.addRoundedRect(
                        in: CGRect(
                            x: frame.minX + Double(index) * step, y: frame.midY - height / 2,
                            width: Self.wide, height: height),
                        cornerSize: CGSize(width: Self.wide / 2, height: Self.wide / 2))
                }
            }
        }
    }
}
