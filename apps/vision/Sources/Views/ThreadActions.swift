import SwiftUI

/// A thread action that waits for the person's answer first.
enum ThreadPrompt: Equatable {
    case rename(ThreadSummary)
    /// `next` is the thread to go on with.
    case archive([ThreadSummary], children: Int, isSettling: Bool, next: String?)
    case delete([ThreadSummary], children: Int)
    case read([ThreadSummary])

    var title: String {
        switch self {
        case .rename: "Rename thread"
        case .archive(let threads, _, let isSettling, _):
            "\(isSettling ? "Settle" : "Archive") \(Self.name(threads))?"
        case .delete(let threads, _): "Delete \(Self.name(threads))?"
        case .read(let threads): "Mark \(Self.name(threads)) as read?"
        }
    }

    var message: String {
        switch self {
        case .rename, .read: return ""
        case .archive(let threads, let children, _, _):
            return children > 0 ? "With \(Self.owner(threads)) \(Self.count(children))." : ""
        case .delete(let threads, let children):
            let what = threads.count == 1 ? "“\(threads[0].title)”" : "All \(threads.count)"
            return what + (children > 0 ? " and \(Self.count(children))" : "")
                + ". This can't be undone."
        }
    }

    private static func name(_ threads: [ThreadSummary]) -> String {
        threads.count == 1 ? "thread" : "\(threads.count) threads"
    }

    private static func owner(_ threads: [ThreadSummary]) -> String {
        threads.count == 1 ? "its" : "their"
    }

    private static func count(_ children: Int) -> String {
        children == 1 ? "1 child thread" : "\(children) child threads"
    }
}

/// Says why an action failed. A window has it once: the lists of its other tabs are
/// there too, and of several alerts for the same thing none may show.
struct ActionFailureAlert: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var board = model.board
        content.alert(
            "That didn't work", isPresented: isPresent($board.actionFailure),
            presenting: board.actionFailure,
            actions: { _ in Button("OK") {} }, message: { Text($0) }
        )
    }
}

private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
    Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
}

/// The questions that go with the actions.
struct ThreadActionPrompts: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var prompt: ThreadPrompt?
    /// The threads left the list by the person's own doing.
    let onRemoval: ([ThreadSummary], String?) -> Void
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .alert(
                prompt?.title ?? "", isPresented: isPresent($prompt), presenting: prompt,
                actions: { buttons($0) },
                message: { if !$0.message.isEmpty { Text($0.message) } }
            )
            .onChange(of: prompt) { _, prompt in
                if case .rename(let thread) = prompt { title = thread.title }
            }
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
        case .archive(let threads, _, let isSettling, let next):
            Button("Cancel", role: .cancel) {}
            Button(isSettling ? "Settle" : "Archive") { remove(.archive, threads, next: next) }
        case .delete(let threads, _):
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { remove(.delete, threads) }
        case .read(let threads):
            Button("Cancel", role: .cancel) {}
            Button("Mark as read") {
                Task { await model.board.perform(on: threads) { _ in .markRead } }
            }
        }
    }

    private func remove(
        _ action: ThreadBoard.Action, _ threads: [ThreadSummary], next: String? = nil
    ) {
        Task {
            if await model.board.perform(on: threads, { _ in action }) { onRemoval(threads, next) }
        }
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
