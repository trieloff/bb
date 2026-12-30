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
