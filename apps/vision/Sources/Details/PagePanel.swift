import Foundation

/// What only the panel at the right of bb's page has.
enum PagePanel: String, CaseIterable, Identifiable, Sendable {
    case terminal, files, sideChat = "side-chat", info, changes

    var id: Self { self }

    var title: String {
        switch self {
        case .terminal: "Terminal"
        case .files: "Files"
        case .sideChat: "Side chat"
        case .info: "Info"
        case .changes: "Changes"
        }
    }

    var symbol: String {
        switch self {
        case .terminal: "apple.terminal"
        case .files: "folder"
        case .sideChat: "bubble.left.and.text.bubble.right"
        case .info: "info.circle"
        case .changes: "plus.forwardslash.minus"
        }
    }

    /// The ones to open from the details. Changes have a row of their own, and
    /// what plugins know of a thread is in its info.
    static func offered(plugins: Set<String>) -> [PagePanel] {
        plugins.contains("side-chat") 
            ? [.terminal, .files, .sideChat, .info] : [.terminal, .files, .info]
    }
}

extension WebShell {
    /// Opens the page's right panel, on something in it or as it was. A narrow page
    /// lays the panel over the messages and closes it as it widens, so it waits for
    /// one that `isWidening`. Answers whether the page has it.
    func open(_ panel: PagePanel?, isWidening: Bool) async -> Bool {
        let answer =
            if let panel {
                await call("__bbVisionPanel", "open", [panel.rawValue, isWidening])
            } else {
                await call("__bbVisionPanel", "show", [isWidening])
            }
        return answer as? Bool ?? false
    }

    var isPanelOpen: Bool? { toolbar.header?.panel?.isOpen }
}
