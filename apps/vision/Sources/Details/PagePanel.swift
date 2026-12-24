import Foundation

/// What only the panel at the right of bb's page has.
enum PagePanel: String, CaseIterable, Identifiable, Sendable {
    case terminal, files, sideChat = "side-chat", changes

    var id: Self { self }

    var title: String {
        switch self {
        case .terminal: "Terminal"
        case .files: "Files"
        case .sideChat: "Side chat"
        case .changes: "Changes"
        }
    }

    var symbol: String {
        switch self {
        case .terminal: "apple.terminal"
        case .files: "folder"
        case .sideChat: "bubble.left.and.text.bubble.right"
        case .changes: "plus.forwardslash.minus"
        }
    }

    /// The ones to open from the details. Changes have a row of their own.
    static func offered(plugins: Set<String>) -> [PagePanel] {
        plugins.contains("side-chat") ? [.terminal, .files, .sideChat] : [.terminal, .files]
    }
}

extension WebShell {
    /// Answers whether the page has it.
    func open(_ panel: PagePanel) async -> Bool {
        await call("__bbVisionPanel", "open", [panel.rawValue]) as? Bool ?? false
    }
}
