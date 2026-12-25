import SwiftUI

/// ⌘F and ⌘K lead to the search field from anywhere in the window.
struct SearchShortcuts: ViewModifier {
    @Environment(AppPlaces.self) private var places

    func body(content: Content) -> some View {
        content.background {
            VStack {
                ForEach(["f", "k"], id: \.self) { key in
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
