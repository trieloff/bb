import SwiftUI

#if !os(visionOS)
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
            /// Below the fold of one that stands like a laptop, with the app above.
            case desk
        }

        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places
        @Environment(\.dynamicTypeSize) private var typeSize
        let shell: WebShell
        let layout: Layout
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
                case .desk: desk
                }
            }
            .environment(\.colorScheme, .dark)
            .foregroundStyle(Shade.words)
            .task { await talk.readVoices() }
            .accessibilityAction(.escape) { makeSmall() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("talk")
        }

        private func makeSmall() { talk.show(full: false) }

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
                                    shell: shell, size: talk.isTyping ? .compact : .regular,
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
                                        if !talk.isTyping {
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
                .safeAreaInset(edge: .bottom) { if talk.isTyping { field.padding(.horizontal, 16).padding(.bottom, 8) } }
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
                TalkSound(talk: talk) { Label("Sound", systemImage: "speaker.wave.2.fill") }
                Button("Type", systemImage: "keyboard") { talk.isTyping = true }
                Toggle(
                    isMuted ? "Muted" : "Mute", systemImage: isMuted ? "microphone.slash.fill" : "microphone.fill",
                    isOn: Binding { isMuted } set: { _ in talk.toggleMute() }
                )
                .accessibilityIdentifier("talk-mute")
            }
            ToolbarSpacer(.fixed, placement: .bottomBar)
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

        /// Below the fold of an iPhone Duo on a table. What to look at is in the middle, and what to
        /// press in the corners, where the hands are.
        private var desk: some View {
            GeometryReader { room in
                let hasKeys = room.safeAreaInsets.bottom > 150
                Color.clear
                    .overlay(alignment: .top) {
                        deskParts(hasKeys: hasKeys)
                            .padding(.horizontal, 24)
                            .padding(.top, 6)
                            .padding(.bottom, 8)
                            .ignoresSafeArea(.keyboard)
                    }
                    .overlay(alignment: .bottom) {
                        if talk.isTyping {
                            field.frame(maxWidth: 560).padding(.horizontal, 24).padding(.bottom, 8)
                        }
                    }
                    .animation(.unlessStill(.default), value: hasKeys)
            }
            .animation(.unlessStill(.snappy), value: asked?.id)
            .onChange(of: asked?.id, initial: true) { talk.askedBelow = asked?.id }
            .onDisappear { talk.askedBelow = nil }
            .accessibilityLabel("Talk")
        }

        private func deskParts(hasKeys: Bool) -> some View {
            VStack(spacing: 8) {
                ZStack(alignment: .top) {
                    if !hasKeys { deskMiddle.transition(.opacity) }
                    // Large words to write need its room.
                    if !hasKeys || !talk.isTyping || !isLarge { deskHead(hasOrb: hasKeys) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                if !hasKeys {
                    if isLarge, asked == nil { deskWords }
                    deskFoot.opacity(talk.isTyping ? 0 : 1)
                        .accessibilityHidden(talk.isTyping)
                        .transition(.opacity)
                }
            }
        }

        private func deskHead(hasOrb: Bool) -> some View {
            HStack(spacing: 10) {
                smallButton
                TalkClock(talk: talk, hasOrb: hasOrb || talk.showsText || !hasDeskOrb, alignment: .leading, isShort: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                textToggle.toggleStyle(HeadToggleStyle())
            }
            // As the buttons below.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }

        @ViewBuilder
        private var deskMiddle: some View {
            if talk.showsText {
                TalkText(talk: talk).frame(maxWidth: 560).padding(.top, isLarge ? 64 : 52)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    if hasDeskOrb {
                        TalkOrb(talk: talk)
                            // Its square has room to spare around it, but beside a question the
                            // clock is above it.
                            .padding(.top, asked == nil ? -30 : 40)
                            .frame(maxWidth: asked == nil ? .infinity : 210)
                    }
                    if asked != nil {
                        ScrollView {
                            TalkSubject(shell: shell, showsCalm: false, picturesHeight: 110, isBelow: true)
                        }
                        .environment(\.sideRoom, 0)
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .padding(.top, hasDeskOrb ? 0 : 64)
                        // The switch for the text is in the corner.
                        .padding(.trailing, hasDeskOrb ? 54 : 0)
                        .transition(.opacity)
                    }
                }
            }
        }

        private var deskFoot: some View {
            HStack(alignment: .top, spacing: 12) {
                mute(side: 72)
                type(side: 72)
                Group { if isLarge { Spacer(minLength: 0) } else { deskWords } }
                    .frame(maxWidth: .infinity, minHeight: 72)
                sound(side: 72)
                end(side: 72)
            }
            .buttonStyle(.plain)
        }

        /// The thread above has the rest.
        private var deskWords: some View {
            VStack(spacing: 6) {
                receipts
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    // With all that was said, it's there already.
                    if let call = talk.staged, !talk.showsText {
                        let words = Text(call.words(at: time.date))
                        Text(verbatim: "\n").lineLimit(2, reservesSpace: true).hidden()
                            .frame(maxWidth: .infinity)
                            .overlay(alignment: .bottom) {
                                ViewThatFits(in: .vertical) {
                                    words.frame(maxHeight: .infinity)
                                    // Its end is what was said last.
                                    words.fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .clipped()
                            .multilineTextAlignment(.center)
                            .foregroundStyle(call.lines.last?.role == .user ? Shade(.white) : .talkWords)
                    }
                }
                .font(.headline)
                .accessibilityIdentifier("talk-words")
            }
        }

        private var isLarge: Bool { typeSize.isAccessibilitySize }
        /// Large words of a question take all the room there is, and the clock has a small orb.
        private var hasDeskOrb: Bool { asked == nil || !isLarge }

        /// What it asks, unless the Inbox above the fold has that in front.
        private var asked: Attention.Entry? {
            guard !talk.showsText, shell.profile.id == model.activeProfileID,
                let entry = talk.staged?.entry(in: model.board.desk.attention), !places.shows(entry.id)
            else { return nil }
            return entry
        }

        /// The question, its answers and what's said need the rest.
        private func picturesHeight(in room: Double) -> Double { max(100, room * 0.27) }

        // MARK: - Parts

        private var head: some View {
            HStack(spacing: 10) {
                smallButton
                clock
                textToggle.toggleStyle(HeadToggleStyle())
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 20).onEnded {
                    if $0.predictedEndTranslation.height > 120 { makeSmall() }
                })
        }

        private var smallButton: some View {
            Button(action: makeSmall) { HeadSymbol(name: "chevron.down") }
                .buttonStyle(.plain)
                .accessibilityLabel("Make small")
                .accessibilityIdentifier("talk-small")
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
        private func controls() -> some View {
            if talk.isTyping {
                field
            } else {
                HStack(alignment: .top) {
                    mute()
                    Spacer(minLength: 4)
                    type()
                    Spacer(minLength: 4)
                    sound()
                    Spacer(minLength: 4)
                    end()
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 350)
            }
        }

        private func mute(side: Double = 64) -> some View {
            Button { talk.toggleMute() } label: {
                TalkButtonLabel(
                    title: isMuted ? "Muted" : "Mute", symbol: "microphone.slash.fill", side: side,
                    ground: isMuted ? Shade(.white) : .hollow, words: isMuted ? .talkBar : Shade(.white))
            }
            .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            .accessibilityAddTraits(isMuted ? .isSelected : [])
            .accessibilityIdentifier("talk-mute")
        }

        private func type(side: Double = 64) -> some View {
            Button { talk.isTyping = true } label: {
                TalkButtonLabel(title: "Type", symbol: "keyboard", side: side)
            }
            .disabled(talk.staged?.isConnected != true)
            .accessibilityIdentifier("talk-type")
        }

        private func sound(side: Double = 64) -> some View {
            TalkSound(talk: talk) { TalkButtonLabel(title: "Sound", symbol: "speaker.wave.2.fill", side: side) }
        }

        private func end(side: Double = 64) -> some View {
            Button { talk.hangUp() } label: {
                TalkButtonLabel(title: "End", symbol: "phone.down.fill", side: side, ground: .hangUp)
            }
            .accessibilityIdentifier("talk-end")
        }

        private var field: some View {
            TalkField(talk: talk) { talk.isTyping = false }
        }
    }

    /// The one button of a bar that ends something.
    private struct Prominent: ViewModifier {
        func body(content: Content) -> some View {
            content.buttonStyle(.glassProminent).tint(Shade.hangUp.dark)
        }
    }

    private struct HeadSymbol: View {
        let name: String
        var isOn = false

        private static let side = Reach.hand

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
#endif
