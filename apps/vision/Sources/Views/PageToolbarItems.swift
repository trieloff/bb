import SwiftUI

/// The buttons plugins put in the bar.
struct PluginToolbarItems: ToolbarContent {
    let shell: WebShell
    var placement: ToolbarItemPlacement = .primaryAction
    /// Leaves out what isn't on.
    var showsOnlyActive = false
    /// Whether they lie on a picture, where the bar doesn't see to their colour.
    var isOnPicture: (() -> Bool)?
    /// Leaves out all but one, which is on if any is.
    var showsOne = false

    private var items: [PageToolbar.Item] {
        let items = shell.toolbar.items.filter { $0.isOn || !showsOnlyActive }
        guard showsOne else { return items }
        return (items.first(where: \.isOn) ?? items.first).map { [$0] } ?? []
    }

    var body: some ToolbarContent {
        ForEach(items) { item in
            ToolbarItem(placement: placement) {
                PluginToolbarButton(shell: shell, offered: item, isOnPicture: isOnPicture)
            }
            .runningDownSide()
        }
    }
}

extension ToolbarContent {
    /// Keeps the item with the others where a bar runs down the side. The
    /// system leaves views it doesn't know at the top, by themselves.
    @ToolbarContentBuilder
    func runningDownSide() -> some ToolbarContent {
        #if os(iOS)
            if #available(iOS 27.1, *) { axisBehavior(.verticalPreferred) } else { self }
        #else
            self
        #endif
    }
}

/// Pressing it does what the plugin says; holding it offers its other choices.
private struct PluginToolbarButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppPlaces.self) private var places: AppPlaces?
    @State private var words = SignWords()
    /// Whether it was pressed and its sign is on the way to the icon.
    @State private var isBeginning = false
    let shell: WebShell
    let offered: PageToolbar.Item
    let isOnPicture: (() -> Bool)?

    /// As it is now: a bar isn't told when only what's in an item changes.
    private var item: PageToolbar.Item {
        shell.toolbar.items.first { $0.id == offered.id } ?? offered
    }

    /// Worked out in here for the same reason. From outside, it would stay as it was.
    private var tint: Color? {
        isOnPicture.map { .signs(isOnPicture: $0(), in: colorScheme) }
    }

    var body: some View {
        if item.beginsTalk {
            #if os(visionOS)
                button.says(words)
            #else
                button.menuStyle(.button).buttonStyle(SignButtonStyle()).says(words)
            #endif
        } else {
            button
        }
    }

    private var button: some View {
        Group {
            let choices = item.menu ?? []
            if !choices.isEmpty || isNamedInMenu {
                Menu {
                    if isNamedInMenu {
                        Button(item.title, sign: item.image, action: press).disabled(item.isDisabled)
                    }
                    ForEach(choices) { choice in
                        Button(role: choice.isDestructive ? .destructive : nil) {
                            shell.run(item, choice: choice)
                        } label: {
                            Label(choice.title, sign: choice.image)
                        }
                        .disabled(choice.isDisabled)
                    }
                } label: {
                    label
                } primaryAction: {
                    press()
                }
            } else {
                Button(role: item.isDestructive ? .destructive : nil) {
                    press()
                } label: {
                    label
                }
            }
        }
        .disabledInBar(item.isDisabled)
        .tint(item.isDestructive ? .red : item.isOn ? .accentColor : tint)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(item.isOn ? .isSelected : [])
        .help(item.title)
    }

    /// Where a Mac's toolbar has no room, its overflow menu has the choices of such a button but not
    /// the button itself, as that has no `Label`. So it's the first of them there.
    private var isNamedInMenu: Bool {
        #if targetEnvironment(macCatalyst)
            item.beginsTalk
        #else
            false
        #endif
    }

    private func press() {
        guard !isBeginning else { return }
        if item.beginsTalk {
            // What's written stays in the box, but the keyboard would lie over the talk.
            shell.composer.requestFocus(false)
            UIApplication.stopWriting()
            if shell.talk.flight.press() {
                isBeginning = true
                Task { [item] in
                    try? await Task.sleep(for: .seconds(SignPlay.wayHome))
                    isBeginning = false
                    shell.run(item)
                }
                return
            }
        }
        shell.run(item)
    }

    @ViewBuilder
    private var label: some View {
        if item.beginsTalk {
            // The app's icon, which opens into the talk's orb.
            let sign = ThreadSign(shell: shell, places: places, words: words).opacity(item.isDisabled ? 0.4 : 1)
            #if os(visionOS)
                Label { Text(item.title) } icon: { sign }
            #else
                sign
            #endif
        } else {
            Label {
                Text(item.title)
            } icon: {
                #if targetEnvironment(macCatalyst)
                    if item.isDisabled {
                        Image(uiImage: .inBar(item.image, isFaint: true, in: colorScheme))
                    } else {
                        symbol
                    }
                #else
                    symbol
                #endif
            }
        }
    }

    private var symbol: some View {
        Image(sign: item.image, variableValue: shell.toolbar.levels[item.id] ?? 1)
            .contentTransition(.symbolEffect(.replace))
    }
}
