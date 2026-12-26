import SwiftUI

/// The sizes of words on the wrist. None is smaller than 15 points, unless the
/// person wants all text smaller.
enum WristFont {
    case title, body, small

    fileprivate var size: Double {
        switch self {
        case .title, .body: 16
        case .small: 15
        }
    }

    fileprivate var weight: Font.Weight {
        switch self {
        case .title: .bold
        case .body: .semibold
        case .small: .regular
        }
    }
}

private struct WristFontModifier: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var scale = 1.0
    let font: WristFont

    func body(content: Content) -> some View {
        content.font(.system(size: font.size * scale, weight: font.weight))
    }
}

extension View {
    func wristFont(_ font: WristFont) -> some View { modifier(WristFontModifier(font: font)) }
}

/// The card on the wrist: what, what's at stake, and the line. The name is in the
/// title above it.
struct WristCard<Words: View>: View {
    var tone = Tone.plain
    var pace: Pace?
    @ViewBuilder var words: Words

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            words
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 7)
            if let pace, pace.hasLine {
                PaceLine(
                    pace: pace, tone: tone, shade: tone == .plain ? .going : nil, width: 2.2,
                    mark: 15, fill: 0.5, margin: 8
                )
                .wristFont(.small)
                .frame(height: 24)
            } else {
                Color.clear.frame(height: 3)
            }
        }
        .foregroundStyle(tone.words)
        .background(tone.ground)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The sign and who it is, beside the time. The system would put a title below the
/// time, where the card should be.
struct WristTitle: Equatable {
    let name: String
    let symbol: String
    let shade: Shade
    let spoken: String

    /// The system centres what's in the bar below the time, as for a round button. A
    /// line of text goes up beside the time, and the card follows.
    static let rise = 9.0
}

extension WristTitle {
    init(_ stop: Attention.Stop) {
        self.init(
            name: stop.name, symbol: stop.kind.symbol, shade: stop.kind.shade,
            spoken: stop.kind.spoken)
    }
}

extension View {
    /// On what scrolls below a `wristTitle`.
    func belowWristTitle() -> some View { padding(.top, -WristTitle.rise) }

    func wristTitle(_ title: WristTitle) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 5) {
                    Image(systemName: title.symbol).foregroundStyle(title.shade)
                        .accessibilityLabel(title.spoken)
                    Text(title.name).foregroundStyle(Shade.words)
                }
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .offset(y: -WristTitle.rise)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("title")
            }
        }
    }
}

/// Buttons of the system, in the app's colours.
struct WristButtonLook: ViewModifier {
    var isMain = false

    func body(content: Content) -> some View {
        Group {
            if isMain {
                content.buttonStyle(.borderedProminent).tint(Shade.suggestion.dark)
            } else {
                content.buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: 20))
        .foregroundStyle(.white)
    }
}

extension View {
    func wristButton(isMain: Bool = false) -> some View {
        modifier(WristButtonLook(isMain: isMain))
    }
}

/// What a button says, as long as it is.
struct WristLabel: View {
    let title: String
    var symbol: String?
    var swatch: String?
    var subtitle: String?

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 6) {
                if swatch != nil {
                    Swatch(code: swatch)
                } else if let symbol {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Text(title)
            }
            .wristFont(.body)
            if let subtitle { Text(subtitle).wristFont(.small).opacity(0.85) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 28)
    }
}

/// Opens the system's dictation, scribble and keyboard. It says there whom the words
/// go to.
struct SayLink: View {
    let name: String
    var title = "Say it"
    var symbol = "mic.fill"
    var isMain = false
    let say: (String) -> Void

    var body: some View {
        TextFieldLink(prompt: Text("To \(name)")) {
            WristLabel(title: title, symbol: symbol)
        } onSubmit: {
            say($0)
        }
        .wristButton(isMain: isMain)
        .accessibilityHint("To \(name)")
        .accessibilityIdentifier("say")
    }
}
