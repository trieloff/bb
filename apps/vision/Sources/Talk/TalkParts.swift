import SwiftUI

/// What one side said, or what the voice did.
struct TalkCaption: View {
    let line: TalkCall.Line
    let font: Font

    var body: some View {
        switch line.role {
        case .action:
            Label {
                Text(line.text).fixedSize(horizontal: false, vertical: true)
            } icon: {
                if line.ok == false {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Shade.warning)
                        .accessibilityLabel("Didn’t work")
                } else {
                    Image(systemName: "checkmark").foregroundStyle(Shade.going)
                        .accessibilityLabel("Done")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
        case .user, .agent:
            let isPerson = line.role == .user
            VStack(alignment: .leading, spacing: 3) {
                Label(isPerson ? "You" : Word.app, systemImage: "waveform")
                    .labelIconToTitleSpacing(6)
                    .font(.subheadline.bold())
                    .foregroundStyle(isPerson ? Shade(.white) : .link)
                Text(line.text)
                    .font(font)
                    .foregroundStyle(isPerson ? Shade(.white) : .talkWords)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// One of the large round buttons, with its name below.
struct TalkButtonLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let symbol: String
    var side = 64.0
    var ground = Shade.hollow
    var words = Shade(.white)

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: side * 0.37, weight: .semibold))
                .foregroundStyle(words)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: side, height: side)
                .background(ground, in: .circle)
                .lightsUp(in: .circle)
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(Shade.softWords)
                .lineLimit(1)
                .fixedSize()
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(.rect)
    }
}

/// The microphone: a tap turns it off and on, holding it hangs up.
struct TalkMicrophone: View {
    let talk: PageTalk
    var side = 44.0
    /// Rather than on the talk's own ground, which is dark.
    var isOnPaper = false
    @State private var isHeld = false

    private static let holdTime = 0.8

    private var isMuted: Bool { talk.call?.muted == true }

    private var symbolShade: Shade {
        if isHeld { return Shade(.white) }
        if isOnPaper { return isMuted ? Shade(.white, dark: .black) : .words }
        return isMuted ? .talkBar : Shade(.white)
    }

    var body: some View {
        Image(systemName: isMuted ? "microphone.slash.fill" : "microphone.fill")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(symbolShade)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: side - 6, height: side - 6)
            .background(isOnPaper ? (isMuted ? .words : .hollow) : Shade(isMuted ? .white : .clear), in: .circle)
            .background(Shade.hangUp.opacity(isHeld ? 1 : 0), in: .circle)
            .overlay {
                Circle().trim(from: 0, to: isHeld ? 1 : 0)
                    .stroke(Shade.hangUp, style: .init(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .animation(.linear(duration: isHeld ? Self.holdTime : 0.15), value: isHeld)
            .frame(width: side, height: side)
            .contentShape(.circle)
            .lightsUp(in: .circle)
            .onTapGesture { talk.toggleMute() }
            .onLongPressGesture(minimumDuration: Self.holdTime) {
                isHeld = false
                talk.hangUp()
            } onPressingChanged: {
                isHeld = $0
            }
            .accessibilityElement()
            .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            .accessibilityHint("Hold to hang up")
            .accessibilityAddTraits(isMuted ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { talk.toggleMute() }
            .accessibilityAction(named: "Hang up") { talk.hangUp() }
            .accessibilityIdentifier("talk-mute")
    }
}

/// The voice for the next talk, and what the plugin has to set.
struct TalkSound<Label: View>: View {
    let talk: PageTalk
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            if let voices = talk.voices, !voices.voices.isEmpty {
                Picker(
                    "Voice for the next talk",
                    selection: Binding { voices.chosen } set: { talk.choose($0) }
                ) {
                    ForEach(voices.voices) { voice in
                        Text(voice.name).tag(voice.id)
                    }
                }
                .pickerStyle(.inline)
            }
            Button("Voice and key…", systemImage: "slider.horizontal.3") { talk.openSettings() }
        } label: {
            label
        }
        .menuStyle(.button)
        .accessibilityLabel("Sound")
        .accessibilityIdentifier("talk-sound")
    }
}

/// How long the talk goes, and what it costs.
struct TalkClock: View {
    let talk: PageTalk
    /// Whether the orb is here, small and without its word, as there's no room below.
    let hasOrb: Bool
    var alignment = HorizontalAlignment.center
    /// Whether it leaves out what the week cost.
    var isShort = false

    var body: some View {
        HStack(spacing: 8) {
            if hasOrb {
                TalkSign(talk: talk, side: 28)
                    .accessibilityElement()
                    .accessibilityLabel(OrbState(talk.staged).title)
                    // It's written beside it then.
                    .accessibilityHidden(OrbState(talk.staged) == .connecting)
            }
            times
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("talk-clock")
    }

    private var times: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            if let call = talk.staged {
                VStack(alignment: alignment, spacing: 0) {
                    if hasOrb, !call.isConnected {
                        Text(call.brief(at: time.date)).font(.headline)
                    }
                    if let spend = call.spend {
                        let now = call.clock(at: time.date)
                        if call.isConnected { Text(spend.time(at: now)).font(.headline) }
                        Text(spend.price(at: now, isShort: isShort)).font(.subheadline)
                            .foregroundStyle(Shade.softWords)
                    } else if call.isConnected {
                        Text("Talk with \(Word.app)").font(.headline)
                    }
                }
                .monospacedDigit()
                .multilineTextAlignment(alignment == .center ? .center : .leading)
            }
        }
    }
}

/// What the voice answered for the person, and what they answered themselves,
/// as long as it can be taken back.
struct TalkReceipts: View {
    let talk: PageTalk
    let desk: AttentionDesk

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { time in
            let answers = (talk.staged?.answers ?? []).filter { $0.isOpen(at: time.date) }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(answers) { answer in
                    receipt("\(answer.label), to \(answer.to)") { talk.undo(answer) }
                }
                if let undoable = desk.undoable {
                    receipt(undoable.text) {
                        Task {
                            await desk.undo()
                            talk.note(undoable.text, for: undoable.entryID, isUndone: true)
                        }
                    }
                }
                if let failure = desk.failure {
                    Label(failure.reason, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Shade.alarming)
                }
            }
        }
    }

    private func receipt(_ text: String, undo: @escaping () -> Void) -> some View {
        UndoLabel(text: text, undo: undo).background(Shade.hollow, in: .capsule)
    }
}

/// All that was said, by both, with what the voice did.
struct TalkText: View {
    let talk: PageTalk

    var body: some View {
        ScrollView { TalkLines(talk: talk) }
            .defaultScrollAnchor(.bottom)
            .accessibilityIdentifier("talk-lines")
    }
}

struct TalkLines: View {
    let talk: PageTalk

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(talk.staged?.lines ?? []) {
                TalkCaption(line: $0, font: .headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

/// Says something in writing, as where speaking would disturb.
struct TalkField: View {
    #if os(visionOS)
        private static let side = 60.0
    #else
        private static let side = Reach.hand
    #endif

    let talk: PageTalk
    let close: () -> Void
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { talk.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        @Bindable var talk = talk
        HStack(spacing: 6) {
            Button {
                talk.typed = ""
                close()
            } label: {
                Image(systemName: "xmark").font(.body.bold())
                    .frame(width: Self.side, height: Self.side).contentShape(.circle)
                    .lightsUp(in: .circle)
            }
            .accessibilityLabel("Stop typing")
            TextField("Write to \(Word.app)", text: $talk.typed, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.send)
                .onSubmit(send)
                .onChange(of: talk.typed) {
                    // In a field that grows, the key for sending breaks the line.
                    if talk.typed.hasSuffix("\n") { send() }
                }
                .accessibilityIdentifier("talk-field")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.body.bold())
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Shade.suggestion, in: .circle)
                    .frame(width: Self.side, height: Self.side)
                    .contentShape(.circle)
                    .lightsUp(in: .circle)
            }
            .disabled(isEmpty)
            .opacity(isEmpty ? 0.45 : 1)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("talk-send")
        }
        .buttonStyle(.plain)
        .padding(4)
        .background(Shade.hollow, in: .rect(cornerRadius: Self.side / 2 + 4, style: .continuous))
        #if os(visionOS)
            .background { TalkKeyWindow { isFocused = true } }
        #else
            .onAppear { isFocused = true }
        #endif
        .onChange(of: isFocused) { if !isFocused { close() } }
    }

    private func send() {
        talk.say(talk.typed)
        talk.typed = ""
        isFocused = true
    }
}

#if os(visionOS)
    /// The talk's window gets what's typed only once it's the key window. Focus
    /// alone doesn't make it that.
    private struct TalkKeyWindow: UIViewRepresentable {
        let onReady: () -> Void

        func makeUIView(context: Context) -> Probe { Probe(onReady: onReady) }
        func updateUIView(_ view: Probe, context: Context) {}

        final class Probe: UIView {
            private let onReady: () -> Void

            init(onReady: @escaping () -> Void) {
                self.onReady = onReady
                super.init(frame: .zero)
                isUserInteractionEnabled = false
            }

            required init?(coder: NSCoder) { nil }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                guard let window else { return }
                Task {
                    window.makeKey()
                    onReady()
                }
            }
        }
    }
#endif
