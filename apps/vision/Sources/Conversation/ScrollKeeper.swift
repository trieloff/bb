import SwiftUI
import UIKit

/// Keeps what a person looks at in place while a conversation changes: the
/// end while they are there, otherwise what they read.
///
/// SwiftUI's own anchors aren't up to it. They go back to the end until the
/// first scroll, even if what was just opened is above it, and let everything
/// slide down when earlier entries come in.
@MainActor
final class ScrollKeeper {
    enum Growth {
        case atEnd
        /// In an entry the person opened, wherever it is.
        case inside
    }

    /// Which entries are made, by where the person is.
    let sight = RowSight()
    init() {}

    /// Knows from the first frame where the conversation is to be.
    init(for conversation: Conversation, isIdle: @escaping () -> Bool, onRun: @escaping (Bool) -> Void = { _ in }) {
        self.onRun = onRun
        sight.conversation = conversation
        sight.isIdle = isIdle
        sight.wait(conversation.waits)
        lastGrowth = { [weak conversation] in conversation?.growth ?? .atEnd }
        takeAim = { [weak conversation] in conversation?.aim }
        isWorking = { [weak conversation] in conversation?.working != nil }
        sent = { [weak conversation] in conversation?.echo?.id }
        lastSent = conversation.echo?.id
    }

    /// Says where what changed the size is.
    var lastGrowth: () -> Growth = { .atEnd }
    /// The entry to keep at the top, whatever comes in around it, until the
    /// person moves.
    var takeAim: () -> Conversation.Aim? = { nil }
    /// Where it is in the content, and which it was.
    private var spot: (aim: Conversation.Aim, y: Double)?
    /// The last one that's done with.
    private var lastTurn = 0
    /// How much shows of what's above it.
    private static let margin = 12.0

    private var held: Double? {
        guard let spot, spot.aim == takeAim(), spot.aim.turn > lastTurn else { return nil }
        return spot.y
    }

    func place(_ aim: Conversation.Aim, at y: Double) {
        spot = (aim, y)
        guard let scroll, held != nil else { return }
        run = nil
        keepEnd(of: scroll)
    }

    private func heldOffset(_ room: Room) -> Double? {
        let above = room.top + sight.room + Self.margin
        return held.map { min(max(-room.top, $0 - above), room.end) }
    }

    /// The room for the header was laid out. What's held stands below that.
    func note(header height: Double) {
        sight.note(room: height)
        if let scroll, held != nil { keepEnd(of: scroll) }
    }

    /// The entry at the top and how far into it that is. Nil at the end, which goes on.
    private var whereabouts: (id: Conversation.Entry.ID, depth: Double)? {
        guard let scroll, !isAtEnd else { return nil }
        return sight.entry(at: scroll.bounds.minY + scroll.adjustedContentInset.top + sight.room + Self.margin)
    }

    private func letGo() { lastTurn = takeAim()?.turn ?? lastTurn }
    /// What decides where the end is.
    private struct Room: Equatable {
        let content, height, top, bottom: Double

        @MainActor
        init(_ scroll: UIScrollView) {
            let inset = scroll.adjustedContentInset
            content = scroll.contentSize.height
            height = scroll.bounds.height
            top = inset.top
            bottom = inset.bottom
        }

        var end: Double { max(-top, content + bottom - height) }

        /// With each step of a scroll, a content that's as high as before says so with another
        /// last digit.
        static func == (one: Room, other: Room) -> Bool {
            zip(one.all, other.all).allSatisfy { abs($0 - $1) < ScrollKeeper.leastGrowth }
        }

        private var all: [Double] { [content, height, top, bottom] }
    }

    nonisolated fileprivate static let leastGrowth = 0.001
    private weak var scroll: UIScrollView?
    /// In the content, to go along with what's laid out before it's drawn.
    private weak var place: UIView?
    private var room: Room?
    private var observations: [NSKeyValueObservation] = []
    private var isAtEnd = true
    /// The same before the content got its size.
    private var wasAtEnd = true
    /// Where it was until it went along with the end just now.
    private var before: Double?

    /// How close to the end still counts as being there.
    static let slack = 40.0
    /// What the person has just unfolded, until they go on from there or it folds.
    private weak var unfolded: Unfolding?
    /// Who reads further up while an answer comes in stays there.
    private var mayShowUnfolded = false
    private var isShowingSoon = false
    /// Whether the agent is at work, so that an answer may come in.
    var isWorking: () -> Bool = { false }

    func goToEnd() {
        unfolded = nil
        runToEnd()
    }

    // MARK: - The way to the end

    /// How many screens it runs at most to get there.
    nonisolated static let run = 1.0
    private var run: Run? {
        didSet {
            guard (run == nil) != (oldValue == nil) else { return }
            if run == nil { ticks = nil }
            sight.isRushing = run != nil
            onRun(run != nil)
        }
    }
    private var ticks: Ticks?
    /// Whether it's on its way to the end now.
    var onRun: (Bool) -> Void = { _ in }
    /// Counts how often it set off.
    private(set) var runs = 0
    var isRunning: Bool { run != nil }

    /// The way to the end, as how far that still is. The end itself may move on meanwhile: guesses
    /// turn into heights just then, and an answer may come in. The system's own animation goes to
    /// one place, so it would have to begin anew with each.
    struct Run {
        static let time = 0.3
        /// A frame that took longer has what's left go on from where it is, and not leap.
        static let longestStep = 1.0 / 30
        let length: Double
        private var passed = 0.0

        init(length: Double) { self.length = length }

        var left: Double { length * pow(1 - passed / Self.time, 3) }
        var isOver: Bool { passed >= Self.time }

        mutating func go(on time: Double) { passed = min(passed + min(time, Self.longestStep), Self.time) }
    }

    private func runToEnd() {
        guard let scroll else { return }
        letGo()
        runs += 1
        // Whatever still moved it ends here.
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        guard !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled else {
            run = nil
            isAtEnd = true
            return keepEnd(of: scroll)
        }
        // What's further away would only be made to rush past.
        let length = min(Room(scroll).end - scroll.bounds.minY, Self.run * scroll.bounds.height)
        run = Run(length: max(0, length))
        ticks = Ticks { [weak self] in self?.goOn(for: $0) }
        goOn(for: 0)
    }

    private func goOn(for time: Double) {
        guard let scroll, var run else { return self.run = nil }
        // A finger stops it.
        guard !scroll.isTracking, !scroll.isDragging else { return self.run = nil }
        run.go(on: time)
        self.run = run
        keepEnd(of: scroll)
        if run.isOver { self.run = nil }
    }

    /// The scroll view got another size or less room in it, which UIKit doesn't tell
    /// observers.
    func roomChanged() {
        if let scroll { keepEnd(of: scroll) }
    }

    fileprivate func hold(_ scroll: UIScrollView?, by place: UIView) {
        self.place = place
        guard scroll !== self.scroll || observations.isEmpty else { return }
        observations = []
        run = nil
        self.scroll = scroll
        guard let scroll else { return }
        sight.conversation?.whereabouts = { [weak self] in self?.whereabouts }
        sight.conversation?.visible = { [weak self] in self?.sight.visible ?? [] }
        sight.conversation?.onCards = { [weak self] in self?.sight.guessAgain($0) }
        sight.onGrowthAbove = { [weak self] in self?.place?.setNeedsLayout() }
        observations = [
            scroll.observe(\.contentSize, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    let growth = (change.newValue?.height ?? 0) - (change.oldValue?.height ?? 0)
                    if abs(growth) >= Self.leastGrowth { self?.contentGrew(by: growth, in: scroll) }
                }
            },
            scroll.observe(\.contentInset, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    if change.newValue != change.oldValue { self?.keepEnd(of: scroll) }
                }
            },
            scroll.observe(\.bounds, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    guard change.newValue?.origin != change.oldValue?.origin else { return }
                    self?.moved(scroll, from: change.oldValue.map { Double($0.minY) })
                }
            },
        ]
        keepEnd(of: scroll)
    }

    private func contentGrew(by growth: Double, in scroll: UIScrollView) {
        wasAtEnd = isAtEnd
        let place = lastGrowth()
        let above = sight.takeRise(in: growth) + sight.takeGrowthAbove()
        // If it's shorter now, the system may have gone back with its end already.
        let before = placeBefore ?? scroll.bounds.minY
        placeBefore = nil
        // Opening something is a move as well.
        if place == .inside { letGo() } else { unfolded = nil }
        switch place {
        case _ where held != nil || run != nil:
            keepEnd(of: scroll)
        case .inside:
            // Closing something may leave nothing below.
            move(scroll, to: min(before + above, Room(scroll).end))
        case _ where above != 0 && !isAtEnd:
            move(scroll, to: min(before + above, Room(scroll).end))
        default:
            keepEnd(of: scroll)
        }
        settle(scroll)
        showUnfoldedSoon()
    }

    // MARK: - What was unfolded

    /// Before it takes its room, after which nobody would be at the end.
    fileprivate func willShowUnfolded() { mayShowUnfolded = isAtEnd || !isWorking() }

    fileprivate func unfold(_ view: Unfolding) {
        guard mayShowUnfolded else { return }
        mayShowUnfolded = false
        unfolded = view
    }

    fileprivate func sizeChanged(of view: Unfolding) {
        if unfolded === view { showUnfoldedSoon() }
    }

    /// Once all of this change is laid out. What was opened may take several steps to its size.
    private func showUnfoldedSoon() {
        guard unfolded != nil, !isShowingSoon else { return }
        isShowingSoon = true
        Task {
            isShowingSoon = false
            showUnfolded()
        }
    }

    private func showUnfolded() {
        guard let scroll, let view = unfolded, view.isDescendant(of: scroll), !scroll.isTracking
        else { return }
        let room = Room(scroll)
        let place = view.convert(view.bounds, to: scroll)
        let top = scroll.bounds.minY + room.top + sight.room
        let seen = top...max(top, scroll.bounds.maxY - room.bottom)
        let step = Self.step(toShow: place.minY...place.maxY, in: seen)
        let target = min(scroll.bounds.minY + step, room.end)
        guard target - scroll.bounds.minY > 1 else { return }
        if UIAccessibility.isReduceMotionEnabled {
            move(scroll, to: target)
        } else if room.end - target < Self.margin {
            // The end may still move on.
            runToEnd()
        } else {
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: true)
        }
    }

    /// How far to go down for all of it to show, or its beginning if it's higher than the screen.
    static func step(toShow part: ClosedRange<Double>, in seen: ClosedRange<Double>) -> Double {
        guard part.upperBound > seen.upperBound else { return 0 }
        return max(
            0,
            min(part.upperBound + margin - seen.upperBound, part.lowerBound - margin - seen.lowerBound))
    }

    /// What the person looks at stays where it is.
    fileprivate func followGrowth() {
        let growth = sight.takeGainAbove()
        guard growth != 0, let scroll, !wasAtEnd, held == nil, run == nil else { return }
        move(scroll, to: scroll.bounds.minY + growth)
        settle(scroll)
    }

    private func keepEnd(of scroll: UIScrollView) {
        // A finger on it decides where it goes.
        if let held = heldOffset(Room(scroll)) {
            if !scroll.isTracking { move(scroll, to: held) }
        } else if let run, !scroll.isTracking {
            move(scroll, to: Room(scroll).end - run.left)
        } else if isAtEnd, !scroll.isTracking {
            let place = scroll.bounds.minY
            move(scroll, to: Room(scroll).end)
            glide(scroll, by: scroll.bounds.minY - place)
            if place != scroll.bounds.minY {
                before = place
                Task { before = nil }
            }
        }
        settle(scroll)
    }

    // MARK: - Gliding

    /// The message that's on its way to the server.
    var sent: () -> Conversation.Echo.ID? = { nil }
    private var lastSent: Conversation.Echo.ID?
    private var glidesUntil: ContinuousClock.Instant?
    /// What comes of one message may take several steps.
    private static let glideTime = Duration.seconds(0.15)
    static let glideKey = "glide"
    /// The system's blur at the edges goes along, and would lie over the words further in.
    private static let farthest = 120.0

    /// Has the conversation glide up with what was just sent to where it already is. Only how
    /// it's drawn moves: nothing in it is laid out again, and a finger finds everything in its
    /// new place.
    private func glide(_ scroll: UIScrollView, by way: Double) {
        let sent = sent()
        if sent != lastSent {
            lastSent = sent
            glidesUntil = sent == nil ? nil : .now + Self.glideTime
        }
        guard let glidesUntil, glidesUntil > .now, Self.glides(by: way),
            !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled
        else { return }
        let glide = CABasicAnimation(keyPath: "bounds.origin.y")
        glide.isAdditive = true
        glide.fromValue = -way
        glide.toValue = 0
        glide.duration = 0.25
        glide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        // Several of them add up, and each needs a name of its own.
        scroll.layer.add(glide, forKey: "\(Self.glideKey)-\(UUID())")
    }

    static func glides(by way: Double) -> Bool { way > 1 && way <= farthest }

    /// Setting the offset instead would end a scroll that still runs out.
    private func move(_ scroll: UIScrollView, to place: Double) {
        guard scroll.bounds.minY != place else { return }
        isMovingItself = true
        defer { isMovingItself = false }
        scroll.bounds.origin.y = place
        // The system's bar is a view in the content. It only finds its place again with an offset
        // or insets of its own, and until then it would be off by all the way since.
        isNudged.toggle()
        scroll.verticalScrollIndicatorInsets.bottom += isNudged ? Self.nudge : -Self.nudge
    }

    private var isMovingItself = false
    private var isNudged = false
    /// Less than one sees.
    private static let nudge = 0.01

    /// Where it was before the system moved it for another size of the content.
    private var placeBefore: Double?

    private func moved(_ scroll: UIScrollView, from before: Double?) {
        let hasSameRoom = room == Room(scroll)
        let isByPerson = scroll.isTracking || scroll.isDecelerating || !isMovingItself && hasSameRoom
        placeBefore = isMovingItself || hasSameRoom ? nil : placeBefore ?? before
        note(scroll)
        if isByPerson { wasAtEnd = isAtEnd }
        sight.moved(scroll, byPerson: isByPerson)
    }

    private func settle(_ scroll: UIScrollView) {
        room = Room(scroll)
        note(scroll)
        sight.look(at: scroll)
    }

    /// The offset may change along with the room before that is announced. Then
    /// it says nothing about where the person went.
    private func note(_ scroll: UIScrollView) {
        let room = Room(scroll)
        if scroll.isTracking || scroll.isDecelerating { unfolded = nil }
        guard room == self.room || scroll.isTracking || scroll.isDecelerating else { return }
        // With another inset, SwiftUI sets the offset it had once more.
        if let before, scroll.bounds.minY == before, !scroll.isTracking {
            self.before = nil
            return move(scroll, to: room.end)
        }
        if let held = heldOffset(room), abs(scroll.bounds.minY - held) > 1 { letGo() }
        isAtEnd = scroll.bounds.minY >= room.end - Self.slack
        if scroll.isTracking { run = nil }
    }
}

/// Says with each frame how long it is since the one before.
@MainActor
private final class Ticks: NSObject {
    private let action: (Double) -> Void
    private var link: CADisplayLink?
    private var last: Double?

    /// Ends with the last that holds it.
    init(_ action: @escaping (Double) -> Void) {
        self.action = action
        super.init()
        let link = CADisplayLink(target: Ear(self), selector: #selector(Ear.tick))
        link.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    isolated deinit { link?.invalidate() }

    /// The link keeps what it tells.
    @MainActor private final class Ear: NSObject {
        weak var ticks: Ticks?
        init(_ ticks: Ticks) { self.ticks = ticks }

        @objc func tick(_ link: CADisplayLink) {
            guard let ticks else { return link.invalidate() }
            let now = link.targetTimestamp
            let passed = now - (ticks.last ?? link.timestamp)
            ticks.last = now
            ticks.action(passed)
        }
    }
}

extension EnvironmentValues {
    @Entry var scrollKeeper: ScrollKeeper?
}

extension View {
    /// Has the conversation scroll to where all of this shows, once the person unfolds it.
    func comesIntoView(_ isOpen: Bool) -> some View { modifier(ComesIntoView(isOpen: isOpen)) }
}

private struct ComesIntoView: ViewModifier {
    @Environment(\.scrollKeeper) private var keeper
    let isOpen: Bool
    /// Only then there's a view for it: a long thread has a lot that could unfold. One that's
    /// made open again was opened before.
    @State private var hasOpened = false

    func body(content: Content) -> some View {
        content
            .background { if hasOpened, let keeper { UnfoldingPlace(keeper: keeper) } }
            .onChange(of: isOpen) { _, isOpen in
                if isOpen { keeper?.willShowUnfolded() }
                hasOpened = isOpen
            }
    }
}

private struct UnfoldingPlace: UIViewRepresentable {
    let keeper: ScrollKeeper

    func makeUIView(context: Context) -> Unfolding { Unfolding(keeper) }

    func updateUIView(_ view: Unfolding, context: Context) {}
}

/// Lies behind something that unfolds, as large as that is.
private final class Unfolding: UIView {
    private weak var keeper: ScrollKeeper?

    init(_ keeper: ScrollKeeper) {
        self.keeper = keeper
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        keeper.unfold(self)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        keeper?.sizeChanged(of: self)
    }
}

/// A view a keeper needs in two places: in the scroll view's content, to get
/// hold of it, and behind it, to learn of its size as soon as it changes.
struct ScrollKeeperPlace: UIViewRepresentable {
    let keeper: ScrollKeeper
    var isBehind = false
    /// The view as wide as the column the words are in.
    static let column = "column"

    func makeUIView(context: Context) -> UIView {
        isBehind ? RoomView(keeper) : ContentView(keeper)
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private class PlaceView: UIView {
        let keeper: ScrollKeeper

        init(_ keeper: ScrollKeeper) {
            self.keeper = keeper
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }
    }

    private final class ContentView: PlaceView {
        override init(_ keeper: ScrollKeeper) {
            super.init(keeper)
            accessibilityIdentifier = ScrollKeeperPlace.column
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            #if DEBUG
                Rehearsal.shared.watch(self)
            #endif
            var view = superview
            while let candidate = view, !(candidate is UIScrollView) { view = candidate.superview }
            keeper.hold(view as? UIScrollView, by: self)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            keeper.followGrowth()
        }
    }

    private final class RoomView: PlaceView {
        override func layoutSubviews() {
            super.layoutSubviews()
            keeper.roomChanged()
        }
    }
}
