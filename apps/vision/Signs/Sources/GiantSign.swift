public import Foundation
import SFGiant
public import SwiftUI

/// Signs that neither the system nor GitHub's own set has, from [SF Giant](https://sfgiant.app).
/// A new one needs a case, and its name in `drawn`.
public enum GiantSign: String, CaseIterable, Sendable {
    case broom = "giant.broom"
    case cargoShip = "giant.ship.cargo"
    case claude = "giant.logo.claude"
    case gitHub = "giant.logo.github"
    case openAI = "giant.logo.openai"
    case slack = "giant.logo.slack"

    /// SF Giant's plug-in reads the names here, and puts only these into the app.
    private static let drawn: Void = SFGiant.include(
        .broom, .ship.cargo, .logo.claude, .logo.github, .logo.openai, .logo.slack)

    public static var bundle: Bundle { .module }

    /// What the plug-in calls it in the bundle. SF Giant itself has no `UIImage`, which a menu
    /// needs, and VoiceOver would read out the name of its `Image`.
    public var asset: String { "sfgiant.custom." + rawValue.dropFirst("giant.".count) }

    public var image: Image { Image(decorative: asset, bundle: .module) }
}
