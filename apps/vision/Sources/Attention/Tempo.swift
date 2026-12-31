import SwiftUI

/// How long what moves in the app takes: one time for each kind of change, wherever it is. What
/// follows a finger, the orb, the water and the system's own transitions have their own.
enum Tempo {
    static let quick = 0.15
    static let swap = 0.2
    static let place = 0.25
    static let large = 0.35
    /// How long something takes before anything says that it does.
    static let patience = Duration.milliseconds(300)

    /// How far something comes, in points, how small it begins, and a sign, which is small itself.
    static let step = 6.0
    static let scale = 0.96
    static let signScale = 0.6
    /// Of words that make room for a sign.
    static let blur = 2.0
}

extension Animation {
    /// What leaves, a button that's let go, a small picture that has come.
    static let quick = easeOut(duration: Tempo.quick)
    /// One thing in the place of another, such as signs, words and colours.
    static let swap = easeInOut(duration: Tempo.swap)
    /// What comes in, folds, grows or takes another place.
    static let place = smooth(duration: Tempo.place)
    /// A panel, a column, a header.
    static let large = smooth(duration: Tempo.large)
}

extension View {
    /// How a button of the app's own answers a finger: at once, and back softly.
    /// - Parameter hasGround: false for bare words and signs, which have to give way more to be seen.
    func givesWay(_ isPressed: Bool, hasGround: Bool = true) -> some View {
        animation(isPressed ? nil : .quick) { $0.opacity(!isPressed ? 1 : hasGround ? 0.75 : 0.6) }
    }
}
