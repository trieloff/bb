import SwiftUI

/// The thread's name, with the one it belongs to or its project. They open its header.
struct ThreadTitle: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let thread: ThreadReference
    let look: SkyLook

    var body: some View {
        let title = model.board.title(of: thread) ?? shell.toolbar.header?.title ?? ""
        let origin = shell.origin(of: thread)
        Button { look.isOpen = true } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.headline)
                    if let origin {
                        HStack(spacing: 4) {
                            Image(systemName: ThreadOrigin.symbol).imageScale(.small)
                            Text(origin.title)
                        }
                        .modifier(Below())
                    } else if let project, !project.isEmpty {
                        Text(project).modifier(Below())
                    }
                }
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Reach.hand)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 12).onChanged {
                if $0.translation.height > 24 { look.isOpen = true }
            }
        )
        .accessibilityLabel(title)
        .accessibilityValue(origin.map { "\($0.role), \($0.title)" } ?? project ?? "")
        .accessibilityHint("Shows its pictures and what can be done with it")
        .accessibilityIdentifier("thread-title")
    }

    /// Softer than the name, but legible on whatever is behind the bar: what the system has
    /// for that is too faint on glass over a picture.
    private struct Below: ViewModifier {
        @Environment(\.colorScheme) private var scheme

        func body(content: Content) -> some View {
            content.font(.caption).foregroundStyle(.foreground.opacity(ThreadTitle.softness(in: scheme)))
        }
    }

    static func softness(in scheme: ColorScheme) -> Double { scheme == .dark ? 0.88 : 0.75 }

    private var project: String? { model.board.thread(thread.threadID)?.projectName }
}

extension WebShell {
    func origin(of thread: ThreadReference) -> ThreadOrigin? {
        model.board.origin(of: thread.threadID) ?? notices.parent.flatMap(ThreadOrigin.init)
    }

    /// Goes to the thread this one belongs to.
    func follow(_ origin: ThreadOrigin, from thread: ThreadReference, in places: AppPlaces) {
        if let id = origin.threadID, let other = model.board.thread(id) {
            places.follow(
                ThreadReference(
                    profileID: thread.profileID, threadID: id, projectID: other.projectID))
        } else if let chip = notices.parent {
            // One that's put away is only known to the page.
            notices.press(chip)
        }
    }

    func way(to origin: ThreadOrigin, from thread: ThreadReference, in places: AppPlaces) -> UIAction {
        UIAction(
            title: origin.title, subtitle: origin.role, image: UIImage(systemName: ThreadOrigin.symbol)
        ) { [self] _ in follow(origin, from: thread, in: places) }
    }
}

/// The thread another one belongs to.
struct ThreadOrigin: Equatable {
    static let symbol = "arrow.turn.up.left"

    /// Nil for one that isn't on the board.
    let threadID: String?
    let title: String
    /// What it is to the other one.
    let role: String
}

extension ThreadOrigin {
    /// What the page says of it.
    init?(_ chip: PageNotices.Chip) {
        guard let title = chip.brief else { return nil }
        self.init(
            threadID: nil, title: title.withoutCoordinator,
            role: chip.title.hasPrefix("Forked") ? "Original" : "Parent")
    }
}

extension ThreadBoard {
    func origin(of threadID: String) -> ThreadOrigin? {
        guard let thread = thread(threadID), let id = thread.parentID, let parent = self.thread(id)
        else { return nil }
        let isCoordinator = decisions?.coordinators[id] != nil
        return ThreadOrigin(
            threadID: id, title: parent.title.withoutCoordinator,
            role: thread.isFork ? "Original" : isCoordinator ? "Coordinator" : "Parent")
    }
}
