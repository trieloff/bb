import SwiftUI

/// A thread action that waits for the person's answer first.
enum ThreadPrompt: Equatable {
    case rename(ThreadSummary)
    /// `next` is the thread to go on with.
    case archive(ThreadSummary, children: Int, isSettling: Bool, next: String?)
    case delete(ThreadSummary, children: Int)

    var title: String {
        switch self {
        case .rename: "Rename thread"
        case .archive(_, _, let isSettling, _): isSettling ? "Settle thread?" : "Archive thread?"
        case .delete: "Delete thread?"
        }
    }

    var message: String {
        switch self {
        case .rename: ""
        case .archive(_, let children, true, _):
            "Its \(Self.count(children)) will be settled too. "
                + "They stay under Settled for a day, and in bb's archive for good."
        case .archive(_, let children, false, _):
            "Its \(Self.count(children)) will be archived too. "
                + "Archived threads stay available and can be unarchived."
        case .delete(let thread, let children):
            "“\(thread.title)” "
                + (children > 0 ? "and its \(Self.count(children)) " : "")
                + "will be deleted. This can't be undone."
        }
    }

    private static func count(_ children: Int) -> String {
        children == 1 ? "1 child thread" : "\(children) child threads"
    }
}

/// What long-pressing a thread offers: the web app's own thread actions, those
/// of the Decisions plugin, and opening it in a window of its own.
struct ThreadActionItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openURL) private var openURL
    let family: ThreadFamily
    let link: URL?
    let openInWindow: () -> Void
    @Binding var prompt: ThreadPrompt?
    /// The thread to go on with once this one is settled.
    let next: String?
    /// The thread left the list by the person's own doing.
    let onRemoval: (String?) -> Void

    private var thread: ThreadSummary { family.thread }
    private var isSettled: Bool { family.shelf == .settled }

    var body: some View {
        Section {
            if supportsMultipleWindows {
                Button(
                    "Open in its own window", systemImage: "macwindow.badge.plus",
                    action: openInWindow)
            }
            ForEach(model.board.pullRequests(of: thread)) { pull in
                Button("Pull request #\(String(pull.number))", systemImage: "arrow.triangle.pull") {
                    openURL(pull.url)
                }
            }
            if let link {
                Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
                ShareLink(item: link)
            }
        }
        if model.board.decisions != nil {
            Section {
                ParkingButtons(
                    family: family, offersPreset: true, prompt: $prompt, next: next,
                    onRemoval: onRemoval)
                if thread.parentID == nil, !isSettled { coordinatorButton }
            }
        }
        if !isSettled {
            Section {
                ReadButton(thread: thread)
                PinButton(thread: thread)
            }
            Section {
                Button("Rename…", systemImage: "pencil") { prompt = .rename(thread) }
                Button("Regenerate title", systemImage: "arrow.counterclockwise") {
                    perform(.regenerateTitle)
                }
            }
        }
        Section {
            if model.board.decisions == nil {
                ArchiveThreadButton(
                    thread: thread, prompt: $prompt, next: next, onRemoval: onRemoval)
            }
            Button("Delete…", systemImage: "trash", role: .destructive) {
                Task {
                    guard let children = await model.board.childCount(of: thread, for: .delete)
                    else { return }
                    prompt = .delete(thread, children: children)
                }
            }
        }
    }

    @ViewBuilder
    private var coordinatorButton: some View {
        let isOne = model.board.decisions?.coordinators[thread.id] != nil
        Button(
            isOne ? "Not a coordinator" : "Make coordinator",
            systemImage: "point.3.connected.trianglepath.dotted"
        ) { perform(.setCoordinator(!isOne)) }
    }

    private func perform(_ action: ThreadBoard.Action) {
        Task { await model.board.perform(action, on: thread) }
    }
}

private struct ReadButton: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary

    var body: some View {
        Button(
            thread.isUnread ? "Mark read" : "Mark unread",
            systemImage: thread.isUnread ? "envelope.open" : "envelope.badge"
        ) {
            Task {
                await model.board.perform(thread.isUnread ? .markRead : .markUnread, on: thread)
            }
        }
    }
}

private struct PinButton: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary

    var body: some View {
        Button(
            thread.isPinned ? "Unpin" : "Pin", systemImage: thread.isPinned ? "pin.slash" : "pin"
        ) { Task { await model.board.perform(thread.isPinned ? .unpin : .pin, on: thread) } }
    }
}

/// Putting a thread away with the Decisions plugin, for a while or for good,
/// and taking it out again.
private struct ParkingButtons: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    /// Whether tomorrow is offered as well when the plugin would snooze longer.
    let offersPreset: Bool
    @Binding var prompt: ThreadPrompt?
    let next: String?
    let onRemoval: (String?) -> Void

    private static let tomorrow = "Snooze until tomorrow"

    var body: some View {
        switch family.shelf.parking {
        case .settled:
            Button("Un-settle", systemImage: "arrow.uturn.backward") { perform(.unarchive) }
        case .snoozed:
            Button("Wake now", systemImage: "alarm") { perform(.wake) }
        case nil:
            ArchiveThreadButton(
                thread: family.thread, prompt: $prompt, next: next, onRemoval: onRemoval)
            // What still works or asks can't be put off.
            if family.isAtRest, let decisions = model.board.decisions {
                let quick = QuickSnooze(family.thread, decisions: decisions, at: .now)
                Button(quick.title, systemImage: "clock") {
                    perform(
                        .quickSnooze(
                            projectID: family.thread.projectID,
                            pullRequest: model.board.pullRequests(of: family.thread).first?.url))
                }
                if offersPreset, quick.title != Self.tomorrow {
                    Button(Self.tomorrow, systemImage: "clock") {
                        perform(.snooze(until: QuickSnooze.morning(in: 1, from: .now)))
                    }
                }
            }
        }
    }

    private func perform(_ action: ThreadBoard.Action) {
        Task { await model.board.perform(action, on: family.thread) }
    }
}

/// Archives a thread, asking first when others under it would go along. The
/// Decisions plugin calls that settling.
struct ArchiveThreadButton: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    @Binding var prompt: ThreadPrompt?
    let next: String?
    let onRemoval: (String?) -> Void

    private var isSettling: Bool { model.board.decisions != nil }

    var body: some View {
        Button(
            isSettling ? "Settle" : "Archive", systemImage: isSettling ? "checkmark" : "archivebox"
        ) { Task { await archive() } }
    }

    private func archive() async {
        guard let children = await model.board.childCount(of: thread, for: .archive) else { return }
        if children > 0 {
            prompt = .archive(thread, children: children, isSettling: isSettling, next: next)
        } else if await model.board.perform(.archive, on: thread) {
            onRemoval(next)
        }
    }
}

/// The questions, failures and undo that go with the actions.
struct ThreadActionPrompts: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var prompt: ThreadPrompt?
    let onRemoval: (ThreadSummary, String?) -> Void
    @State private var title = ""

    func body(content: Content) -> some View {
        @Bindable var board = model.board
        content
            .alert(
                prompt?.title ?? "", isPresented: isPresenting, presenting: prompt,
                actions: { buttons($0) },
                message: { if !$0.message.isEmpty { Text($0.message) } }
            )
            .alert(
                "That didn't work", isPresented: isPresent($board.actionFailure),
                presenting: board.actionFailure,
                actions: { _ in Button("OK") {} }, message: { Text($0) }
            )
            .onChange(of: prompt) { _, prompt in
                if case .rename(let thread) = prompt { title = thread.title }
            }
            .safeAreaInset(edge: .bottom) { undo }
            .animation(.default, value: board.undoable)
    }

    private var isPresenting: Binding<Bool> { isPresent($prompt) }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    @ViewBuilder
    private func buttons(_ prompt: ThreadPrompt) -> some View {
        switch prompt {
        case .rename(let thread):
            TextField("Thread name", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name != thread.title else { return }
                Task { await model.board.perform(.rename(name), on: thread) }
            }
        case .archive(let thread, _, let isSettling, let next):
            Button("Cancel", role: .cancel) {}
            Button(isSettling ? "Settle" : "Archive") { remove(.archive, thread, next: next) }
        case .delete(let thread, _):
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { remove(.delete, thread) }
        }
    }

    private func remove(
        _ action: ThreadBoard.Action, _ thread: ThreadSummary, next: String? = nil
    ) {
        Task {
            if await model.board.perform(action, on: thread) { onRemoval(thread, next) }
        }
    }

    @ViewBuilder
    private var undo: some View {
        if let undoable = model.board.undoable {
            HStack {
                Text(undoable.message).lineLimit(1)
                Spacer()
                Button("Undo") { Task { await model.board.undo() } }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .floatingGlass(in: .capsule)
            .padding(12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Swiping a thread's row on iPhone and iPad, for the actions used most.
struct ThreadSwipeActions: ViewModifier {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    @Binding var prompt: ThreadPrompt?
    let next: String?
    let onRemoval: (String?) -> Void

    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            content
                .swipeActions(edge: .trailing) {
                    if let decisions = model.board.decisions {
                        // A coordinator stays, so it isn't put away in passing.
                        if decisions.coordinators[family.id] == nil {
                            ParkingButtons(
                                family: family, offersPreset: false, prompt: $prompt, next: next,
                                onRemoval: onRemoval
                            )
                            .tint(.indigo)
                        }
                    } else {
                        ArchiveThreadButton(
                            thread: family.thread, prompt: $prompt, next: next, onRemoval: onRemoval
                        )
                        .tint(.indigo)
                    }
                }
                .swipeActions(edge: .leading) {
                    if family.shelf != .settled {
                        ReadButton(thread: family.thread).tint(.blue)
                        PinButton(thread: family.thread).tint(.orange)
                    }
                }
        #endif
    }
}

extension View {
    /// The system's glass for something that floats over the window.
    @ViewBuilder
    func floatingGlass(in shape: some InsettableShape) -> some View {
        #if os(visionOS)
            glassBackgroundEffect(in: shape)
        #else
            glassEffect(.regular, in: shape)
        #endif
    }
}
