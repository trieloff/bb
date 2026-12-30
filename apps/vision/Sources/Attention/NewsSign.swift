import SwiftUI

/// Says that there's something new: one dot in every place, and one word for who can't see it.
enum NewsSign {
    static let symbol = "circle.fill"
    /// On plain ground, the same in every thread.
    static let shade = Shade(Color(hex: 0x0B5E9B), dark: Color(hex: 0x79BDF0), glass: Color(hex: 0xA9D6F7))
    /// On a colour.
    static let onColour = Shade(.white)
    static let spoken = Word.unread
}
