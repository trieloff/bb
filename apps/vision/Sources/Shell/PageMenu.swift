import Signs
import UIKit

/// A menu bb's web app opened, as menus.js reads it from the page.
struct PageMenu: Decodable, Equatable, Sendable {
    struct Section: Decodable, Equatable, Sendable {
        enum Style: String, Decodable, Sendable {
            /// Kinds to choose from, whose choices the other sections have.
            case tabs
            /// Choices that go with whatever is chosen above.
            case settings
            /// One such setting with a few choices.
            case menu
            /// One with steps from less to more. Its items are what isn't a step.
            case slider
        }

        struct Slider: Decodable, Equatable, Sendable {
            let id: String
            let value, maximum: Double
            /// What the page calls this step.
            let text: String
            let isDisabled: Bool
        }

        let title: String?
        var style: Style?
        let items: [Item]
        var slider: Slider?
    }

    struct Item: Decodable, Equatable, Sendable {
        let id: String
        let title: String
        let subtitle: String?
        let icon: String?
        /// Nil for an item that isn't a choice.
        let checked: Bool?
        let disabled: Bool
        let destructive: Bool
        /// Whether it opens another level instead of choosing something.
        let submenu: Bool
        /// The page's name for its picture, for `PageLogos`.
        let logo: String?
        let isSwitch: Bool
    }

    /// What it's for, as the page calls it.
    let title: String?
    /// What its field for searching says while it's empty, if it has one.
    let search: String?
    /// Whether there's more to it than a menu of the system's can show.
    let isList: Bool
    /// Whether this is a level that leads back to another.
    let isFurther: Bool
    let sections: [Section]
}

extension PageMenu {
    /// With the projects from A to Z, wherever the page has a menu of them. What else is in
    /// it stays below.
    var sorted: PageMenu {
        guard title == "Project" else { return self }
        return PageMenu(
            title: title, search: search, isList: isList, isFurther: isFurther,
            sections: sections.map { section in
                guard section.title == title, section.items.allSatisfy({ $0.icon == "Folder" })
                else { return section }
                return Section(
                    title: section.title, style: section.style,
                    items: section.items.sorted(byName: \.title), slider: section.slider)
            })
    }
}

/// The pictures of one color that the page has for some of its choices.
@MainActor
@Observable
final class PageLogos {
    private(set) var images: [String: UIImage] = [:]

    fileprivate func add(_ data: Data, named name: String) {
        images[name] = UIImage(data: data)?.withRenderingMode(.alwaysTemplate)
    }
}

/// A choice of the page's, for the app to show in a list of its own.
@MainActor
@Observable
final class PageChoices: Identifiable {
    /// Which menu of the page's this is.
    let token: Int
    /// Where in the window the button is that opened it.
    let frame: CGRect
    fileprivate(set) var menu: PageMenu
    let logos: PageLogos
    @ObservationIgnored private let page: PageMenuPresenter.Page

    nonisolated let id = UUID()

    init(
        token: Int, frame: CGRect, menu: PageMenu, logos: PageLogos,
        page: @escaping PageMenuPresenter.Page
    ) {
        self.token = token
        self.frame = frame
        self.menu = menu
        self.logos = logos
        self.page = page
    }

    func choose(_ item: PageMenu.Item) { tell("choose", item.id) }
    func goBack() { tell("back") }
    func search(_ text: String) { tell("search", text) }
    func slide(_ slider: PageMenu.Section.Slider, to value: Double) {
        tell("slide", slider.id, value)
    }
    func dismiss() { tell("dismiss") }

    /// The page says itself what became of it.
    private func tell(_ function: String, _ arguments: Any...) {
        Task { _ = await page(function, [token as Any] + arguments) }
    }
}

/// What menus.js tells the app.
enum PageMenuMessage: Equatable, Sendable {
    case open(token: Int, anchor: CGRect, menu: PageMenu)
    case update(token: Int, menu: PageMenu)
    case close(token: Int)
    case logo(name: String, data: Data)

    init?(json: String) {
        struct Fields: Decodable {
            struct Anchor: Decodable {
                let x, y, width, height: Double
            }
            let type: String
            let token: Int?
            let anchor: Anchor?
            let menu: PageMenu?
            let name: String?
            let data: Data?
        }
        guard let fields = try? JSONDecoder().decode(Fields.self, from: Data(json.utf8)) else {
            return nil
        }
        if fields.type == "logo", let name = fields.name, let data = fields.data {
            self = .logo(name: name, data: data)
            return
        }
        guard let token = fields.token else { return nil }
        switch (fields.type, fields.menu, fields.anchor) {
        case ("open", let menu?, let anchor?):
            self = .open(
                token: token,
                anchor: CGRect(
                    x: anchor.x, y: anchor.y, width: anchor.width, height: anchor.height),
                menu: menu.sorted)
        case ("update", let menu?, _):
            self = .update(token: token, menu: menu.sorted)
        case ("close", _, _):
            self = .close(token: token)
        default:
            return nil
        }
    }
}

/// Shows a page's menus as the system's own, over the control that opened
/// them, and passes the choice back to the page.
@MainActor
final class PageMenuPresenter {
    /// Calls a function of `window.__bbVisionMenus` and returns its answer.
    typealias Page = @MainActor (_ function: String, _ arguments: [Any]) async -> Any?

    private final class Anchor: UIButton {
        var onEnd: (() -> Void)?

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willEndFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(
                interaction, willEndFor: configuration, animator: animator)
            let onEnd = onEnd
            self.onEnd = nil
            if let animator {
                animator.addCompletion { onEnd?() }
            } else {
                onEnd?()
            }
        }
    }

    private struct Presentation {
        let token: Int
        let anchor: Anchor
        let opener: Opener?
        var hasChosen = false
    }

    /// A button of the app's own that opened one of the page's menus.
    struct Opener {
        /// Where it is in the window.
        let frame: CGRect
        /// What the app adds above what the page has, and below it.
        var first: [UIMenuElement] = []
        var additions: [UIMenuElement] = []
        /// What the menu opens from, if that isn't the page.
        weak var view: UIView?
        /// Makes a menu of the app's own of what the page has, given a way to
        /// show one of its items.
        var arrange: ((PageMenu, (PageMenu.Item) -> UIMenuElement) -> [UIMenuElement])?
        fileprivate let time = ContinuousClock.now
    }

    private weak var webView: UIView?
    private let page: Page
    private var current: Presentation? {
        didSet {
            if (current == nil) != (oldValue == nil) { onMenu?(current != nil) }
        }
    }
    private var opener: Opener?
    /// Tells whether one of the system's menus shows.
    var onMenu: ((Bool) -> Void)?
    /// Hands over what takes a list, and nil once the page is done with it.
    var onChoices: ((PageChoices?) -> Void)?
    private let logos = PageLogos()
    private var choices: PageChoices? {
        didSet { if choices !== oldValue { onChoices?(choices) } }
    }
    private static let patience: Duration = .seconds(5)

    init(webView: UIView, page: @escaping Page) {
        self.webView = webView
        self.page = page
    }

    /// The next menu the page opens is this button's.
    func expect(from opener: Opener) { self.opener = opener }

    /// Shows a menu that has nothing of the page's, as if a button of the app's own opened it.
    func show(ours first: [UIMenuElement], _ children: [UIMenuElement], at frame: CGRect) {
        end()
        guard let webView, webView.window != nil else { return }
        let top = first.isEmpty ? [] : [UIMenu(options: .displayInline, children: first)]
        present(
            UIMenu(children: top + children), token: Self.own,
            at: webView.convert(frame, from: nil), over: webView, for: nil)
    }

    /// What the app's own menus have for a token. The page counts from one.
    private static let own = 0

    /// `scale` is how much the page is enlarged: its points are the page's
    /// pixels times this.
    func receive(_ message: PageMenuMessage, scale: Double) {
        switch message {
        case .open(let token, let anchor, let menu):
            show(menu, token: token, at: anchor, scale: scale)
        case .update(let token, let menu):
            if let choices, choices.token == token {
                choices.menu = menu
                return
            }
            guard let current, current.token == token else { return }
            let updated = self.menu(menu, token: token, for: current.opener)
            current.anchor.menu = updated
            current.anchor.contextMenuInteraction?.updateVisibleMenu { visible in
                visible.identifier == updated.identifier ? updated : visible
            }
        case .close(let token):
            if let choices, choices.token == token {
                self.choices = nil
            }
            guard let current, current.token == token else { return }
            end()
        case .logo(let name, let data):
            logos.add(data, named: name)
        }
    }

    private func show(_ menu: PageMenu, token: Int, at rect: CGRect, scale: Double) {
        end()
        guard let webView, webView.window != nil else {
            Task { _ = await page("reveal", [token]) }
            return
        }
        let opener = opener.flatMap { $0.time.duration(to: .now) < Self.patience ? $0 : nil }
        self.opener = nil
        let surface = opener?.view ?? webView
        let frame =
            opener.map { surface.convert($0.frame, from: nil) }
            ?? Self.frame(rect, scale: scale, within: webView.bounds)
        // The list lies behind what's over the page.
        if menu.isList, surface === webView {
            choices = PageChoices(
                token: token, frame: webView.convert(frame, to: nil), menu: menu, logos: logos,
                page: page)
            return
        }
        present(
            self.menu(menu, token: token, for: opener), token: token, at: frame, over: surface,
            for: opener)
    }

    private func present(
        _ menu: UIMenu, token: Int, at frame: CGRect, over surface: UIView, for opener: Opener?
    ) {
        let anchor = Anchor(type: .custom)
        anchor.frame = frame
        anchor.hoverStyle = nil
        anchor.isAccessibilityElement = false
        anchor.preferredMenuElementOrder = .fixed
        anchor.showsMenuAsPrimaryAction = true
        anchor.menu = menu
        anchor.onEnd = { [weak self] in self?.ended(token) }
        surface.addSubview(anchor)
        current = Presentation(token: token, anchor: anchor, opener: opener)
        anchor.performPrimaryAction()
    }

    /// The page's own menu is gone, so this one goes too.
    private func end() {
        choices = nil
        guard let current else { return }
        self.current = nil
        current.anchor.onEnd = nil
        current.anchor.contextMenuInteraction?.dismissMenu()
        current.anchor.removeFromSuperview()
    }

    private func ended(_ token: Int) {
        // UIKit may report the end before it runs the chosen action.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let current, current.token == token else { return }
            self.current = nil
            current.anchor.removeFromSuperview()
            if token != Self.own, !current.hasChosen { _ = await page("dismiss", [token]) }
        }
    }

    private func choose(_ function: String, _ arguments: [Any], token: Int) {
        if current?.token == token { current?.hasChosen = true }
        Task { _ = await page(function, arguments) }
    }

    static func frame(_ rect: CGRect, scale: Double, within bounds: CGRect) -> CGRect {
        let scaled = rect.applying(CGAffineTransform(scaleX: scale, y: scale))
        let visible = scaled.intersection(bounds)
        guard visible.isNull || visible.isEmpty else { return visible }
        return CGRect(
            x: min(max(scaled.minX, bounds.minX), bounds.maxX - 1),
            y: min(max(scaled.minY, bounds.minY), bounds.maxY - 1), width: 1, height: 1)
    }

    // MARK: - Building

    private func menu(_ menu: PageMenu, token: Int, for opener: Opener?) -> UIMenu {
        func ours(_ items: [UIMenuElement]?) -> [UIMenuElement] {
            guard let items, !items.isEmpty else { return [] }
            return [UIMenu(options: .displayInline, children: items)]
        }
        let arranged = opener?.arrange?(menu) { element($0, token: token) }
        return UIMenu(
            identifier: UIMenu.Identifier("page-menu-\(token)"),
            children: ours(opener?.first) + (arranged ?? elements(menu, token: token))
                + ours(opener?.additions))
    }

    private func elements(_ menu: PageMenu, token: Int) -> [UIMenuElement] {
        let isPlain = menu.sections.count == 1 && menu.sections[0].title == nil
        return menu.sections.flatMap { section -> [UIMenuElement] in
            let items = section.items.map { element($0, token: token) }
            if isPlain { return items }
            // Text on its own, such as a hint under the choices.
            if items.isEmpty {
                return [
                    UIMenu(
                        options: .displayInline,
                        children: [
                            UIAction(title: section.title ?? "", attributes: .disabled) { _ in }
                        ])
                ]
            }
            return [UIMenu(title: section.title ?? "", options: .displayInline, children: items)]
        }
    }

    private func element(_ item: PageMenu.Item, token: Int) -> UIMenuElement {
        let image = PageMenuIcon.symbol(for: item.icon).flatMap { UIImage(sign: $0) }
        if item.submenu, !item.disabled {
            let choices = UIDeferredMenuElement.uncached { [weak self] provide in
                Task { @MainActor in provide(await self?.choices(of: item, token: token) ?? []) }
            }
            let submenu = UIMenu(title: item.title, image: image, children: [choices])
            submenu.subtitle = item.subtitle
            return submenu
        }
        var attributes: UIMenuElement.Attributes = []
        if item.disabled { attributes.insert(.disabled) }
        if item.destructive { attributes.insert(.destructive) }
        return UIAction(
            title: item.title, subtitle: item.subtitle, image: image, attributes: attributes,
            state: item.checked == true ? .on : .off
        ) { [weak self] _ in
            self?.choose("choose", [token, item.id], token: token)
        }
    }

    private func choices(of item: PageMenu.Item, token: Int) async -> [UIMenuElement] {
        if let object = await page("submenu", [token, item.id]) as? [String: Any],
            let data = try? JSONSerialization.data(withJSONObject: object),
            let menu = try? JSONDecoder().decode(PageMenu.self, from: data)
        {
            return elements(menu, token: token)
        }
        // A submenu with a search field, say, is one only the page can show.
        return [
            UIAction(title: "Show in the page", image: UIImage(systemName: "macwindow")) {
                [weak self] _ in self?.choose("reveal", [token], token: token)
            }
        ]
    }
}

/// The system's symbols for the icons bb's menus name.
enum PageMenuIcon {
    static func symbol(for name: String?) -> String? { name.flatMap { symbols[$0] } }

    /// For what the page gives no icon, by its title.
    static let unmarked = [
        "Permission mode": "hand.raised", "Agent options": "slider.horizontal.3",
    ]

    static let symbols: [String: String] = [
        "AlertCircle": "exclamationmark.circle", "AlertTriangle": "exclamationmark.triangle",
        "AppWindow": "macwindow", "Archive": "archivebox", "ArchiveRestore": "tray.and.arrow.up",
        "ArrowDown": "arrow.down", "ArrowLeft": "arrow.left", "ArrowReloadHorizontal": "arrow.clockwise",
        "ArrowRight": "arrow.right", "ArrowTurnBackward": "arrow.uturn.backward",
        "ArrowTurnForward": "arrow.uturn.forward", "ArrowUp": "arrow.up",
        "ArrowUpDown": "arrow.up.arrow.down", "ArrowUpRight": "arrow.up.right",
        "BellDot": "bell.badge", "Bot": "cpu", "Brain": "brain", "Browser": "globe",
        "Bug": "ladybug", "Calendar": "calendar", "ChartColumn": "chart.bar",
        "ChildThread": "arrow.turn.down.right",
        "Compact": "arrow.down.right.and.arrow.up.left",
        "Check": "checkmark", "CircleCheck": "checkmark.circle", "CircleQuestion": "questionmark.circle",
        "CircleX": "xmark.circle", "Clean": GiantSign.broom.rawValue, "Clock": "clock", "Cloud": "cloud",
        "CloudOff": "icloud.slash", "Code": "chevron.left.forwardslash.chevron.right",
        "Columns2": "rectangle.split.2x1", "ComputerCloud": "desktopcomputer",
        "ComputerTerminal01": "apple.terminal", "Copy": "document.on.document", "DateTime": "calendar.badge.clock",
        "Download": "arrow.down.circle", "Edit": "pencil", "EditFile": "square.and.pencil",
        "ElectricPlugs": "powerplug", "Explore": "safari", "ExternalLink": "arrow.up.right.square",
        "Eye": "eye", "EyeOff": "eye.slash", "File": "document", "FileAttachment": "paperclip",
        "FileDiff": "plus.forwardslash.minus", "FileText": "text.document",
        "Filter": "line.3.horizontal.decrease", "FilterHorizontal": "line.3.horizontal.decrease",
        "Folder": "folder", "Folder02": "folder", "FolderEdit": "folder.badge.gearshape",
        "FolderExport": "square.and.arrow.up", "FolderGit": "folder.badge.gearshape",
        "FolderMinus": "folder.badge.minus", "FolderOpen": "folder",
        "FolderPlus": "folder.badge.plus", "FolderSearch": "magnifyingglass",
        "FolderSync": "arrow.trianglehead.2.clockwise.rotate.90", "FolderUnknown": "folder.badge.questionmark",
        "Fork": "arrow.trianglehead.branch", "GitBranch": "arrow.trianglehead.branch",
        "GitMerge": "github.pull.merged", "GitPullRequest": "github.pull",
        "Github": GiantSign.gitHub.rawValue, "Globe": "globe",
        "GridView": "square.grid.2x2", "Home": "house", "Info": "info.circle",
        "Keyboard": "keyboard", "Laptop": "laptopcomputer", "Layers": "square.3.layers.3d",
        "LayoutList": "list.bullet.rectangle", "Link": "link", "ListTodo": "checklist",
        "ListView": "list.bullet", "Lock": "lock", "Mail": "envelope.badge",
        "MailOpen": "envelope.open", "Maximize2": "arrow.up.left.and.arrow.down.right",
        "Megaphone02": "megaphone", "MessageCirclePlus": "plus.message",
        "MessageQuestion": "questionmark.message", "MessageSquare": "message",
        "MessageSquarePlus": "plus.message", "Mic": "microphone", "Minimize2": "arrow.down.right.and.arrow.up.left",
        "Minus": "minus", "MoveTo": "arrow.turn.down.right", "NewTab": "plus.square.on.square",
        "Palette": "paintpalette", "PanelBottom": "inset.filled.bottomthird.rectangle",
        "PanelLeft": "sidebar.left", "PanelRight": "sidebar.right", "Paperclip": "paperclip",
        "Pause": "pause", "Pin": "pin", "PinOff": "pin.slash", "Play": "play",
        "Plug02": "powerplug", "Plus": "plus", "Puzzle": "puzzlepiece.extension",
        "Repeat": "repeat", "RotateCcw": "arrow.counterclockwise",
        "Rows2": "rectangle.split.1x2", "Search": "magnifyingglass",
        "SectionAdd": "rectangle.stack.badge.plus", "SectionMove": "rectangle.stack",
        "Settings": "slider.horizontal.3", "SideChat": "bubble.left.and.text.bubble.right",
        "SlidersHorizontal": "slider.horizontal.3", "Smartphone": "iphone",
        "Sort": "arrow.up.arrow.down", "Sparkles": "sparkles", "Square": "stop",
        "Star": "star", "Target": "target", "Terminal": "apple.terminal", "TextWrap": "text.alignleft",
        "TimeSchedule": "calendar.badge.clock", "Toolbox": "wrench.and.screwdriver",
        "ToolCase": "wrench.and.screwdriver", "Trash2": "trash", "UserRound": "person",
        "UserRoundPlus": "person.badge.plus", "Workflow": "flowchart",
        "Zap": "bolt", "ZoomIn": "plus.magnifyingglass", "ZoomOut": "minus.magnifyingglass",
    ]
}
