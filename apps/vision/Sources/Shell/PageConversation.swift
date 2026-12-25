import SwiftUI

/// The place a page has for a thread's messages, as conversation.js reports
/// it, for the app to show them itself.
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
        /// How much of it at the bottom the message box takes, with what the
        /// page has around it.
        let footer: Double
        /// What of the page's lies over the messages, such as a dialog.
        let covers: [Frame]
        /// What the page paints behind it all, in 0...255.
        let color: [Double]?
    }

    /// Where the messages go in the web view.
    struct Place: Equatable {
        let frame: CGRect
        let footer: Double
        let covers: [CGRect]
    }

    private(set) var place: Place?
    /// How wide the app's own messages get, and what's free beside them.
    static let measure = 760.0
    static let margin = 20.0

    /// Where the app's own messages have their edges, for the message box to have
    /// the same. The page leaves room for a scroll bar and centers its box in the
    /// rest.
    var column: CGRect? {
        guard current != nil, let frame = place?.frame else { return nil }
        let width = min(Self.measure, frame.width - 2 * Self.margin)
        return CGRect(x: frame.midX - width / 2, y: frame.minY, width: width, height: frame.height)
    }

    private(set) var color: Color?
    /// The conversation the page shows; nil if the page has to show it.
    private(set) var current: Conversation?
    /// Whether the person wants the app's own.
    private(set) var isWanted: Bool

    /// Calls a function of conversation.js.
    @ObservationIgnored var page: ((_ function: String, _ arguments: [Any]) -> Void)?
    @ObservationIgnored var make: ((_ threadID: String) -> Conversation?)?
    /// The latest first. Going back to one shows it at once.
    @ObservationIgnored private var recent: [Conversation] = []
    @ObservationIgnored private var threadID: String?
    /// Whether the app shows what is still to be sent as well.
    @ObservationIgnored private var takesQueue = false
    /// A message a link leads to, in a thread that isn't here yet.
    @ObservationIgnored private var wanted: (threadID: String, message: Int)?
    @ObservationIgnored private var lastStir = ContinuousClock.now - .seconds(60)

    private static let kept = 5

    init(isWanted: Bool) { self.isWanted = isWanted }

    func receive(_ state: State?, scale: Double) {
        guard let state else {
            place = nil
            return
        }
        let place = Place(
            frame: state.frame.scaled(by: scale), footer: state.footer * scale,
            covers: state.covers.map { $0.scaled(by: scale) })
        if place != self.place { self.place = place }
        let color = state.color.flatMap { parts in
            parts.count == 3
                ? Color(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255) : nil
        }
        if color != self.color { self.color = color }
        guard state.threadID != threadID else { return }
        threadID = state.threadID
        choose()
    }

    func want(_ isWanted: Bool) {
        guard isWanted != self.isWanted else { return }
        self.isWanted = isWanted
        page?("take", [isWanted])
        choose()
    }

    /// Leaves the thread to the page, which can show it even so.
    func giveUp(on conversation: Conversation) {
        guard conversation === current else { return }
        recent.removeAll { $0 === conversation }
        current = nil
        page?("take", [false])
    }

    private func choose() {
        guard isWanted, let threadID else {
            current = nil
            return
        }
        if let known = recent.first(where: { $0.threadID == threadID }) {
            current = known
        } else {
            current = make?(threadID)
        }
        recent.removeAll { $0 === current }
        if let current { recent.insert(current, at: 0) }
        recent = Array(recent.prefix(Self.kept))
        find()
        page?("take", [current != nil])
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
        introduce()
    }

    /// Tells a page that has just loaded what it can't know yet.
    func introduce() { page?("takeQueue", [takesQueue]) }

    /// The page went away.
    func clear() {
        place = nil
        threadID = nil
    }

    /// The page only takes what it shows for read while the person is there.
    func stir() {
        guard .now - lastStir > .seconds(5) else { return }
        lastStir = .now
        page?("stir", [])
    }

    /// Whether a touch there is for the app's messages, not the page.
    func takes(_ point: CGPoint) -> Bool {
        guard current != nil, let place else { return false }
        var frame = place.frame
        frame.size.height -= place.footer
        return frame.contains(point) && !place.covers.contains { $0.contains(point) }
    }
}
