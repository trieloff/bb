import Foundation

/// The sign from one moment to the next, without a view: which course it follows, where its drops are,
/// and whether anybody has to draw them.
struct SignPlay {
    /// What there is to know of the thread in view.
    struct Told: Equatable {
        /// Nil without one, or while it isn't read yet.
        var threadID: String?
        var news = SignCourse.News()
        /// How many keys were pressed in its message box so far. Never which.
        var keys = 0
        /// A talk goes on or begins, and has the sign to itself. It has to be the icon then.
        var isTaken = false
    }

    private(set) var course: SignCourse
    private(set) var drops: SignDrops
    private var told: Told
    private var last: Double
    /// Going home for a talk, it hurries, and is there after this time but for what nobody sees.
    private static let haste = 4.0
    static let wayHome = 0.15

    init(_ told: Told = Told(), at time: Double) {
        self.told = told
        course = Self.course(told, at: time)
        drops = SignDrops(at: course)
        last = time
    }

    private static func course(_ told: Told, at time: Double) -> SignCourse {
        SignCourse(told.isTaken ? .init() : told.news, at: time)
    }

    mutating func hear(_ next: Told, at time: Double) {
        let before = told
        told = next
        if next.threadID != before.threadID {
            // Another thread is as it is at once. Nothing glides over from the one before.
            course = Self.course(next, at: time)
            drops = SignDrops(at: course)
        } else if next.isTaken != before.isTaken {
            course = Self.course(next, at: time)
            drops.begin(course)
        } else if !next.isTaken {
            course.hear(next.news, at: time)
            // Several at once are one knock.
            if next.keys > before.keys { course.press(at: time) }
        }
        follow()
    }

    /// The state may change by itself, or the drops be on their way.
    mutating func step(to time: Double) {
        let past = min(0.1, max(0, time - last))
        last = max(last, time)
        course.step(to: time)
        drops.step(course, told.isTaken ? past * Self.haste : past)
    }

    /// It begins to move after it stood still for a while.
    mutating func wake(at time: Double) {
        last = time
        course.step(to: time)
        follow()
    }

    private mutating func follow() { drops.step(course, 0) }

    /// How many pictures a second it takes; 0 if the last one will do.
    var rate: Float { drops.isStill ? 0 : drops.isTurning ? 15 : 30 }

    /// Whether it's the icon, which is there as a picture.
    var isHome: Bool { course.doing == .rest && drops.isStill }

    /// When to look again, if it stands still.
    var next: Double? { course.next }
}
