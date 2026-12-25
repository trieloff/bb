import SwiftUI

/// What the page and its plugins have at its own message box, which the app has
/// another in place of. box.js tells of it and presses its buttons, unseen.
@MainActor
@Observable
final class PageBox {
    typealias Frame = PageConversation.State.Frame

    struct Picture: Decodable, Equatable, Sendable {
        /// A data URL.
        let data: String
        /// Whether it is one colour, for the app to choose.
        let isTemplate: Bool

        var image: UIImage? {
            data.split(separator: ",", maxSplits: 1).last
                .flatMap { Data(base64Encoded: String($0)) }
                .flatMap { UIImage(data: $0, scale: 3) }?
                .withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal)
        }
    }

    /// One that a plugin put there.
    struct Button: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        /// The name of one of bb's icons.
        let icon: String?
        let picture: Picture?
        let isOn: Bool
        let isDisabled: Bool
    }

    struct State: Decodable, Equatable, Sendable {
        let path: String
        /// Whether its plus button is there.
        let hasMenu: Bool
        let buttons: [Button]
        /// Where in the page the things are that only it can show, if there are
        /// any: what an agent asks, or a plugin's card.
        let left: Frame?
        /// Whether an agent's question is among them.
        let isAsking: Bool
        /// What opened over the page.
        let layers: [Frame]
    }

    /// What the app has in the page's place.
    struct Role: Equatable {
        /// Whether that's the message box.
        var isTaken = false
        /// Whether the page still has to ask what the agent wants to know.
        var showsAsks = false
        /// Whether it's all there is for a new thread.
        var begins = false
    }

    /// One of the page's menus.
    enum Menu: String { case plus, send }

    private(set) var state: State?
    /// What plugins add to the menus, once the page was asked.
    private(set) var additions: [Menu: [PageMenu.Item]] = [:]
    private var role = Role()

    /// Calls a function of box.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    /// The same, for its answer.
    @ObservationIgnored var ask: ((_ function: String, _ arguments: [Any]) async -> Any?)?
    /// The next menu the page opens is for there.
    @ObservationIgnored var onOpenMenu: ((PageMenuPresenter.Opener) -> Void)?

    /// Those bb has itself, which the app has as well.
    private static let known: [Menu: Set<String>] = [
        .plus: ["Attach files", "Skills", "Plan", "Goal"],
        .send: ["Steer", "Queue", "Send later", "Send later…"],
    ]

    func receive(_ state: State) { self.state = state }

    func take(_ role: Role) {
        guard role != self.role else { return }
        self.role = role
        introduce()
    }

    /// Tells a page that has just loaded what it can't know yet.
    func introduce() { page?("take", [role.isTaken, role.showsAsks, role.begins]) }

    /// The page went away.
    func clear() {
        state = nil
        additions = [:]
    }

    /// What plugins add to that menu, for which the page opens it unseen.
    func items(in menu: Menu) async -> [PageMenu.Item] {
        if let known = additions[menu] { return known }
        guard state?.hasMenu == true, let answer = await ask?("list", [menu.rawValue]),
            JSONSerialization.isValidJSONObject(answer),
            let data = try? JSONSerialization.data(withJSONObject: answer),
            let page = try? JSONDecoder().decode(PageMenu.self, from: data)
        else { return [] }
        let known = Self.known[menu] ?? []
        let items = page.sections.flatMap(\.items).filter {
            !known.contains($0.title) && $0.icon != "Paperclip"
        }
        additions[menu] = items
        return items
    }

    func choose(_ item: PageMenu.Item, in menu: Menu, at frame: CGRect) {
        guard item.submenu else {
            page?("pick", [menu.rawValue, item.title])
            return
        }
        onOpenMenu?(
            .init(frame: frame) { menu, element in
                menu.sections.flatMap(\.items).filter { $0.title == item.title }.map(element)
            })
        page?("open", [menu.rawValue])
    }

    /// Has the page ask for the folder of a new project.
    func addProject() { page?("pick", ["project", "New project"]) }

    func press(_ button: Button, at frame: CGRect) {
        onOpenMenu?(.init(frame: frame))
        page?("press", [button.id])
    }
}
