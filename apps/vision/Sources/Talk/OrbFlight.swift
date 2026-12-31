import SwiftUI

/// The way of a talk's orb from the button that began it to where it's shown, and back once
/// the talk is over. The talk's ground grows out of the button with it, and becomes the full
/// view. Bars, sheets and what covers the window each have views of their own, which nothing can
/// grow across, so there's one orb over all of them for that long (`OrbSky`). The others keep
/// their places free meanwhile (`TalkSign`).
///
/// Below the fold of an iPhone Duo the ground grows in its own half only, around the place the orb
/// flies to. There it also flies from the bar and back.
@MainActor
@Observable
final class OrbFlight {
    struct Trip: Equatable {
        let kind: OrbWay
        var isHere = true
        /// Whether the talk's ground goes along, to the full view or from there.
        var hasGround = false
        /// Whether the full view is there behind it.
        var showsFull = false
        /// Whether it's between the bar and the full view, and the talk goes on.
        var isOfBar = false
        /// Whether the orb that stays is to be seen already, below the one that came.
        var hasLanded = false
    }

    /// Where an orb is shown, in the window.
    struct Seat: Equatable {
        var frame: CGRect
        var isLight = false
    }

    private(set) var trip: Trip?
    /// The way from the icon where the orb is shown, instead of a trip.
    private(set) var inPlace: OrbArrival?

    @ObservationIgnored let memory: OrbMemory
    @ObservationIgnored private(set) var path = OrbPath()
    @ObservationIgnored private var seats: [(id: UUID, seat: Seat)] = []
    /// Where the button is, or was before the talk took it away.
    @ObservationIgnored private var button: CGRect?
    /// Whether it still has to be found again, now that the talk is over.
    @ObservationIgnored private var seeksButton = false
    /// How wide the window was then. The button keeps its distance from the trailing edge.
    @ObservationIgnored private var width: Double?
    /// Looks for the button in the window.
    @ObservationIgnored var find: () -> CGRect? = { nil }
    /// Whether the full view has a place beside the app, and where. Else it has all the window.
    @ObservationIgnored var isBeside = false
    @ObservationIgnored var panel: CGRect?
    /// Whether that's below the fold of an iPhone Duo.
    @ObservationIgnored var isBelow = false
    #if os(visionOS)
        /// The window the talk begins in, in the room.
        @ObservationIgnored var window: OrbWindow.Place?
        @ObservationIgnored private(set) var isFromButton = false
    #endif
    /// How far it is from the bar, and when that was so.
    @ObservationIgnored private var fromBar = (way: 0.0, time: Double?.none)
    @ObservationIgnored private var pressed: ContinuousClock.Instant?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private let isCalm: () -> Bool
    private struct Sign { weak var view: SignView? }
    /// The window in which the button was pressed.
    @ObservationIgnored private weak var pressedIn: UIWindow?
    @ObservationIgnored private var signs: [Sign] = []

    /// On a Mac only a click tells where it is.
    private func findAgain() -> CGRect? {
        #if targetEnvironment(macCatalyst)
            nil
        #else
            find()
        #endif
    }

    /// How large the sign is on the button, in its picture `TalkSign`.
    nonisolated static let sign = 26.0
    /// And by itself, on the first picture of the app.
    nonisolated static let largeSign = 150.0
    nonisolated static let panelCorner = 38.0
    /// A page that still loads may take as long for the button.
    private static let patience = Duration.seconds(20)
    /// However it goes, nothing is in the way for longer.
    private static let longest = Duration.seconds(2.5)
    /// How many seconds it takes between the bar and the full view.
    private static let barTime = 0.55

    /// On Apple Vision Pro it goes through the room, which is `OrbStage`'s.
    #if os(visionOS)
        private static let flies = false
    #else
        private static let flies = true
    #endif

    init(_ memory: OrbMemory, isCalm: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        (self.memory, self.isCalm) = (memory, isCalm)
    }

    // MARK: - Where things are

    /// The button is gone as soon as the talk begins. Answers whether its sign shows something else
    /// and first has to be the icon, which takes `SignPlay.wayHome`.
    @discardableResult
    func press(at time: ContinuousClock.Instant = .now) -> Bool {
        pressed = time
        button = find() ?? button
        pressedIn = signs.last { $0.view?.window != nil }?.view?.window
        return signs.compactMap { $0.view?.goHome() }.contains(true)
    }

    /// A sign on a button to talk, wherever there is one.
    func meet(_ sign: SignView) { signs = signs.filter { $0.view != nil } + [.init(view: sign)] }

    /// Where the button to talk is in a window: the last one there, as another may be on its way out.
    func button(in window: UIWindow) -> CGRect? {
        signs.last { $0.view?.window === window }?.view.map { $0.convert($0.bounds, to: nil) }
    }

    /// The bar takes the button away at once, and the orb needs a moment to show. Until then the icon is
    /// where it was, below the ground that grows over it. On a Mac nobody knows just where that is.
    private func keepSign() {
        #if !targetEnvironment(macCatalyst) && !os(visionOS)
            guard let window = pressedIn, let button else { return }
            let sign = UIImageView(image: UIImage(named: "TalkSign"))
            sign.bounds.size = CGSize(width: Self.sign, height: Self.sign)
            sign.center = CGPoint(x: button.midX, y: button.midY)
            sign.layer.zPosition = 999
            window.addSubview(sign)
            Task {
                try? await Task.sleep(for: .seconds(0.25))
                sign.removeFromSuperview()
            }
        #endif
    }

    /// Whether the button was pressed for the talk that begins now.
    func takePress(at time: ContinuousClock.Instant = .now) -> Bool {
        defer { pressed = nil }
        return pressed.map { $0.duration(to: time) < Self.patience } ?? false
    }

    func sit(_ id: UUID, at seat: Seat) {
        guard !seat.frame.isEmpty else { return }
        if let index = seats.firstIndex(where: { $0.id == id }) {
            seats[index].seat = seat
        } else {
            seats.append((id, seat))
        }
        // On its way back it comes from where it was.
        if trip?.isHere == true { path.seat = seats.last?.seat }
        if trip?.isOfBar == true, trip?.isHere == false { path.home = seats.last?.seat.frame }
    }

    func rise(_ id: UUID) { seats.removeAll { $0.id == id } }

    // MARK: - There and back

    /// The app was opened for a talk: the icon's circles meet over its first picture.
    func arrive() { go(.meets, hasGround: true, fillsAll: true) }

    /// A talk began. Its orb comes out of the button, if that was pressed for it.
    /// - Parameter change: what else is so from then on; see `goes`.
    func begin(isPressed: Bool, also change: () -> Void = {}) {
        #if os(visionOS)
            isFromButton = isPressed
        #endif
        if isPressed || trip != nil {
            go(.opens, hasGround: isPressed, also: change)
        } else {
            memory.stand(isHere: true)
            change()
        }
    }

    private func go(_ kind: OrbWay, hasGround: Bool, fillsAll: Bool = false, also change: () -> Void = {}) {
        guard trip == nil else {
            change()
            // It turns round where it is.
            trip?.isHere = true
            trip?.hasLanded = false
            if hasGround { trip?.hasGround = true }
            path.seat = seats.last?.seat ?? path.seat
            return hurry()
        }
        memory.stand(isHere: false)
        guard Self.flies, !isCalm() else {
            inPlace = OrbArrival(kind: kind, isHere: true, from: Self.sign)
            change()
            guard isCalm() else { return }
            // Or it would fade in again in each place it's shown in later.
            limit = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.inPlace = nil }
            }
            return
        }
        path = OrbPath(home: fillsAll ? nil : button, seat: seats.last?.seat)
        path.fillsAll = fillsAll
        if hasGround { path.veil = 1 }
        if hasGround, !fillsAll { keepSign() }
        set(Trip(kind: kind, hasGround: hasGround, showsFull: fillsAll), also: change)
        hurry()
    }

    /// The person opens the full view from the bar, or goes back to that. False if the orb doesn't
    /// fly there.
    /// - Parameter change: what else is so from then on. In a change of its own SwiftUI may draw what
    ///   depends on it from before, and leave it at that.
    func goes(toFull isFull: Bool, also change: () -> Void) -> Bool {
        if var trip, trip.isOfBar {
            (trip.isHere, trip.hasLanded) = (isFull, false)
            set(trip, also: change)
            hurry()
            return true
        }
        guard trip == nil, isBelow, Self.flies, !isCalm(), let seat = seats.last?.seat else { return false }
        path = isFull ? OrbPath(home: seat.frame) : OrbPath(seat: seat)
        path.isFromLight = isFull && seat.isLight
        if isFull { path.veil = 1 }
        fromBar = (isFull ? 0 : 1, nil)
        set(Trip(kind: .opens, isHere: isFull, hasGround: true, showsFull: !isFull, isOfBar: true), also: change)
        hurry()
        return true
    }

    /// How far it is between the two, from 0 to 1.
    func wayFromBar(_ trip: Trip, at time: Double) -> Double {
        let past = min(0.1, max(0, time - (fromBar.time ?? time)))
        fromBar = (min(1, max(0, fromBar.way + (trip.isHere ? past : -past) / Self.barTime)), time)
        return fromBar.way
    }

    /// The talk is over.
    /// - Parameters:
    ///   - isGone: whether nothing is left to show of it.
    ///   - isFull: whether it had the full view.
    func end(isGone: Bool, isFull: Bool) {
        limit?.cancel()
        inPlace = nil
        if trip == nil {
            guard isGone, Self.flies, !isCalm(), let seat = seats.last?.seat else { return }
            memory.stand(isHere: true)
            path = OrbPath(home: button, seat: seat)
            set(Trip(kind: .opens, isHere: false, hasGround: isFull, showsFull: isFull))
        } else {
            trip?.isHere = false
            trip?.hasLanded = false
            path.fillsAll = false
            path.home = button ?? path.home
        }
        seeksButton = true
        hurry()
    }

    /// It's there. The orb that stays needs a moment to show, and until then this one does.
    func land() {
        guard var next = trip, next.isHere || next.isOfBar else { return settle() }
        next.hasLanded = true
        set(next)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.05))
            // It may have turned round meanwhile.
            if self?.trip == next { self?.settle() }
        }
    }

    /// It's where it was to be, or can't get there.
    func settle() {
        limit?.cancel()
        limit = nil
        guard let trip else { return }
        // To the bar it stays the orb.
        memory.arrive(isHere: trip.isHere || trip.isOfBar && !seeksButton)
        set(nil)
    }

    /// What's behind the ground comes and goes at once.
    private func set(_ next: Trip?, also act: () -> Void = {}) {
        var change = Transaction()
        change.disablesAnimations = true
        withTransaction(change) {
            trip = next
            act()
        }
    }

    private func hurry() {
        limit?.cancel()
        limit = Task { [weak self] in
            try? await Task.sleep(for: Self.longest)
            if !Task.isCancelled { self?.settle() }
        }
    }

    // MARK: - Each frame

    struct Moment: Equatable {
        var frame: CGRect
        /// How large the orb is once it's there.
        var side: Double
        var isLight: Bool
        var opacity: Double
        /// The talk's ground, and how much there is of it; nil if it doesn't go along.
        var ground: CGRect?
        var corner = 0.0
        var veil = 0.0
        /// Whether the full view is to be there behind it.
        var showsFull: Bool
        var isDone: Bool
    }

    func moment(_ trip: Trip, way: Double, at time: Double, in window: CGSize) -> Moment {
        let all = CGRect(origin: .zero, size: window)
        if path.fillsAll, path.home == nil {
            let side = Self.largeSign
            path.home = CGRect(
                x: (window.width - side) / 2, y: (window.height - side) / 2, width: side, height: side)
        }
        if !trip.isHere, seeksButton {
            if let found = findAgain() {
                (button, path.home, seeksButton) = (found, found, false)
            } else if let button, let width {
                path.home = button.offsetBy(dx: window.width - width, dy: 0)
            }
        }
        if trip.isHere { width = window.width }
        if trip.hasGround { path.card = isBeside && !path.fillsAll ? panel : all }
        path.isBelow = isBelow && !path.fillsAll
        let isSeated = !seats.isEmpty
        if trip.hasGround, path.seat == nil, let card = path.card {
            // About there, until it's laid out.
            let side = min(card.width * 0.55, isBelow ? card.height * 0.6 : 220)
            path.seat = Seat(frame: CGRect(
                x: card.midX - side / 2, y: card.minY + card.height * (isBelow ? 0.34 : 0.27) - side / 2,
                width: side, height: side))
        }
        let places = path.places(way: way, isHere: trip.isHere, showsFull: trip.showsFull && isSeated, at: time)
        let isThere = way == (trip.isHere ? 1 : 0) && path.isStill
        let appears = path.fillsAll ? 1 : min(1, way / 0.12)
        let isInBar = trip.isOfBar && way < 0.5
        return Moment(
            frame: places.orb, side: path.seat.map { Double($0.frame.width) } ?? 28,
            isLight: isInBar ? path.isFromLight : !trip.hasGround && path.seat?.isLight == true,
            // On the button it takes the place of the button's own sign.
            opacity: trip.isOfBar ? 1 : appears, ground: places.ground, corner: corner(way, in: window), veil: path.veil * appears,
            showsFull: trip.isHere ? trip.showsFull || path.isFilled(way) : trip.showsFull && path.veil < 1,
            isDone: isThere && (!trip.isHere || isSeated && path.veil < 0.01))
    }

    /// Tells what the full view does behind the ground.
    func show(full isShown: Bool) {
        guard var trip, trip.hasGround, trip.showsFull != isShown else { return }
        trip.showsFull = isShown
        set(trip)
    }

    /// Round as the button, and in the end as the full view. A display may have no round corners.
    private func corner(_ way: Double, in window: CGSize) -> Double {
        let fill = path.fill(way)
        let start = min(path.home?.height ?? 36, 44) / 2
        guard path.card?.size == window || path.isBelow else { return start + (Self.panelCorner - start) * fill }
        return path.fillsAll ? 0 : (start + (48 - start) * min(1, fill * 2)) * (1 - max(0, fill - 0.9) * 10)
    }
}

/// Where the orb and the talk's ground are on their way. Each end may turn out to be another
/// meanwhile.
struct OrbPath {
    /// The button, or the sign by itself.
    var home: CGRect?
    /// Where the orb is shown.
    var seat: OrbFlight.Seat?
    /// The full view, if the talk's ground goes along.
    var card: CGRect?
    /// Whether the ground is all over the app from the start.
    var fillsAll = false
    /// Whether the full view is the lower half of a folded iPhone Duo. The ground grows there, while
    /// the orb goes its own way.
    var isBelow = false
    /// Whether it begins in a bar that's light.
    var isFromLight = false
    /// How much there is of the ground, from 0 to 1.
    var veil = 0.0

    /// The middle, the width and the height.
    private typealias Spot = SIMD4<Double>
    private struct Ends: Equatable {
        var home, seat, card: CGRect?
        var fillsAll = false
        var isBelow = false
    }
    private var known: Ends?
    /// How far both still are from where they should be since an end changed.
    private var slip = Spot()
    private var groundSlip = Spot()
    private var last: Double?

    /// From here on the ground is all there, and only becomes the full view.
    private static let filled = 0.75

    init(home: CGRect? = nil, seat: OrbFlight.Seat? = nil) { (self.home, self.seat) = (home, seat) }

    var isStill: Bool { [slip.x, slip.y, slip.z].map(abs).reduce(0, +) < 0.3 }

    func isFilled(_ way: Double) -> Bool { fillsAll || way >= Self.filled }

    /// How far the ground has grown.
    func fill(_ way: Double) -> Double { fillsAll ? 1 : Self.smooth(way / Self.filled) }

    mutating func places(way: Double, isHere: Bool, showsFull: Bool, at time: Double) -> (orb: CGRect, ground: CGRect?) {
        let past = min(0.1, max(0, time - (last ?? time)))
        last = max(last ?? time, time)
        slip *= exp(-past / 0.06)
        groundSlip *= exp(-past / 0.06)
        let ends = Ends(home: home, seat: seat?.frame, card: card, fillsAll: fillsAll, isBelow: isBelow)
        let (orb, ground) = (spot(ends, way), groundSpot(ends, way))
        if let known, known != ends {
            slip += spot(known, way) - orb
            if let ground {
                // One that only comes now grows out of the button all the same.
                groundSlip += (groundSpot(known, way) ?? groundSpot(ends, 0) ?? ground) - ground
            }
        }
        known = ends
        if isHere {
            // It goes once the full view is there behind it.
            let wanted = showsFull ? 1 - Self.smooth((way - Self.filled) / (1 - Self.filled)) : 1
            veil = min(veil, max(wanted, veil - past / 0.15))
            if !isFilled(way) { veil = 1 }
        } else {
            veil = isFilled(way) ? min(1, veil + past / 0.1) : 1
        }
        return (Self.rect(orb + slip), ground.map { Self.rect($0 + groundSlip) })
    }

    private func groundSpot(_ ends: Ends, _ way: Double) -> Spot? {
        guard let card = ends.card else { return nil }
        if ends.fillsAll { return Self.spot(card) }
        if ends.isBelow {
            let middle = ends.seat ?? card
            let start = Spot(middle.midX, middle.midY, sign, sign)
            return Self.mix(start, Self.spot(card), Self.smooth(way / Self.filled))
        }
        // Without a button it grows out of its corner, which is below that.
        let home = ends.home ?? CGRect(x: card.maxX - 60, y: card.minY + 16, width: 44, height: 44)
        return Self.mix(Self.spot(home), Self.spot(card), Self.smooth(way / Self.filled))
    }

    private func spot(_ ends: Ends, _ way: Double) -> Spot {
        let there = ends.seat.map(Self.spot)
        if let card = ends.card, !ends.fillsAll, !ends.isBelow, let ground = groundSpot(ends, way) {
            guard let there, card.width > 0, card.height > 0 else { return Spot(ground.x, ground.y, sign, sign) }
            // It keeps its place in what grows, from the middle of the button on.
            let fill = Self.smooth(way / Self.filled)
            let x = (there.x - card.midX) / card.width * fill, y = (there.y - card.midY) / card.height * fill
            let side = sign + (there.z - sign) * fill
            return Spot(ground.x + x * ground.z, ground.y + y * ground.w, side, side)
        }
        let here = ends.home.map { home in
            let side = home.width > 100 ? Double(home.width) : sign
            return Spot(home.midX, home.midY, side, side)
        }
        // Without a button it grows where it is.
        guard let from = here ?? there.map({ Spot($0.x, $0.y, min($0.z, sign), min($0.z, sign)) }) else { return Spot() }
        guard let there else { return from }
        return Self.mix(from, there, Self.smooth(way))
    }

    private var sign: Double { OrbFlight.sign }

    private static func smooth(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }
    private static func mix(_ a: Spot, _ b: Spot, _ share: Double) -> Spot { a + (b - a) * share }
    private static func spot(_ rect: CGRect) -> Spot { Spot(rect.midX, rect.midY, rect.width, rect.height) }
    private static func rect(_ spot: Spot) -> CGRect {
        CGRect(x: spot.x - spot.z / 2, y: spot.y - spot.w / 2, width: max(0, spot.z), height: max(0, spot.w))
    }
}

/// Has the one orb that's on its way over all that's in the window.
struct OrbSky: View {
    @Environment(\.scenePhase) private var phase
    let shell: WebShell

    private var talk: PageTalk { shell.talk }
    private var trip: OrbFlight.Trip? { talk.flight.trip }
    /// Nobody means to touch what the ground lies over. Once the full view is there, it's in use.
    private var covers: Bool { trip.map { $0.hasGround && $0.isHere && !$0.showsFull } ?? false }

    var body: some View {
        #if os(visionOS)
            EmptyView()
        #else
            OrbLayer(shell: shell, isOn: trip != nil, covers: covers)
                .accessibilityHidden(true)
                .onChange(of: phase) { if phase == .background { talk.flight.settle() } }
        #endif
    }
}

#if !os(visionOS)
    /// Lies in the window itself, as what's presented does.
    private struct OrbLayer: UIViewRepresentable {
        let shell: WebShell
        let isOn: Bool
        let covers: Bool

        func makeUIView(context: Context) -> Anchor { Anchor() }

        func updateUIView(_ anchor: Anchor, context: Context) {
            shell.talk.flight.find = { [weak anchor, weak shell] in
                guard let window = anchor?.window, let shell else { return nil }
                #if targetEnvironment(macCatalyst)
                    // There it's in the window's own toolbar, and only the pointer tells.
                    return shell.toolbar.items.contains(where: \.beginsTalk) ? window.clickInToolbar() : nil
                #else
                    return shell.talk.flight.button(in: window)
                #endif
            }
            anchor.covers = covers
            anchor.talk = isOn ? shell.talk : nil
            anchor.show()
        }

        static func dismantleUIView(_ anchor: Anchor, coordinator: ()) {
            anchor.talk?.flight.settle()
            anchor.talk = nil
            anchor.show()
        }

        final class Anchor: UIView {
            var talk: PageTalk?
            var covers = false { didSet { layerView?.isUserInteractionEnabled = covers } }
            private var layerView: UIView?
            private var host: UIViewController?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                show()
            }

            func show() {
                guard let talk, let window else {
                    layerView?.removeFromSuperview()
                    (layerView, host) = (nil, nil)
                    return
                }
                guard layerView == nil else { return }
                let host = UIHostingController(rootView: OrbInFlight(talk: talk))
                host.safeAreaRegions = []
                guard let view = host.view else { return }
                view.backgroundColor = .clear
                view.isUserInteractionEnabled = false
                let layer = UIView(frame: window.bounds)
                layer.isUserInteractionEnabled = covers
                layer.accessibilityElementsHidden = true
                layer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                // Sheets that open later go below it.
                layer.layer.zPosition = 1000
                view.frame = layer.bounds
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                layer.addSubview(view)
                window.addSubview(layer)
                (layerView, self.host) = (layer, host)
            }
        }
    }

    private struct OrbInFlight: View {
        let talk: PageTalk

        var body: some View {
            GeometryReader { window in
                if let trip = talk.flight.trip {
                    TimelineView(.animation) { now in
                        frame(trip, at: now.date.timeIntervalSince(talk.orb.began), in: window.size)
                    }
                }
            }
            .ignoresSafeArea()
        }

        private func frame(_ trip: OrbFlight.Trip, at time: Double, in window: CGSize) -> some View {
            let arrival = OrbArrival(kind: trip.kind, isHere: trip.isHere, from: OrbFlight.sign)
            let state = OrbState(talk.call)
            let way = trip.isOfBar ? talk.flight.wayFromBar(trip, at: time) : talk.orb.way(arrival, state, at: time)
            // From the bar it's the orb already.
            let shown = trip.isOfBar ? state : talk.orb.shown(state, arrival)
            let step = talk.orb.step(to: shown, level: talk.level, at: time)
            let moment = talk.flight.moment(trip, way: way, at: time, in: window)
            return ZStack {
                if let ground = moment.ground {
                    RoundedRectangle(cornerRadius: moment.corner, style: .continuous).fill(Shade.talkGround)
                        .shadow(color: .black.opacity(0.4), radius: 35, y: 12)
                        .frame(width: ground.width, height: ground.height)
                        .opacity(moment.veil)
                        .position(x: ground.midX, y: ground.midY)
                }
                OrbPicture(
                    side: moment.side, step: step, time: time, mirror: talk.orb.mirror(talk.mirrored, at: time),
                    life: talk.orb.play.life(level: talk.level, at: time), arrival: arrival,
                    way: trip.isOfBar ? 1 : way
                )
                .frame(width: moment.frame.width, height: moment.frame.height)
                .opacity(moment.opacity)
                .position(x: moment.frame.midX, y: moment.frame.midY)
            }
            .environment(\.colorScheme, moment.isLight ? .light : .dark)
            .onChange(of: moment.showsFull) { talk.flight.show(full: moment.showsFull) }
            .onChange(of: moment.isDone) { if moment.isDone { talk.flight.land() } }
        }
    }
#endif

extension PageToolbar.Item {
    /// Whether it's the Audio plugin's button to talk, and none is on.
    var beginsTalk: Bool { id == "voice" && !isOn }
}

#if targetEnvironment(macCatalyst)
    extension UIWindow {
        /// Where the pointer is, if it's in the toolbar. All of its buttons are at one height.
        fileprivate func clickInToolbar() -> CGRect? {
            guard let click = CGEvent(source: nil)?.location, let place = windowScene?.effectiveGeometry.systemFrame
            else { return nil }
            let x = click.x - place.minX, height = max(safeAreaInsets.top, 40)
            guard (0...bounds.width).contains(x), (0...height).contains(click.y - place.minY) else { return nil }
            return CGRect(x: x - 18, y: height / 2 - 18, width: 36, height: 36)
        }
    }
#endif
