import Foundation

/// The system's symbols for what agents call. `src/signs.ts` in the package
/// vision-timeline tells which one a command or tool has.
enum CallSign {
    static let symbols = [
        "archive": "archivebox",
        "ask": "questionmark.circle",
        "branch": "arrow.triangle.branch",
        "browser": "safari",
        "build": "hammer",
        "changes": "plus.forwardslash.minus",
        "checks": "checklist",
        "cloud": "cloud",
        "container": "cube",
        "coordinators": "point.3.filled.connected.trianglepath.dotted",
        "copy": "doc.on.doc",
        "cursor": "cursorarrow.rays",
        "database": "cylinder.split.1x2",
        "device": "iphone",
        "edit": "pencil",
        "fetch": "arrow.down.circle",
        "film": "film",
        "folder": "folder.badge.plus",
        "github": "chevron.left.forwardslash.chevron.right",
        "history": "clock.arrow.circlepath",
        "inbox": "tray.full",
        "issue": "smallcircle.filled.circle",
        "javascript": "curlybraces",
        "key": "key",
        "later": "moon.zzz",
        "list": "folder",
        "machine": "gauge.with.dots.needle.33percent",
        "mail": "envelope",
        "merge": "arrow.triangle.merge",
        "message": "message",
        "number": "number",
        "package": "shippingbox",
        "picture": "photo",
        "pull": "arrow.triangle.pull",
        "push": "arrow.up.circle",
        "python": "function",
        "read": "doc.text",
        "release": "tag",
        "script": "scroll",
        "search": "magnifyingglass",
        "server": "server.rack",
        "sound": "speaker.wave.2",
        "stop": "bolt.slash",
        "table": "tablecells",
        "test": "testtube.2",
        "threads": "bubble.left.and.bubble.right",
        "tidy": "wand.and.sparkles",
        "time": "clock",
        "trash": "trash",
        "wait": "hourglass",
        "web": "globe",
    ]
}

extension AgentCall {
    var symbol: String {
        sign.flatMap { CallSign.symbols[$0] } ?? PageMenuIcon.symbol(for: glyph) ?? "terminal"
    }
}
