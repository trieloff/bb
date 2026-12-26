import SwiftUI

/// A thread: its messages, and below them the box to write in. The app lays out
/// both. bb's page is behind them, for what only it has, and comes to the front
/// where something of it lies over the messages. Those the app couldn't load are
/// for the page to show.
struct ThreadScreen: View {
    @Environment(\.floatingRoom) private var floatingRoom
    let shell: WebShell
    let thread: ThreadReference
    /// Whether it's the one in view, which has the page.
    let isOnShow: Bool

    var body: some View {
        ZStack {
            if let conversation = shell.conversation.of(thread) {
                if isOnShow { page(shows: needsPage).zIndex(needsPage ? 1 : -1) }
                messages(conversation)
            } else if isOnShow {
                pagesMessages
            }
            if isOnShow { ToastLayer(notices: shell.notices).zIndex(2) }
        }
        .background { ShellBackdrop(shell: shell) }
        .onChange(of: isOnShow, initial: true) { _, isOnShow in
            if isOnShow { shell.conversation.show(thread) }
        }
    }

    // MARK: - bb's page

    private var needsPage: Bool { !shell.covers.isEmpty }

    @ViewBuilder
    private func page(shows: Bool) -> some View {
        let view = ShellWebView(shell: shell)
            .opacity(shows ? 1 : 0)
            .accessibilityHidden(!shows)
            .modifier(PageServices(shell: shell))
        #if os(visionOS)
            view
        #else
            view.ignoresSafeArea(.container, edges: floatingRoom == nil ? .vertical : .all)
                .ignoresSafeArea(.keyboard)
        #endif
    }

    /// The box is the app's all the same, and makes way for what lies over them.
    private var pagesMessages: some View {
        GeometryReader { proxy in
            ZStack {
                page(shows: shell.phase == .ready)
                ShellStatus(shell: shell)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if !needsPage { box(in: ThreadColumn(in: proxy.size.width)) }
            }
            .modifier(SuggestionPlace(shell: shell, place: .thread(thread)))
            .onChange(of: proxy.size.height, initial: true) { _, height in shell.room = height }
        }
        .modifier(KeepsPlace())
    }

    // MARK: - The app's own

    private func box(in column: ThreadColumn) -> some View {
        MessageBox(shell: shell, place: .thread(thread))
            .padding(.horizontal, column.inset)
            .padding(.vertical, 8)
    }

    private func messages(_ conversation: Conversation) -> some View {
        GeometryReader { proxy in
            let column = ThreadColumn(in: proxy.size.width, beside: floatingRoom)
            ThreadMessages(shell: shell, conversation: conversation)
                .safeAreaBar(edge: .bottom, spacing: 0) { box(in: column) }
                .modifier(SuggestionPlace(shell: shell, place: .thread(thread)))
                .environment(\.threadColumn, column)
                .overlay {
                    if conversation.phase == .loading, isOnShow, shell.phase.isStuck {
                        ShellStatus(shell: shell).background { ShellBackdrop(shell: shell) }
                    }
                }
                .onChange(of: proxy.size.height, initial: true) { _, height in
                    if isOnShow { shell.room = height }
                }
        }
        .modifier(KeepsPlace(isWide: true))
    }
}

extension WebShell.Phase {
    /// Whether it won't come by itself.
    var isStuck: Bool {
        switch self {
        case .needsPairing, .failed: true
        case .connecting, .loading, .ready: false
        }
    }
}
