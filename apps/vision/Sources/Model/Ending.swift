import SwiftUI

/// What a thread that's done with is called, and its sign: settled where the Decisions
/// plugin is there, else archived as in bb.
enum Ending: Equatable, Sendable {
    case settled, archived

    var word: String { self == .settled ? "Settled" : "Archived" }
    var verb: String { self == .settled ? "Settle" : "Archive" }
    var undoing: String { self == .settled ? "Un-settle" : "Unarchive" }
    var symbol: String { self == .settled ? "checkmark" : "archivebox" }
    /// Of one thread, as a sentence.
    var sentence: String { "Thread is \(word.lowercased())" }
}

extension ThreadBoard {
    var ending: Ending { decisions == nil ? .archived : .settled }
}

extension PageNotices.Notice {
    /// The page only knows the archive.
    func told(_ ending: Ending) -> Self {
        guard ending == .settled else { return self }
        var notice = self
        switch title {
        case Ending.archived.sentence: notice.title = ending.sentence
        case "Thread archived", "Threads archived": notice.title = ending.word
        default: return self
        }
        if icon == "Archive" { notice.icon = "Check" }
        for index in actions.indices where actions[index].title == Ending.archived.undoing {
            notice.actions[index].title = ending.undoing
        }
        return notice
    }
}

/// Its sign and its word.
struct EndingLabel: View {
    let ending: Ending

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: ending.symbol).imageScale(.small).accessibilityHidden(true)
            Text(ending.word)
        }
    }
}
