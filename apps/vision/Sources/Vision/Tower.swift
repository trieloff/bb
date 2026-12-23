import RealityKit
import SwiftUI

/// The tower of one coordinator: a base as wide as the project's backlog is
/// long, its open threads around the rim, a stack with a piece for each pull
/// request, beads that circle it for each issue closed a day, and a question
/// mark over it for each question that waits for the person.
@MainActor
struct Tower {
    /// Stands on the tray and is what moves when the order changes.
    let root = Entity()
    /// What's looked at and tapped, and rises while its figures show.
    let target = Entity()
    private let parts = Entity()
    private let plaque = Entity()
    private(set) var station: Station
    private(set) var animates: Bool

    static let stackHeight: Float = 0.15
    static let width: Float = 0.14
    /// From its middle to the edge of the shelf in front of it.
    static let reach: Float = 0.085

    init(_ station: Station, animates: Bool) {
        self.station = station
        self.animates = animates
        target.name = station.id
        target.components.set(InputTargetComponent())
        target.components.set(HoverEffectComponent(.highlight(.init(strength: 0.6))))
        target.addChild(parts)
        root.addChild(target)
        // On the edge of the shelf, where it hides nothing of the tower.
        plaque.position = [0, -0.022, Self.reach + 0.003]
        plaque.orientation = simd_quatf(angle: -.pi / 14, axis: [1, 0, 0])
        root.addChild(plaque)
        build()
    }

    mutating func show(_ station: Station, animates: Bool) {
        guard station != self.station || animates != self.animates else { return }
        self.station = station
        self.animates = animates
        build()
    }

    func lift(_ isLifted: Bool, animates: Bool) {
        let height: Float = isLifted ? 0.014 : 0
        guard abs(target.position.y - height) > 0.0005 else { return }
        target.move(
            to: Transform(translation: [0, height, 0]), relativeTo: root,
            duration: animates ? 0.25 : 0, timingFunction: .easeOut)
    }

    private func build() {
        for child in Array(parts.children) { child.removeFromParent() }
        let radius = Self.baseRadius(issues: station.issues)
        parts.addChild(base(radius: radius))
        for peg in pegs(radius: radius) { parts.addChild(peg) }
        let height = addStack()
        if let halo = halo(radius: radius, at: Self.floor + max(0.022, height * 0.55)) {
            parts.addChild(halo)
        }
        addQuestions(above: Self.floor + height)

        let top = Self.floor + height + (station.questions > 0 ? 0.05 : 0.012)
        target.components.set(
            CollisionComponent(shapes: [
                // No smaller than what eyes can hit.
                .generateBox(size: [max(radius * 2, 0.08), max(top, 0.05), 0.08])
                    .offsetBy(translation: [0, max(top, 0.05) / 2, 0])
            ]))
        plaque.components.set(ViewAttachmentComponent(rootView: Plaque(station: station)))
        var accessibility = AccessibilityComponent()
        accessibility.isAccessibilityElement = true
        accessibility.label = "\(station.title), \(station.state.label)"
        accessibility.value = "\(station.summary)"
        accessibility.traits = .button
        accessibility.systemActions = [.activate]
        target.components.set(accessibility)
    }

    // MARK: - The base

    private static let baseHeight: Float = 0.01
    /// Where the stack starts.
    private static let floor: Float = 0.012

    /// On a log scale, for backlogs run from nothing to hundreds.
    static func baseRadius(issues: Int) -> Float {
        min(0.066, 0.034 + 0.014 * log10(1 + Float(issues)))
    }

    private func base(radius: Float) -> Entity {
        let base = Entity()
        let plate = ModelEntity(
            mesh: Shape.disc.mesh, materials: [Finish.base.material])
        plate.scale = [radius, Self.baseHeight, radius]
        plate.position.y = Self.baseHeight / 2 + 0.002
        plate.components.set(GroundingShadowComponent(castsShadow: true))
        base.addChild(plate)
        // An unread report is the normal state of a coordinator, so only what
        // goes on or went wrong lights up.
        if let state = station.thread?.state, state != .idle, state != .unread {
            let rim = ModelEntity(
                mesh: Shape.disc.mesh, materials: [Finish.glow(UIColor(state.color)).material])
            rim.scale = [radius + 0.003, 0.003, radius + 0.003]
            rim.position.y = 0.0015
            base.addChild(rim)
        }
        return base
    }

    /// As many threads as there is room for around the stack.
    private func pegs(radius: Float) -> [Entity] {
        let threads = station.workers.prefix(24)
        let ring = max(radius - 0.006, 0.0285)
        return threads.enumerated().map { index, thread in
            let isBusy = thread.state != .idle && thread.state != .unread
            let peg = ModelEntity(
                mesh: Shape.peg.mesh,
                materials: [
                    (isBusy ? Finish.glow(UIColor(thread.state.color)) : .idle).material
                ])
            // From the front, to both sides.
            let step = Float(index.isMultiple(of: 2) ? index / 2 : -(index + 1) / 2)
            let angle = step * 2 * .pi / Float(max(threads.count, 14))
            peg.position = [sin(angle) * ring, Self.floor + 0.006, cos(angle) * ring]
            return peg
        }
    }

    // MARK: - Pull requests

    private static let pitch: Float = 0.0096

    /// How far apart the pieces of a stack are; closer in a tall one.
    static func pitch(of count: Int) -> Float { min(pitch, stackHeight / Float(max(count, 1))) }

    /// Adds the stack and says how high it is.
    private func addStack() -> Float {
        let pulls = station.pulls
        let pitch = Self.pitch(of: pulls.count)
        for (index, pull) in pulls.enumerated() {
            let shape: Shape =
                pull.isFailing
                ? (pull.isDraft ? .hollowSquare : .square) : (pull.isDraft ? .ring : .disc)
            let finish: Finish =
                pull.isFailing ? .failing : pull.isDraft ? .draft : .open
            let piece = ModelEntity(mesh: shape.mesh, materials: [finish.material])
            let size: Float = pull.isFailing ? 0.0225 : 0.021
            // The rings are thinner, to tell them from the side as well.
            piece.scale = [size, pitch * (pull.isDraft ? 0.4 : 0.76), size]
            piece.position.y = Self.floor + (Float(index) + 0.5) * pitch
            // Turned a little, so that corners stick out all round.
            if pull.isFailing {
                piece.orientation = simd_quatf(angle: Float(index) * 0.5 + .pi / 4, axis: [0, 1, 0])
            }
            piece.components.set(GroundingShadowComponent(castsShadow: true))
            parts.addChild(piece)
        }
        return Float(pulls.count) * pitch
    }

    // MARK: - What gets done

    /// One bead for each issue closed a day; none for less than one in two days.
    static func beads(_ throughput: Double) -> Int { min(36, Int(throughput.rounded())) }

    private func halo(radius: Float, at height: Float) -> Entity? {
        let count = Self.beads(station.throughput)
        guard count > 0 else { return nil }
        let tilt = Entity()
        tilt.position.y = height
        tilt.orientation = simd_quatf(angle: 0.16, axis: simd_normalize([1, 0, 0.6]))
        let halo = Entity()
        tilt.addChild(halo)
        for index in 0..<count {
            let bead = ModelEntity(mesh: Shape.bead.mesh, materials: [Finish.done.material])
            let angle = Float(index) * 2 * .pi / Float(count)
            bead.position = [sin(angle) * 0.041, 0, cos(angle) * 0.041]
            halo.addChild(bead)
        }
        if animates { halo.components.set(TurnComponent(speed: 0.35)) }
        return tilt
    }

    // MARK: - What waits for the person

    private func addQuestions(above height: Float) {
        // More than three wouldn't fit, and three are enough to go and look.
        let count = min(station.questions, 3)
        for index in 0..<count {
            let holder = Entity()
            holder.position = [(Float(index) - Float(count - 1) / 2) * 0.026, height + 0.028, 0]
            let mark = ModelEntity(
                mesh: Shape.question.mesh, materials: [Finish.glow(.systemOrange).material])
            mark.position = -Shape.question.mesh.bounds.center
            holder.addChild(mark)
            // From the side it would be an exclamation mark.
            if animates { holder.components.set(TurnComponent(speed: 1.2, reach: 0.45)) }
            parts.addChild(holder)
        }
    }
}

/// The name in front of a tower.
private struct Plaque: View {
    let station: Station

    var body: some View {
        VStack(spacing: 1) {
            Text(station.title)
                .font(.callout.weight(station.thread?.isUnread == true ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(figures).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: 176)
        .glassBackgroundEffect(in: .rect(cornerRadius: 14))
    }

    private var figures: String {
        let pulls = station.pulls.count
        let parts = [
            pulls > 0 ? "\(pulls) PR\(pulls == 1 ? "" : "s")" : nil,
            station.throughput >= 0.5 ? "\(station.pace) a day" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? station.state.label : parts.joined(separator: " · ")
    }
}

// MARK: - Shapes and materials

/// The pieces are a meter wide and high, to be scaled, except the round ones.
@MainActor
private enum Shape {
    case disc, ring, square, hollowSquare, peg, bead, question

    var mesh: MeshResource { Self.meshes[self]! }

    private static let meshes: [Shape: MeshResource] = [
        .disc: .generateCylinder(height: 1, radius: 1),
        .ring: extruded { path in
            path.addEllipse(in: CGRect(x: -1, y: -1, width: 2, height: 2))
            path.addEllipse(in: CGRect(x: -0.6, y: -0.6, width: 1.2, height: 1.2), transform: hole)
        },
        .square: extruded { path in
            path.addRoundedRect(
                in: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8),
                cornerSize: CGSize(width: 0.16, height: 0.16))
        },
        .hollowSquare: extruded { path in
            path.addRoundedRect(
                in: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8),
                cornerSize: CGSize(width: 0.16, height: 0.16))
            path.addRoundedRect(
                in: CGRect(x: -0.52, y: -0.52, width: 1.04, height: 1.04),
                cornerSize: CGSize(width: 0.08, height: 0.08), transform: hole)
        },
        .peg: .generateBox(width: 0.0052, height: 0.012, depth: 0.0052, cornerRadius: 0.0025),
        .bead: .generateSphere(radius: 0.0032),
        .question: .generateText(
            "?", extrusionDepth: 0.006,
            font: UIFont(
                descriptor: UIFont.systemFont(ofSize: 0.045, weight: .heavy).fontDescriptor
                    .withDesign(.rounded) ?? .init(), size: 0.045)),
    ]

    /// Mirrored, an outline runs the other way round, which cuts it out.
    private static let hole = CGAffineTransform(scaleX: -1, y: 1)

    /// Lies flat, as a slice of the stack.
    private static func extruded(_ draw: (inout Path) -> Void) -> MeshResource {
        var path = Path()
        draw(&path)
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: 1)
        options.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 24)
        guard let mesh = try? MeshResource(extruding: path, extrusionOptions: options) else {
            return .generateCylinder(height: 1, radius: 1)
        }
        return mesh.lyingFlat() ?? mesh
    }
}

extension MeshResource {
    /// Turned so that what faced forward faces up.
    fileprivate func lyingFlat() -> MeshResource? {
        let turn = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        var contents = contents
        var models = MeshModelCollection()
        for model in contents.models {
            var parts: [MeshResource.Part] = []
            for var part in model.parts {
                part.positions = MeshBuffers.Positions(part.positions.elements.map { turn.act($0) })
                if let normals = part.normals {
                    part.normals = MeshBuffers.Normals(normals.elements.map { turn.act($0) })
                }
                part.tangents = nil
                part.bitangents = nil
                parts.append(part)
            }
            models.insert(MeshResource.Model(id: model.id, parts: parts))
        }
        contents.models = models
        return try? MeshResource.generate(from: contents)
    }
}

@MainActor
private enum Finish: Hashable {
    case base, idle, open, draft, failing, done
    case glow(UIColor)

    var material: any RealityKit.Material {
        switch self {
        case .base: Self.glossy(UIColor(white: 0.32, alpha: 1), glow: 0, roughness: 0.35)
        case .idle: Self.glossy(UIColor(white: 0.75, alpha: 1), glow: 0, roughness: 0.4)
        case .open: Self.glossy(.systemGreen, glow: 0.25)
        case .draft: Self.glossy(UIColor(white: 0.85, alpha: 1), glow: 0.05)
        case .failing: Self.glossy(.systemRed, glow: 0.45)
        case .done: Self.glossy(.systemPurple, glow: 0.8)
        case .glow(let color): Self.glossy(color, glow: 0.8)
        }
    }

    private static func glossy(
        _ color: UIColor, glow: Float, roughness: Float = 0.18
    ) -> any RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.clearcoat = 0.6
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = glow
        return material
    }
}

// MARK: - Turning

/// Turns around the upright axis, in radians a second.
struct TurnComponent: Component {
    let speed: Float
    /// How far it sways to each side, in radians; nil for all the way round.
    var reach: Float?
    fileprivate var phase: Float = 0

    init(speed: Float, reach: Float? = nil) {
        self.speed = speed
        self.reach = reach
    }
}

struct TurnSystem: System {
    private static let query = EntityQuery(where: .has(TurnComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var turn = entity.components[TurnComponent.self] else { continue }
            turn.phase = (turn.phase + turn.speed * Float(context.deltaTime))
                .truncatingRemainder(dividingBy: 2 * .pi)
            entity.components.set(turn)
            entity.orientation = simd_quatf(
                angle: turn.reach.map { sin(turn.phase) * $0 } ?? turn.phase, axis: [0, 1, 0])
        }
    }
}
