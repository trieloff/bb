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
            .opacity(0)
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(true)
        }
    }
}
