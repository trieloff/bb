import SwiftUI

/// What the app opens with: a button to talk with DoubbleV, and the talk.
struct TalkPage: View {
    @Environment(OpenLine.self) private var line

    var body: some View {
        if line.isLive { LiveTalk() } else { TalkStart() }
    }
}

private struct TalkStart: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    @WristDown private var isDim
    @State private var isTrial = false

    var body: some View {
        Group {
            if let reason = line.reason {
                VStack(spacing: 8) {
                    over(reason)
                    button.frame(maxWidth: 76, maxHeight: 76)
                }
            } else {
                GeometryReader { place in
                    let side = min(place.size.width, place.size.height)
                    ZStack {
                        if let water = desk.water { WaterRing(layers: water.all, width: side * 0.16) }
                        button.padding(side * 0.19)
                    }
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { isTrial = await Trial.isOffered() }
    }

    private var button: some View {
        Button {
            Task { await line.start() }
        } label: {
            Circle().fill(Shade.suggestion.dark.opacity(isDim ? 0.4 : 1))
                .overlay {
                    Image(systemName: "waveform").font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .handGestureShortcut(.primaryAction, isEnabled: desk.page == .talk)
        .accessibilityLabel("Talk")
        .accessibilityIdentifier("talk-start")
    }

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
        .scenePadding(.horizontal)
        .accessibilityLabel(reason)
        .accessibilityIdentifier("talk-over")
    }
}

/// The talk: the orb, and over it what was said last. Before that what it's about stands above
/// the orb and, where there's room, its state below. With the wrist down everything stays where
/// it is, without the words.
private struct LiveTalk: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    @WristDown private var isDim
    @ScaledMetric(relativeTo: .caption) private var wordHeight = 20.0
    @State private var height = 0.0

    /// Any smaller, and the orb can't be told from afar.
    private static let leastOrb = 64.0

    var body: some View {
        VStack(spacing: 6) {
            // Words need the room, and lead there as well.
            if line.lines.isEmpty { subject.scenePadding(.horizontal) }
            ZStack {
                TalkOrb(isBehindWords: !line.lines.isEmpty)
                    .padding(.bottom, line.lines.isEmpty && hasStatus ? wordHeight : 0)
                    // What's below says the same.
                    .accessibilityHidden(isBare && line.endsAt == nil)
                VStack(spacing: 6) {
                    caption
                    receipts
                }
                .scenePadding(.horizontal)
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk")
    }

    /// Whether no words are over the orb.
    private var isBare: Bool { line.lines.isEmpty || isDim }

    /// Whether its state stands below the orb: where there's room, or if the orb can't say it.
    private var hasStatus: Bool {
        !line.lines.isEmpty || height - wordHeight >= Self.leastOrb || line.state == .broken
            || line.endsAt != nil
    }

    private var stop: Attention.Stop? { desk.stop(about: line.subject) }

    private func goToCard() {
        if let stop { withAnimation { desk.go(to: stop) } }
    }

    /// Leads to its card, where one can answer by hand.
    @ViewBuilder
    private var subject: some View {
        if let stop {
            Button(action: goToCard) { soft(stop.title ?? stop.label) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("talk-subject")
        } else if let mate = desk.mate(about: line.subject), let headline = mate.headline {
            soft(headline)
        }
    }

    private func soft(_ words: String) -> some View {
        Text(words).wristFont(.small).foregroundStyle(Shade.softWords).lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .privacySensitive()
            .opacity(isDim ? 0 : 1)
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
                    Text(answer.text).lineLimit(2)
                    Image(systemName: "arrow.uturn.backward").accessibilityLabel("Undo")
                }
                .wristFont(.small)
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(Color(white: 0.2), in: .capsule)
                .contentShape(.rect.inset(by: -7))
            }
            .buttonStyle(.plain)
            .opacity(isDim ? 0 : 1)
            .accessibilityIdentifier("talk-undo")
        }
    }

    /// The end of it, if there isn't room for all. Leads to the card it's about.
    private var caption: some View {
        ViewThatFits(in: .vertical) {
            words.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isBare ? .bottom : .center)
            words.frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottom)
                .mask {
                    // Older words go gently, rather than in the middle of a line.
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 18)
                        Color.black
                    }
                }
        }
        .contentShape(.rect)
        .onTapGesture(perform: goToCard)
        .allowsHitTesting(stop != nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(OrbState(line).title), isEnabled: isBare && !hasStatus)
        .accessibilityAddTraits(stop == nil ? [] : .isButton)
        .accessibilityIdentifier("talk-words")
    }

    private var words: some View {
        VStack(spacing: 5) {
            if !isDim {
                ForEach(line.lines) { said($0).opacity($0.id == line.line?.id ? 1 : 0.6) }
                if let deed = line.deed, line.line?.role != .person {
                    Label(
                        deed.text, systemImage: deed.isDone ? "checkmark" : "exclamationmark.triangle.fill"
                    )
                    .wristFont(.small)
                    .foregroundStyle(deed.isDone ? Shade.going : .warning)
                    .lineLimit(1)
                }
            }
            status
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func said(_ words: OpenLine.Line) -> some View {
        let isTheirs = words.role == .doubbleV
        return Text(words.text).wristFont(.body)
            .foregroundStyle(isTheirs ? .talkWords : Shade(.white))
            .privacySensitive()
            .accessibilityLabel("\(isTheirs ? Word.app : "You"): \(words.text)")
    }

    /// Only what counts down needs a clock.
    @ViewBuilder
    private var status: some View {
        if line.endsAt == nil {
            soft(status: words(at: .now))
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { soft(status: words(at: $0.date)) }
        }
    }

    @ViewBuilder
    private func soft(status: String?) -> some View {
        if let status { Text(status).wristFont(.small).foregroundStyle(Shade.softWords) }
    }

    private func words(at now: Date) -> String? {
        if isBare, !hasStatus { return nil }
        switch line.state {
        case .connecting: return "Connecting"
        case .broken: return "Reconnecting"
        default: break
        }
        if let end = line.endsAt {
            let left = max(0, end.timeIntervalSince(now))
            return left > 60 ? "Hangs up in \(Int((left / 60).rounded(.up))) min" : "Hangs up in \(Int(left)) s"
        }
        if isBare { return OrbState(line).title }
        return line.isMuted ? "Muted" : nil
    }
}

/// Mute and hang up, in the corners.
struct TalkBar: View {
    @Environment(OpenLine.self) private var line
    let isDim: Bool

    var body: some View {
        Button {
            line.setMuted(!line.isMuted)
        } label: {
            Image(systemName: line.isMuted ? "microphone.slash.fill" : "microphone.fill")
                .foregroundStyle(line.isMuted ? .red : .white)
        }
        .accessibilityLabel(line.isMuted ? "Unmute" : "Mute")
        .accessibilityIdentifier("talk-mute")
        Spacer()
        Button {
            line.hangUp()
        } label: {
            Image(systemName: "phone.down.fill")
        }
        .mainBarButton(isDim ? .hangUp.opacity(0.35) : .hangUp)
        .accessibilityLabel("Hang up")
        .accessibilityIdentifier("hang-up")
    }
}

/// How many things wait, which leads to the first, and all coordinators.
struct StartBar: View {
    @Environment(WristDesk.self) private var desk

    var body: some View {
        if let first = desk.stops.first {
            Button {
                withAnimation { desk.go(to: first) }
            } label: {
                Text("\(desk.stops.count)").font(.headline).monospacedDigit()
                    .foregroundStyle(first.kind.shade.inWriting)
            }
            .accessibilityLabel(
                desk.stops.count == 1 ? "1 thing waits" : "\(desk.stops.count) things wait")
            .accessibilityIdentifier("what-waits")
        }
        Spacer()
        if !desk.paces.isEmpty {
            NavigationLink(value: WristDesk.Place.mates) { Image(systemName: "list.bullet") }
                .accessibilityLabel("Coordinators")
                .accessibilityIdentifier("all-coordinators")
        }
    }
}

/// Talks about one thing, on the talk's own page.
struct TalkButton<Words: View>: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    let name: String
    let subject: OpenLine.Subject
    /// Closes a page of its own.
    var done: () -> Void = {}
    @ViewBuilder var label: Words

    var body: some View {
        Button {
            done()
            desk.goToTalk()
            Task { await line.start(about: subject) }
        } label: {
            label
        }
        .accessibilityLabel("Talk")
        .accessibilityHint("About \(name)")
        .accessibilityIdentifier("talk-about")
    }
}

/// The same among other buttons. Beside it is the keyboard, for where nobody can speak.
struct TalkLink: View {
    let name: String
    let subject: OpenLine.Subject
    /// Closes a page of its own.
    var done: () -> Void = {}
    let write: @MainActor (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            TalkButton(name: name, subject: subject, done: done) {
                WristLabel(title: "Talk", symbol: "waveform")
            }
            .wristButton()
            WriteLink(name: name, write: write).wristButton().frame(width: 48)
        }
    }
}
