import Foundation
import Signs

/// The signs for what agents call, the system's where it has one that says it. `src/signs.ts` in the package
/// vision-timeline tells which one a command or tool has.
enum CallSign {
    static let symbols = [
        "archive": "archivebox",
        "ask": "questionmark.circle",
        "branch": "arrow.trianglehead.branch",
        "browser": "safari",
        "build": "hammer",
        "changes": "plus.forwardslash.minus",
        "checks": "checkmark.seal",
        "claude": GiantSign.claude.rawValue,
        "cloud": "cloud",
        "codex": GiantSign.openAI.rawValue,
        "container": GiantSign.cargoShip.rawValue,
        "coordinators": Coordinator.symbol,
        "copy": "document.on.document",
        "cursor": "pointer.arrow.rays",
        "database": "cylinder.split.1x2",
        "device": "iphone",
        "edit": "pencil",
        "fetch": "arrow.down.circle",
        "film": "film",
        "folder": "folder.badge.plus",
        "github": GiantSign.gitHub.rawValue,
        "history": "clock.arrow.trianglehead.counterclockwise.rotate.90",
        "inbox": "tray.full",
        "issue": GitHubSign.issue.symbol,
        "javascript": "curlybraces",
        "key": "key",
        "later": "moon.zzz",
        "list": "folder",
        "machine": "gauge.with.dots.needle.33percent",
        "mail": "envelope",
        "merge": GitHubSign.pullMerged.symbol,
        "message": "message",
        "number": "number",
        "package": "shippingbox",
        "picture": "photo",
        "pull": GitHubSign.pull.symbol,
        "push": "arrow.up.circle",
        "python": "function",
        "read": "text.document",
        "release": "tag",
        "script": "scroll",
        "search": "magnifyingglass",
        "server": "server.rack",
        "slack": GiantSign.slack.rawValue,
        "sound": "speaker.wave.2",
        "stop": "stop.circle",
        "table": "tablecells",
        "test": "testtube.2",
        "threads": "bubble.left.and.bubble.right",
        "tidy": GiantSign.broom.rawValue,
        "time": Agenda.symbol,
        "trash": "trash",
        "wait": "hourglass",
        "web": "globe",
    ]

    /// Of an agent, by bb's ID for it: its maker's, or a chip for all others.
    static func ofAgent(_ providerID: String?) -> String {
        switch providerID {
        case "claude-code": GiantSign.claude.rawValue
        case "codex": GiantSign.openAI.rawValue
        default: "cpu"
        }
    }
}

extension AgentCall {
    var symbol: String {
        sign.flatMap { CallSign.symbols[$0] } ?? PageMenuIcon.symbol(for: glyph) ?? "apple.terminal"
    }
}
