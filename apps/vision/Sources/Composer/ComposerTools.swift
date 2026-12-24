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
            // Next to a word on the button that sends, a phone has no room for the
            // microphone, which its keyboard has as well.
            ViewThatFits(in: .horizontal) {
                line(hasVoice: true)
                line(hasVoice: composer.mode == nil)
            }
        }
    }

    private func line(hasVoice: Bool) -> some View {
        HStack(spacing: 0) {
            PlusButton(shell: shell)
            settings
            Spacer(minLength: 4)
            if hasVoice { VoiceButton(composer: composer, state: state) }
            SendButton(composer: composer, state: state)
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

    /// The model gives way where there's little room, and the effort after it stays.
    private func names(in label: String) -> some View {
        let effort = label.range(of: ", ", options: .backwards)
        return HStack(spacing: 0) {
            Text(label[..<(effort?.lowerBound ?? label.endIndex)])
                .lineLimit(1).truncationMode(.tail)
                .allowsTightening(true).minimumScaleFactor(0.8)
            if let effort {
                Text(label[effort.lowerBound...]).lineLimit(1).fixedSize()
            }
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
        if composer.isEditing { composer.requestFocus(false) }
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
                        shell.composer.requestFocus(false)
                    }
                    shell.composer.workFrames[.context] = frame()
                    shell.shownWork = .context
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

/// The arrow, with a word on it that says how the message goes out while the agent
/// works. With nothing written it stops the agent.
struct SendButton: View {
    @ScaledMetric(relativeTo: .body) private var disc = BoxSize.disc
    let composer: PageComposer
    let state: PageComposer.State

    private var submit: PageComposer.Control { state.submit }
    private var stops: Bool { submit.kind == .stop && !composer.hasMessage }

    var body: some View {
        AnchoredView { frame in
            HStack(spacing: 2) {
                if let mode = composer.mode { word(mode, frame) }
                arrow(frame)
            }
            .padding(.horizontal, (BoxSize.target - BoxSize.disc) / 2)
        }
    }

    private func word(
        _ mode: PageComposer.SendMode, _ frame: @escaping () -> CGRect
    ) -> some View {
        Button {
            openOptions(at: frame())
        } label: {
            HStack(spacing: 4) {
                Text(mode.word).lineLimit(1).fixedSize()
                Image(systemName: "chevron.up").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Shade.link)
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .frame(minHeight: disc)
            .background(Shade.linkGround, in: leading)
            .lightsUp(in: leading)
            .frame(minHeight: BoxSize.target)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(submit.hasOptions != true)
        .accessibilityLabel("How it goes out")
        .accessibilityValue(mode.word)
        .accessibilityIdentifier("send-mode")
    }

    private func arrow(_ frame: @escaping () -> CGRect) -> some View {
        Button {
            composer.submit()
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
            .frame(width: disc + (composer.mode == nil ? 0 : 4), height: disc)
            .background(stops ? Shade.hollow : Shade.suggestion, in: trailing)
            .opacity(isEnabled ? 1 : 0.35)
            .lightsUp(in: trailing)
            .frame(minHeight: BoxSize.target)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture().onEnded { _ in openOptions(at: frame()) }
        )
        .disabled(!isEnabled)
        .accessibilityLabel(stops ? submit.title : composer.mode?.spoken ?? "Send")
        .accessibilityIdentifier("send-message")
        .accessibilityAction(named: "Other ways to send") { openOptions(at: frame()) }
    }

    private var isEnabled: Bool {
        if stops { return !submit.isDisabled }
        return submit.isBusy != true && composer.hasMessage
            && (submit.kind != .send || !submit.isDisabled || composer.hasText)
    }

    private func openOptions(at frame: CGRect) {
        guard submit.hasOptions == true, composer.hasMessage else { return }
        composer.openOptions(
            from: .init(frame: frame) { menu, element in
                SendMenu(composer: composer).elements(of: menu, element)
            })
    }

    private static let joint = 6.0

    private var leading: UnevenRoundedRectangle {
        .rect(
            topLeadingRadius: disc / 2, bottomLeadingRadius: disc / 2,
            bottomTrailingRadius: Self.joint, topTrailingRadius: Self.joint)
    }

    private var trailing: UnevenRoundedRectangle {
        let joint = composer.mode == nil ? disc / 2 : Self.joint
        return .rect(
            topLeadingRadius: joint, bottomLeadingRadius: joint, bottomTrailingRadius: disc / 2,
            topTrailingRadius: disc / 2)
    }
}

extension PageComposer.SendMode {
    var word: String {
        switch self {
        case .steer: "Steer"
        case .queue: "Queue"
        case .later: "Later"
        }
    }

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
            title: title, subtitle: subtitle, image: UIImage(systemName: symbol),
            state: composer.mode == mode ? .on : .off
        ) { _ in composer.choose(mode) }
    }
}
