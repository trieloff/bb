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
        fileprivate(set) var isMade: Bool {
            didSet { if isMade { isGuess = false } }
        }
        /// Whether nobody has seen yet how high it is.
        @ObservationIgnored fileprivate var isGuess: Bool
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
        fileprivate(set) var room: Double?
        /// Until when what it grows by goes up, as it comes into view above what was read.
        @ObservationIgnored fileprivate var growsUpUntil = 0.0
        /// Where all of it is, for what's in it.
        fileprivate(set) var nearness = Nearness.far
        /// The view it has to itself, if it does.
        @ObservationIgnored weak var stand: (any RowStand)?
        @ObservationIgnored private var holders: Set<UUID> = []
        /// Those of them with something the person wrote.
        @ObservationIgnored private var written: Set<UUID> = []

        fileprivate init(height: Double?, isGuess: Bool) {
            isMade = height == nil
            self.isGuess = isGuess
            self.height = height
        }

        fileprivate func make(isHurried: Bool = false, keepsRoom: Bool = false) {
            self.isHurried = isHurried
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

        fileprivate func note(_ nearness: Nearness, _ distance: Double) {
            if self.nearness != nearness { self.nearness = nearness }
            if distance <= Reach.shown || isHeld {
                stand?.stand(near: true)
            } else if distance > Reach.hidden {
                stand?.stand(near: false)
            }
        }
    }

    /// How far from view things happen, in screens. An entry takes longer to make than a
    /// frame lasts, so most of them are made ahead, while nothing moves.
    private enum Reach {
        static let now = 0.5
        static let moving = 1.0
        static let resting = 4.0
        static let far = 7.0
        /// To let go of something takes its time, too.
        static let farMoving = 14.0
        /// Of a thread that waits behind the one on show.
        static let waiting = 0.5
        static let farWaiting = 2.0
        /// At once in the first moment of a thread, which has all that shows by then.
        static let first = 0.05
        /// Up to where one with a view to itself is in the window, and from where it isn't.
        static let shown = 1.0
        static let hidden = 1.5
    }

    /// The room above the first entry: the edge of the content, and the sign for older ones.
    static let edge = 16.0
    static let older = 32.0
    private static let frame = 0.008
    /// The pause between two entries of a thread nobody is at, for others to get their turn.
    private static let turn = 0.03
    /// How long a thread counts as new on show.
    private static let opening = 0.15
    /// How long it stands still before it counts as resting.
    private static let calm = 0.15
    /// How often it's looked at in that time at least, before its height counts.
    private static let looks = 4
    /// How long after a scroll the system's bar is gone: a second, and its fading.
    private static let barTime = 1.5

    weak var conversation: Conversation?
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

    /// Something above what the person looks at is higher than it was, or less high.
    var onGrowthAbove: (Double) -> Void = { _ in }
    /// Counts how often entries got the room they need, all at once.
    @MainActor
    @Observable
    final class Settlings { fileprivate(set) var count = 0 }
    let settlings = Settlings()
    /// How much that adds above what the person looks at, until the thread has its new length.
    private var growthAbove = 0.0
    /// The same for all of the thread. If that's nothing, nobody will ask.
    private var growth = 0.0
    private var ruler: RowRuler?
    /// Whether the rooms are still those for another width or size of text.
    private var isOutgrown = false
    /// What's free above that for the header. A thread may only get it later.
    private var free: Double?
    var room: Double { free ?? 0 }
    private var places: [Conversation.Entry.ID: Place] = [:]
    private weak var scroll: UIScrollView?
    private var lastMove = 0.0
    /// The top of what showed when it was last looked at.
    private var lastTop: Double?
    /// The same, but only by the person's own doing.
    private var lastScroll = 0.0
    private var next: (time: Double, task: Task<Void, Never>)?

    /// What came in as an older entry has a guess for its height, as has what's far from view
    /// when the thread opens. What's new is made at once.
    func place(of entry: Conversation.Entry, isGuess: Bool = false) -> Place {
        if let place = places[entry.id] { return place }
        let expected = isGuess ? expected(entry) : nil
        let place = Place(height: expected?.height, isGuess: expected?.isKnown == false)
        places[entry.id] = place
        return place
    }

    /// How wide the column is and how large the text.
    func fit(_ setting: RowRuler.Setting) {
        guard ruler?.setting != setting else { return }
        isOutgrown = ruler != nil
        let ruler = RowRuler(setting)
        ruler.hasCards = { [weak conversation] text in
            guard let conversation else { return false }
            let links = conversation.session.links
            return links.cards(for: text, on: conversation.session.profile.serverURL)
                .contains { links.answers[$0] != LinkPreviews.Answer.none }
        }
        self.ruler = ruler
        if isOutgrown { look(in: Self.calm) }
    }

    private func key(_ entry: Conversation.Entry, _ ruler: RowRuler) -> RowHeights.Key {
        .init(thread: conversation?.threadID ?? "", entry: entry.id, setting: ruler.setting)
    }

    /// The height it had last time, or a guess.
    func expected(_ entry: Conversation.Entry) -> (height: Double, isKnown: Bool) {
        guard let ruler else { return (0, false) }
        let guess = ruler.height(of: entry.row)
        let known = RowHeights.height(key(entry, ruler), guess: guess)
        return (known ?? guess, known != nil)
    }

    private func remember(_ height: Double, of entry: Conversation.Entry, _ place: Place) {
        // What the person opened in it will be closed again.
        guard let ruler, !place.isHeld else { return }
        RowHeights.remember(height, key(entry, ruler), guess: ruler.height(of: entry.row))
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
    func make(_ id: Conversation.Entry.ID) { places[id]?.make() }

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

    /// Where the entries are, by how high they are.
    private var rows: [Row] {
        guard let conversation else { return [] }
        var y = Self.edge + room + (conversation.hasOlder ? Self.older : 0)
        var previous: TimelineRow?
        return conversation.entries.compactMap { entry in
            let row = entry.row
            guard let place = places[entry.id] else { return nil }
            let top = y + (previous.map(row.gap(after:)) ?? 0)
            previous = row
            y = top + (place.height ?? 0)
            return Row(id: entry.id, place: place, top: top, bottom: y)
        }
    }

    /// The entry at a height of the thread, and how much of it is above that.
    func entry(at y: Double) -> (id: Conversation.Entry.ID, depth: Double)? {
        guard let row = rows.first(where: { $0.bottom > y }) else { return nil }
        return (row.id, max(0, y - row.top) / (row.bottom - row.top))
    }

    /// What shows, by how high the entries are now, although that may not be laid out yet.
    private func seen(in scroll: UIScrollView) -> CGRect { scroll.bounds.offsetBy(dx: 0, dy: growthAbove) }

    /// Whether what the person looks at goes down as this one grows. In a large step it may show
    /// before its height is known.
    private func isAbove(_ bottom: Double, _ place: Place, _ seen: CGRect) -> Bool {
        bottom <= seen.minY + 1 || CACurrentMediaTime() < place.growsUpUntil
    }

    /// An entry was laid out.
    func note(_ entry: Conversation.Entry, height: Double) {
        let place = place(of: entry)
        remember(height, of: entry, place)
        if place.room != nil {
            place.found = height
            return look(in: Self.frame)
        }
        let before = place.height
        guard before != height else { return }
        let bottom = before == nil ? nil : rows.first { $0.id == entry.id }?.bottom
        place.height = height
        if let before, let bottom, let scroll, isAbove(bottom, place, seen(in: scroll)) {
            onGrowthAbove(height - before)
        }
        look(in: Self.frame)
    }

    /// The room for the header was laid out.
    func note(room height: Double) {
        let before = free
        guard before != height else { return }
        free = height
        if let before, let scroll, Self.edge + before <= scroll.bounds.minY + 1 {
            onGrowthAbove(height - before)
        }
        look(in: Self.frame)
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
            isChanged = isChanged || growth != 0
            self.growth += growth
            row.place.height = found
            row.place.found = nil
            if row.place.room != nil { row.place.room = nil }
        }
        if isChanged { settlings.count += 1 }
    }

    /// To go along with it in the same step as the thread gets its new length: one sooner or
    /// later, and the words would jump.
    func takeGrowthAbove() -> Double {
        defer { (growthAbove, growth) = (0, 0) }
        return growthAbove
    }

    /// The new rooms are laid out.
    func hasSettled() {
        if growthAbove != 0, abs(growth) < 0.01 { onGrowthAbove(takeGrowthAbove()) }
        look(in: Self.frame)
    }

    /// Guesses again in another width or size of text, for all but those that are made.
    private func refit(in seen: CGRect) {
        guard let conversation else { return }
        isOutgrown = false
        for entry in conversation.entries {
            guard let place = places[entry.id], !place.isMade else { continue }
            let (height, isKnown) = expected(entry)
            (place.found, place.isGuess) = (height, !isKnown)
        }
        settle(rows.filter { !$0.place.isMade }, in: seen)
        look(in: Self.frame)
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
        if opened == 0 { opened = CACurrentMediaTime() }
        let isMoving = scroll.isTracking || CACurrentMediaTime() - lastMove < Self.calm
        if isOutgrown {
            if isMoving { look(in: Self.calm) } else { return refit(in: seen) }
        }
        let isNew = CACurrentMediaTime() - opened < Self.opening
        let now = isWaiting ? -1 : isNew ? Reach.first : Reach.now
        let (soon, far) =
            isWaiting ? (Reach.waiting, Reach.farWaiting)
            : isMoving ? (Reach.moving, Reach.farMoving) : (Reach.resting, Reach.far)
        var nearest: (distance: Double, place: Place)?
        var farthest: (distance: Double, place: Place)?
        var unknown: (distance: Double, place: Place)?
        var close: [Row] = []
        let rows = rows
        for row in rows {
            if row.place.found != nil { row.place.looks += 1 }
            let distance = row.distance(from: seen)
            if let before, distance <= now, row.bottom <= before + 1, !row.place.isMade || row.place.room != nil {
                row.place.growsUpUntil = CACurrentMediaTime() + Self.calm
            }
            if row.place.isMade {
                row.place.note(row.nearness(to: seen), distance)
                let isKnown =
                    row.place.room == nil
                    ? row.place.height != nil
                    : row.place.found != nil && row.place.looks >= Self.looks
                        && CACurrentMediaTime() - row.place.lastFound > Self.calm
                if distance > far, distance > farthest?.distance ?? 0, isKnown, !row.place.isHeld {
                    farthest = (distance, row.place)
                }
                if row.place.found != nil, distance <= Reach.now { close.append(row) }
            } else if distance <= now {
                row.place.make(isHurried: isMoving)
            } else if distance <= soon, distance < nearest?.distance ?? .infinity {
                nearest = (distance, row.place)
            } else if row.place.isGuess, distance < unknown?.distance ?? .infinity {
                unknown = (distance, row.place)
            }
        }
        if !close.isEmpty { settle(close, in: seen) }
        // What doesn't show waits until all that does is on the screen.
        if isNew { return look(in: Self.calm) }
        nearest?.place.make(isHurried: isMoving, keepsRoom: !isWaiting)
        farthest?.place.isMade = false
        if nearest != nil || farthest != nil {
            look(in: isWaiting ? Self.turn : Self.frame)
        } else if isMoving {
            look(in: Self.calm)
        } else if let unknown, !isWaiting {
            // Once it's known how high each is, nothing moves any more wherever the person goes.
            let isIdle = isIdle()
            if isIdle { unknown.place.make(keepsRoom: true) }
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
