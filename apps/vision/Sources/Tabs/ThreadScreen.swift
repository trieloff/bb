import SwiftUI

/// A thread: its messages, and below them the box to write in. The app lays out
/// both. bb's page is behind them, for what only it has, and comes to the front
/// where something of it lies over the messages.
struct ThreadScreen: View {
    @Environment(\.floatingRoom) private var floatingRoom
    let shell: WebShell
    let thread: ThreadReference
    /// Whether it's the one in view, which has the page.
    let isOnShow: Bool

    var body: some View {
        ZStack {
            if let conversation = shell.conversation.of(thread) {
                if isOnShow { page.zIndex(needsPage ? 1 : -1) }
                messages(conversation)
                if isOnShow { ToastLayer(notices: shell.notices).zIndex(2) }
            } else if isOnShow {
                ShellSurface(shell: shell).modifier(KeepsPlace())
            }
        }
        .background { ShellBackdrop(shell: shell) }
        .onChange(of: isOnShow, initial: true) { _, isOnShow in
            if isOnShow { shell.conversation.show(thread) }
        }
    }

    // MARK: - bb's page

    private var needsPage: Bool { !shell.covers.isEmpty }

    @ViewBuilder
    private var page: some View {
        let view = ShellWebView(shell: shell, isBehind: true)
            .opacity(needsPage ? 1 : 0)
            .accessibilityHidden(!needsPage)
            .modifier(PageServices(shell: shell))
        #if os(visionOS)
            view
        #else
            view.ignoresSafeArea(.container, edges: floatingRoom == nil ? .vertical : .all)
                .ignoresSafeArea(.keyboard)
        #endif
    }

    // MARK: - The app's own

    private func messages(_ conversation: Conversation) -> some View {
        GeometryReader { proxy in
            let column = ThreadColumn(in: proxy.size.width, beside: floatingRoom)
            ThreadMessages(shell: shell, conversation: conversation)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    ThreadBox(shell: shell, thread: thread, isOnShow: isOnShow)
                        .padding(.leading, column.inset)
                        .padding(.trailing, column.inset)
                        .padding(.vertical, ThreadBox.margin)
                }
                .environment(\.threadColumn, column)
                .overlay(alignment: .bottom) {
                    if isOnShow { suggestions(in: proxy.size.height, column) }
                }
                .overlay {
                    if conversation.phase == .loading, isOnShow, shell.phase.isStuck {
                        ShellStatus(shell: shell).background { ShellBackdrop(shell: shell) }
                    }
                }
                .onChange(of: proxy.size.height, initial: true) { _, height in
                    if isOnShow { shell.composer.room = height }
                }
        }
        .modifier(KeepsPlace(isWide: true))
    }

    /// Above the box itself, over whatever stands on it. On Apple Vision Pro one would
    /// see that through it.
    @ViewBuilder
    private func suggestions(in height: Double, _ column: ThreadColumn) -> some View {
        let composer = shell.composer
        if composer.suggestions != nil {
            #if os(visionOS)
                let box = composer.height
            #else
                let box = composer.height - composer.lead
            #endif
            let below = box + ThreadBox.margin + 8
            SuggestionList(composer: composer)
                .frame(height: max(0, min(composer.suggestionsHeight, height - below - 8)))
                .padding(.horizontal, column.inset)
                .padding(.bottom, below)
        }
    }
}

/// The box to write in, with all that stands on it. Until the page is at the
/// thread, there's one of the same size that can't be written in.
private struct ThreadBox: View {
    static let margin = 8.0
    let shell: WebShell
    let thread: ThreadReference
    let isOnShow: Bool
    /// Whether the page has had its time to come.
    @State private var isLate = false

    var body: some View {
        if isOnShow, isThere {
            ComposerArea(shell: shell)
        } else if isOnShow, hasOnlyNotices {
            NoticeStack(shell: shell)
        } else {
            VStack(spacing: 8) {
                if isLate {
                    if TalkBar.isOn(shell) { TalkBar(shell: shell) }
                    ThreadStrip(shell: shell)
                }
                resting
            }
            .task(id: isOnShow) {
                isLate = false
                guard isOnShow else { return }
                try? await Task.sleep(for: .seconds(2))
                isLate = !Task.isCancelled
            }
        }
    }

    private var isThere: Bool {
        guard shell.phase == .ready, let state = shell.composer.state else { return false }
        let place = ThreadReference(profileID: shell.profile.id, path: state.path)
        return place?.threadID == thread.threadID
    }

    /// Such as an archived one, which can't be written in.
    private var hasOnlyNotices: Bool {
        shell.phase == .ready && shell.composer.state == nil && shell.notices.state.frame != nil
            && shell.thread?.threadID == thread.threadID
    }

    private var resting: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: BoxSize.target + 6)
            .floats(in: .rect(cornerRadius: BoxSize.radius))
            .accessibilityHidden(true)
    }
}

extension WebShell.Phase {
    /// Whether it won't come by itself.
    fileprivate var isStuck: Bool {
        switch self {
        case .needsPairing, .failed: true
        case .connecting, .loading, .ready: false
        }
    }
}

extension WebShell {
    /// What of the page lies over the app's messages, in the page's coordinates.
    var covers: [CGRect] { conversation.covers(hasPanel: isPanelOpen == true) }
}
