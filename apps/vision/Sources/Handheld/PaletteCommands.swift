import SwiftUI

/// Something the app can do that also has a button or a menu.
@MainActor
struct PaletteCommand {
    let id, title, symbol: String
    /// What else one might call it.
    var words: [String] = []
    /// As the menu bar writes them.
    var keys: String?
    /// Whether one goes on with what one did, so that the cursor goes back there.
    var isAside = false
    let perform: @MainActor () -> Void

    /// What bb's own code looks through.
    struct Name: Encodable, Sendable {
        let id, title: String
        let words: [String]
    }

    var name: Name { Name(id: id, title: title, words: words) }
}

@MainActor
struct PaletteCommands {
    let model: AppModel
    let places: AppPlaces
    let shell: WebShell
    /// What a thread's own menu asks and opens.
    let hand: ThreadHand
    let exits: (ThreadSummary) -> ThreadExits

    /// - Parameter isInSheet: whether a page lies over the thread, which is then not the
    ///   one meant.
    func all(isInSheet: Bool) -> [PaletteCommand] {
        (isInSheet ? [] : ofThread) + begin + tabs + sides(isInSheet: isInSheet) + turns + pages
            + (isInSheet ? [] : ofPlugins) + servers
    }

    // MARK: - The app's

    private var begin: [PaletteCommand] {
        [
            .init(id: "new-thread", title: "New thread", symbol: "square.and.pencil", keys: "⌘N") {
                places.beginThread(with: shell)
            },
            .init(id: "new-project", title: "New project…", symbol: "folder.badge.plus", keys: "⇧⌘N") {
                places.page = nil
                places.isAddingProject = true
            },
        ]
    }

    private var tabs: [PaletteCommand] {
        AppTab.allCases.enumerated().map { index, tab in
            .init(id: "tab \(tab.rawValue)", title: tab.title, symbol: tab.symbol, keys: "⌘\(index + 1)") {
                places.page = nil
                places.visit(tab)
            }
        }
    }

    private func sides(isInSheet: Bool) -> [PaletteCommand] {
        guard !isInSheet else { return [] }
        var sides: [PaletteCommand] = []
        if !places.isStacked {
            sides.append(
                .init(
                    id: "sidebar", title: places.showsList ? "Hide sidebar" : "Show sidebar",
                    symbol: "sidebar.leading", words: ["Toggle list"], keys: "⌃⌘S", isAside: true
                ) { places.showsList.toggle() })
        }
        #if !targetEnvironment(macCatalyst)
            if places.thread != nil {
                sides.append(
                    .init(
                        id: "details", title: places.showsDetails ? "Hide details" : "Show details",
                        symbol: "sidebar.trailing", words: ["Toggle inspector"], keys: "⌥⌘I",
                        isAside: true
                    ) { places.showsDetails.toggle() })
            }
        #endif
        return sides
    }

    private var turns: [PaletteCommand] {
        [
            (AppPlaces.Turn.back, "Back", "chevron.backward", "⌘["),
            (.forward, "Forward", "chevron.forward", "⌘]"),
        ]
            .filter { !places.ways($0.0).isEmpty }
            .map { turn, title, symbol, keys in
                .init(id: title, title: title, symbol: symbol, words: ["Go \(title)"], keys: keys) {
                    places.page = nil
                    places.go(turn)
                }
            }
    }

    private var pages: [PaletteCommand] {
        shell.places.all.map { place in
            .init(id: "page \(place.id)", title: place.title, symbol: place.image) {
                places.page = place.path
            }
        } + [
            .init(
                id: "settings", title: "Settings", symbol: "slider.horizontal.3",
                words: ["Preferences"], keys: "⌘,"
            ) { places.page = "/settings" }
        ]
    }

    private var servers: [PaletteCommand] {
        model.profiles.filter { $0.id != model.activeProfileID }.map { profile in
            .init(
                id: "server \(profile.id)", title: "Switch to \(profile.label)", symbol: "server.rack",
                words: ["Server"]
            ) { model.activate(profile.id) }
        } + [
            .init(id: "servers", title: "Servers…", symbol: "externaldrive.connected.to.line.below") {
                places.page = nil
                model.isShowingServers = true
            },
            .init(
                id: "reload", title: "Reload", symbol: "arrow.clockwise", words: ["Refresh"],
                keys: "⌘R", isAside: true
            ) { shell.reloadAll() },
            .init(id: "link-key", title: "Key for links…", symbol: "key", words: ["x-callback-url", "Shortcuts"]) {
                places.page = nil
                model.isShowingLinkKey = true
            },
            .init(id: "open-source", title: "Open source", symbol: "text.document", words: ["Licences"]) {
                places.page = nil
                model.isShowingOpenSource = true
            },
        ]
    }

    /// The buttons they have in the bar, and what holding one offers.
    private var ofPlugins: [PaletteCommand] {
        shell.toolbar.items.filter { !$0.isDisabled }.flatMap { item in
            let own = PaletteCommand(
                id: "plugin \(item.id)", title: item.title, symbol: item.image, isAside: true
            ) { shell.run(item) }
            let choices = (item.menu ?? []).filter { !$0.isDisabled }.map { choice in
                PaletteCommand(
                    id: "plugin \(item.id) \(choice.id)", title: choice.title, symbol: choice.image,
                    words: [item.title], isAside: true
                ) { shell.run(item, choice: choice) }
            }
            return [own] + choices
        }
    }

    // MARK: - The thread's

    /// All its menu has, by the same hand.
    private var ofThread: [PaletteCommand] {
        guard let id = places.thread?.threadID, let family = model.board.family(of: id) else { return [] }
        return Self.commands(of: hand.menu(for: family, exits(family.thread), select: nil, next: { nil }))
    }

    /// A menu's parts without what holds them together. What can't be done now is left out,
    /// and so is the system's sheet for sharing, which belongs to a button.
    static func commands(of parts: [MenuPart], in menu: (title: String, symbol: String)? = nil)
        -> [PaletteCommand]
    {
        parts.flatMap { part -> [PaletteCommand] in
            switch part {
            case .deed(let deed): command(deed, in: menu).map { [$0] } ?? []
            case .signs(let deeds): deeds.compactMap { command($0, in: menu) }
            case .section(let parts): commands(of: parts, in: menu)
            case .menu(let title, let symbol, let parts): commands(of: parts, in: (title, symbol))
            case .share: []
            }
        }
    }

    private static func command(_ deed: Deed, in menu: (title: String, symbol: String)?) -> PaletteCommand? {
        guard !deed.isDisabled, menu == nil || deed.isOn != true else { return nil }
        let name = names[deed.title]
        let title =
            if let menu {
                "\(menu.title): \(deed.title)"
            } else if deed.isOn == true {
                name?.off ?? deed.title
            } else {
                name?.title ?? deed.title
            }
        return PaletteCommand(
            id: "thread \(title)", title: title, symbol: deed.symbol ?? menu?.symbol ?? "ellipsis",
            words: name?.words ?? [], isAside: true, perform: deed.perform)
    }

    /// Titles that are short beside their sign, or say only what's switched on.
    private static let names: [String: (title: String?, off: String?, words: [String])] = [
        "Read": ("Mark as read", nil, []),
        "Unread": ("Mark as unread", nil, []),
        "Coordinator": ("Make it a coordinator", "No longer a coordinator", []),
        "Settle": (nil, nil, ["Archive", "Done"]),
        "Un-settle": (nil, nil, ["Unarchive", "Reopen"]),
        "Archive": (nil, nil, ["Settle"]),
        "Wake now": (nil, nil, ["Unsnooze"]),
        "Rename…": (nil, nil, ["Change title"]),
        "Open in new window": (nil, nil, ["Open in own window"]),
    ]
}
