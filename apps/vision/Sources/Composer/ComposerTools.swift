import SwiftUI
import UIKit

/// How large things are in the message box.
enum BoxSize {
    /// How much of the row is always for the words.
    static let words = 88.0
    #if os(visionOS)
        /// What an eye has to rest on.
        static let target = 60.0
        static let disc = 50.0
        static let radius = 30.0
        static let icon = 22.0
        static let sign = 60.0
    #elseif targetEnvironment(macCatalyst)
        static let target = 36.0
        static let disc = 28.0
        static let radius = 20.0
        static let icon = 15.0
        static let sign = 32.0
    #else
        /// What a finger has to meet.
        static let target = 44.0
        static let disc = 38.0
        static let radius = 25.0
        static let icon = 19.0
        /// How narrow what stands beside others may be.
        static let sign = 40.0
    #endif
}

/// Everything that can go into a message, and who answers it how. Held, it goes
/// straight to the person's photos.
struct PlusButton: UIViewRepresentable {
    @ScaledMetric(relativeTo: .body) private var icon = BoxSize.icon
    let shell: WebShell
    let composer: Composer

    func makeUIView(context: Context) -> BoxButton {
        let button = BoxButton { [weak shell, weak composer] frame in
            guard let shell, let composer else { return [] }
            return PlusMenu(shell: shell, composer: composer, frame: frame).elements
        } follow: { [weak composer] in
            composer?.follow(.menu, isOpen: $0)
        }
        button.opensMenuOnTap { [weak composer] open in
            guard let composer else { return }
            composer.tapPlus(openingMenu: open)
        } onHold: { [weak shell, weak composer] frame in
            guard let shell, let composer else { return }
            AttachmentPicker.present(.photos, for: composer, in: shell, from: frame)
        }
        button.accessibilityHint = "Hold for your photos"
        button.accessibilityIdentifier = "composer-add"
        return button
    }

    func updateUIView(_ button: BoxButton, context: Context) {
        let side = min(icon, BoxSize.disc * 0.7)
        // The screenshots are there already, and the menu has the rest.
        let hasMore = composer.tray.isOpen
        button.show(hasMore ? "ellipsis" : "plus", size: side, weight: .medium, colour: .label)
        button.accessibilityLabel = hasMore ? "More" : "Add"
        button.isEnabled = context.environment.isEnabled
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: BoxButton, context: Context
    ) -> CGSize? { CGSize(width: BoxSize.target, height: BoxSize.target) }
}

/// The arrow. Held, it offers the other ways to send. With nothing written it
/// stops the agent.
struct SendButton: View {
    let shell: WebShell
    let composer: Composer
    /// Whether it stands on glass of its own, as large as the bar's buttons.
    var isOutside = false

    private var stops: Bool { composer.isWorking && !composer.hasMessage && !composer.isStarting }

    var body: some View {
        // Said here, as SwiftUI has a button of UIKit's be what it takes it to be.
        SendArrow(shell: shell, composer: composer, stops: stops, isOutside: isOutside)
            .disabled(!stops && !composer.isReady)
    }
}

private struct SendArrow: UIViewRepresentable {
    @ScaledMetric(relativeTo: .body) private var scaled = BoxSize.disc
    let shell: WebShell
    let composer: Composer
    let stops: Bool
    let isOutside: Bool

    /// The row leaves it no more than that.
    private var disc: Double { min(scaled, BoxSize.target) }
    private var side: Double { isOutside ? BarColumn.button : BoxSize.target }

    func makeUIView(context: Context) -> BoxButton {
        let button = BoxButton { [weak shell, weak composer] frame in
            guard let shell, let composer else { return [] }
            return SendMenu(shell: shell, composer: composer, frame: frame).elements
        } follow: { [weak composer] in
            composer?.follow(.menu, isOpen: $0)
        }
        button.addAction(
            UIAction { [weak composer] _ in composer?.submit() }, for: .primaryActionTriggered)
        button.accessibilityIdentifier = "send-message"
        return button
    }

    func updateUIView(_ button: BoxButton, context: Context) {
        let isReady = context.environment.isEnabled
        let ground = (isReady && !stops ? Shade.suggestion : isOutside ? .clear : .hollow)
            .resolve(in: context.environment)
        // Not for what's typed or taken out again, which has to cost nothing.
        let turn = BoxButton.Turn(departures: composer.departures, isWorking: composer.isWorking)
        let turns = button.turn.map { $0 != turn } ?? false
        let isRecoloured = context.transaction.animation != nil && button.accents != context.environment.accents
        button.fade(turns || isRecoloured) {
            button.show(
                stops ? "stop.fill" : "arrow.up", size: disc * (stops ? 0.38 : 0.47), weight: .bold,
                colour: stops ? .label : isReady ? .white : .tertiaryLabel,
                disc: (UIColor(ground), isOutside ? side : disc), in: side, isBusy: composer.isStarting)
            button.isEnabled = isReady
            // Its own way to another look would come on top, one part of it before the other.
            if turns { button.settle() }
        }
        button.accents = context.environment.accents
        button.turn = turn
        button.isContextMenuInteractionEnabled = isReady && !stops
        button.accessibilityLabel = stops ? "Stop" : composer.usualWay?.spoken ?? "Send"
        button.accessibilityHint = button.isContextMenuInteractionEnabled ? "Hold for other ways to send" : nil
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: BoxButton, context: Context
    ) -> CGSize? { CGSize(width: side, height: side) }
}

extension Composer.Way {
    fileprivate var spoken: String {
        switch self {
        case .steer: "Steer now"
        case .queue: "Queue"
        case .later: "Send later"
        }
    }
}

/// One with a menu of the system's, made anew each time it opens. The keyboard
/// stays for it.
final class BoxButton: UIButton {
    private let follow: (Bool) -> Void
    /// What it was last shown in.
    var accents: Accents?
    /// What has its sign turn into another, besides what's written.
    struct Turn: Equatable {
        let departures: Int
        let isWorking: Bool
    }
    var turn: Turn?
    private var onHold: ((CGRect) -> Void)?

    /// `elements` is given where in the window the button is.
    init(elements: @escaping (CGRect) -> [UIMenuElement], follow: @escaping (Bool) -> Void) {
        self.follow = follow
        super.init(frame: .zero)
        configuration = .plain()
        // On the Mac it would be one of its own, which shows no menu when held.
        preferredBehavioralStyle = .pad
        preferredMenuElementOrder = .fixed
        #if os(visionOS)
            hoverStyle = .init(effect: .automatic, shape: .circle)
        #endif
        menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] provide in
                guard let self else { return provide([]) }
                provide(elements(convert(bounds, to: nil)))
            }
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A tap gets a way to open the menu, for holding the button to do something else, which
    /// is given where in the window it is.
    func opensMenuOnTap(
        onTap: @escaping (_ openMenu: @escaping () -> Void) -> Void, onHold: @escaping (CGRect) -> Void
    ) {
        self.onHold = onHold
        isContextMenuInteractionEnabled = false
        addAction(
            UIAction { [weak self] _ in
                onTap { self?.openMenu() }
            }, for: .touchUpInside)
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(hold)))
    }

    private func openMenu() {
        // Only while it opens, or holding would open it too.
        isContextMenuInteractionEnabled = true
        showsMenuAsPrimaryAction = true
        performPrimaryAction()
        showsMenuAsPrimaryAction = false
    }

    @objc private func hold(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, isEnabled else { return }
        #if os(iOS)
            UIImpactFeedbackGenerator(style: .medium, view: self).impactOccurred()
        #endif
        onHold?(convert(bounds, to: nil))
    }

    func show(
        _ symbol: String, size: Double, weight: UIImage.SymbolWeight, colour: UIColor,
        disc: (colour: UIColor, side: Double)? = nil, in side: Double = BoxSize.target, isBusy: Bool = false
    ) {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight))
        look.baseForegroundColor = colour
        look.contentInsets = .zero
        look.showsActivityIndicator = isBusy
        look.cornerStyle = .capsule
        if let disc {
            let inset = (side - disc.side) / 2
            look.background.backgroundColor = disc.colour
            look.background.backgroundInsets = .init(
                top: inset, leading: inset, bottom: inset, trailing: inset)
        }
        configuration = look
    }

    /// Has the look it was given last right away.
    func settle() {
        UIView.performWithoutAnimation {
            updateConfiguration()
            layoutIfNeeded()
        }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(
            interaction, willDisplayMenuFor: configuration, animator: animator)
        follow(true)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if onHold != nil { isContextMenuInteractionEnabled = false }
        let follow = follow
        // The touch that closes it comes a moment before.
        if let animator { animator.addCompletion { follow(false) } } else { follow(false) }
    }
}

/// The ways a message can go out, with what bb's plugins add.
@MainActor
struct SendMenu {
    let shell: WebShell
    let composer: Composer
    let frame: CGRect

    var elements: [UIMenuElement] {
        var ways: [UIMenuElement] = []
        if composer.usualWay != nil {
            if composer.isWorking {
                ways.append(action(.steer, "Steer now", "arrow.turn.down.right"))
            }
            ways.append(action(.queue, "Queue", "text.append"))
        }
        ways.append(action(.later, "Send later…", "clock"))
        return [
            UIMenu(options: .displayInline, children: ways),
            UIMenu(options: .displayInline, children: PluginItems(shell, composer, .send, frame).elements),
            UIMenu(options: .displayInline, children: composer.isWorking ? [stop] : []),
        ]
    }

    /// With something written, the button only sends.
    private var stop: UIAction {
        UIAction(
            title: "Stop", image: UIImage(systemName: "stop.fill"), attributes: .destructive
        ) { _ in composer.stop() }
    }

    private func action(_ way: Composer.Way, _ title: String, _ symbol: String) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol)) { _ in composer.send(way) }
    }
}

/// What plugins add to one of the page's menus. The page has to be asked for that
/// the first time.
@MainActor
struct PluginItems {
    private let shell: WebShell
    private let composer: Composer
    private let menu: PageBox.Menu
    private let frame: CGRect

    init(_ shell: WebShell, _ composer: Composer, _ menu: PageBox.Menu, _ frame: CGRect) {
        self.shell = shell
        self.composer = composer
        self.menu = menu
        self.frame = frame
    }

    var elements: [UIMenuElement] {
        // Where the page is elsewhere, its menus aren't about this message.
        guard shell.composer === composer, shell.phase == .ready, shell.box.state?.hasMenu == true
        else { return [] }
        if let known = shell.box.additions[menu] { return known.map(action) }
        return [
            UIDeferredMenuElement.uncached { provide in
                Task {
                    await composer.shareNow()
                    provide(await shell.box.items(in: menu).map(action))
                }
            }
        ]
    }

    private func action(_ item: PageMenu.Item) -> UIAction {
        UIAction(
            title: item.title, subtitle: item.subtitle,
            image: UIImage(sign: PageMenuIcon.symbol(for: item.icon) ?? "puzzlepiece.extension"),
            attributes: item.disabled ? .disabled : [], state: item.checked == true ? .on : .off
        ) { _ in
            Task {
                // It's about what's written. The menu closes first, too.
                await composer.shareNow()
                try? await Task.sleep(for: .milliseconds(300))
                shell.box.choose(item, in: menu, at: frame)
            }
        }
    }
}
