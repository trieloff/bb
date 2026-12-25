import SwiftUI

/// Puts the small bar for talking to bb above the tab bar. Above the message box,
/// `ComposerArea` has it.
struct TalkPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    func body(content: Content) -> some View {
        #if os(visionOS)
            content.ornament(
                visibility: isOn ? .automatic : .hidden,
                attachmentAnchor: .scene(.top)
            ) {
                TalkBar(shell: shell).frame(width: 460).glassBackgroundEffect(in: .capsule)
            }
        #else
            if #available(iOS 26.1, *) {
                content.tabViewBottomAccessory(isEnabled: isOn) {
                    TalkBar(shell: shell)
                }
            } else if isOn {
                content.tabViewBottomAccessory { TalkBar(shell: shell) }
            } else {
                content
            }
        #endif
    }

    private var isOn: Bool { TalkBar.isOn(shell) && places.thread == nil && !places.hasFloatingSidebars }
}
