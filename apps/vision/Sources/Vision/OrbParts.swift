import SwiftUI

/// Below the orb: what was said last, and its buttons. Both keep their size, so that the buttons
/// stay where they are.
struct OrbFoot: View {
    let shell: WebShell
    let home: OrbHome
    @State private var isTyping = false

    private var talk: PageTalk { shell.talk }

    var body: some View {
        VStack(spacing: 14) {
            words
            Group {
                if isTyping {
                    TalkField(talk: talk) { isTyping = false }
                        .frame(width: 460)
                        .padding(6)
                        .modifier(OrbGlass(shape: .capsule))
                } else {
                    OrbControls(shell: shell, home: home) { isTyping = true }
                }
            }
            .frame(height: OrbControls.height)
        }
        .foregroundStyle(Shade.words)
        .task { await talk.readVoices() }
    }

    /// As in the small bar: the last thing said, or why nothing is.
    private var words: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            if let call = talk.staged {
                // One line stands in the middle of the room for two.
                Text(verbatim: "\n").lineLimit(2, reservesSpace: true).hidden()
                    .frame(width: 460)
                    .overlay {
                        Text(call.brief(at: time.date))
                            .lineLimit(2)
                            // Its end is what was said last.
                            .truncationMode(.head)
                            .multilineTextAlignment(.center)
                    }
                    .font(.title3)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .modifier(OrbGlass(shape: .rect(cornerRadius: 28, style: .continuous)))
                    .accessibilityElement()
                    .accessibilityLabel(call.spoken(at: time.date))
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityIdentifier("talk-words")
            }
        }
    }
}

/// Small and round, on glass. They stand back until someone looks at them, which only the
/// system knows.
private struct OrbControls: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.colorSchemeContrast) private var contrast
    let shell: WebShell
    let home: OrbHome
    let type: () -> Void

    static let side = 60.0
    static let height = side + 16

    private var talk: PageTalk { shell.talk }
    private var isMuted: Bool { talk.staged?.muted == true }
    private var isPlain: Bool { hasVoiceOver || contrast == .increased }

    var body: some View {
        @Bindable var talk = talk
        HStack(spacing: 16) {
            button(isMuted ? "Unmute" : "Mute", "microphone.slash.fill", isOn: isMuted) { talk.toggleMute() }
                .accessibilityIdentifier("talk-mute")
            button("Type", "keyboard", action: type)
                .disabled(talk.staged?.isConnected != true)
                .accessibilityIdentifier("talk-type")
            button("Text of the talk", "text.bubble", isOn: talk.showsText) { talk.showsText.toggle() }
                .accessibilityIdentifier("talk-text")
            TalkSound(talk: talk) { sign("speaker.wave.2.fill") }
                .buttonStyle(.plain)
                .help("Sound")
            switch home {
            case .room:
                button("Show other apps", "macwindow.on.rectangle") { model.orb.move(to: .volume) }
                    .accessibilityIdentifier("talk-beside")
            case .volume:
                button("Fill the room", "arrow.up.left.and.arrow.down.right") { model.orb.move(to: .room) }
                    .accessibilityIdentifier("talk-room")
            }
            button("End", "phone.down.fill", ground: .hangUp) { talk.hangUp() }
                .accessibilityIdentifier("talk-end")
        }
        .padding(8)
        .contentShape(.capsule)
        .hoverEffect { effect, isLookedAt, _ in
            effect.animation(.easeOut(duration: 0.3)) { $0.opacity(isLookedAt || isPlain ? 1 : 0.7) }
        }
        .modifier(OrbGlass(shape: .capsule))
    }

    private func button(
        _ title: LocalizedStringKey, _ symbol: String, isOn: Bool = false, ground: Shade = Shade(.clear),
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { sign(symbol, isOn: isOn, ground: ground) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .help(title)
    }

    private func sign(_ symbol: String, isOn: Bool = false, ground: Shade = Shade(.clear)) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(isOn ? .talkBar : Shade(.white))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: Self.side, height: Self.side)
            .background(isOn ? Shade(.white) : ground, in: .circle)
            .contentShape(.circle)
            .lightsUp(in: .circle)
    }
}

/// Beside the orb: what it's about, with its answers, or all that was said. Nothing without either.
struct OrbSide: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell

    private static let width = 430.0
    @State private var ready: Attention.Entry.ID?
    @State private var pictured: Attention.Entry.ID?

    private var talk: PageTalk { shell.talk }

    private var board: ThreadBoard { model.board }
    private var isKnown: Bool { shell.profile.id == model.activeProfileID }
    private var entry: Attention.Entry? { isKnown ? talk.staged?.entry(in: board.desk.attention) : nil }
    /// Whether there's anything to show of what it's about.
    private var hasSubject: Bool {
        entry != nil || isKnown && talk.staged?.subject.map { board.thread($0.threadId) != nil } == true
    }
    /// It comes with its pictures, or after a second without them.
    private var isReady: Bool { entry == nil || entry?.id == ready }
    private var hasPictures: Bool { entry?.id == pictured }

    private func getPictures() async {
        guard let entry, entry.id != pictured else { return }
        let ofQuestion = entry.questionPictures.map { all in all.images.indices.map { ThreadBoard.item($0, of: all) } }
        let items = (ofQuestion ?? []) + entry.options.indices.map { ThreadBoard.item($0, of: entry) }
        let limit = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { ready = entry.id }
        }
        await withTaskGroup { [board] group in
            for item in items.compactMap(\.self) { group.addTask { _ = await board.still(of: item) } }
        }
        limit.cancel()
        guard !Task.isCancelled else { return }
        pictured = entry.id
        // They still have to be drawn.
        try? await Task.sleep(for: .milliseconds(150))
        ready = entry.id
    }

    var body: some View {
        VStack(spacing: 12) {
            if talk.showsText {
                VStack(spacing: 12) {
                    TalkClock(talk: talk, hasOrb: false).frame(maxWidth: .infinity)
                    Fitted(most: 420) { TalkLines(talk: talk) }.defaultScrollAnchor(.bottom)
                }
                .modifier(OnGlass())
            } else if hasSubject {
                Fitted(most: 620) {
                    TalkSubject(shell: shell, showsCalm: false, showsPictures: hasPictures, picturesHeight: 190)
                }
                .modifier(OnGlass())
                .opacity(isReady ? 1 : 0)
                .animation(.unlessStill(.easeOut), value: isReady)
                .allowsHitTesting(isReady)
                .accessibilityHidden(!isReady)
            }
            TalkReceipts(talk: talk, desk: model.board.desk)
        }
        .frame(width: Self.width)
        .foregroundStyle(Shade.words)
        .environment(\.sideRoom, 0)
        .task(id: entry?.id) { await getPictures() }
    }

    private struct OnGlass: ViewModifier {
        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
            content.padding(20).modifier(OrbGlass(shape: shape))
        }
    }
}

/// As high as what's in it, up to a point. From there on it scrolls.
private struct Fitted<Content: View>: View {
    let most: Double
    @ViewBuilder let content: Content
    @State private var height = 0.0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: min(max(height, 1), most))
    }
}

/// Glass with a ground of its own: a window behind it has words, too.
private struct OrbGlass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    private static var ground: Shade { Shade(Color(hex: 0x101C27)) }

    func body(content: Content) -> some View {
        content.background(Self.ground, in: shape).glassBackgroundEffect(in: shape)
    }
}
