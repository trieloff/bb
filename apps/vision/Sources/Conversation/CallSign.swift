import Foundation

/// The system's symbols for what agents call. `src/signs.ts` in the package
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
        "cloud": "cloud",
        "container": "cube",
        "coordinators": Coordinator.symbol,
        "copy": "document.on.document",
        "cursor": "pointer.arrow.rays",
        "database": "cylinder.split.1x2",
        "device": "iphone",
        "edit": "pencil",
        "fetch": "arrow.down.circle",
        "film": "film",
        "folder": "folder.badge.plus",
        "github": "chevron.left.forwardslash.chevron.right",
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
        "sound": "speaker.wave.2",
        "stop": "stop.circle",
        "table": "tablecells",
        "test": "testtube.2",
        "threads": "bubble.left.and.bubble.right",
        "tidy": "wand.and.sparkles",
        "time": Agenda.symbol,
        "trash": "trash",
        "wait": "hourglass",
        "web": "globe",
    ]
}

extension AgentCall {
    var symbol: String {
        sign.flatMap { CallSign.symbols[$0] } ?? PageMenuIcon.symbol(for: glyph) ?? "apple.terminal"
    }
}
