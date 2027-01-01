/// The words for how things stand, each written once: for the app, what's outside of it,
/// and VoiceOver.
enum Word {
    /// One thread.
    static let working = "Working"
    /// Several, or a list of them.
    static let atWork = "At work"
    static let unread = "Unread"
    static let sending = "Sending"
    /// The small things only the person can do.
    static let forYou = "For you"
    /// The app, and the voice one talks with. bb is the server. The full name is for the App
    /// Store, Siri and the car.
    static let app = "DoubbleV"
    static let openApp = "Open \(app) on your iPhone"
    /// Whoever works for a thread: those it started, and sub-agents inside of it.
    static let workers = "Workers"
    /// Where nothing waits at all.
    static let nothing = "Nothing for you"

    /// "3 at work"
    static func atWork(_ count: Int) -> String { count == 0 ? "Nobody at work" : "\(count) at work" }

    /// "For you 3"
    static func forYou(_ count: Int) -> String { count > 0 ? "\(forYou) \(count)" : forYou }

    /// "3 workers"
    static func workers(_ count: Int) -> String { count == 1 ? "1 worker" : "\(count) workers" }

    /// "3 waiting", whatever they are.
    static func waiting(_ count: Int) -> String { "\(count) waiting" }

    /// What a card of decisions has: "2 questions", "1 next step", "For you 3".
    static func parts(questions: Int, steps: Int, loose: Int) -> [String] {
        var parts: [String] = []
        if questions > 0 { parts.append(questions == 1 ? "1 question" : "\(questions) questions") }
        if steps > 0 { parts.append(steps == 1 ? "1 next step" : "\(steps) next steps") }
        if loose > 0 { parts.append(forYou(loose)) }
        return parts
    }
}
