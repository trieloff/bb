import SwiftUI

/// What everything stands on, lists as well as threads and pages. On Apple Vision
/// Pro it lets the room through, so two would be darker than one: a list needs none,
/// as what's beside it runs on below it.
struct Ground: View {
    #if os(visionOS)
        @AppStorage(Preference.glass) private var usesGlass = true

        /// Text on plain glass is hard to read in a bright room.
        var body: some View {
            (usesGlass ? Color(white: 0.06).opacity(0.5) : Color(white: 0.09)).ignoresSafeArea()
        }
    #else
        var body: some View { Rectangle().fill(Shade.ground).ignoresSafeArea() }
    #endif
}
