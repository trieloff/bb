import SwiftUI

/// A thread action that waits for the person's answer first.
enum ThreadPrompt: Equatable {
    case rename(ThreadSummary)
    case archive(ThreadSummary, children: Int)
    case delete(ThreadSummary, children: Int)

    var thread: ThreadSummary {
        switch self {
        case .rename(let thread), .archive(let thread, _), .delete(let thread, _): thread
        }
    }

    var title: String {
        switch self {
        case .rename: "Rename thread"
        case .archive: "Archive thread?"
        case .delete: "Delete thread?"
        }
    }

    var message: String {
        switch self {
        case .rename: ""
        case .archive(_, let children):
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

/// What long-pressing a thread offers: the web app's own thread actions, and
/// opening it in a window of its own.
struct ThreadActionItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    let thread: ThreadSummary
    let link: URL?
    let openInWindow: () -> Void
    @Binding var prompt: ThreadPrompt?
    /// The thread left the list by the person's own doing.
    let onRemoval: () -> Void

    var body: some View {
        Section {
            if supportsMultipleWindows {
                Button(
                    "Open in its own window", systemImage: "macwindow.badge.plus",
                    action: openInWindow)
            }
            if let link {
                Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
                ShareLink(item: link)
            }
        }
        Section {
            if thread.isUnread {
                Button("Mark read", systemImage: "envelope.open") { perform(.markRead) }
            } else {
                Button("Mark unread", systemImage: "envelope.badge") { perform(.markUnread) }
            }
            if let wakesAt = model.board.decisions.snoozes[thread.id], wakesAt > .now {
                Button("Wake now", systemImage: "alarm") { perform(.wake) }
            }
            if thread.isPinned {
                Button("Unpin", systemImage: "pin.slash") { perform(.unpin) }
            } else {
                Button("Pin", systemImage: "pin") { perform(.pin) }
            }
        }
        Section {
            Button("Rename…", systemImage: "pencil") { prompt = .rename(thread) }
            Button("Regenerate title", systemImage: "arrow.counterclockwise") {
                perform(.regenerateTitle)
            }
        }
        Section {
            ArchiveThreadButton(thread: thread, prompt: $prompt, onRemoval: onRemoval)
            Button("Delete…", systemImage: "trash", role: .destructive) {
                Task {
                    guard let children = await model.board.childCount(of: thread, for: .delete)
                    else { return }
                    prompt = .delete(thread, children: children)
                }
            }
        }
    }

    private func perform(_ action: ThreadBoard.Action) {
        Task { await model.board.perform(action, on: thread) }
    }
}

/// Archives a thread, asking first when others under it would go along.
struct ArchiveThreadButton: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    @Binding var prompt: ThreadPrompt?
    let onRemoval: () -> Void

    var body: some View {
        Button("Archive", systemImage: "archivebox") { Task { await archive() } }
    }

    private func archive() async {
        guard let children = await model.board.childCount(of: thread, for: .archive) else { return }
        if children > 0 {
            prompt = .archive(thread, children: children)
        } else if await model.board.perform(.archive, on: thread) {
            onRemoval()
        }
    }
}

/// The questions, failures and undo that go with the actions.
struct ThreadActionPrompts: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var prompt: ThreadPrompt?
    let onRemoval: (ThreadSummary) -> Void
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
            .animation(.default, value: board.archived)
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
        case .archive(let thread, _):
            Button("Cancel", role: .cancel) {}
            Button("Archive") { remove(.archive, thread) }
        case .delete(let thread, _):
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { remove(.delete, thread) }
        }
    }

    private func remove(_ action: ThreadBoard.Action, _ thread: ThreadSummary) {
        Task {
            if await model.board.perform(action, on: thread) { onRemoval(thread) }
        }
    }

    @ViewBuilder
    private var undo: some View {
        if let archived = model.board.archived {
            HStack {
                Text(
                    archived.threadIDs.count > 1
                        ? "Archived \(archived.threadIDs.count) threads"
                        : "Archived “\(archived.title)”"
                )
                .lineLimit(1)
                Spacer()
                Button("Undo") { Task { await model.board.undoArchive() } }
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
    let thread: ThreadSummary
    @Binding var prompt: ThreadPrompt?
    let onRemoval: () -> Void

    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            content
                .swipeActions(edge: .trailing) {
                    ArchiveThreadButton(thread: thread, prompt: $prompt, onRemoval: onRemoval)
                        .tint(.indigo)
                }
                .swipeActions(edge: .leading) {
                    if thread.isUnread {
                        Button("Mark read", systemImage: "envelope.open") { perform(.markRead) }
                            .tint(.blue)
                    } else {
                        Button("Mark unread", systemImage: "envelope.badge") {
                            perform(.markUnread)
                        }
                        .tint(.blue)
                    }
                    Button(
                        thread.isPinned ? "Unpin" : "Pin",
                        systemImage: thread.isPinned ? "pin.slash" : "pin"
                    ) { perform(thread.isPinned ? .unpin : .pin) }
                        .tint(.orange)
                }
        #endif
    }

    private func perform(_ action: ThreadBoard.Action) {
        Task { await model.board.perform(action, on: thread) }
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
