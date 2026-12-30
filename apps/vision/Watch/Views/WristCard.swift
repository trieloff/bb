import SwiftUI

/// Whether the wrist is down, or a test says so.
@propertyWrapper
struct WristDown: DynamicProperty {
    @Environment(\.isLuminanceReduced) private var isDim
    @Environment(WristDesk.self) private var desk

    @MainActor var wrappedValue: Bool {
        #if DEBUG
            isDim || desk.isLowered
        #else
            isDim
        #endif
    }
}

/// The system's own sizes of words, which grow with the watch and as the person wants.
enum WristFont {
    /// What a page is about.
    case question
    case title, body, small

    fileprivate var font: Font {
        switch self {
        case .question: .title3.weight(.semibold)
        case .title: .headline
        case .body: .body.weight(.medium)
        case .small: .caption
        }
    }
}

extension View {
    func wristFont(_ font: WristFont) -> some View { self.font(font.font) }

    /// Has what scrolls fade out before the buttons at the bottom, rather than be read
    /// between them.
    func endsAboveBar(_ hasBar: Bool = true) -> some View {
        mask {
            GeometryReader { page in
                VStack(spacing: 0) {
                    Color.black
                    if hasBar {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 16)
                        // The one in the middle is higher than the bar.
                        Color.clear.frame(height: page.safeAreaInsets.bottom + 3)
                    }
                }
                .ignoresSafeArea()
            }
        }
    }
}

/// What a page is about, in its middle: words, and below them the coordinator's week.
struct WristCard<Words: View>: View {
    var water: WaterLayers?
    @ViewBuilder var words: Words

    var body: some View {
        VStack(spacing: 6) {
            words
            if let water {
                LayeredWater(layers: water, tail: 3).frame(width: 96, height: 16)
                    .clipShape(.rect(cornerRadius: 3))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .scenePadding(.horizontal)
        .foregroundStyle(Shade.words)
        .accessibilityElement(children: .combine)
    }
}

/// What kind of thing it is, in the corner beside the time, and how far one is through
/// all of them.
struct PlaceSign: View {
    let symbol: String
    let shade: Shade
    let spoken: String
    /// From 0 to 1.
    var share = 1.0

    var body: some View {
        ZStack {
            Circle().stroke(shade.opacity(0.32), lineWidth: 3)
            Circle().trim(from: 0, to: share)
                .stroke(shade, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
        }
        .padding(1.5)
        .frame(width: 32, height: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("sign")
    }
}

extension Attention.Entry.Kind {
    /// Without a circle of its own, for inside of one.
    var bareSymbol: String {
        switch self {
        case .question: "questionmark"
        case .ready: "play.fill"
        case .loose: "checklist"
        default: symbol
        }
    }
}

/// Someone's voice: circles that grow with it. Words may lie over them.
struct Pulse: View {
    /// From 0 to 1.
    let level: Double
    let shade: Shade
    /// With the wrist down there's only an outline.
    var isOutline = false

    var body: some View {
        ZStack {
            if isOutline {
                Circle().stroke(Shade.softWords.opacity(0.5), lineWidth: 1.5).scaleEffect(0.5)
            } else {
                ForEach(0..<3, id: \.self) { ring in
                    Circle().fill(shade.opacity(0.14 + Double(ring) * 0.09))
                        .scaleEffect(0.4 + (0.6 - Double(ring) * 0.13) * level)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Buttons of the system, in the app's colours.
struct WristButtonLook: ViewModifier {
    @Environment(\.accents) private var accents
    var isMain = false

    func body(content: Content) -> some View {
        Group {
            if isMain {
                content.buttonStyle(.borderedProminent).tint((accents?.suggestion ?? .suggestion).dark)
            } else {
                content.buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: 22))
        .foregroundStyle(.white)
    }
}

extension View {
    func wristButton(isMain: Bool = false) -> some View {
        modifier(WristButtonLook(isMain: isMain))
    }

    /// The one in the middle of the bar at the bottom.
    /// - Parameter shade: nil for a suggestion's, which has the colour of the thread that asks.
    func mainBarButton(_ shade: Shade? = nil, isRound: Bool = true) -> some View {
        modifier(MainBarButton(shade: shade, isRound: isRound))
    }
}

private struct MainBarButton: ViewModifier {
    @Environment(\.accents) private var accents
    let shade: Shade?
    let isRound: Bool

    func body(content: Content) -> some View {
        content
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(isRound ? .circle : .capsule)
            .tint((shade ?? accents?.suggestion ?? .suggestion).dark)
            .foregroundStyle(.white)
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
