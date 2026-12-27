import SwiftUI

/// What the app opens with: a button to talk with bb, and the talk.
struct TalkPage: View {
    @Environment(OpenLine.self) private var line
    @Environment(\.isLuminanceReduced) private var isDim

    var body: some View {
        if !line.isLive {
            TalkStart()
        } else if isDim {
            DimTalk()
        } else {
            LiveTalk()
        }
    }
}

private struct TalkStart: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    @State private var isTrial = false

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            if let reason = line.reason { over(reason) }
            Button {
                Task { await line.start() }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "waveform")
                        .font(.system(size: line.reason == nil ? 36 : 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .background(Shade.suggestion.dark, in: .circle)
                    Text("Talk").wristFont(.title).foregroundStyle(Shade.words)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .handGestureShortcut(.primaryAction, isEnabled: desk.page == .talk)
            .accessibilityIdentifier("talk-start")
            Spacer(minLength: 0)
            if let first = desk.stops.first {
                Button {
                    withAnimation { desk.go(to: first) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: first.kind.symbol).foregroundStyle(first.kind.shade)
                            .accessibilityHidden(true)
                        Text(desk.stops.count == 1 ? "1 thing waits" : "\(desk.stops.count) things wait")
                    }
                    .wristFont(.small)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("what-waits")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Shade.softWords)
        .task { isTrial = await Trial.isOffered() }
    }

    /// Smaller where something else has to be said.
    private var size: Double { line.reason == nil ? 88 : 60 }

    /// Why the last talk ended. While it's tried out, the log goes along to share.
    @ViewBuilder
    private func over(_ reason: String) -> some View {
        Group {
            if isTrial, let log = line.log {
                ShareLink(item: log.text) {
                    Text("\(reason) \(Image(systemName: "square.and.arrow.up"))")
                }
                .buttonStyle(.plain)
            } else {
                Text(reason)
            }
        }
        .wristFont(.small)
        .foregroundStyle(Shade.softWords)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(reason)
        .accessibilityIdentifier("talk-over")
    }
}

/// The talk: what was said last, or before that what it's about, and the way out of it.
private struct LiveTalk: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Words need the room, and lead there as well.
            if line.lines.isEmpty { subject }
            receipts
            caption
            controls
        }
        .padding(.horizontal, 8)
        .background { TalkRing().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk")
    }

    private var stop: Attention.Stop? { desk.stop(about: line.subject) }

    private func goToCard() {
        if let stop { withAnimation { desk.go(to: stop) } }
    }

    /// Leads to its card, where one can answer by hand.
    @ViewBuilder
    private var subject: some View {
        if let stop {
            Button(action: goToCard) { soft(stop.title) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("talk-subject")
        } else if let mate = desk.mate(about: line.subject), let headline = mate.headline {
            soft(headline)
        }
    }

    private func soft(_ words: String) -> some View {
        Text(words).wristFont(.small).foregroundStyle(Shade.softWords).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .privacySensitive()
    }

    @ViewBuilder
    private var receipts: some View {
        if let answer = line.answers.last {
            Button {
                line.undo(answer)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark").foregroundStyle(Shade.going)
                        .accessibilityHidden(true)
                    Text(answer.text).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.uturn.backward").accessibilityLabel("Undo")
                }
                .wristFont(.small)
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(Shade.hollow, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("talk-undo")
        }
    }

    /// The end of it, if there isn't room for all. Leads to the card it's about.
    private var caption: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(line.lines) { said($0).opacity($0.id == line.line?.id ? 1 : 0.6) }
            if let deed = line.deed, line.line?.role != .person {
                Label(deed.text, systemImage: deed.isDone ? "checkmark" : "exclamationmark.triangle.fill")
                    .wristFont(.small)
                    .foregroundStyle(deed.isDone ? Shade.going : .asking)
                    .lineLimit(1)
            }
            status
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(
            maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottomLeading)
        .mask {
            // Older words go gently, rather than in the middle of a line.
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 18)
                Color.black
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: goToCard)
        .allowsHitTesting(stop != nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(stop == nil ? [] : .isButton)
        .accessibilityIdentifier("talk-words")
    }

    private func said(_ words: OpenLine.Line) -> some View {
        let isTheirs = words.role == .bb
        return VStack(alignment: .leading, spacing: 1) {
            Text(isTheirs ? "bb" : "You").wristFont(.small)
                .foregroundStyle(isTheirs ? Shade.link : Shade(.white))
            Text(words.text).wristFont(.title)
                .foregroundStyle(isTheirs ? .talkWords : Shade(.white))
                .privacySensitive()
        }
    }

    private var status: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            if let words = words(at: time.date) {
                Text(words).wristFont(.small).foregroundStyle(Shade.softWords)
            }
        }
    }

    private func words(at now: Date) -> String? {
        switch line.state {
        case .connecting: return "Connecting"
        case .broken: return "Reconnecting"
        default: break
        }
        if let end = line.endsAt {
            let left = max(0, end.timeIntervalSince(now))
            return left > 60 ? "Hangs up in \(Int((left / 60).rounded(.up))) min" : "Hangs up in \(Int(left)) s"
        }
        if line.isMuted { return "You are muted" }
        return line.line == nil ? "Listening" : nil
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                line.setMuted(!line.isMuted)
            } label: {
                round(
                    line.isMuted ? "mic.slash.fill" : "mic.fill",
                    ground: line.isMuted ? Shade(.white) : .hollow,
                    words: line.isMuted ? .talkBar : Shade(.white))
            }
            .accessibilityLabel(line.isMuted ? "Unmute" : "Mute")
            .accessibilityIdentifier("talk-mute")
            TalkWave()
            Button {
                line.hangUp()
            } label: {
                round("phone.down.fill", ground: .hangUp, words: Shade(.white))
            }
            .accessibilityLabel("Hang up")
            .accessibilityIdentifier("hang-up")
        }
        .buttonStyle(.plain)
    }

    private func round(_ symbol: String, ground: Shade, words: Shade) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(words)
            .frame(width: 44, height: 44)
            .background(ground, in: .circle)
            .contentShape(.circle)
    }
}

/// With the wrist down: that the line is open, and nothing of what's said.
private struct DimTalk: View {
    @Environment(OpenLine.self) private var line

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: line.isMuted ? "mic.slash.fill" : "waveform")
                .font(.system(size: 30, weight: .semibold))
            Text(line.state == .open ? "Line open" : "Reconnecting").wristFont(.body)
        }
        .foregroundStyle(Shade.softWords)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension OpenLine.Voice {
    fileprivate var shade: Shade { self == .person ? Shade(.white) : .talkRing }
}

/// Bars that move with whoever speaks.
private struct TalkWave: View {
    @Environment(OpenLine.self) private var line
    @Environment(\.accessibilityReduceMotion) private var isStill
    private static let heights = [0.35, 0.7, 0.5, 1, 0.8, 0.45, 0.75, 0.3]

    var body: some View {
        let isQuiet = line.voice == .nobody
        let level = isStill ? 0.6 : line.level
        HStack(spacing: 3) {
            ForEach(Self.heights.indices, id: \.self) { index in
                Capsule().frame(
                    width: 3, height: isQuiet ? 4 : 5 + 22 * Self.heights[index] * min(1, 0.3 + level))
            }
        }
        .foregroundStyle(line.voice.shade)
        .opacity(isQuiet ? 0.5 : 1)
        .frame(maxWidth: .infinity, minHeight: 44)
        .animation(isStill ? nil : .easeOut(duration: 0.12), value: level)
        .animation(isStill ? nil : .default, value: line.voice)
        .accessibilityHidden(true)
    }
}

/// The light around the talk, as on the iPhone: blue for bb, white for the person,
/// thin while nobody speaks.
private struct TalkRing: View {
    @Environment(OpenLine.self) private var line
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        let isQuiet = line.voice == .nobody
        let level = isStill ? 0.5 : line.level
        let shape = ConcentricRectangle(corners: .concentric, isUniform: true)
        ZStack {
            shape.stroke(line.voice.shade.opacity(0.7), lineWidth: 16)
                .blur(radius: 9)
                .opacity(isQuiet ? 0.1 : 0.4 + 0.6 * level)
            shape.stroke(line.voice.shade, lineWidth: isQuiet ? 3 : 5).opacity(isQuiet ? 0.45 : 1)
        }
        .clipShape(shape)
        .animation(isStill ? nil : .easeOut(duration: 0.15), value: level)
        .animation(isStill ? nil : .default, value: line.voice)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Talks about one thing. Beside it is the keyboard, for where nobody can speak.
struct TalkLink: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    let name: String
    let subject: OpenLine.Subject
    var isMain = false
    /// Closes a page of its own.
    var done: () -> Void = {}
    let write: @MainActor (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button {
                done()
                desk.goToTalk()
                Task { await line.start(about: subject) }
            } label: {
                WristLabel(title: "Talk", symbol: "waveform")
            }
            .wristButton(isMain: isMain)
            .accessibilityHint("About \(name)")
            .accessibilityIdentifier("talk-about")
            WriteLink(name: name, write: write)
        }
    }
}
