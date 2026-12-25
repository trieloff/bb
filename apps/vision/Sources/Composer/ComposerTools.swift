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

/// The buttons below the text: what goes along, who answers and how the message
/// goes out.
struct ComposerTools: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let shell: WebShell
    let state: PageComposer.State

    private var composer: PageComposer { shell.composer }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { settings }
                HStack(spacing: 0) {
                    PlusButton(shell: shell)
                    Spacer(minLength: 4)
                    VoiceButton(composer: composer, state: state)
                    SendButton(composer: composer, state: state)
                }
            }
        } else {
            HStack(spacing: 0) {
                PlusButton(shell: shell)
                settings
                Spacer(minLength: 4)
                VoiceButton(composer: composer, state: state)
                SendButton(composer: composer, state: state)
            }
        }
    }

    @ViewBuilder
    private var settings: some View {
        ModelButton(shell: shell)
        if let ring = composer.footer?.trailing.first(where: { $0.kind == .context }) {
            MemoryRing(shell: shell, control: ring)
        }
    }
}

/// Everything that can go into a message, or change what the agent does with it.
struct PlusButton: View {
    @ScaledMetric(relativeTo: .body) private var icon = BoxSize.icon
    let shell: WebShell

    private var composer: PageComposer { shell.composer }

    var body: some View {
        if let plus = composer.controls.first(where: { $0.kind == .add }) {
            AnchoredView { frame in
                Button {
                    let others = composer.controls.filter { $0.kind == .other }
                    composer.press(
                        plus.id,
                        from: .init(frame: frame()) { menu, element in
                            PlusMenu(shell: shell, frame: frame(), others: others)
                                .elements(of: menu, element)
                        })
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: icon, weight: .medium))
                        .foregroundStyle(Shade.words)
                        .frame(width: BoxSize.target, height: BoxSize.target)
                        .contentShape(.rect)
                        .lightsUp(in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(plus.isDisabled)
                .accessibilityLabel("Add")
                .accessibilityIdentifier("composer-add")
            }
        }
    }
}

/// Names the model and how hard it thinks, and opens all there is to choose about
/// the agent.
struct ModelButton: View {
    let shell: WebShell

    private var composer: PageComposer { shell.composer }
    private var model: PageComposer.Control? { composer.controls.first { $0.kind == .model } }

    var body: some View {
        if let label = model?.label ?? settings.first(where: { $0.label != nil })?.label {
            AnchoredView { frame in
                Button {
                    open(at: frame())
                } label: {
                    HStack(spacing: 4) {
                        names(in: label)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .imageScale(.small)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Shade.softWords)
                    .padding(.horizontal, 8)
                    .frame(minHeight: BoxSize.target)
                    .contentShape(.rect)
                    .lightsUp(in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Model and permissions")
                .accessibilityValue(spoken(label))
                .accessibilityIdentifier("model")
            }
            // The rest of the line can't do with less.
            .layoutPriority(-1)
        }
    }

    /// What the page has beside the model, some of which only says something.
    private var settings: [PageComposer.Control] {
        guard let footer = composer.footer else { return [] }
        return ((footer.isNew ? [] : footer.leading) + footer.trailing)
            .filter { $0.kind != .context }
    }

    /// Where there's little room, the effort goes before the model is cut short.
    private func names(in label: String) -> some View {
        let model = label.range(of: ", ", options: .backwards).map { label[..<$0.lowerBound] }
        return ViewThatFits(in: .horizontal) {
            Text(label).lineLimit(1)
            Text(model ?? label[...])
                .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.8)
        }
    }

    private func spoken(_ label: String) -> String {
        ([label] + settings.filter { $0.kind != .label }.compactMap(\.label))
            .joined(separator: ", ")
    }

    private func reopen(at frame: CGRect) -> @MainActor () -> Void {
        {
            guard let model else { return }
            composer.press(model.id, from: .init(frame: frame))
        }
    }

    private func open(at frame: CGRect) {
        let composer = composer
        let model = model.flatMap { $0.isDisabled ? nil : $0 }
        // It needs the keyboard's room.
        composer.interrupt()
        let companion = PageChoices.Companion(
            controls: { settings },
            open: { composer.press($0.id, from: .init(frame: frame)) },
            reopen: model == nil ? nil : reopen(at: frame))
        let opener = PageMenuPresenter.Opener(frame: frame, companion: companion)
        if let model {
            composer.press(model.id, from: opener)
        } else {
            shell.showSettings(from: opener)
        }
    }
}

/// How full the agent's memory is. It opens to tell what of, and to make room.
struct MemoryRing: View {
    @ScaledMetric(relativeTo: .body) private var side = 22.0
    let shell: WebShell
    let control: PageComposer.Control

    var body: some View {
        let share = Double(control.percent ?? 0) / 100
        AnchoredView { frame in
            Button {
                if shell.conversation.current?.context == nil {
                    shell.composer.press(control, at: frame())
                } else {
                    // The box closes along with the keyboard, and a popover needs
                    // something to point at, but a sheet doesn't.
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        shell.composer.interrupt()
                    }
                    shell.composer.contextFrame = frame()
                    shell.showsContext = true
                }
            } label: {
                ZStack {
                    Circle().stroke(Shade.hollow, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: share)
                        .stroke(ContextUsage.shade(for: share), lineWidth: 4)
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: side - 4, height: side - 4)
                .frame(width: BoxSize.target, height: BoxSize.target)
                .contentShape(.rect)
                .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Memory")
            .accessibilityValue("\(control.percent ?? 0)% full")
            .accessibilityIdentifier("context-window")
        }
    }
}

/// Starts to record, for the page to write down.
struct VoiceButton: View {
    @ScaledMetric(relativeTo: .body) private var icon = BoxSize.icon
    let composer: PageComposer
    let state: PageComposer.State

    var body: some View {
        if let voice {
            Button {
                composer.press(voice.id)
            } label: {
                Image(systemName: "microphone")
                    .font(.system(size: icon))
                    .foregroundStyle(Shade.softWords)
                    .frame(width: BoxSize.target, height: BoxSize.target)
                    .contentShape(.rect)
                    .lightsUp(in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(voice.isDisabled)
            .accessibilityLabel(voice.title)
            .accessibilityIdentifier("voice")
        }
    }

    /// Where nothing is written, the page has it in the place of its arrow.
    private var voice: PageComposer.Control? {
        state.controls.first { $0.kind == .voice }
            ?? (state.submit.kind == .voice ? state.submit : nil)
    }
}

/// The arrow. Held, it offers the other ways to send. With nothing written it
/// stops the agent.
struct SendButton: View {
    @ScaledMetric(relativeTo: .body) private var disc = BoxSize.disc
    let composer: PageComposer
    let state: PageComposer.State
    /// Whether this touch opened the menu, so that letting go doesn't send as well.
    @State private var isHeld = false

    private var submit: PageComposer.Control { state.submit }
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
                .foregroundStyle(stops ? AnyShapeStyle(Shade.words) : AnyShapeStyle(.white))
                .frame(width: disc, height: disc)
                .background(stops ? Shade.hollow : Shade.suggestion, in: .circle)
                .opacity(isEnabled ? 1 : 0.35)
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

    private var isEnabled: Bool {
        if stops { return !submit.isDisabled }
        return submit.isBusy != true && composer.incoming.isEmpty && composer.hasMessage
            && (submit.kind != .send || !submit.isDisabled || composer.hasText)
    }

    private var hasOptions: Bool { submit.hasOptions == true && composer.hasMessage }

    private func openOptions(at frame: CGRect) {
        composer.openOptions(
            from: .init(frame: frame) { menu, element in
                SendMenu(composer: composer).elements(of: menu, element)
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
    let composer: PageComposer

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
            modes.append(
                action(
                    .steer, "Steer now", "Goes into the running answer", "arrow.turn.down.right"))
        }
        if usual == .queue || isOffered("Queue") {
            modes.append(action(.queue, "Queue", "Goes out after this answer", "text.append"))
        }
        for item in items where !["Steer", "Queue"].contains(item.title) {
            if item.title.hasPrefix("Send later"), !item.disabled {
                modes.append(
                    action(.later, "Send later…", "Tonight, tomorrow, any time", "clock"))
            } else {
                others.append(element(item))
            }
        }
        return [
            UIMenu(options: .displayInline, children: modes),
            UIMenu(options: .displayInline, children: others),
        ]
    }

    private func action(
        _ mode: PageComposer.SendMode, _ title: String, _ subtitle: String, _ symbol: String
    ) -> UIAction {
        UIAction(
            title: title, subtitle: subtitle, image: UIImage(systemName: symbol)
        ) { _ in composer.send(as: mode) }
    }
}
