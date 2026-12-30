import SwiftUI

/// The way of a talk's orb from the button that began it to where it's shown, and back once
/// the talk is over. Bars, sheets and what covers the window each have views of their own, which
/// nothing can grow across, so there's one orb over all of them for that long (`OrbSky`). The
/// others keep their places free meanwhile (`TalkSign`).
@MainActor
@Observable
final class OrbFlight {
    struct Trip: Equatable {
        let kind: OrbWay
        var isHere = true
        /// Whether the talk's ground is behind it, over all of the app.
        var hasGround = false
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
    /// Looks for the button in the window.
    @ObservationIgnored var find: () -> CGRect? = { nil }
    @ObservationIgnored private var pressed: ContinuousClock.Instant?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private let isCalm: () -> Bool

    /// How large the sign is on the button.
    nonisolated static let sign = 24.0
    /// And by itself, on the first picture of the app.
    nonisolated static let largeSign = 150.0
    /// A page that still loads may take as long for the button.
    private static let patience = Duration.seconds(20)
    /// However it goes, nothing is in the way for longer.
    private static let longest = Duration.seconds(2.5)

    /// On Apple Vision Pro the talk has a window of its own, and nothing goes across those.
    #if os(visionOS)
        private static let flies = false
    #else
        private static let flies = true
    #endif

    init(_ memory: OrbMemory, isCalm: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        (self.memory, self.isCalm) = (memory, isCalm)
    }

    // MARK: - Where things are

    /// The button is gone as soon as the talk begins.
    func press(at time: ContinuousClock.Instant = .now) {
        pressed = time
        button = find() ?? button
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
    }

    func rise(_ id: UUID) { seats.removeAll { $0.id == id } }

    // MARK: - There and back

    /// The app was opened for a talk: the icon's circles meet over its first picture.
    func arrive() { go(.meets, hasGround: true) }

    /// A talk began. Its orb comes out of the button, if that was pressed for it.
    func begin(at time: ContinuousClock.Instant = .now) {
        let isFromButton = pressed.map { $0.duration(to: time) < Self.patience } ?? false
        pressed = nil
        if isFromButton || trip != nil {
            go(.opens)
        } else {
            memory.stand(isHere: true)
        }
    }

    private func go(_ kind: OrbWay, hasGround: Bool = false) {
        guard trip == nil else {
            // It turns round where it is.
            trip?.isHere = true
            path.seat = seats.last?.seat ?? path.seat
            return hurry()
        }
        memory.stand(isHere: false)
        guard Self.flies, !isCalm() else {
            inPlace = OrbArrival(kind: kind, isHere: true, from: Self.sign)
            guard isCalm() else { return }
            // Or it would fade in again in each place it's shown in later.
            limit = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.inPlace = nil }
            }
            return
        }
        path = OrbPath(home: hasGround ? nil : button, seat: seats.last?.seat)
        if hasGround { path.ground = 1 }
        trip = Trip(kind: kind, hasGround: hasGround)
        hurry()
    }

    /// The talk is over.
    /// - Parameter isGone: whether nothing is left to show of it.
    func end(isGone: Bool) {
        limit?.cancel()
        inPlace = nil
        if trip == nil {
            guard isGone, Self.flies, !isCalm(), let seat = seats.last?.seat else { return }
            memory.stand(isHere: true)
            path = OrbPath(home: button, seat: seat)
            trip = Trip(kind: .opens, isHere: false)
        } else {
            trip?.isHere = false
            path.home = button ?? path.home
        }
        seeksButton = true
        hurry()
    }

    /// It's where it was to be, or can't get there.
    func settle() {
        limit?.cancel()
        limit = nil
        guard let trip else { return }
        memory.arrive(isHere: trip.isHere)
        self.trip = nil
    }

    private func hurry() {
        limit?.cancel()
        limit = Task { [weak self] in
            try? await Task.sleep(for: Self.longest)
            if !Task.isCancelled { self?.settle() }
        }
    }

    // MARK: - Each frame

    struct Moment {
        var frame: CGRect
        /// How large the orb is once it's there.
        var side: Double
        var isLight: Bool
        var opacity: Double
        var ground: Double
        var isDone: Bool
    }

    func moment(_ trip: Trip, way: Double, at time: Double, in window: CGSize) -> Moment {
        if trip.hasGround, path.home == nil {
            let side = Self.largeSign
            path.home = CGRect(
                x: (window.width - side) / 2, y: (window.height - side) / 2, width: side, height: side)
        }
        if !trip.isHere, seeksButton, let found = find() {
            (button, path.home, seeksButton) = (found, found, false)
        }
        #if targetEnvironment(macCatalyst)
            // Nobody can say where in the window's toolbar the button is: about there.
            if path.home == nil { path.home = CGRect(x: window.width - 134, y: 4, width: 44, height: 44) }
        #endif
        let frame = path.frame(way: way, isHere: trip.isHere, at: time)
        let isThere = way == (trip.isHere ? 1 : 0) && path.isStill
        return Moment(
            frame: frame, side: path.seat.map { Double($0.frame.width) } ?? 28, isLight: path.seat?.isLight ?? false,
            // On the button it takes the place of the button's own sign.
            opacity: trip.hasGround && trip.isHere ? 1 : min(1, way / 0.12), ground: path.ground,
            isDone: isThere && (!trip.isHere || path.seat != nil))
    }
}

/// Where the orb is between two places, either of which may turn out to be another on the way.
struct OrbPath {
    var home: CGRect?
    var seat: OrbFlight.Seat?
    /// How much there is of the ground, from 0 to 1.
    var ground = 0.0

    /// The middle, and the side.
    private typealias Spot = SIMD3<Double>
    private var known: (home: CGRect?, seat: CGRect?)?
    /// How far it still is from where it should be since one of them changed.
    private var slip = Spot()
    private var last: Double?

    init(home: CGRect? = nil, seat: OrbFlight.Seat? = nil) { (self.home, self.seat) = (home, seat) }

    var isStill: Bool { abs(slip.x) + abs(slip.y) + abs(slip.z) < 0.3 && ground < 0.01 }

    mutating func frame(way: Double, isHere: Bool, at time: Double) -> CGRect {
        let past = min(0.1, max(0, time - (last ?? time)))
        last = max(last ?? time, time)
        slip *= exp(-past / 0.06)
        let spot = Self.spot(home, seat?.frame, way)
        if let known, known.home != home || known.seat != seat?.frame {
            slip += Self.spot(known.home, known.seat, way) - spot
        }
        known = (home, seat?.frame)
        // It goes once what's behind it is there.
        let wanted = !isHere ? 0 : seat == nil ? 1 : 1 - min(1, max(0, (way - 0.5) / 0.4))
        ground = min(ground, max(wanted, ground - past / 0.25))
        let shown = spot + slip
        return CGRect(x: shown.x - shown.z / 2, y: shown.y - shown.z / 2, width: shown.z, height: shown.z)
    }

    private static func spot(_ home: CGRect?, _ seat: CGRect?, _ way: Double) -> Spot {
        let there = seat.map { Spot($0.midX, $0.midY, $0.width) }
        let here = home.map { Spot($0.midX, $0.midY, $0.width > 100 ? $0.width : OrbFlight.sign) }
        // Without a button it grows where it is.
        guard let from = here ?? there.map({ Spot($0.x, $0.y, min($0.z, OrbFlight.sign)) }) else { return Spot() }
        guard let there else { return from }
        return from + (there - from) * (way * way * (3 - 2 * way))
    }
}

/// Has the one orb that's on its way over all that's in the window.
struct OrbSky: View {
    @Environment(\.scenePhase) private var phase
    let shell: WebShell

    private var talk: PageTalk { shell.talk }

    var body: some View {
        #if os(visionOS)
            EmptyView()
        #else
            OrbLayer(shell: shell, isOn: talk.flight.trip != nil)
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

        func makeUIView(context: Context) -> Anchor { Anchor() }

        func updateUIView(_ anchor: Anchor, context: Context) {
            shell.talk.flight.find = { [weak anchor, weak shell] in
                let button = shell?.toolbar.items.first(where: \.beginsTalk)
                return button.flatMap { anchor?.window?.frame(ofBarButton: $0.title) }
            }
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
                view.accessibilityElementsHidden = true
                view.frame = window.bounds
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                // Sheets that open later go below it.
                view.layer.zPosition = 1000
                window.addSubview(view)
                (layerView, self.host) = (view, host)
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
            let way = talk.orb.way(arrival, state, at: time)
            let step = talk.orb.step(to: talk.orb.shown(state, arrival), level: talk.level, at: time)
            let moment = talk.flight.moment(trip, way: way, at: time, in: window)
            return ZStack {
                Rectangle().fill(Shade.talkGround).opacity(moment.ground)
                OrbPicture(
                    side: moment.side, step: step, time: time, mirror: talk.orb.mirror(talk.mirrored, at: time),
                    arrival: arrival, way: way
                )
                .frame(width: moment.frame.width, height: moment.frame.height)
                .opacity(moment.opacity)
                .position(x: moment.frame.midX, y: moment.frame.midY)
            }
            .environment(\.colorScheme, moment.isLight ? .light : .dark)
            .onChange(of: moment.isDone) { if moment.isDone { talk.flight.settle() } }
        }
    }
#endif

extension PageToolbar.Item {
    /// Whether it's the Audio plugin's button to talk, and none is on.
    var beginsTalk: Bool { id == "voice" && !isOn }
}

extension UIWindow {
    /// Where a button of the bars is, by its name. SwiftUI makes one of the system's of it, and
    /// only the system knows where that lies.
    func frame(ofBarButton name: String) -> CGRect? {
        for bar in bars(in: self) {
            guard let top = bar.topItem else { continue }
            let items = top.trailingItemGroups.flatMap(\.barButtonItems) + (top.rightBarButtonItems ?? [])
            guard let item = items.first(where: { $0.accessibilityLabel == name || $0.title == name }) else { continue }
            if let frame = item.frame(in: self), !frame.isEmpty { return frame }
        }
        return nil
    }

    private func bars(in view: UIView) -> [UINavigationBar] {
        guard !view.isHidden else { return [] }
        return view.subviews.flatMap { ($0 as? UINavigationBar).map { [$0] } ?? bars(in: $0) }
    }
}
