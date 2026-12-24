import SwiftUI

/// The small bar for talking to bb, while the person does so elsewhere in the
/// app. There's none yet: the buttons of bb-audio in the bar do it all.
struct TalkBar: View {
    let shell: WebShell

    /// Whether there's something to show.
    static func isOn(_ shell: WebShell) -> Bool { false }

    var body: some View { EmptyView() }
}

/// Puts it above the tab bar. Above the message box, `ComposerArea` has it.
struct TalkPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    func body(content: Content) -> some View {
        #if os(visionOS)
            content.ornament(
                visibility: isOn ? .automatic : .hidden,
                attachmentAnchor: .scene(.top)
            ) {
                TalkBar(shell: shell).glassBackgroundEffect()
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

    private var isOn: Bool { TalkBar.isOn(shell) && places.threadOnShow == nil }
}
