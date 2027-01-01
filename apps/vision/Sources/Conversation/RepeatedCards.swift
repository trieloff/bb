import SwiftUI

/// Which pages of a conversation get no card, as the nearest cards before show them already.
/// It's worked out for all entries at once, whenever they change.
struct RepeatedCards {
    /// What a card is about, whichever address leads there.
    struct Subject: Hashable, Sendable {
        private let address: String

        init(_ url: URL) {
            if let pull = PullRequestLink(url), !pull.isOnlyPart {
                // GitHub doesn't tell capitals in names from small letters.
                address = pull.url.absoluteString.lowercased()
                return
            }
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
                address = url.absoluteString
                return
            }
            if parts.scheme?.lowercased() == "http" { parts.scheme = "https" }
            parts.host = parts.host?.lowercased()
            while parts.path.hasSuffix("/") { parts.path.removeLast() }
            address = parts.string ?? url.absoluteString
        }
    }

    struct Page: Equatable {
        let url: URL
        let subject: Subject

        init(_ url: URL) { (self.url, subject) = (url, Subject(url)) }
    }

    /// What an entry may show cards of.
    private enum Strip: Equatable {
        case pages([Page])
        /// A call has a card of its own, which always stays.
        case calls([AgentCall.ID])
    }

    private var strips: [String: Strip] = [:]
    /// What each call shows as large as a link's card, once that's known.
    private var shown: [AgentCall.ID: Subject] = [:]
    /// The pages of each entry as they were last gone through.
    private var before: [String: Set<URL>] = [:]
    /// The entries in view that would have other cards if they weren't.
    private(set) var held: Set<String> = []

    /// Takes in entries that changed, and answers whether that matters here.
    mutating func take(_ rows: [TimelineRow], pages: (MessageText) -> [URL]) -> Bool {
        var isChanged = false
        for row in rows {
            let strip = Self.strip(of: row, pages)
            if strips[row.id] != strip { (strips[row.id], isChanged) = (strip, true) }
        }
        return isChanged
    }

    /// A call shows a page by now. Answers whether that's new.
    mutating func take(_ url: URL, of call: AgentCall.ID) -> Bool {
        let subject = Subject(url)
        guard shown[call] != subject else { return false }
        shown[call] = subject
        return true
    }

    private static func strip(of row: TimelineRow, _ pages: (MessageText) -> [URL]) -> Strip? {
        let texts: [MessageText]
        switch row {
        case .message(let message): texts = [message.text]
        // Its links are only certain once it's written.
        case .answer(let answer): texts = answer.isLive ? [] : [answer.text]
        case .notice(let notice): texts = notice.isLetter ? [notice.text] : []
        case .mail(let mail): texts = mail.messages.map(\.text)
        case .run(let run): return run.calls.isEmpty ? nil : .calls(run.calls.map(\.id))
        case .activity, .fault, .divider: return nil
        }
        var known: Set<URL> = []
        let found = texts.flatMap(pages).filter { known.insert($0).inserted }
        return found.isEmpty ? nil : .pages(found.map(Page.init))
    }

    /// Goes through the entries in their order, and answers which pages each has no card for,
    /// if it has pages at all.
    ///
    /// - Parameters:
    ///   - isPlain: whether there's no preview for a page, and so no card.
    ///   - repeated: what an entry leaves out so far.
    ///   - visible: the entries in view, where nothing that shows may go or come.
    mutating func sort(
        _ order: [String], isPlain: (URL) -> Bool, repeated: (String) -> Set<URL>, visible: () -> Set<String>
    ) -> [String: Set<URL>] {
        var result: [String: Set<URL>] = [:]
        var pagesBefore: [String: Set<URL>] = [:]
        var nearest: Set<Subject> = []
        var seen: Set<String>?
        var kept: [String: Strip] = [:]
        held = []
        for id in order {
            guard let strip = strips[id] else { continue }
            kept[id] = strip
            guard case .pages(let pages) = strip else {
                if case .calls(let calls) = strip, !shown.isEmpty {
                    let subjects = Set(calls.compactMap { shown[$0] })
                    if !subjects.isEmpty { nearest = subjects }
                }
                continue
            }
            var (left, own): (Set<URL>, Set<Subject>) = ([], [])
            for page in pages where !isPlain(page.url) {
                var isRepeated = nearest.contains(page.subject) || own.contains(page.subject)
                if before[id]?.contains(page.url) == true, repeated(id).contains(page.url) != isRepeated {
                    seen = seen ?? visible()
                    if seen?.contains(id) == true {
                        isRepeated.toggle()
                        held.insert(id)
                    }
                }
                if isRepeated { left.insert(page.url) } else { own.insert(page.subject) }
            }
            if !own.isEmpty { nearest = own }
            result[id] = left
            pagesBefore[id] = Set(pages.map(\.url))
        }
        (strips, before) = (kept, pagesBefore)
        return result
    }
}

extension EnvironmentValues {
    /// The pages an entry leads to without a card, as the one before shows them.
    @Entry var repeatedPages: Set<URL> = []
}
