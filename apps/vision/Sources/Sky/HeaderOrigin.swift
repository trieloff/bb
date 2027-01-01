import SwiftUI

/// What a thread belongs to, below its title: the thread that started it, which a touch
/// leads to and which has its own colour, or else its project.
struct HeaderOrigin: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.sky) private var sky
    let shell: WebShell
    let thread: ThreadReference
    let onLeave: () -> Void

    var body: some View {
        if let origin = shell.origin(of: thread) {
            Button {
                onLeave()
                shell.follow(origin, from: thread, in: places)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: ThreadOrigin.symbol).imageScale(.small)
                    Text(origin.title)
                }
                .frame(minHeight: Reach.hand)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .modifier(Line(ink: origin.threadID.flatMap(model.board.colours)?.ink ?? .softWords))
            // Its words are no further from the others than a project's.
            .padding(.vertical, (22 - Reach.hand) / 2)
            .accessibilityLabel(origin.title)
            .accessibilityHint(origin.role)
            .accessibilityIdentifier("header-origin")
        } else if let project = model.board.thread(thread.threadID)?.projectName, !project.isEmpty {
            Text(project).modifier(Line(ink: sky?.ink ?? .softWords))
        }
    }

    private struct Line: ViewModifier {
        let ink: Shade

        func body(content: Content) -> some View {
            content.font(.body.weight(.medium)).foregroundStyle(ink).lineLimit(1).padding(.top, 2)
        }
    }
}
