import SwiftUI

/// A count among signs that rolls on to the next, up for more and down for less. Not for a time,
/// nor for what changes every second: it would never rest.
struct Rolls: ViewModifier {
    let value: Int

    func body(content: Content) -> some View {
        content.contentTransition(.numericText(value: Double(value))).animation(.unlessStill(), value: value)
    }
}
