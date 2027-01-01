import Observation
import SwiftUI
import UIKit

/// Which entries of a conversation are made. What's far from view is no more than the room
/// it had.
///
/// With every step of a scroll SwiftUI goes through all that's in the scroll view, seen or
/// not, and in a long thread that takes longer than a frame. A `LazyVStack` guesses at the
/// room of what it hasn't made, and moves what one reads as it finds out.
@MainActor
final class RowSight {
    @MainActor
    @Observable
    final class Place {
        @ObservationIgnored fileprivate(set) var isMade: Bool {
            didSet { if isMade { isGuess = false } }
        }
        /// Whether nobody has seen yet how high it is.
        @ObservationIgnored fileprivate var isGuess: Bool
        /// Whether it's made as the thread opens. Made again later it isn't.
        @ObservationIgnored fileprivate(set) var isFirst: Bool
        /// Whether it was made while the person scrolled. What takes long in it comes a step
        /// later then.
        @ObservationIgnored fileprivate(set) var isHurried = false
        /// The room it has in the thread: its height when that was last looked at, or a guess.
        @ObservationIgnored fileprivate(set) var height: Double?
        /// The height it turned out to have, while it still has the room it was given before.
        @ObservationIgnored fileprivate var found: Double? {
            didSet { if found != nil { (lastFound, looks) = (CACurrentMediaTime(), 0) } }
        }
        /// When that was. Something long only folds once it's laid out.
        @ObservationIgnored fileprivate var lastFound = 0.0
        /// How often it was looked at since. On a busy device time goes by with nothing laid out.
        @ObservationIgnored fileprivate var looks = 0
        /// That room, while it's made but far from view. What's learned there changes the
        /// length of the thread, which one sees by the scroll bar, so it waits for a better
        /// moment.
        @ObservationIgnored fileprivate(set) var room: Double?
        /// Until when what it grows by goes up, as it comes into view above what was read.
        @ObservationIgnored fileprivate var growsUpUntil = 0.0
        /// Whether what's in its strips is made, too. Its height doesn't depend on that, which is all
        /// one wants to know of what's far.
        fileprivate(set) var isWhole = true
        /// Where all of it is, for what's in it.
        fileprivate(set) var nearness = Nearness.far
        /// The view it has to itself, if it does.
        @ObservationIgnored weak var stand: (any RowStand)?
        @ObservationIgnored private var holders: Set<UUID> = []
        /// Those of them with something the person wrote.
        @ObservationIgnored private var written: Set<UUID> = []

        fileprivate init(height: Double?, isGuess: Bool, isFirst: Bool) {
            isMade = height == nil
            self.isFirst = isFirst
            self.isGuess = isGuess
            self.height = height
        }

        fileprivate func make(isHurried: Bool = false, keepsRoom: Bool = false, isWhole: Bool = true) {
            self.isHurried = isHurried
            if self.isWhole != isWhole { self.isWhole = isWhole }
            if !isMade { isFirst = false }
            room = keepsRoom ? height : nil
            if !keepsRoom { found = nil }
            isMade = true
        }

        fileprivate var isHeld: Bool { !holders.isEmpty }
        fileprivate var hasWriting: Bool { !written.isEmpty }

        /// Has it stay, for what in it would be lost.
        func hold(_ holder: UUID, _ isHeld: Bool, hasWriting: Bool = false) {
            if isHeld { holders.insert(holder) } else { holders.remove(holder) }
            if isHeld, hasWriting { written.insert(holder) } else { written.remove(holder) }
        }

        /// Takes the view it has to itself out of the window if it's far and `mayGo`, and says whether it did.
        fileprivate func note(_ nearness: Nearness, _ distance: Double, mayGo: Bool) -> Bool {
            if self.nearness != nearness { self.nearness = nearness }
            guard let stand else { return false }
            if distance <= Reach.shown || isHeld {
                stand.stand(near: true)
            } else if distance > Reach.hidden, mayGo, stand.isShown {
                stand.stand(near: false)
                return !stand.isShown
            }
            return false
        }
    }

    /// How far from view things happen, in screens. An entry takes longer to make than a
    /// frame lasts, so most of them are made ahead, while nothing moves.
    private enum Reach {
        static let now = 0.5
        static let moving = 1.0
        static let opening = 4.0
        /// As far as a few quick flicks go.
        static let resting = 8.0
        static let far = 12.0
        /// To let go of something takes its time, too.
        static let farMoving = 20.0
        /// From where on older entries are asked for, which takes about half a second.
        static let older = 6.0
        /// Of a thread that waits behind the one on show.
        static let waiting = 0.5
        static let farWaiting = 2.0
        /// At once in the first moment of a thread, which has all that shows by then.
        static let first = 0.05
        /// Up to where one with a view to itself is in the window, and from where it isn't.
        static let shown = 1.0
        static let hidden = 1.5
        /// From the end up, what stays made wherever the person is, as the way there takes no
        /// time. It rushes past the last screen and comes from the one above.
        static let end = ScrollKeeper.run + 1.75
    }

    /// The room above the first entry: the edge of the content, and the sign for older ones.
    static let edge = 16.0
    static let older = 32.0
    private static let frame = 0.008
    /// The pause between two entries made ahead. Each takes longer than a frame, and a touch would
    /// have to wait for all of them.
    private static let pause = 1.0 / 60
    /// The same in a thread nobody is at, for others to get their turn.
    private static let turn = 0.03
    /// How long a thread counts as new on show.
    private static let opening = 0.15
    /// How long after that most of what's made ahead waits. Who only looks in needs none of it.
    private static let settling = 3.0
    /// How long it stands still before it counts as resting.
    private static let calm = 0.15
    /// How many go out of the window in one step of a scroll. After a rest all of those made
    /// ahead would.
    private static let leaving = 2
    /// How often it's looked at in that time at least, before its height counts.
    private static let looks = 4
    /// How long after a scroll the system's bar is gone: a second, and its fading.
    private static let barTime = 1.5
    static let untilBarIsGone = Duration.seconds(barTime)

    weak var conversation: Conversation?
    /// Whether the person is on the way to the end, where all is made. The rest can wait until then.
    var isRushing = false
    /// Whether the thread is made ready behind the one on show.
    private(set) var isWaiting = false
    private var opened = 0.0
    /// Whether nothing the person does would have to wait.
    var isIdle: () -> Bool = { true }

    /// Whether anyone is at the thread. Whoever comes finds what shows, made or not.
    func wait(_ isWaiting: Bool) {
        self.isWaiting = isWaiting
        opened = 0
        if let scroll { look(at: scroll) }
    }

    /// Something above what the person looks at is higher than it was, or less high, for
    /// `takeGrowthAbove` once that's laid out.
    var onGrowthAbove: () -> Void = {}
    /// Which entries are made and how much room each has, as counts of how often that changed.
    /// The view reads only this: in a scroll SwiftUI goes through the whole thread at once for
    /// each change it's told of, so all of a step is one.
    struct Step: Equatable {
        fileprivate(set) var makings = 0
        /// How often entries got the room they need, all at once.
        fileprivate(set) var settlings = 0
    }
    @MainActor
    @Observable
    final class Steps { fileprivate(set) var last = Step() }
    let steps = Steps()
    private var step = Step()
    private func publish() { if steps.last != step { steps.last = step } }
    /// How much that adds above what the person looks at, until the thread has its new length.
    private var growthAbove = 0.0
    /// The same of entries that are laid out with their new height already.
    private var gainAbove = 0.0
    /// The same for all of the thread. If that's nothing, nobody will ask.
    private var growth = 0.0
    private var ruler: RowRuler?
    /// Whether the rooms are still those for another width or size of text.
    private var isOutgrown = false
    /// What's free above that for the header. A thread may only get it later.
    private var free: Double? { didSet { measured = nil } }
    var room: Double { free ?? 0 }
    private var places: [Conversation.Entry.ID: Place] = [:] { didSet { measured = nil } }
    private weak var scroll: UIScrollView?
    private var lastMove = 0.0
    /// The top of what showed when it was last looked at.
    private var lastTop: Double?
    /// The same, but only by the person's own doing.
    private var lastScroll = 0.0
    /// When one was last made ahead or laid out.
    private var lastMaking = 0.0
    /// How much room earlier entries take that came in, or took that went, until that's laid out.
    private var rise = 0.0 { didSet { if rise == 0 { risenSince = nil } } }
    private var risenSince: Double?
    /// How long that takes at most.
    private static let layout = 1.0
    /// Whether the person scrolls and comes near the first entry.
    @MainActor
    @Observable
    final class Start { fileprivate(set) var isNear = false }
    let start = Start()
    private var next: (time: Double, task: Task<Void, Never>)?

    /// What came in as an older entry has a guess for its height, as has what's far from view
    /// when the thread opens. What's new is made at once.
    func place(of entry: Conversation.Entry, isGuess: Bool = false, isFirst: Bool = false) -> Place {
        if let place = places[entry.id] { return place }
        let expected = isGuess ? expected(entry) : nil
        let place = Place(height: expected?.height, isGuess: expected?.isKnown == false, isFirst: isFirst)
        places[entry.id] = place
        return place
    }

    /// How wide the column is and how large the text.
    func fit(_ setting: RowRuler.Setting) {
        guard ruler?.setting != setting else { return }
        isOutgrown = ruler != nil
        let ruler = RowRuler(setting)
        ruler.hasCards = { [weak conversation] text, repeated in
            guard let conversation else { return false }
            let links = conversation.session.links
            return links.cards(for: text, on: conversation.session.profile.serverURL)
                .contains { links.answers[$0] != LinkPreviews.Answer.none && !repeated.contains($0) }
        }
        self.ruler = ruler
        if isOutgrown { look(in: Self.calm) }
    }

    private func key(_ entry: Conversation.Entry, _ ruler: RowRuler) -> RowHeights.Key {
        .init(thread: conversation?.threadID ?? "", entry: entry.id, setting: ruler.setting)
    }

    private func guess(_ entry: Conversation.Entry, _ ruler: RowRuler) -> Double {
        ruler.height(of: entry.row, repeated: entry.repeatedPages)
    }

    /// The height it had last time, or a guess.
    func expected(_ entry: Conversation.Entry) -> (height: Double, isKnown: Bool) {
        guard let ruler else { return (0, false) }
        let guess = guess(entry, ruler)
        let known = RowHeights.height(key(entry, ruler), guess: guess)
        return (known ?? guess, known != nil)
    }

    private func remember(_ height: Double, of entry: Conversation.Entry, _ place: Place) {
        // What the person opened in it will be closed again.
        guard let ruler, !place.isHeld else { return }
        RowHeights.remember(height, key(entry, ruler), guess: guess(entry, ruler))
    }

    /// The entries to make first in a thread that opens: those at its end, or around the one it
    /// leads to. All of a long one would take a second.
    static func first(
        of entries: [Conversation.Entry], at aim: Conversation.Entry.ID?, in height: Double,
        high: (Conversation.Entry) -> Double
    ) -> Range<Int> {
        guard !entries.isEmpty else { return 0..<0 }
        let aimed = aim.flatMap { id in entries.firstIndex { $0.id == id } }
        // With room for what's less high than guessed.
        let most = height * 1.15
        var end = entries.count
        var room = 0.0
        if let aimed {
            end = aimed
            while end < entries.count, end == aimed || room < most {
                room += high(entries[end])
                end += 1
            }
            // A bit of what's above it shows, or more if it's near the end.
            room = min(room, most - height / 2)
        }
        var start = aimed ?? entries.count
        while start > 0, room < most {
            start -= 1
            room += high(entries[start])
        }
        return start..<end
    }

    /// The entries that are made, each with the room of those before it that aren't, and the room
    /// after the last. Only these have views: SwiftUI goes through each with every step of a
    /// scroll, even if it's no more than room.
    func made(of entries: [Conversation.Entry]) -> (rows: [(index: Int, before: Double)], after: Double) {
        var rows: [(index: Int, before: Double)] = []
        var room = 0.0
        for (index, entry) in entries.enumerated() {
            let place = place(of: entry)
            if place.isMade {
                rows.append((index, room))
                room = 0
            } else {
                let gap = index > 0 ? entry.row.gap(after: entries[index - 1].row) : 0
                room += gap + (place.height ?? 0)
            }
        }
        return (rows, room)
    }

    func knows(_ entry: Conversation.Entry) -> Bool { places[entry.id] != nil }

    /// Whether the person wrote something into an entry, which would be lost with it.
    var hasWriting: Bool { places.values.contains(where: \.hasWriting) }

    /// To learn where it is, wherever that is.
    func make(_ id: Conversation.Entry.ID) {
        guard let place = places[id] else { return }
        place.make()
        step.makings += 1
        publish()
    }

    /// The entries that are left of those it knows.
    func forget(but entries: [Conversation.Entry]) {
        let kept = Set(entries.map(\.id))
        places = places.filter { kept.contains($0.key) }
    }

    private struct Row {
        let id: Conversation.Entry.ID
        let place: Place
        let top, bottom: Double

        /// How many screens away it is.
        func distance(from seen: CGRect) -> Double {
            max(0, top - seen.maxY, seen.minY - bottom) / seen.height
        }

        func nearness(to seen: CGRect) -> Nearness {
            distance(from: seen) >= 1 ? .far : bottom < seen.minY ? .above : .near
        }
    }

    /// Where they were found to be, until something has another height or others come.
    private var measured: (rows: [Row], revision: Int)? {
        didSet { if let measured { before = measured.rows } }
    }
    private var before: [Row] = []
    /// How often all of them were gone through for that.
    private(set) var measurings = 0

    /// Where the entries are, by how high they are.
    private var rows: [Row] {
        guard let conversation else { return [] }
        if let measured, measured.revision == conversation.revision { return measured.rows }
        measurings += 1
        var y = Self.edge + room + (conversation.hasOlder ? Self.older : 0)
        var previous: TimelineRow?
        let rows = conversation.entries.compactMap { entry -> Row? in
            let row = entry.row
            guard let place = places[entry.id] else { return nil }
            let top = y + (previous.map(row.gap(after:)) ?? 0)
            previous = row
            y = top + (place.height ?? 0)
            return Row(id: entry.id, place: place, top: top, bottom: y)
        }
        rise += Self.rise(from: before, to: rows)
        measured = (rows, conversation.revision)
        return rows
    }

    /// How much further down entries are as earlier ones came in, or went.
    private static func rise(from before: [Row], to rows: [Row]) -> Double {
        guard let first = before.first, let now = rows.first, first.id != now.id else { return 0 }
        if let same = rows.first(where: { $0.id == first.id }) { return same.top - first.top }
        return before.first { $0.id == now.id }.map { now.top - $0.top } ?? 0
    }

    /// The same once the content has that much more room, which may be that of others at first.
    func takeRise(in growth: Double) -> Double {
        _ = rows
        guard rise != 0, growth / rise > 0.5 else { return 0 }
        defer { rise = 0 }
        return rise
    }

    /// The entry at a height of the thread, and how much of it is above that.
    func entry(at y: Double) -> (id: Conversation.Entry.ID, depth: Double)? {
        guard let row = rows.first(where: { $0.bottom > y }) else { return nil }
        return (row.id, max(0, y - row.top) / (row.bottom - row.top))
    }

    /// What shows, by how high the entries are now, although that may not be laid out yet.
    private func seen(in scroll: UIScrollView) -> CGRect { scroll.bounds.offsetBy(dx: 0, dy: growthAbove + gainAbove) }

    /// Whether what the person looks at goes down as this one grows. In a large step it may show
    /// before its height is known.
    private func isAbove(_ bottom: Double, _ place: Place, _ seen: CGRect) -> Bool {
        bottom <= seen.minY + 1 || CACurrentMediaTime() < place.growsUpUntil
    }

    /// An entry was laid out.
    func note(_ entry: Conversation.Entry, height: Double) {
        let place = place(of: entry)
        remember(height, of: entry, place)
        lastMaking = CACurrentMediaTime()
        if place.room != nil {
            place.found = height
            return look(in: Self.frame)
        }
        let before = place.height
        guard before != height else { return }
        let bottom = before == nil ? nil : rows.first { $0.id == entry.id }?.bottom
        place.height = height
        measured = nil
        if let before, let bottom, let scroll, isAbove(bottom, place, seen(in: scroll)) {
            gain(height - before)
        }
        look(in: Self.frame)
    }

    /// The room for the header was laid out.
    func note(room height: Double) {
        let before = free
        guard before != height else { return }
        free = height
        if let before, let scroll, Self.edge + before <= scroll.bounds.minY + 1 {
            gain(height - before)
        }
        look(in: Self.frame)
    }

    /// Many entries may be laid out in one step, and to move on for each would have SwiftUI go
    /// through the thread as often.
    private func gain(_ height: Double) {
        gainAbove += height
        onGrowthAbove()
    }

    /// The person moves, or what they look at does.
    func moved(_ scroll: UIScrollView, byPerson isScroll: Bool) {
        lastMove = CACurrentMediaTime()
        if isScroll { lastScroll = lastMove }
        look(at: scroll)
    }

    /// Gives them the room they turned out to need, all in one step.
    private func settle(_ rows: [Row], in seen: CGRect) {
        var isChanged = false
        for row in rows {
            guard let found = row.place.found else { continue }
            let growth = found - (row.place.height ?? 0)
            if isAbove(row.bottom, row.place, seen) { growthAbove += growth }
            // Without its room it may grow, which the view has to hear even if it's as high as guessed.
            isChanged = isChanged || growth != 0 || row.place.room != nil
            self.growth += growth
            row.place.height = found
            row.place.found = nil
            row.place.room = nil
        }
        measured = nil
        if isChanged { step.settlings += 1 }
    }

    /// To go along with it in the same step as the thread gets its new length: one sooner or
    /// later, and the words would jump.
    func takeGrowthAbove() -> Double {
        defer { (growthAbove, growth) = (0, 0) }
        return growthAbove + takeGainAbove()
    }

    /// The part of it that's laid out already.
    func takeGainAbove() -> Double {
        defer { gainAbove = 0 }
        return gainAbove
    }

    /// The new rooms are laid out.
    func hasSettled() {
        if growthAbove != 0, abs(growth) < 0.01 {
            let above = growthAbove
            (growthAbove, growth) = (0, 0)
            gain(above)
        }
        look(in: Self.frame)
    }

    /// Guesses again in another width or size of text, for all but those that are made.
    private func refit(in seen: CGRect) {
        isOutgrown = false
        guess(in: seen) { _ in true }
        publish()
        look(in: Self.frame)
    }

    private func guess(in seen: CGRect, _ isMeant: (Conversation.Entry.ID) -> Bool) {
        guard let conversation else { return }
        for entry in conversation.entries where isMeant(entry.id) {
            guard let place = places[entry.id], !place.isMade else { continue }
            let (height, isKnown) = expected(entry)
            (place.found, place.isGuess) = (height, !isKnown)
        }
        settle(rows.filter { !$0.place.isMade }, in: seen)
    }

    // MARK: - Cards that come and go

    /// The entries that have other cards since they were guessed.
    private var outdated: Set<Conversation.Entry.ID> = []

    func guessAgain(_ entries: Set<Conversation.Entry.ID>) {
        outdated.formUnion(entries)
        look(in: Self.frame)
    }

    /// Those that show right now.
    var visible: Set<Conversation.Entry.ID> {
        guard !isWaiting, let scroll, scroll.window != nil else { return [] }
        let seen = seen(in: scroll)
        return Set(rows.filter { $0.distance(from: seen) == 0 }.map(\.id))
    }

    /// What kept its cards only as it was in view may have others once it isn't, and once the
    /// system's bar is gone.
    private func changeCards(_ rows: [Row], in seen: CGRect) {
        guard let conversation else { return }
        let held = conversation.heldCards
        if !held.isEmpty, rows.contains(where: { held.contains($0.id) && $0.distance(from: seen) > 0 }) {
            let rest = lastScroll + Self.barTime - CACurrentMediaTime()
            if rest > 0 { look(in: rest) } else { conversation.sortCards() }
        }
        guard !outdated.isEmpty else { return }
        guess(in: seen, outdated.contains)
        outdated = []
    }

    /// Makes what comes into view, and lets go of what's far. All but what shows is done bit
    /// by bit, for no step of a scroll to wait for it.
    func look(at scroll: UIScrollView) {
        self.scroll = scroll
        let seen = seen(in: scroll)
        guard seen.height > 0 else { return }
        let before = lastTop.flatMap { seen.minY < $0 && $0 < seen.maxY ? $0 : nil }
        lastTop = seen.minY
        if isWaiting, !isIdle() { return look(in: Self.calm) }
        let isNear = lastScroll > 0 && seen.minY < Reach.older * seen.height
        if start.isNear != isNear { start.isNear = isNear }
        let rows = rows
        guard !rows.isEmpty else { return }
        if opened == 0 { opened = CACurrentMediaTime() }
        let isMoving = scroll.isTracking || CACurrentMediaTime() - lastMove < Self.calm
        if isOutgrown {
            if isMoving { look(in: Self.calm) } else { return refit(in: seen) }
        }
        let isNew = CACurrentMediaTime() - opened < Self.opening
        let settling = lastScroll > 0 ? 0 : opened + Self.settling - CACurrentMediaTime()
        let now = isWaiting ? -1 : isNew ? Reach.first : Reach.now
        let (soon, far) =
            isWaiting ? (Reach.waiting, Reach.farWaiting)
            : isMoving ? (Reach.moving, Reach.farMoving)
            : (settling > 0 ? Reach.opening : Reach.resting, Reach.far)
        // Until earlier ones are laid out, everything is known to be further down than it shows.
        if rise != 0 {
            let since = risenSince ?? CACurrentMediaTime()
            risenSince = since
            if CACurrentMediaTime() - since < Self.layout { return look(in: Self.frame) }
            rise = 0
        }
        // Whatever this step makes, settles or lets go of is one change.
        defer { publish() }
        if isMoving { if !outdated.isEmpty { look(in: Self.calm) } } else { changeCards(rows, in: seen) }
        var nearest: (distance: Double, place: Place)?
        var farthest: (distance: Double, place: Place)?
        var unknown: (distance: Double, place: Place)?
        var close: [Row] = []
        var gone = 0
        var isJoined = false
        let end = (rows.last?.bottom ?? 0) - Reach.end * seen.height
        for row in rows {
            if row.place.found != nil { row.place.looks += 1 }
            let distance = row.distance(from: seen)
            if let before, distance <= now, row.bottom <= before + 1, !row.place.isMade || row.place.room != nil {
                row.place.growsUpUntil = CACurrentMediaTime() + Self.calm
            }
            if row.place.isMade {
                let isEnd = row.bottom >= end && !isWaiting
                let mayGo = isMoving ? gone < Self.leaving : !isEnd
                // While nothing moves, what's at the end comes into the window: all at once as the
                // person goes there would take several frames.
                if isEnd, !isMoving, !isJoined, let stand = row.place.stand, !stand.isShown {
                    stand.stand(near: true)
                    isJoined = true
                }
                if row.place.note(row.nearness(to: seen), distance, mayGo: mayGo) { gone += 1 }
                let isKnown =
                    row.place.room == nil
                    ? row.place.height != nil
                    : row.place.found != nil && row.place.looks >= Self.looks
                        && CACurrentMediaTime() - row.place.lastFound > Self.calm
                if distance > far, distance > farthest?.distance ?? 0, isKnown, !row.place.isHeld, !isEnd {
                    farthest = (distance, row.place)
                }
                if row.place.found != nil, distance <= Reach.now { close.append(row) }
                if !row.place.isWhole, distance <= soon || isEnd, distance < nearest?.distance ?? .infinity {
                    nearest = (distance, row.place)
                }
            } else if distance <= now {
                row.place.make(isHurried: isMoving)
                step.makings += 1
            } else if !isMoving, !isWaiting, row.bottom >= end, nearest == nil {
                nearest = (distance, row.place)
            } else if distance <= soon, distance < nearest?.distance ?? .infinity {
                nearest = (distance, row.place)
            } else if row.place.isGuess, distance < unknown?.distance ?? .infinity {
                unknown = (distance, row.place)
            }
        }
        if isJoined { look(in: Self.pause) }
        if !close.isEmpty { settle(close, in: seen) }
        // If nothing else is left to do: once those just made may go out of the window, and once
        // it's time for the rest.
        let stood = lastMaking + Duration.standFirst / .seconds(1) + Self.calm - CACurrentMediaTime()
        let pending = [stood, settling].filter { $0 > 0 }.min()
        defer { if let pending, !isMoving, next == nil { look(in: pending) } }
        // What doesn't show waits until all that does is on the screen.
        if isNew || isRushing { return look(in: Self.calm) }
        let rest = lastMaking + Self.pause - CACurrentMediaTime()
        if rest > 0, nearest != nil || !isMoving && unknown != nil { return look(in: rest) }
        if nearest != nil { lastMaking = CACurrentMediaTime() }
        if let place = nearest?.place, place.isMade {
            place.stand?.standAnew()
            place.isWhole = true
        } else {
            nearest?.place.make(isHurried: isMoving, keepsRoom: !isWaiting)
        }
        farthest?.place.isMade = false
        if nearest != nil || farthest != nil {
            step.makings += 1
            look(in: isWaiting ? Self.turn : Self.frame)
        } else if isMoving {
            look(in: Self.calm)
        } else if let unknown, !isWaiting {
            // Once it's known how high each is, nothing moves any more wherever the person goes.
            let isIdle = isIdle()
            if isIdle {
                unknown.place.make(keepsRoom: true, isWhole: false)
                step.makings += 1
            }
            look(in: isIdle ? Self.turn : Self.calm)
        } else if let last = rows.compactMap({ $0.place.found == nil ? nil : $0.place.lastFound }).max() {
            let rest = max(lastScroll + Self.barTime, last + Self.calm) - CACurrentMediaTime()
            let isEarly = rows.contains { $0.place.found != nil && $0.place.looks < Self.looks }
            if isWaiting || rest <= 0 && !isEarly { settle(rows, in: seen) } else { look(in: max(rest, Self.turn)) }
        }
    }

    private func look(in time: Double) {
        let due = CACurrentMediaTime() + time
        if let next, next.time <= due { return }
        next?.task.cancel()
        let task = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(time))) != nil, let self else { return }
            next = nil
            if let scroll { look(at: scroll) }
        }
        next = (due, task)
    }
}

/// The view an entry has to itself.
@MainActor
protocol RowStand: AnyObject {
    /// Whether what's in it is in the window.
    var isShown: Bool { get }
    /// Has it in the window for as long as when it was made, as nothing is made outside of one.
    func standAnew()
    /// It needn't be in the window while it's far.
    func stand(near isNear: Bool)
}

extension EnvironmentValues {
    /// The entry something is in.
    @Entry var rowPlace: RowSight.Place?
}

extension View {
    /// Has the entry this is in stay made while it's so, however far it is.
    /// What the person wrote also keeps older entries from being let go of altogether.
    func holdsRow(_ isOn: Bool, hasWriting: Bool = false) -> some View {
        modifier(HoldsRow(isOn: isOn, hasWriting: hasWriting))
    }
}

private struct HoldsRow: ViewModifier {
    @Environment(\.rowPlace) private var place
    let isOn: Bool
    let hasWriting: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isOn, initial: true) { _, isOn in place?.hold(id, isOn, hasWriting: hasWriting) }
            .onDisappear { place?.hold(id, false) }
    }
}

/// The room for something that isn't there, or as much as it takes itself. A clear colour in
/// its place would have to be told of every step of a scroll.
struct Room: Layout {
    var width: Double?
    /// Nil for what's in it to say.
    var height: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = subviews.first?.sizeThatFits(within(proposal)) ?? .zero
        return CGSize(width: width ?? own.width, height: height ?? own.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: within(proposal))
    }

    /// What's in a room of another height still has its own.
    private func within(_ proposal: ProposedViewSize) -> ProposedViewSize {
        .init(width: width.map { CGFloat($0) } ?? proposal.width, height: height == nil ? proposal.height : nil)
    }
}
