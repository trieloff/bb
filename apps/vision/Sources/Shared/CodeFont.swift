import SwiftUI

/// What's as wide as it's typed: code, commands, paths. It's in Fira Code with the signs of
/// Nerd Fonts, which prompts and tools put into their output. Everything else is in San
/// Francisco.
///
/// Whatever draws it needs both files, and their names under `UIAppFonts` in its Info.plist.
enum CodeFont: String, CaseIterable {
    /// Between regular and medium, made for sharp screens.
    case plain = "FiraCodeNF-Ret"
    case strong = "FiraCodeNF-SemBd"

    /// With Bold Text everything is strong. The system only does that for its own fonts.
    static func face(isStrong: Bool) -> CodeFont { isStrong || isBoldTextOn ? .strong : .plain }

    #if os(watchOS)
        private static var isBoldTextOn: Bool { false }
    #else
        private static var isBoldTextOn: Bool { UITraitCollection.current.legibilityWeight == .bold }
    #endif

    #if !os(watchOS)
        /// As large as San Francisco is in this style. At the standard size, as it grows from there.
        static func size(_ style: Font.TextStyle) -> Double {
            let style: UIFont.TextStyle =
                switch style {
                case .title3: .title3
                case .headline: .headline
                case .callout: .callout
                case .subheadline: .subheadline
                case .footnote: .footnote
                case .caption: .caption1
                default: .body
                }
            let standard = UITraitCollection(preferredContentSizeCategory: .large)
            return UIFont.preferredFont(forTextStyle: style, compatibleWith: standard).pointSize
        }
    #else
        static func size(_ style: Font.TextStyle) -> Double { 15 }
    #endif
}

extension Font {
    static func code(_ style: TextStyle, isStrong: Bool = false) -> Font {
        .custom(
            CodeFont.face(isStrong: isStrong).rawValue, size: CodeFont.size(style), relativeTo: style)
    }

    /// The same whatever size of text the person has chosen.
    static func code(size: Double) -> Font { .custom(CodeFont.face(isStrong: false).rawValue, fixedSize: size) }
}

extension UIFont {
    static func code(size: Double, isStrong: Bool) -> UIFont {
        UIFont(name: CodeFont.face(isStrong: isStrong).rawValue, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: isStrong ? .semibold : .regular)
    }
}
