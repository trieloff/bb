import SwiftUI

/// ⌘F leads to the search field from anywhere in the window, and so does ⌘K where there's no
/// palette.
struct SearchShortcuts: ViewModifier {
    @Environment(AppPlaces.self) private var places

    func body(content: Content) -> some View {
        content.background {
            VStack {
                ForEach(UIDevice.current.isRoomy ? ["f"] : ["f", "k"], id: \.self) { key in
                    Button("Search") { places.askForSearch() }
                        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: .command)
                }
            }
            // Merely see-through, they'd still be there for the system's accessibility audit.
            .hidden()
        }
    }
}
