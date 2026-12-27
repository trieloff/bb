import SwiftUI

/// The voice conversation as a bar that stays while the person moves around: a
/// tap opens all of it, the microphone turns off with a tap, and holding that
/// hangs up. It stands above the tab bar, or in the message box where there is one,
/// and shows nothing while the full view is open.
struct TalkBar: View {
    #if os(iOS)
        /// Set above the tab bar, where the system gives it its size and shape.
        @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif
    let shell: WebShell
    /// Whether it's the head of a message box, which has a ground of its own.
    var isInBox = false

    private var talk: PageTalk { shell.talk }

    /// Whether there's something to show.
    static func isOn(_ shell: WebShell) -> Bool { shell.talk.shown != nil && !shell.talk.isFull }

    #if os(visionOS)
        static let height = 64.0
        private static let side = 60.0
    #else
        static let height = 52.0
        private static let side = Reach.hand
    #endif

    var body: some View {
        if Self.isOn(shell), let call = talk.shown {
            Group {
                if call.isLive { bar(call) } else { ending(call) }
            }
            .foregroundStyle(isInBox ? Shade.words : Shade(.white))
            .frame(minHeight: isAboveTabs ? nil : Self.height)
            .frame(maxHeight: isAboveTabs ? .infinity : nil)
            .background(isInBox ? Shade(.clear) : Shade.talkBar, in: shape)
            .modifier(TalkBarEdge(talk: talk, shape: shape, isThere: !isInBox))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("talk-bar")
            .transition(.opacity)
        }
    }

    private var isAboveTabs: Bool {
        #if os(iOS)
            placement != nil
        #else
            false
        #endif
    }

    private var shape: RoundedRectangle { .init(cornerRadius: Self.height / 2, style: .continuous) }

    private func bar(_ call: TalkCall) -> some View {
        HStack(spacing: 4) {
            Button {
                shell.composer.requestFocus(false)
                withAnimation(.snappy) { talk.isFull = true }
            } label: {
                HStack(spacing: 11) {
                    TalkWave(talk: talk, isOnPaper: isInBox)
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        Text(call.brief(at: time.date))
                            .font(.subheadline.bold())
                            .lineLimit(2)
                            .minimumScaleFactor(isAboveTabs ? 0.8 : 1)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.leading, 16)
                .padding(.vertical, isAboveTabs ? 0 : 6)
                .frame(minHeight: isAboveTabs ? Self.side : Self.height)
                .contentShape(.rect)
                .lightsUp(in: shape)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the talk")
            .accessibilityIdentifier("open-talk")
            TalkMicrophone(talk: talk, side: Self.side, isOnPaper: isInBox)
                .padding(.trailing, isInBox ? 0 : 4)
            if isInBox {
                Button("End") { talk.hangUp() }
                    .buttonStyle(EndTalkStyle())
                    .padding(.trailing, 8)
                    .accessibilityLabel("End the talk")
                    .accessibilityIdentifier("talk-end")
            }
        }
    }

    /// Why it's over, if there's something to say about that.
    private func ending(_ call: TalkCall) -> some View {
        HStack(spacing: 8) {
            Image(systemName: call.state == .failed ? "exclamationmark.triangle.fill" : "phone.down.fill")
                .foregroundStyle(call.state == .failed ? Shade.asking : isInBox ? .words : Shade(.white))
                .accessibilityHidden(true)
            Text(call.reason ?? "The talk is over.")
                .font(.subheadline.bold())
                .minimumScaleFactor(isAboveTabs ? 0.7 : 1)
                .fixedSize(horizontal: false, vertical: !isAboveTabs)
                .frame(maxWidth: .infinity, alignment: .leading)
            if call.needsSettings {
                Button("Settings") { talk.openSettings() }
                    .buttonStyle(AttentionButtonStyle(tone: .tinted))
            }
            Button {
                talk.dismiss()
            } label: {
                Image(systemName: "xmark").font(.footnote.bold())
                    .frame(width: Self.side, height: Self.side)
                    .contentShape(.circle)
                    .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .modifier(Darkened(isDark: !isInBox))
        .padding(.leading, isInBox ? 16 : 18)
        .padding(.trailing, 4)
        .padding(.vertical, isAboveTabs ? 0 : 4)
    }
}

/// On the talk's own ground, which is always dark.
private struct Darkened: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let isDark: Bool

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, isDark ? .dark : scheme)
    }
}

private struct EndTalkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Shade.hangUp, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect.inset(by: -4))
            .lightsUp(in: .capsule)
    }
}

/// Follows who speaks, without the rest of the bar being laid out again.
private struct TalkBarEdge<Outline: InsettableShape>: ViewModifier {
    let talk: PageTalk
    let shape: Outline
    let isThere: Bool

    func body(content: Content) -> some View {
        let voice = TalkVoice(talk)
        content.overlay {
            shape.strokeBorder(voice.shade.opacity(voice == .nobody ? 0.35 : 0.8), lineWidth: isThere ? 1.5 : 0)
                .allowsHitTesting(false)
        }
    }
}

extension TalkCall {
    /// What the bar says: the last thing said, or why nothing is.
    func brief(at date: Date) -> String {
        switch state {
        case .connecting: return "Connecting…"
        case .reconnecting: return "Connecting again…"
        default: break
        }
        if let silence = silence(at: date) { return silence }
        if muted, state != .speaking { return "You are muted" }
        return lines.last?.text ?? "Say something"
    }
}

/// The bar for a page without the app's message box.
struct TalkBarLayer: View {
    let shell: WebShell

    var body: some View {
        if !shell.beginsThread {
            // The page may have a box of its own at the bottom.
            let hasBox = shell.phase == .ready && shell.usesPageToBegin
            TalkBar(shell: shell).atBottom
                .padding(.top, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: hasBox ? .top : .bottom)
        }
    }
}

extension TalkBar {
    /// Below what has no message box.
    var atBottom: some View {
        frame(maxWidth: 560).padding(.horizontal, 16).padding(.bottom, 12)
    }
}
