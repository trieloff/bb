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
        /// Its height when it was last laid out, or a guess.
        @ObservationIgnored fileprivate(set) var height: Double?
        /// Where all of it is, for what's in it.
        fileprivate(set) var nearness = Nearness.far
        /// The view it has to itself, if it does.
        @ObservationIgnored weak var stand: (any RowStand)?
        @ObservationIgnored private var holders: Set<UUID> = []
        /// Those of them with something the person wrote.
        @ObservationIgnored private var written: Set<UUID> = []

        fileprivate init(guess: Double?) {
            isMade = guess == nil
            isGuess = guess != nil
            height = guess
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
    /// What's free above that for the header. A thread may only get it later.
    private var free: Double?
    var room: Double { free ?? 0 }
    private var places: [Conversation.Entry.ID: Place] = [:]
    private weak var scroll: UIScrollView?
    private var lastMove = 0.0
    private var next: (time: Double, task: Task<Void, Never>)?

    /// What came in as an older entry has a guess for its height, as has what's far from view
    /// when the thread opens. What's new is made at once.
    func place(of entry: Conversation.Entry, isGuess: Bool = false) -> Place {
        if let place = places[entry.id] { return place }
        let place = Place(guess: isGuess ? entry.row.guessedHeight : nil)
        places[entry.id] = place
        return place
    }

    /// The entries to make first in a thread that opens: those at its end, or around the one it
    /// leads to. All of a long one would take a second.
    static func first(
        of entries: [Conversation.Entry], at aim: Conversation.Entry.ID?, in height: Double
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
                room += entries[end].row.guessedHeight
                end += 1
            }
            // A bit of what's above it shows, or more if it's near the end.
            room = min(room, most - height / 2)
        }
        var start = aimed ?? entries.count
        while start > 0, room < most {
            start -= 1
            room += entries[start].row.guessedHeight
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
    func make(_ id: Conversation.Entry.ID) { places[id]?.isMade = true }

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

    /// An entry was laid out.
    func note(_ entry: Conversation.Entry, height: Double) {
        let place = place(of: entry)
        let before = place.height
        guard before != height else { return }
        let bottom = before == nil ? nil : rows.first { $0.id == entry.id }?.bottom
        place.height = height
        if let before, let bottom, let scroll, bottom <= scroll.bounds.minY + 1 {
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
    func moved(_ scroll: UIScrollView) {
        lastMove = CACurrentMediaTime()
        look(at: scroll)
    }

    /// Makes what comes into view, and lets go of what's far. All but what shows is done bit
    /// by bit, for no step of a scroll to wait for it.
    func look(at scroll: UIScrollView) {
        self.scroll = scroll
        let seen = scroll.bounds
        guard seen.height > 0 else { return }
        if isWaiting, !isIdle() { return look(in: Self.calm) }
        if opened == 0 { opened = CACurrentMediaTime() }
        let isMoving = scroll.isTracking || CACurrentMediaTime() - lastMove < Self.calm
        let isNew = CACurrentMediaTime() - opened < Self.opening
        let now = isWaiting ? -1 : isNew ? Reach.first : Reach.now
        let (soon, far) =
            isWaiting ? (Reach.waiting, Reach.farWaiting)
            : isMoving ? (Reach.moving, Reach.farMoving) : (Reach.resting, Reach.far)
        var nearest: (distance: Double, place: Place)?
        var farthest: (distance: Double, place: Place)?
        var unknown: (distance: Double, place: Place)?
        for row in rows {
            let distance = row.distance(from: seen)
            if row.place.isMade {
                row.place.note(row.nearness(to: seen), distance)
                if distance > far, distance > farthest?.distance ?? 0, row.place.height != nil, !row.place.isHeld {
                    farthest = (distance, row.place)
                }
            } else if distance <= now {
                row.place.isHurried = isMoving
                row.place.isMade = true
            } else if distance <= soon, distance < nearest?.distance ?? .infinity {
                nearest = (distance, row.place)
            } else if row.place.isGuess, distance < unknown?.distance ?? .infinity {
                unknown = (distance, row.place)
            }
        }
        // What doesn't show waits until all that does is on the screen.
        if isNew { return look(in: Self.calm) }
        nearest?.place.isHurried = isMoving
        nearest?.place.isMade = true
        farthest?.place.isMade = false
        if nearest != nil || farthest != nil {
            look(in: isWaiting ? Self.turn : Self.frame)
        } else if isMoving {
            look(in: Self.calm)
        } else if let unknown, !isWaiting {
            // Once it's known how high each is, nothing moves any more wherever the person goes.
            let isIdle = isIdle()
            if isIdle { unknown.place.isMade = true }
            look(in: isIdle ? Self.turn : Self.calm)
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

extension TimelineRow {
    /// About how high it is, in a thread as wide as most are.
    fileprivate var guessedHeight: Double {
        func words(_ text: MessageText) -> Double {
            text.source.split(separator: "\n").reduce(0) { $0 + Double(1 + $1.count / 90) * 23 }
                + Double(text.blocks.count) * 11
        }
        return switch self {
        case .message(let message): min(words(message.text), 320) + 40
        case .answer(let answer): words(answer.text) + (answer.text.linkedTiles.isEmpty ? 0 : 230)
        case .notice(let notice): notice.isLetter ? min(words(notice.text), 170) + 80 : 30
        case .activity: 30
        case .run(let run):
            (run.calls.isEmpty ? 0 : CallCard.height(1)) + (run.pictures.isEmpty ? 0 : 230)
        case .mail: LinkCard.height(1)
        case .fault: 56
        case .divider: 40
        }
    }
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

    private func within(_ proposal: ProposedViewSize) -> ProposedViewSize {
        .init(width: width.map { CGFloat($0) } ?? proposal.width, height: proposal.height)
    }
}
