import SwiftUI

/// How large things are in the message box.
enum BoxSize {
    #if os(visionOS)
        /// What an eye has to rest on.
        static let target = 60.0
        static let disc = 50.0
        static let radius = 30.0
        static let icon = 22.0
    #else
        /// What a finger has to meet.
        static let target = 44.0
        static let disc = 38.0
        static let radius = 25.0
        static let icon = 19.0
    #endif
}

/// Everything that can go into a message, and who answers it how.
struct PlusButton: View {
    @ScaledMetric(relativeTo: .body) private var icon = BoxSize.icon
    let shell: WebShell

    private var composer: PageComposer { shell.composer }

    var body: some View {
        // It has its place before the page has told of its own.
        let plus = composer.controls.first { $0.kind == .add }
        AnchoredView { frame in
            Button {
                guard let plus else { return }
                composer.press(
                    plus.id,
                    from: .init(frame: frame()) { menu, element in
                        PlusMenu(shell: shell, frame: frame()).elements(of: menu, element)
                    })
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: min(icon, BoxSize.disc * 0.7), weight: .medium))
                    .foregroundStyle(Shade.words)
                    .frame(width: BoxSize.target, height: BoxSize.target)
                    .contentShape(.rect)
                    .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(plus?.isDisabled != false)
            .accessibilityLabel("Add")
            .accessibilityIdentifier("composer-add")
        }
    }
}

/// The arrow. Held, it offers the other ways to send. With nothing written it
/// stops the agent.
struct SendButton: View {
    @ScaledMetric(relativeTo: .body) private var scaled = BoxSize.disc
    let shell: WebShell
    let state: PageComposer.State
    /// Whether this touch opened the menu, so that letting go doesn't send as well.
    @State private var isHeld = false

    private var composer: PageComposer { shell.composer }
    private var submit: PageComposer.Control { state.submit }
    /// The row leaves it no more than that.
    private var disc: Double { min(scaled, BoxSize.target) }
    private var stops: Bool { submit.kind == .stop && !composer.hasMessage }

    var body: some View {
        AnchoredView { frame in
            Button {
                if !isHeld { composer.submit() }
            } label: {
                Group {
                    if submit.isBusy == true {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: stops ? "stop.fill" : "arrow.up")
                            .font(.system(size: disc * (stops ? 0.38 : 0.47), weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .foregroundStyle(sign)
                .frame(width: disc, height: disc)
                .background(isEnabled && !stops ? Shade.suggestion : Shade.hollow, in: .circle)
                .lightsUp(in: .circle)
                .frame(width: BoxSize.target, height: BoxSize.target)
                .contentShape(.rect)
            }
            .buttonStyle(TouchStyle { isHeld = false })
            .simultaneousGesture(
                LongPressGesture().onEnded { _ in
                    guard hasOptions else { return }
                    isHeld = true
                    openOptions(at: frame())
                }
            )
            .disabled(!isEnabled)
            .accessibilityLabel(stops ? submit.title : composer.mode?.spoken ?? "Send")
            .accessibilityHint(hasOptions ? "Hold for other ways to send" : "")
            .accessibilityIdentifier("send-message")
            .accessibilityActions {
                if hasOptions {
                    Button("Other ways to send") { openOptions(at: frame()) }
                }
            }
        }
    }

    private var sign: AnyShapeStyle {
        if stops { return AnyShapeStyle(Shade.words) }
        return isEnabled ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary)
    }

    private var isEnabled: Bool {
        if stops { return !submit.isDisabled }
        return submit.isBusy != true && composer.incoming.isEmpty && composer.hasMessage
            && (submit.kind != .send || !submit.isDisabled || composer.hasText)
    }

    private var hasOptions: Bool { submit.hasOptions == true && composer.hasMessage }

    private func openOptions(at frame: CGRect) {
        composer.openOptions(
            from: .init(frame: frame) { menu, element in
                SendMenu(shell: shell).elements(of: menu, element)
            })
    }
}

/// Looks like nothing, but tells when a touch begins.
private struct TouchStyle: ButtonStyle {
    let began: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in if isPressed { began() } }
    }
}

extension PageComposer.SendMode {
    fileprivate var spoken: String {
        switch self {
        case .steer: "Steer now"
        case .queue: "Queue"
        case .later: "Send later"
        }
    }
}

/// The ways a message can go out, with what bb's plugins add.
@MainActor
struct SendMenu {
    let shell: WebShell

    private var composer: PageComposer { shell.composer }

    func elements(
        of menu: PageMenu, _ element: (PageMenu.Item) -> UIMenuElement
    ) -> [UIMenuElement] {
        var modes: [UIMenuElement] = []
        var others: [UIMenuElement] = []
        let items = menu.sections.flatMap(\.items)
        // The page only offers the way it wouldn't take by itself.
        let usual = composer.usualMode
        let isOffered = { (word: String) in items.contains { $0.title == word } }
        if usual == .steer || isOffered("Steer") {
            modes.append(action(.steer, "Steer now", "arrow.turn.down.right"))
        }
        if usual == .queue || isOffered("Queue") {
            modes.append(action(.queue, "Queue", "text.append"))
        }
        for item in items where !["Steer", "Queue"].contains(item.title) {
            if item.title.hasPrefix("Send later"), !item.disabled {
                modes.append(action(.later, "Send later…", "clock"))
            } else {
                others.append(element(item))
            }
        }
        return [
            UIMenu(options: .displayInline, children: modes),
            UIMenu(options: .displayInline, children: others),
            UIMenu(options: .displayInline, children: usual == nil ? [] : [stop].compactMap(\.self)),
        ]
    }

    /// With something written, the button only sends.
    private var stop: UIAction? {
        shell.conversation.current.map { conversation in
            UIAction(
                title: "Stop", image: UIImage(systemName: "stop.fill"), attributes: .destructive
            ) { _ in
                Task { await conversation.pending.stop() }
            }
        }
    }

    private func action(
        _ mode: PageComposer.SendMode, _ title: String, _ symbol: String
    ) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol)) { _ in composer.send(as: mode) }
    }
}
