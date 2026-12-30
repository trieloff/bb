import SwiftUI

/// All of the voice conversation: what it's about, what both said, what the
/// voice answered, and the controls.
struct TalkView: View {
    enum Layout: Equatable {
        /// All of the window, or half of it.
        case screen
        /// Under a camera beside which the system lays the bars.
        case sideBars
        /// Beside the app, which stays in use.
        case panel
        /// Standing like a laptop: to read above the fold, to touch below.
        case laptop(CGRect)
    }

    @Environment(AppModel.self) private var model
    let shell: WebShell
    let layout: Layout
    @State private var isTyping = false
    /// Whether all else leaves no room for the orb with its word.
    @State private var isCramped = false
    @ScaledMetric(relativeTo: .title3) private var word = 25.0

    private var talk: PageTalk { shell.talk }

    var body: some View {
        Group {
            switch layout {
            case .screen: screen
            case .sideBars: sideBars
            case .panel: panel
            case .laptop(let fold): laptop(fold)
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Shade.words)
        .task { await talk.readVoices() }
        .accessibilityAction(.escape) { makeSmall() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk")
    }

    private func makeSmall() { withAnimation(.unlessStill(.snappy)) { talk.isFull = false } }

    // MARK: - Layouts

    private var screen: some View {
        VStack(spacing: 0) {
            head
            GeometryReader { proxy in
                if talk.showsText {
                    TalkText(talk: talk).padding(.vertical, 12)
                } else {
                    ScrollView {
                        TalkRoom(height: proxy.size.height - 28, word: word) {
                            orb
                            // The keyboard leaves room for the question only.
                            TalkSubject(
                                shell: shell, size: isTyping ? .compact : .regular,
                                picturesHeight: picturesHeight(in: proxy.size.height))
                            words
                        }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 20)
                    }
                    // Pictures go from edge to edge.
                    .padding(.horizontal, -20)
                    .environment(\.sideRoom, 20)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(.bottom, for: .sizeChanges)
                }
            }
            controls()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var sideBars: some View {
        NavigationStack {
            VStack(spacing: 12) {
                clock
                GeometryReader { proxy in
                    if talk.showsText {
                        TalkText(talk: talk)
                    } else {
                        ScrollView {
                            TalkRoom(height: proxy.size.height, word: word) {
                                orb
                                // The keyboard leaves room for the words only.
                                VStack(spacing: 0) {
                                    if !isTyping {
                                        TalkSubject(
                                            shell: shell, picturesHeight: picturesHeight(in: proxy.size.height))
                                    }
                                }
                                words
                            }
                            .padding(.horizontal, 16)
                        }
                        .padding(.horizontal, -16)
                        .environment(\.sideRoom, 16)
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .defaultScrollAnchor(.bottom, for: .sizeChanges)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .safeAreaInset(edge: .bottom) { if isTyping { field.padding(.horizontal, 16).padding(.bottom, 8) } }
            .background { Rectangle().fill(Shade.talkGround).ignoresSafeArea() }
            .toolbar { sideControls }
        }
    }

    @ToolbarContentBuilder
    private var sideControls: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Make small", systemImage: "chevron.down", action: makeSmall)
        }
        ToolbarItem(placement: .topBarTrailing) { textToggle }
        ToolbarItemGroup(placement: .bottomBar) {
            sound { Label("Sound", systemImage: "speaker.wave.2.fill") }
            Button("Type", systemImage: "keyboard") { isTyping = true }
            Toggle(
                isMuted ? "Muted" : "Mute", systemImage: isMuted ? "microphone.slash.fill" : "microphone.fill",
                isOn: Binding { isMuted } set: { _ in talk.toggleMute() }
            )
            .accessibilityIdentifier("talk-mute")
        }
        #if !os(visionOS)
            ToolbarSpacer(.fixed, placement: .bottomBar)
        #endif
        ToolbarItem(placement: .bottomBar) {
            Button("End", systemImage: "phone.down.fill", role: .destructive) { talk.hangUp() }
                .modifier(Prominent())
                .accessibilityIdentifier("talk-end")
        }
    }

    private var panel: some View {
        VStack(spacing: 14) {
            head
            if talk.showsText {
                TalkText(talk: talk).frame(height: 420)
            } else {
                ViewThatFits(in: .vertical) {
                    panelContent(.title2.bold())
                    // An iPad on its side has less height below its bars.
                    panelContent(.headline)
                    ScrollView { panelContent(.headline) }.scrollIndicators(.hidden)
                        .defaultScrollAnchor(.bottom, for: .sizeChanges)
                }
            }
            controls()
        }
        .padding(20)
        .environment(\.sideRoom, 20)
    }

    private func panelContent(_ font: Font) -> some View {
        // It stays beside the app, so the orb is no larger than it has to be.
        TalkRoom(word: word, most: 180) {
            orb
            VStack(alignment: .leading, spacing: 16) {
                TalkSubject(shell: shell)
                receipts
                captions(font)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func laptop(_ fold: CGRect) -> some View {
        VStack(spacing: 0) {
            Group {
                if talk.showsText {
                    TalkText(talk: talk).frame(maxWidth: 560)
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        ScrollView {
                            TalkRoom(height: fold.minY - 32, word: word) {
                                orb
                                TalkSubject(shell: shell, picturesHeight: picturesHeight(in: fold.minY))
                            }
                        }
                        .environment(\.sideRoom, 0)
                        .scrollIndicators(.hidden)
                            .scrollBounceBehavior(.basedOnSize)
                        ScrollView { captions(.title.bold()) }
                            .scrollIndicators(.hidden)
                            .scrollBounceBehavior(.basedOnSize)
                            .defaultScrollAnchor(.bottom)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(height: fold.minY)
            VStack(spacing: 16) {
                head
                receipts
                Spacer(minLength: 0)
                controls(side: 92)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .padding(.top, fold.height)
        }
    }

    /// The question, its answers and what's said need the rest.
    private func picturesHeight(in room: Double) -> Double { max(100, room * 0.27) }

    // MARK: - Parts

    private var head: some View {
        HStack(spacing: 10) {
            Button(action: makeSmall) { HeadSymbol(name: "chevron.down") }
                .buttonStyle(.plain)
                .accessibilityLabel("Make small")
                .accessibilityIdentifier("talk-small")
            clock
            textToggle.toggleStyle(HeadToggleStyle())
        }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 20).onEnded {
                if $0.predictedEndTranslation.height > 120 { makeSmall() }
            })
    }

    private var orb: some View {
        TalkOrb(talk: talk)
            .onGeometryChange(for: Bool.self) { $0.size.height < 1 } action: { isCramped = $0 }
    }

    private var clock: some View {
        TalkClock(talk: talk, hasOrb: isCramped || talk.showsText).frame(maxWidth: .infinity)
    }

    private var textToggle: some View {
        @Bindable var talk = talk
        return Toggle("Text of the talk", systemImage: "text.bubble", isOn: $talk.showsText)
            .accessibilityIdentifier("talk-text")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 14) {
            receipts
            captions(.title2.bold())
        }
    }

    /// What was said last, and faintly what came before.
    private func captions(_ font: Font) -> some View {
        let lines = Array((talk.staged?.lines ?? []).suffix(2))
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(lines) { line in
                let isLast = line.id == lines.last?.id
                TalkCaption(line: line, font: isLast ? font : .body.bold())
                    .opacity(isLast ? 1 : 0.65)
            }
            // The orb says all else.
            if lines.isEmpty, OrbState(talk.staged) == .listening {
                Text("Say something").font(font).foregroundStyle(Shade.softWords)
            }
            TimelineView(.periodic(from: .now, by: 1)) { time in
                if let call = talk.staged, call.isConnected {
                    if let silence = call.silence(at: time.date) {
                        status(silence, "moon.zzz.fill")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func status(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline)
            .foregroundStyle(Shade.softWords)
    }

    private var receipts: some View { TalkReceipts(talk: talk, desk: model.board.desk) }

    private var isMuted: Bool { talk.staged?.muted == true }

    @ViewBuilder
    private func controls(side: Double = 64) -> some View {
        if isTyping {
            field
        } else {
            HStack(alignment: .top) {
                Button { talk.toggleMute() } label: {
                    TalkButtonLabel(
                        title: isMuted ? "Muted" : "Mute", symbol: "microphone.slash.fill", side: side,
                        ground: isMuted ? Shade(.white) : .hollow,
                        words: isMuted ? .talkBar : Shade(.white))
                }
                .accessibilityLabel(isMuted ? "Unmute" : "Mute")
                .accessibilityAddTraits(isMuted ? .isSelected : [])
                .accessibilityIdentifier("talk-mute")
                Spacer(minLength: 4)
                Button { isTyping = true } label: {
                    TalkButtonLabel(title: "Type", symbol: "keyboard", side: side)
                }
                .disabled(talk.staged?.isConnected != true)
                .accessibilityIdentifier("talk-type")
                Spacer(minLength: 4)
                sound { TalkButtonLabel(title: "Sound", symbol: "speaker.wave.2.fill", side: side) }
                Spacer(minLength: 4)
                Button { talk.hangUp() } label: {
                    TalkButtonLabel(
                        title: "End", symbol: "phone.down.fill", side: side, ground: .hangUp)
                }
                .accessibilityIdentifier("talk-end")
            }
            .buttonStyle(.plain)
            .frame(maxWidth: side > 80 ? 470 : 350)
        }
    }

    private func sound(@ViewBuilder label: () -> some View) -> some View {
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
            label()
        }
        .menuStyle(.button)
        .accessibilityLabel("Sound")
        .accessibilityIdentifier("talk-sound")
    }

    private var field: some View {
        TalkField(talk: talk) { isTyping = false }
    }
}

/// The one button of a bar that ends something.
private struct Prominent: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
            content.tint(.red)
        #else
            content.buttonStyle(.glassProminent).tint(Shade.hangUp.dark)
        #endif
    }
}

private struct HeadSymbol: View {
    let name: String
    var isOn = false

    #if os(visionOS)
        private static let side = 60.0
    #else
        private static let side = Reach.hand
    #endif

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isOn ? Shade.talkBar : Shade(.white))
            .frame(width: Self.side, height: Self.side)
            .background(isOn ? Shade(.white) : .hollow, in: .circle)
            .contentShape(.circle)
            .lightsUp(in: .circle)
    }
}

private struct HeadToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HeadSymbol(name: "text.bubble", isOn: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Text of the talk"))
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// How long the talk goes, and what it costs.
private struct TalkClock: View {
    let talk: PageTalk
    /// Whether the orb is here, small and without its word, as there's no room below.
    let hasOrb: Bool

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
                VStack(spacing: 0) {
                    if hasOrb, !call.isConnected {
                        Text(call.brief(at: time.date)).font(.headline)
                    }
                    if let spend = call.spend {
                        let now = call.clock(at: time.date)
                        if call.isConnected { Text(spend.time(at: now)).font(.headline) }
                        Text(spend.price(at: now)).font(.subheadline)
                            .foregroundStyle(Shade.softWords)
                    } else if call.isConnected {
                        Text("Talk with \(Word.app)").font(.headline)
                    }
                }
                .monospacedDigit()
                .multilineTextAlignment(.center)
            }
        }
    }
}

/// What the voice answered for the person, and what they answered themselves,
/// as long as it can be taken back.
private struct TalkReceipts: View {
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
private struct TalkText: View {
    let talk: PageTalk

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(talk.staged?.lines ?? []) {
                    TalkCaption(line: $0, font: .headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
        .accessibilityIdentifier("talk-lines")
    }
}

/// Says something in writing, as where speaking would disturb.
private struct TalkField: View {
    #if os(visionOS)
        private static let side = 60.0
    #else
        private static let side = Reach.hand
    #endif

    let talk: PageTalk
    let close: () -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: close) {
                Image(systemName: "xmark").font(.body.bold())
                    .frame(width: Self.side, height: Self.side).contentShape(.circle)
                    .lightsUp(in: .circle)
            }
            .accessibilityLabel("Stop typing")
            TextField("Write to \(Word.app)", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.send)
                .onSubmit(send)
                .onChange(of: text) {
                    // In a field that grows, the key for sending breaks the line.
                    if text.hasSuffix("\n") { send() }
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
        talk.say(text)
        text = ""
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
