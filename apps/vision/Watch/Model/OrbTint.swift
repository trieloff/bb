import SwiftUI

/// Turns the icon's blue in the orb's pictures into a thread's colour, as `Orb/orb.shader` has it above
/// the drop. The green below turns along and becomes a neighbour of it.
struct OrbTint: Equatable {
    /// In degrees.
    var turn = 0.0
    var strength = 1.0
    var light = 1.0

    static let icon = OrbTint()

    /// For a hue in OKLCH every 30 degrees. Turned alone, yellow and green get dark, and pink and
    /// violet shrill.
    private static let known: [OrbTint] = [
        .init(turn: 131, strength: 0.62, light: 1.05), .init(turn: 161, strength: 0.68, light: 1.04),
        .init(turn: 188, strength: 0.77, light: 1.04), .init(turn: 208, strength: 0.79, light: 1.07),
        .init(turn: 233, strength: 0.63, light: 1.09), .init(turn: 284, strength: 0.54, light: 1.09),
        .init(turn: 320, strength: 0.70, light: 1.07), .init(turn: 342, strength: 0.85, light: 1.05),
        .init(turn: 361, strength: 0.81, light: 1.06), .init(turn: 391, strength: 0.71, light: 1.08),
        .init(turn: 418, strength: 0.64, light: 1.07), .init(turn: 457, strength: 0.54, light: 1.04),
        .init(turn: 491, strength: 0.62, light: 1.05),
    ]
}

extension OrbTint {
    init(hue: Int) {
        let hue = (hue % 360 + 360) % 360
        let (from, to) = (Self.known[hue / 30], Self.known[hue / 30 + 1])
        let share = Double(hue % 30) / 30
        func between(_ part: KeyPath<OrbTint, Double>) -> Double {
            from[keyPath: part] + (to[keyPath: part] - from[keyPath: part]) * share
        }
        self.init(turn: between(\.turn), strength: between(\.strength), light: between(\.light))
    }
}

extension View {
    func tinted(_ tint: OrbTint) -> some View {
        hueRotation(.degrees(tint.turn)).saturation(tint.strength)
            .colorMultiply(Color(.sRGB, white: tint.light))
    }
}
