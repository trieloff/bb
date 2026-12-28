import SwiftUI

/// A colour that differs between light, dark, and the glass of Apple Vision Pro.
struct Shade: ShapeStyle, Equatable {
    let light: Color
    let dark: Color
    let glass: Color
    /// What it's for, if a thread has a colour of its own for that.
    private var accent: Accent?

    private struct Accent: Equatable {
        let role: KeyPath<Accents, Shade> & Sendable
        var opacity = 1.0
    }

    init(_ light: Color, dark: Color, glass: Color? = nil) {
        self.light = light
        self.dark = dark
        self.glass = glass ?? dark
    }

    init(_ always: Color) { self.init(always, dark: always) }

    /// The same, but in a thread it's as `role` has it there.
    fileprivate func following(_ role: KeyPath<Accents, Shade> & Sendable) -> Self {
        var shade = self
        shade.accent = Accent(role: role)
        return shade
    }

    func resolve(in environment: EnvironmentValues) -> Color {
        color(in: environment.colorScheme, environment.accents)
    }

    func color(in scheme: ColorScheme, _ accents: Accents?) -> Color {
        guard let accent, let accents else { return color(in: scheme) }
        let own = accents[keyPath: accent.role].color(in: scheme)
        return accent.opacity == 1 ? own : own.opacity(accent.opacity)
    }

    /// As it is outside of a thread.
    func color(in scheme: ColorScheme) -> Color {
        #if os(visionOS)
            glass
        #else
            scheme == .dark ? dark : light
        #endif
    }

    func opacity(_ opacity: Double) -> Self {
        var shade = Self(
            light.opacity(opacity), dark: dark.opacity(opacity), glass: glass.opacity(opacity))
        shade.accent = accent.map { .init(role: $0.role, opacity: $0.opacity * opacity) }
        return shade
    }
}

/// What the app has its own blue for, in the colours of a thread.
struct Accents: Equatable, Sendable {
    /// Behind the suggestion and the arrow that sends, with white on it.
    let suggestion: Shade
    /// Words one can tap.
    let link: Shade
    let linkGround: Shade
    /// Code and links among other words.
    let inWords: Shade
}

extension EnvironmentValues {
    /// Those of the thread it's in; nil outside of one, where the app has its own.
    @Entry var accents: Accents?
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255)
    }

    /// From #RRGGBB.
    init?(code: String) {
        guard code.hasPrefix("#"), code.count == 7, let hex = UInt32(code.dropFirst(), radix: 16)
        else { return nil }
        self.init(hex: hex)
    }
}

/// The colours of what waits and of who works, each legible on its ground.
extension Shade {
    static let words = Shade(.black, dark: .white)
    static let softWords = Shade(
        .black.opacity(0.66), dark: .white.opacity(0.72), glass: .white.opacity(0.86))
    static let hairline = Shade(
        .black.opacity(0.12), dark: .white.opacity(0.16), glass: .white.opacity(0.2))
    static let hollow = Shade(
        .black.opacity(0.07), dark: .white.opacity(0.14), glass: .white.opacity(0.16))
    /// Behind cards, and cards themselves, in the colours the system's lists have.
    #if os(iOS)
        static let ground = Shade(Color(uiColor: .systemGroupedBackground))
        static let paper = Shade(Color(uiColor: .secondarySystemGroupedBackground))
    #else
        static let ground = Shade(Color(hex: 0xF2F2F7), dark: .black, glass: .clear)
        static let paper = Shade(
            .white, dark: Color(hex: 0x1C1C1E), glass: .white.opacity(0.085))
    #endif

    static let asking = Shade(
        Color(hex: 0xA04800), dark: Color(hex: 0xFFB340), glass: Color(hex: 0xFFC970))
    static let alarming = Shade(
        Color(hex: 0xB81A14), dark: Color(hex: 0xFF7B73), glass: Color(hex: 0xFFB3AE))
    static let going = Shade(
        Color(hex: 0x006B52), dark: Color(hex: 0x5AD8B4), glass: Color(hex: 0x7DEBCD))

    /// On one of the three as a ground.
    static let onSign = Shade(.white, dark: Color(hex: 0x1D1200))

    // The app's own colour is the blue of its icon. `AccentColor`, for what the system
    // draws, lies between the two that are here for dark.

    /// Behind the suggestion, with white on it.
    static let suggestion = Shade(Color(hex: 0x0C6CB0), dark: Color(hex: 0x2279B8))
        .following(\.suggestion)
    /// Words one can tap.
    static let link = news.following(\.link)
    /// Says that there's something new, which looks the same in every thread.
    static let news = Shade(Color(hex: 0x0B5E9B), dark: Color(hex: 0x79BDF0), glass: .white)
    static let linkGround = Shade(
        Color(hex: 0x0C6CB0).opacity(0.12), dark: Color(hex: 0x5AAEEB).opacity(0.26),
        glass: Color(hex: 0x6CB8F0).opacity(0.3)
    ).following(\.linkGround)
    /// Code and links among other words.
    static let inWords = Shade(
        Color(hex: 0x0B5E9B), dark: Color(hex: 0x79BDF0), glass: Color(hex: 0xA9D6F7)
    ).following(\.inWords)
    /// The coordinators' lines, and where they're slow.
    static let quietLine = Shade(
        Color(hex: 0x6E6E7A), dark: Color(hex: 0xA4A4B0), glass: .white.opacity(0.7))
    static let slowLine = Shade(
        Color(hex: 0xE5A02E), dark: Color(hex: 0xEEB045), glass: Color(hex: 0xFFC970))
    static let slowestLine = Shade(
        Color(hex: 0xE25B52), dark: Color(hex: 0xEE6A61), glass: Color(hex: 0xFF9A92))

    /// Pull requests, as GitHub colours them.
    static let pullOpen = Shade(
        Color(hex: 0x17702F), dark: Color(hex: 0x3FB950), glass: Color(hex: 0x86EB95))
    static let pullMerged = Shade(
        Color(hex: 0x8250DF), dark: Color(hex: 0xB08CFF), glass: Color(hex: 0xD9C6FF))
    static let pullDraft = Shade(
        Color(hex: 0x59636E), dark: Color(hex: 0x9AA4AF), glass: Color(hex: 0xD5DAE0))
}

/// Talking with bb, which is dark everywhere.
extension Shade {
    static let talkGround = Shade(
        Color(hex: 0x06121C), dark: Color(hex: 0x06121C), glass: .black.opacity(0.5))
    static let talkBar = Shade(Color(hex: 0x0E2438))
    /// Around it all while bb speaks, and its words.
    static let talkRing = Shade(Color(hex: 0x79BDF0))
    static let talkWords = Shade(Color(hex: 0xD3E9FA))
    static let hangUp = Shade(Color(hex: 0xD93025))
}

/// How loud a card is: plain in the app, and louder on the Home Screen. A sign and
/// words always say the same, so that it also works where there is no colour.
enum Tone: Sendable {
    /// Nothing that waits for an answer.
    case plain
    /// Ready, and nobody waits.
    case pale
    /// Asks something.
    case orange
    /// Stands still.
    case red
    /// On a tinted Home Screen, where only light and dark are left.
    case tinted

    private static let ink = Color(hex: 0x1D1200)

    var ground: Shade {
        switch self {
        case .plain: .paper
        case .orange: Shade(Color(hex: 0xFFB02E))
        case .pale:
            Shade(Color(hex: 0xFFE6B8), dark: Color(hex: 0x3B2A0C), glass: Color(hex: 0x4A3817))
        case .red: Shade(Color(hex: 0xB3142A))
        case .tinted: Shade(.white.opacity(0.16))
        }
    }

    var words: Shade {
        switch self {
        case .plain: .words
        case .orange: Shade(Self.ink)
        case .pale: Shade(Self.ink, dark: Color(hex: 0xFFE0A6), glass: Color(hex: 0xFFE3AF))
        case .red, .tinted: Shade(.white)
        }
    }

    var softWords: Shade { self == .plain ? .softWords : words.opacity(0.8) }

    var line: Shade { self == .plain ? .quietLine : words.opacity(0.74) }

    /// Behind the suggested button on the card, and what it says.
    var mainGround: Shade {
        switch self {
        case .plain: .suggestion
        case .orange: Shade(Self.ink)
        case .pale: Shade(Self.ink, dark: Color(hex: 0xFFB02E))
        case .red, .tinted: Shade(.white)
        }
    }

    var mainWords: Shade {
        switch self {
        case .plain, .orange: Shade(.white)
        case .pale: Shade(.white, dark: Self.ink)
        case .red: Shade(Color(hex: 0xA01024))
        case .tinted: Shade(Color(hex: 0x23202E))
        }
    }

    /// Behind the other buttons, which say what they say in `words`.
    var otherGround: Shade {
        switch self {
        case .plain: .hollow
        case .orange: Shade(.white.opacity(0.5))
        case .pale:
            Shade(.white.opacity(0.55), dark: .white.opacity(0.14), glass: .white.opacity(0.16))
        case .red, .tinted: Shade(.white.opacity(0.2))
        }
    }
}

extension Attention.Entry.Kind {
    var symbol: String {
        switch self {
        case .stuck, .failed: "exclamationmark.triangle.fill"
        case .question: "questionmark.circle.fill"
        case .secret: "key.fill"
        case .approval: "hand.raised.fill"
        case .plan: "list.clipboard.fill"
        case .ready: "play.circle.fill"
        case .loose: "circle"
        }
    }

    var tone: Tone {
        switch self {
        case .stuck, .failed: .red
        case .question, .secret, .approval, .plan: .orange
        case .ready: .pale
        case .loose: .plain
        }
    }

    /// Its colour where it isn't on a card of its own.
    var shade: Shade { tone == .red ? .alarming : .asking }

    /// What the sign says, for who can't see it.
    var spoken: String {
        switch self {
        case .stuck: "Stuck"
        case .failed: "Failed"
        case .question: "Question"
        case .secret: "Needs a key"
        case .approval: "Asks first"
        case .plan: "Plan"
        case .ready: "Next step"
        case .loose: "For you"
        }
    }
}

enum AttentionSymbol {
    /// The number of all that waits, whatever it is.
    static let queue = "tray.full.fill"
    static let calm = "checkmark.circle.fill"
}
