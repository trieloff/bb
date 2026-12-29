/// Signs that neither the system nor GitHub's own set has, from [SF Giant](https://sfgiant.app).
/// `Scripts/signs.mjs` reads their names here and brings the drawings, for the app only: the
/// widgets and the watch have none. `Image(sign:)` draws one.
enum GiantSign: String, CaseIterable, Sendable {
    case broom = "giant.broom"
    case cargoShip = "giant.ship.cargo"
    case claude = "giant.logo.claude"
    case gitHub = "giant.logo.github"
    case openAI = "giant.logo.openai"
    case slack = "giant.logo.slack"
}
