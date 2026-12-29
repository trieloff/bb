import SwiftUI

/// The conversations of the window's threads, drawn by the app itself, and what
/// conversation.js reports of the page behind the one on show.
///
/// The page's own messages stay where they are, unseen. So whatever else the
/// page does with them, such as marking them read, goes on working.
@MainActor
@Observable
final class PageConversation {
    struct State: Decodable, Equatable, Sendable {
        /// In the page's pixels.
        struct Frame: Decodable, Equatable, Sendable {
            let x, y, width, height: Double

            func scaled(by scale: Double) -> CGRect {
                CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
            }
        }
        let threadID: String
        let frame: Frame
        /// What of the page's lies over the messages, such as a dialog.
        let covers: [Frame]
    }

    /// Where the page has its own messages, and what lies over them there.
    struct Place: Equatable {
        let frame: CGRect
        let covers: [CGRect]
    }

    /// Nil while the page isn't at a thread.
    private(set) var place: Place?
    /// The conversation on show; nil if the page has to show it.
    private(set) var current: Conversation?
    /// The threads the app couldn't load, which the page may be able to show.
    private var givenUp: Set<String> = []

    /// Calls a function of conversation.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    @ObservationIgnored var make: ((ThreadReference) -> Conversation?)?
    /// The latest first. Going back to one shows it at once.
    @ObservationIgnored private var recent: [Conversation] = []
    /// Those that were read before the person came to them.
    @ObservationIgnored private var ahead: [Conversation] = []
    /// Those whose messages are laid out, seen or not. Empty where only the one on show is.
    private(set) var staged: [Conversation] = []
    /// Whether the messages on show move under the person's hand.
    @ObservationIgnored var isScrolling = false
    /// When the person last typed.
    @ObservationIgnored var typedAt = ContinuousClock.now - .seconds(60)
    /// Whether nothing the person does would have to wait for something else now.
    var isIdle: Bool {
        !isScrolling && current?.phase != .loading && .now - typedAt > .milliseconds(500)
    }
    /// A message a link leads to, in a thread that isn't here yet.
    @ObservationIgnored private var wanted: (threadID: String, message: Int)?
    @ObservationIgnored private var lastStir = ContinuousClock.now - .seconds(60)

    private static let kept = 5

    func receive(_ state: State?, scale: Double) {
        guard let state else {
            place = nil
            return
        }
        let place = Place(
            frame: state.frame.scaled(by: scale), covers: state.covers.map { $0.scaled(by: scale) })
        if place != self.place { self.place = place }
    }

    /// The thread's conversation, unless it's one for the page to show.
    func of(_ thread: ThreadReference) -> Conversation? {
        guard !givenUp.contains(thread.threadID) else { return nil }
        if let known = recent.first(where: { $0.threadID == thread.threadID }) { return known }
        guard let conversation = readied(thread.threadID) ?? make?(thread) else { return nil }
        ahead.removeAll { $0 === conversation }
        recent.insert(conversation, at: 0)
        while recent.count > Self.kept, let last = recent.lastIndex(where: { $0 !== current }) {
            recent.remove(at: last)
        }
        return conversation
    }

    // MARK: - Ahead of the person

    /// The thread's conversation, for somebody to read it before the person comes.
    func ready(_ thread: ThreadReference) -> Conversation? {
        guard !givenUp.contains(thread.threadID) else { return nil }
        if let known = known(thread.threadID) ?? readied(thread.threadID) { return known }
        guard let conversation = make?(thread) else { return nil }
        ahead.append(conversation)
        return conversation
    }

    func readied(_ threadID: String) -> Conversation? { ahead.first { $0.threadID == threadID } }

    /// Lets go of what was read ahead of anything else.
    func keepAhead(_ threadIDs: Set<String>) {
        ahead.removeAll { !threadIDs.contains($0.threadID) }
    }

    /// Has these laid out ahead, besides the one on show.
    func stage(_ threadIDs: [String]) {
        let wanted = threadIDs.compactMap { known($0) ?? readied($0) }
        // Another place among them means nothing.
        var next = staged.filter { one in one === current || wanted.contains { $0 === one } }
        next += wanted.filter { one in !next.contains { $0 === one } }
        for one in next where !one.isFollowed && one !== current && !one.waits { one.waits = true }
        if next.map(\.identity) != staged.map(\.identity) { staged = next }
    }

    func onStage(with conversation: Conversation) -> [Conversation] {
        staged.contains { $0 === conversation } ? staged : staged + [conversation]
    }

    /// Those the person was at, the last one first.
    var visited: [String] { recent.map(\.threadID) }

    /// Gives back all but the one on show, as the system needs the memory.
    func letGo() {
        ahead = []
        staged.removeAll { $0 !== current }
        recent.removeAll { $0 !== current && !$0.isFollowed }
    }

    // MARK: - On show

    /// The person is at this thread now.
    func show(_ thread: ThreadReference) {
        isScrolling = false
        // It's another try every time.
        if current?.threadID != thread.threadID { givenUp.remove(thread.threadID) }
        let next = of(thread)
        if let next, next.waits { next.waits = false }
        if let current, current !== next, staged.contains(where: { $0 === current }) { current.waits = true }
        // It stays as it is for when the person comes back.
        if let next, !staged.isEmpty, !staged.contains(where: { $0 === next }) { staged.append(next) }
        if next !== current { current = next }
        if let next, let index = recent.firstIndex(where: { $0 === next }), index > 0 {
            recent.insert(recent.remove(at: index), at: 0)
        }
        find()
        page?("take", [next != nil])
    }

    /// Leaves the thread to the page, which can show it even so.
    func giveUp(on conversation: Conversation) {
        givenUp.insert(conversation.threadID)
        recent.removeAll { $0 === conversation }
        staged.removeAll { $0 === conversation }
        guard conversation === current else { return }
        current = nil
        page?("take", [false])
    }

    /// Goes to a message once its thread is here.
    func find(_ message: Int, in threadID: String) {
        wanted = (threadID, message)
        find()
    }

    private func find() {
        guard let wanted, let current, current.threadID == wanted.threadID else { return }
        self.wanted = nil
        current.find(wanted.message)
    }

    /// Tells a page that has just loaded what it can't know yet.
    func introduce() { page?("take", [current != nil]) }

    /// The same conversation, if it's here already.
    func known(_ threadID: String) -> Conversation? { recent.first { $0.threadID == threadID } }

    /// The page went away.
    func clear() { place = nil }

    /// The page only takes what it shows for read while the person is there.
    func stir() {
        guard .now - lastStir > .seconds(5) else { return }
        lastStir = .now
        page?("stir", [])
    }

    /// What of the page's lies over the app's messages.
    var covers: [CGRect] { current == nil ? [] : place?.covers ?? [] }
}
