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
        /// What the page paints behind it all, in 0...255.
        let color: [Double]?
    }

    /// Where the page has its own messages, and what lies over them there.
    struct Place: Equatable {
        let frame: CGRect
        let covers: [CGRect]
    }

    /// Nil while the page isn't at a thread.
    private(set) var place: Place?
    private(set) var color: Color?
    /// The conversation on show; nil if the page has to show it.
    private(set) var current: Conversation?
    /// The threads the app couldn't load, which the page may be able to show.
    private var givenUp: Set<String> = []

    /// Calls a function of conversation.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    @ObservationIgnored var make: ((ThreadReference) -> Conversation?)?
    /// The latest first. Going back to one shows it at once.
    @ObservationIgnored private var recent: [Conversation] = []
    /// Whether the app shows what is still to be sent as well.
    @ObservationIgnored private var takesQueue = false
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
        let color = state.color.flatMap { parts in
            parts.count == 3
                ? Color(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255) : nil
        }
        if color != self.color { self.color = color }
    }

    /// The thread's conversation, unless it's one for the page to show.
    func of(_ thread: ThreadReference) -> Conversation? {
        guard !givenUp.contains(thread.threadID) else { return nil }
        if let known = recent.first(where: { $0.threadID == thread.threadID }) { return known }
        guard let conversation = make?(thread) else { return nil }
        recent.insert(conversation, at: 0)
        while recent.count > Self.kept, let last = recent.lastIndex(where: { $0 !== current }) {
            recent.remove(at: last)
        }
        return conversation
    }

    /// The person is at this thread now.
    func show(_ thread: ThreadReference) {
        // It's another try every time.
        if current?.threadID != thread.threadID { givenUp.remove(thread.threadID) }
        let next = of(thread)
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

    func takeQueue(_ isTaken: Bool) {
        guard isTaken != takesQueue else { return }
        takesQueue = isTaken
        page?("takeQueue", [takesQueue])
    }

    /// Tells a page that has just loaded what it can't know yet.
    func introduce() {
        page?("takeQueue", [takesQueue])
        page?("take", [current != nil])
    }

    /// The page went away.
    func clear() { place = nil }

    /// The page only takes what it shows for read while the person is there.
    func stir() {
        guard .now - lastStir > .seconds(5) else { return }
        lastStir = .now
        page?("stir", [])
    }

    /// What of the page's lies over the app's messages, `hasPanel` being its right
    /// panel beside its own.
    func covers(hasPanel: Bool) -> [CGRect] {
        guard current != nil, let place else { return [] }
        guard hasPanel else { return place.covers }
        let edge = place.frame.maxX
        return place.covers + [CGRect(x: edge, y: 0, width: 10_000, height: 10_000)]
    }
}
