import SwiftUI

/// One of the answers under a card, with room for a picture and a second line.
struct ChoiceRow<Picture: View>: View {
    let choice: AttentionChoice
    let action: () -> Void
    /// What the option looks like. The picture itself comes from the server.
    @ViewBuilder var picture: Picture

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if choice.picture != nil {
                    picture
                        .frame(width: 112, height: 68)
                        .clipShape(.rect(cornerRadius: 9, style: .continuous))
                } else if choice.swatch == nil {
                    Image(systemName: choice.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(choice.isMain ? Shade(.white) : .link)
                        .frame(width: 40, height: 40)
                        .background(choice.isMain ? Shade(.white.opacity(0.22)) : .linkGround, in: .circle)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Swatch(code: choice.swatch)
                        Text(choice.title).fontWeight(.semibold)
                    }
                    if let subtitle = choice.subtitle {
                        Text(subtitle)
                            .foregroundStyle(choice.isMain ? Shade(.white) : .softWords)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(.body)
            .padding(12)
            .frame(minHeight: choice.picture != nil ? 92 : choice.subtitle != nil ? 76 : 64)
            .contentShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(ChoiceRowStyle(isMain: choice.isMain))
        .accessibilityIdentifier("answer-\(choice.id)")
        .accessibilityHint(choice.isMain ? "Suggested" : "")
    }
}

extension ChoiceRow where Picture == EmptyView {
    init(choice: AttentionChoice, action: @escaping () -> Void) {
        self.init(choice: choice, action: action) { EmptyView() }
    }
}

private struct ChoiceRowStyle: ButtonStyle {
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        configuration.label
            .foregroundStyle(isMain ? Shade(.white) : .words)
            .background(isMain ? .suggestion : Shade.paper, in: shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
            #if os(visionOS)
                .contentShape(.hoverEffect, shape)
                .hoverEffect()
            #endif
    }
}

/// A colour that an option names.
struct Swatch: View {
    let code: String?

    var body: some View {
        if let code, let color = Color(code: code) {
            Circle().fill(color).stroke(.white, lineWidth: 1.5).frame(width: 17, height: 17)
                .accessibilityHidden(true)
        }
    }
}

/// An answer on the card itself, for strips, widgets and the watch.
struct AttentionButtonStyle: ButtonStyle {
    let tone: Tone
    var isMain = false
    /// The capsule may be low, but a finger always gets 44 points.
    var height = 36.0
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isMain ? tone.mainWords : tone == .plain ? .link : tone.words)
            .padding(.horizontal, 13)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: height)
            .background(isMain ? tone.mainGround : tone.otherGround, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect.inset(by: min(0, (height - 44) / 2)))
            #if os(visionOS)
                .contentShape(.hoverEffect, .capsule)
                .hoverEffect()
            #endif
    }
}

/// Says what was answered and lets the person take it back while that's possible.
/// Whoever shows it puts it on glass.
struct UndoLabel: View {
    let text: String
    /// Outside of a bar, a second line is better than words cut short.
    var lines = 1
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: AttentionSymbol.calm).foregroundStyle(Shade.going)
                .accessibilityHidden(true)
            Text(text).lineLimit(lines)
            Button(action: undo) {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(AttentionButtonStyle(tone: .plain, height: 34))
            // In a narrow bar the text gives way, not the way back.
            .fixedSize()
            .accessibilityIdentifier("undo-answer")
        }
        .font((lines > 1 ? Font.subheadline : .body).weight(.semibold))
        .foregroundStyle(Shade.words)
        .padding(.leading, 13)
        .padding(.trailing, 5)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}
