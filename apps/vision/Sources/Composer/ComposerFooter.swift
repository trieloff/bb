import SwiftUI

/// The line under the message box, with what the thread works in and what its
/// agent may do. The page's own lies below its box, unseen.
struct ComposerFooter: View {
    let shell: WebShell
    let footer: PageComposer.State.Footer

    #if os(visionOS)
        private static let side = 44.0
        private static let font = Font.subheadline
    #else
        private static let side = 32.0
        private static let font = Font.footnote
    #endif

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: ButtonSize.gap) {
                items(footer.leading)
                Spacer(minLength: 12)
                items(footer.trailing)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: ButtonSize.gap) { items(footer.leading) }
                HStack(spacing: ButtonSize.gap) { items(footer.trailing) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 6)
    }

    private func items(_ controls: [PageComposer.Control]) -> some View {
        ForEach(controls) { control in
            switch control.kind {
            case .label:
                HStack(spacing: 5) {
                    ControlIcon(control: control, side: Self.side * 0.44)
                    Text(control.title).font(Self.font).lineLimit(1)
                }
                .foregroundStyle(Color(uiColor: .secondaryLabel))
                .padding(.horizontal, 8)
                .frame(minHeight: Self.side)
                .accessibilityElement(children: .combine)
            case .context:
                ContextButton(shell: shell, control: control, side: Self.side)
            default:
                ControlButton(
                    composer: shell.composer, control: control, side: Self.side, font: Self.font)
            }
        }
    }
}

/// How full the agent's context is, as a ring that opens to tell more.
private struct ContextButton: View {
    let shell: WebShell
    let control: PageComposer.Control
    let side: Double

    var body: some View {
        let share = Double(control.percent ?? 0) / 100
        AnchoredView { frame in
            Button {
                if shell.conversation.current?.context == nil {
                    shell.composer.press(control, at: frame())
                } else {
                    // A narrow page hides the ring along with the keyboard, which a
                    // popover needs to point at, and a sheet doesn't.
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        shell.composer.requestFocus(false)
                    }
                    shell.composer.workFrames[.context] = frame()
                    shell.shownWork = .context
                }
            } label: {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: share)
                        .stroke(
                            ContextUsage.tint(for: share), style: .init(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: side * 0.45, height: side * 0.45)
                .frame(width: side, height: side)
                .lightsUp(in: .circle)
                .padding(ButtonSize.margin)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Context window")
            .accessibilityValue("\(control.percent ?? 0)% used")
            .accessibilityIdentifier("context-window")
        }
    }
}
