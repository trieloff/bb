import RealityKit
import SwiftUI

/// Tells where a window is in the room, which the system only says while the room is the app's,
/// and only of what's in a scene of RealityKit's.
struct OrbWindow: View {
    @MainActor
    final class Place {
        fileprivate let middle = Entity()
        fileprivate var size = CGSize.zero

        /// The middles of its right and its lower edge, in metres. The button to talk is in the bar
        /// at the lower one.
        var edges: OrbPlace.Window? {
            guard let place = middle.transformMatrix(relativeTo: .immersiveSpace) else { return nil }
            func edge(_ x: Double, _ y: Double) -> SIMD3<Float> {
                let point = place * SIMD4(Float(x * size.width / Self.points), Float(y * size.height / Self.points), 0, 1)
                return SIMD3(point.x, point.y, point.z)
            }
            return .init(right: edge(0.5, 0), bottom: edge(0, -0.5))
        }

        /// To the metre, in a window that's near.
        private static let points = 1360.0
    }

    let flight: OrbFlight
    @State private var place = Place()

    var body: some View {
        RealityView { $0.add(place.middle) }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { place.size = $0 }
            .onAppear { flight.window = place }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The orb with all that stands around it, in the room or in a volume: where it is, how it moves,
/// and when it's made anew. What it looks like is `OrbFigure`'s.
@MainActor
final class OrbStage {
    /// What it stands on. In a volume that's the volume's middle.
    let root = Entity()
    /// The orb is in it. With both hands on it, the person makes it larger or smaller.
    private let seat = Entity()
    /// The bar they move all of it by, as under a window. A volume has the system's.
    private let bar = OrbStage.makeBar()
    /// From the bar to the seat, while they have it.
    private var reach: SIMD3<Float>?
    /// What's to be read and touched, of its own size.
    private let stand = Entity()
    private let lamp = Entity()
    private let figure: OrbFigure
    private let talk: PageTalk
    private let home: OrbHome
    /// Nil in a volume, where the system doesn't say.
    private let world: OrbWorld?

    private var journey = OrbJourney()
    /// The button, in metres.
    private var button: SIMD3<Float>?
    private var eyes: SIMD3<Float>?
    private var isTurning = false
    private var isTaken = false
    private var hasPlace = false
    /// Whether it comes out of the icon.
    private var isNew: Bool
    /// Since when it's drawn, still too small to be seen. The first time takes the system a moment.
    private var began: Double?
    private var made = -1.0
    /// Whether it was changing when it was made last. What it comes to rest in is made as well.
    private var wasChanging = false
    private var asked = 0.0
    private var subject: OrbSubject?
    /// With Reduce Motion: what it shows, and how much of it.
    private var calm: (state: OrbState?, opacity: Double) = (nil, 0)
    private var isGone = false
    private var hung: CGImage?

    var isCalm = false
    var isAway = false
    /// What stands around it can be read, and the orb went home. Each once.
    var onRead, onEnd: (() -> Void)?

    /// Its radius with all that swings, in its own measure.
    private static let round: Float = 0.76
    private static let gap: Float = 0.035
    private static let sizes: ClosedRange<Float> = 0.35...3

    init(_ talk: PageTalk, _ figure: OrbFigure, in home: OrbHome, defaults: UserDefaults) {
        (self.talk, self.figure, self.home) = (talk, figure, home)
        world = home == .room ? OrbWorld(defaults: defaults) : nil
        root.addChild(seat)
        root.addChild(stand)
        seat.addChild(figure.root)
        seat.addChild(lamp)
        figure.root.components.set(GroundingShadowComponent(castsShadow: true))
        seat.components.set([
            OrbSkin(), InputTargetComponent(),
            CollisionComponent(shapes: [.generateSphere(radius: OrbFigure.unit * 0.66)]),
            HoverEffectComponent(.highlight(.init(strength: 0.25))),
        ])
        if home == .room {
            var moving = Self.taking
            moving.dynamics.scalingBehavior = .none
            bar.components.set(moving)
            root.addChild(bar)
        }
        // One that goes on already has no way to go, and only grows where it is.
        isNew = OrbState(talk.call) == .connecting
        if isNew { talk.orb.stand(isHere: false) }
        seat.isEnabled = false
        stand.components.set(OpacityComponent(opacity: 0))
    }

    /// It has one side for the person, whom all of it turns to by itself.
    private static var taking: ManipulationComponent {
        var taking = ManipulationComponent()
        taking.releaseBehavior = .stay
        taking.dynamics.primaryRotationBehavior = .none
        taking.dynamics.secondaryRotationBehavior = .none
        taking.audioConfiguration = .none
        return taking
    }

    private static func makeBar() -> Entity {
        var white = UnlitMaterial(color: .white)
        white.blending = .transparent(opacity: 0.6)
        let bar = ModelEntity(
            mesh: .generateBox(size: [0.11, 0.007, 0.002], cornerRadius: 0.0035), materials: [white])
        // As high as a button is, to be looked at with ease.
        ManipulationComponent.configureEntity(
            bar, hoverEffect: .highlight(.default), collisionShapes: [.generateBox(size: [0.16, 0.044, 0.02])])
        var words = AccessibilityComponent()
        words.isAccessibilityElement = true
        words.label = "Move"
        bar.components.set(words)
        return bar
    }

    /// Finds its place, and begins.
    func begin() async {
        var place: SIMD3<Float>
        if home == .volume {
            // In its middle.
            place = .zero
        } else if let known = await world?.begin(), let head = known.head {
            eyes = head.place
            await findWindow()
            if let left = known.left, OrbPlace.isAtHand(left.place, from: head) {
                place = left.place
                seat.scale = .init(repeating: left.size)
            } else {
                place = OrbPlace.begin(before: head, window: window)
            }
            if isNew, talk.flight.isFromButton, let from = window?.bottom, OrbJourney.comes(from: from, to: place, around: head.place) {
                button = from
            }
        } else {
            // Someone who sits, looking where the room has its front.
            place = [0, 1.05, -OrbPlace.distance]
            eyes = [0, 1.2, 0]
        }
        seat.position = place
        hasPlace = true
        talk.cues.place = chime
    }

    private var window: OrbPlace.Window? { talk.flight.window?.edges }

    /// The system knows it a moment after the room is there.
    private func findWindow() async {
        let end = ContinuousClock.now + .seconds(0.4)
        while talk.flight.window != nil, window == nil, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    /// The person asked the system to bring all of it before them again.
    func comeBack() {
        guard let head = world?.head else { return }
        seat.position = OrbPlace.begin(before: head, window: window)
        keep()
    }

    func end() {
        if talk.cues.place === chime { talk.cues.place = nil }
        world?.end()
    }

    func take(_ entity: Entity) {
        isTaken = true
        if entity === bar { reach = seat.position - bar.position }
    }

    func letGo() {
        (isTaken, reach) = (false, nil)
        keep()
    }

    // MARK: - Hands on it

    private var play: OrbPlay { talk.orb.play }
    private var time: Double { Date.now.timeIntervalSince(talk.orb.began) }
    private var isTouched = false
    /// How large it was before both hands took it.
    private var size: Float?
    /// With Reduce Motion a touch only changes its light, which goes again.
    private var gleam: Float = 0
    private lazy var chime = OrbChime(seat) { [weak self] in self?.time ?? 0 }

    /// A finger on it, or a pinch while they look at it: it gives way there, and spins along.
    /// - Parameter place: in the scene.
    func touch(at place: SIMD3<Float>) {
        guard size == nil, let (place, way) = grip(place) else { return }
        guard isTouched else {
            guard talk.isFull, !isOnWay || isCalm else { return }
            (isTouched, isTaken) = (true, true)
            // The system doesn't say how hard.
            let strength = 0.6
            chime.touch(strength: strength, isSpeaking: talk.call?.state == .speaking)
            if isCalm { gleam = 1 } else { play.touch(at: place, on: way, strength: strength, time: time) }
            return
        }
        if !isCalm { play.drag(to: place, on: way, time: time) }
    }

    func leaveIt() {
        guard isTouched else { return }
        (isTouched, isTaken) = (false, size != nil)
        play.release(at: time)
    }

    /// With both hands, in the room. A volume has the size it has.
    func grow(by factor: Double) {
        guard home == .room, talk.isFull else { return }
        if size == nil {
            // The first hand was there a moment before.
            leaveIt()
            (size, isTaken) = (seat.scale.x, true)
        }
        guard let size else { return }
        seat.scale = .init(repeating: Self.sizes.clamp(size * Float(factor)))
    }

    func leaveSize() {
        guard size != nil else { return }
        size = nil
        letGo()
    }

    /// Where it is for the person who looks at it, and as seen from its middle.
    private func grip(_ place: SIMD3<Float>) -> (SIMD2<Double>, SIMD3<Double>)? {
        let own = SIMD3<Double>(figure.root.convert(position: place, from: nil))
        let far = length(own)
        guard far.isFinite, far > 0.01 else { return nil }
        return (SIMD2(own.x, own.y), own / far)
    }

    private func keep() {
        let (place, size) = (seat.position, seat.scale.x)
        Task { await world?.keep(place, size: size) }
    }

    // MARK: - What stands around it

    private var below, beside: Entity?

    func stand(below: Entity?, beside: Entity?) {
        for entity in [below, beside].compactMap(\.self) where entity.parent !== stand { stand.addChild(entity) }
        (self.below, self.beside) = (below, beside)
    }

    private func arrange(at distance: Float) {
        // As far as a window may be, it's as easy to read as from near.
        let scale = max(1, distance / OrbPlace.distance)
        stand.scale = .init(repeating: scale)
        let radius = Self.round * OrbFigure.unit * seat.scale.x / scale
        func size(_ entity: Entity) -> SIMD3<Float> { entity.attachment?.bounds.extents ?? .zero }
        if let below {
            below.position = [0, -radius - Self.gap * 0.4 - size(below).y / 2, 0.02]
            if reach == nil, home == .room {
                let under = SIMD3<Float>(0, below.position.y - size(below).y / 2 - 0.022, 0.02)
                bar.transform = Transform(
                    scale: stand.scale, rotation: stand.orientation, translation: stand.convert(position: under, to: root))
            }
        }
        if let beside {
            let (width, height) = (size(beside).x, size(beside).y)
            // Past the orb, and past what's below it.
            let x = max(radius, (below.map { size($0).x } ?? 0) / 2) + Self.gap + width / 2
            // It ends no lower than what's below does.
            let lowest = (below.map { $0.position.y - size($0).y / 2 } ?? -radius) + height / 2
            beside.position = [x, max(0, lowest), 0.02]
            // Turned to the person, as all of it stands on a circle around them.
            let turn = atan2(x * scale, max(0.6, distance)) * 0.8
            beside.orientation = .init(angle: -turn, axis: [0, 1, 0])
        }
    }

    // MARK: - Each frame

    func tick(_ past: Double) {
        guard hasPlace else { return }
        // After a moment without any frame it goes on from where it was seen last.
        let past = min(past, 0.05)
        let now = Date.now.timeIntervalSince(talk.orb.began)
        if let world, now - asked > 0.1, let head = world.head { (eyes, asked) = (head.place, now) }

        let isOver = !talk.isFull
        if isOver == journey.isHere {
            journey.turn(toRoom: !isOver)
            // It may turn round on its way back, and the window may be elsewhere by now.
            isNew = true
            if isOver, button != nil { button = window?.bottom ?? button }
        }
        let state = OrbState(talk.call)
        let arrival =
            isNew ? OrbArrival(kind: .meets, isHere: journey.hasMet, from: OrbFlight.sign) : nil
        let shown = talk.orb.shown(state, isOver || journey.hasMet ? arrival : nil)
        let level = talk.level
        let step = talk.orb.step(to: shown, level: isAway ? 0 : level, at: now)
        let way = talk.orb.way(arrival, state, at: now)
        if isCalm {
            fade(to: isOver ? nil : shown, on: past, at: now, level: step.levels[0])
        } else {
            if now - (began ?? now) > 0.25 { journey.go(on: past, become: way) }
            began = began ?? now
            move()
            make(step, shown: shown, way: way, at: now, life: play.life(level: isAway ? 0 : level, at: now))
            stand.components.set(OpacityComponent(opacity: isOver ? Float(max(0, 2 * way - 1)) : Float(way)))
            shine(state, level: step.levels[1], opacity: way)
        }
        seat.isEnabled = true
        if let reach { seat.position = bar.position + reach }
        bar.components.set(OpacityComponent(opacity: stand.opacity))
        turn(Float(past))
        arrange(at: eyes.map { distance($0, seat.position) } ?? OrbPlace.distance)
        if stand.opacity == 1 {
            onRead?()
            onRead = nil
        }
        if isCalm ? isGone : journey.isOver {
            onEnd?()
            onEnd = nil
        }
    }

    private var isOnWay: Bool { !journey.isThere }

    /// Between the button and its place. The seat has the place itself; only the orb is on its way.
    private func move() {
        guard isOnWay else {
            if figure.root.position != .zero { figure.root.position = .zero }
            figure.root.scale = .init(repeating: OrbFigure.unit)
            return
        }
        let place = journey.place(from: button, to: seat.position, around: eyes ?? seat.position)
        figure.root.position = (place - seat.position) / seat.scale.x
        figure.root.scale = .init(repeating: OrbFigure.unit * Float(journey.size))
    }

    private func make(_ step: OrbMemory.Step, shown: OrbState, way: Double, at now: Double, life: OrbLife) {
        let isChanging = step.from != step.to || way > 0 && way < 1 || isOnWay
        let isLit = subject != talk.mirrored
        let mirror = talk.orb.mirror(talk.mirrored, at: now)
        let isInFlux = isChanging || mirror.melt < 1 || isLit || play.isMoving
        let isHeard = shown == .listening && life.isHeard
        let isQuick = isInFlux || isHeard || shown != .listening
        let pace = OrbPace(
            isAway: isAway, moves: shown.moves || isInFlux || wasChanging || made < 0, isQuick: isQuick, isHeard: isHeard,
            distance: (eyes.map { distance($0, seat.position) } ?? 1) / seat.scale.x, isHot: Self.isHot)
        guard let pace, now - made >= pace.interval - 0.004 else { return }
        (made, wasChanging) = (now, isInFlux)
        var frame = OrbFigure.Frame(cells: pace.cells)
        frame.look = OrbLook(step, time: now, mirror: mirror, way: way)
        (frame.look.alive, frame.look.spin, frame.life) = (1, life.spin, life)
        frame.apart = way < 1 ? Float(journey.apart) : 0
        hang(mirror)
        figure.draw(frame)
    }

    /// The two pictures only change with what it's about.
    private func hang(_ mirror: OrbMemory.Mirror) {
        guard subject != mirror.now || hung == nil else { return }
        subject = mirror.now
        hung = OrbSubject.pair(mirror.before, mirror.now) ?? OrbSubject.blank
        try? figure.hang(hung)
    }

    private static var isHot: Bool { ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue }

    /// With Reduce Motion: it's there, and only its light changes. From one state to the next it
    /// goes and comes; nil is the end.
    private func fade(to state: OrbState?, on past: Double, at now: Double, level: Float) {
        if let state, calm.state != state, calm.opacity == 0 { (calm.state, made) = (state, -1) }
        let step = past / OrbWay.calmFade
        calm.opacity = min(1, max(0, calm.opacity + (calm.state == state ? step : -step)))
        figure.root.components.set(OpacityComponent(opacity: Float(calm.opacity)))
        // What's to be read stays meanwhile.
        if state == nil || Double(stand.opacity) < calm.opacity {
            stand.components.set(OpacityComponent(opacity: Float(calm.opacity)))
        }
        guard let shown = calm.state else { return }
        if state == nil, calm.opacity == 0 { return isGone = true }
        let mirror = talk.orb.mirror(talk.mirrored, at: 0, isCalm: true)
        let still = OrbMemory.Step(from: shown, to: shown, levels: .init(repeating: 0.5, count: 8))
        hang(mirror)
        gleam = isTouched ? 1 : max(0, gleam - Float(past / 0.4))
        figure.light = 1 + 0.3 * level + 0.35 * gleam
        figure.draw(.init(look: OrbLook(still, time: shown.loop * shown.still, mirror: mirror, way: 1)))
        shine(shown, level: level, opacity: calm.opacity)
    }

    /// What it casts on the room: a colour, and how strongly.
    private var cast = SIMD4<Float>(repeating: -1)

    /// Its colour on the table and on the wall, from visionOS 27 on.
    private func shine(_ state: OrbState, level: Float, opacity: Double) {
        guard home == .room, #available(visionOS 27.0, *) else { return }
        let glow: Float = state == .muted || state == .over || Self.isHot ? 0 : 0.55 + 0.45 * level
        let strength = (glow * Float(opacity) * 20).rounded() / 20
        let colour = subject?.above ?? [0.18, 0.64, 0.92]
        guard cast != SIMD4(colour, strength) else { return }
        cast = SIMD4(colour, strength)
        // It reaches the table and no further: each lit pixel takes the device time. It's there from
        // the start, as the orb would be gone for a moment when the first light comes to it.
        lamp.components.set(
            PointLightComponent(
                color: .init(red: CGFloat(colour.x), green: CGFloat(colour.y), blue: CGFloat(colour.z), alpha: 1),
                intensity: 3000 * strength, attenuationRadius: strength > 0 ? 1.3 : 0.01))
        if !lamp.components.has(PointLightComponent.SurroundingsLight.self) {
            lamp.components.set(PointLightComponent.SurroundingsLight())
        }
    }

    /// To the person. In a volume the system says from which side they look.
    private func turn(_ past: Float) {
        stand.position = seat.position
        guard let eyes, !isTaken else { return }
        let goal = OrbPlace.facing(eyes, from: seat.position)
        guard hasFaced else {
            (stand.orientation, hasFaced) = (goal, true)
            figure.root.orientation = OrbPlace.facing(eyes, from: seat.position, pitch: 0)
            return
        }
        (stand.orientation, isTurning) = OrbPlace.turn(stand.orientation, to: goal, isTurning: isTurning, past: past)
        let level = OrbPlace.facing(eyes, from: seat.position, pitch: 0)
        if isTurning { figure.root.orientation = simd_slerp(figure.root.orientation, level, 1 - exp(-past / 0.25)) }
    }

    private var hasFaced = false

    func turn(to side: SquareAzimuth) {
        let turn = simd_quatf(side.orientation)
        root.move(
            to: Transform(rotation: turn), relativeTo: root.parent, duration: isCalm ? 0 : 0.5, timingFunction: .easeInOut)
    }

    /// For VoiceOver. The words beside it say the rest.
    func say(_ state: OrbState) {
        var words = AccessibilityComponent()
        words.isAccessibilityElement = true
        words.label = "\(Word.app)"
        words.value = "\(state.title)"
        seat.components.set(words)
    }
}

/// What answers to hands.
struct OrbSkin: Component {}

extension ClosedRange<Float> {
    fileprivate func clamp(_ value: Float) -> Float { Swift.min(upperBound, Swift.max(lowerBound, value)) }
}

extension Entity {
    fileprivate var attachment: ViewAttachmentComponent? { components[ViewAttachmentComponent.self] }
    fileprivate var opacity: Float { components[OpacityComponent.self]?.opacity ?? 1 }
}

extension OrbLook {
    init(_ step: OrbMemory.Step, time: Double, mirror: OrbMemory.Mirror, way: Double) {
        self.init()
        (from, to, blend) = (Float(step.from.rawValue), Float(step.to.rawValue), Float(step.blend))
        // What stands still is the same at any time, and isn't made anew. The rest has the whole of
        // all loops, as a float gets coarse after hours.
        self.time = step.from.moves || step.to.moves ? Float(time.truncatingRemainder(dividingBy: 12)) : 0
        early = SIMD4(step.levels[0], step.levels[1], step.levels[2], step.levels[3])
        late = SIMD4(step.levels[4], step.levels[5], step.levels[6], step.levels[7])
        self.mirror(mirror.now, after: mirror.before, melt: mirror.melt)
        self.way = Float(way)
    }
}
