import SwiftUI

/// The voice conversation as a bar that stays while the person moves around: a
/// tap opens all of it, the microphone turns off with a tap, and holding that
/// hangs up. Whoever has the place for it decides where it goes; it shows
/// nothing while there's nothing to show, or while the full view is open.
struct TalkBar: View {
    let talk: PageTalk
    /// Before the full view opens, as to put the keyboard away.
    var onOpen: () -> Void = {}

    #if os(visionOS)
        static let height = 64.0
        private static let side = 60.0
    #else
        static let height = 52.0
        private static let side = 44.0
    #endif

    var body: some View {
        if let call = talk.shown, !talk.isFull {
            Group {
                if call.isLive { bar(call) } else { ending(call) }
            }
            .foregroundStyle(.white)
            .frame(minHeight: Self.height)
            .background(Shade.talkBar, in: shape)
            .modifier(TalkBarEdge(talk: talk, shape: shape))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("talk-bar")
            .transition(.opacity)
        }
    }

    private var shape: RoundedRectangle { .init(cornerRadius: Self.height / 2, style: .continuous) }

    private func bar(_ call: TalkCall) -> some View {
        HStack(spacing: 4) {
            Button {
                onOpen()
                withAnimation(.snappy) { talk.isFull = true }
            } label: {
                HStack(spacing: 11) {
                    TalkWave(talk: talk)
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        Text(call.brief(at: time.date))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.leading, 16)
                .padding(.vertical, 6)
                .frame(minHeight: Self.height)
                .contentShape(.rect)
                .lightsUp(in: shape)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the talk")
            .accessibilityIdentifier("open-talk")
            TalkMicrophone(talk: talk, side: Self.side).padding(.trailing, 4)
        }
    }

    /// Why it's over, if there's something to say about that.
    private func ending(_ call: TalkCall) -> some View {
        HStack(spacing: 8) {
            Image(systemName: call.state == .failed ? "exclamationmark.triangle.fill" : "phone.down.fill")
                .foregroundStyle(call.state == .failed ? Shade.asking : Shade(.white))
                .accessibilityHidden(true)
            Text(call.reason ?? "The talk is over.")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if call.needsSettings {
                Button("Settings") { talk.openSettings() }
                    .buttonStyle(AttentionButtonStyle(tone: .tinted))
            }
            Button {
                talk.dismiss()
            } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold))
                    .frame(width: Self.side, height: Self.side)
                    .contentShape(.circle)
                    .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .environment(\.colorScheme, .dark)
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
    }
}

/// Follows who speaks, without the rest of the bar being laid out again.
private struct TalkBarEdge<Outline: InsettableShape>: ViewModifier {
    let talk: PageTalk
    let shape: Outline

    func body(content: Content) -> some View {
        let voice = TalkVoice(talk)
        content.overlay {
            shape.strokeBorder(voice.shade.opacity(voice == .nobody ? 0.35 : 0.8), lineWidth: 1.5)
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

/// The bar for a page without a message box, where it would stand otherwise.
struct TalkBarLayer: View {
    let shell: WebShell

    var body: some View {
        if shell.phase != .ready || shell.composer.state == nil {
            TalkBar(talk: shell.talk)
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
