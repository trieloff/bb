import RealityKit
import SwiftUI

/// The live agents as objects in the room: each thread that runs, waits or
/// just finished is an orb, and tapping one opens its thread.
struct AgentsVolume: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scene = AgentsScene()

    /// In meters.
    static let size = Size3D(width: 0.76, height: 0.42, depth: 0.4)
    private static let capacity = AgentsScene.columns * 2

    private var agents: [ThreadSummary] { Array(model.board.live.prefix(Self.capacity)) }

    var body: some View {
        RealityView { content in
            content.add(scene.root)
            scene.onActivate = open
            scene.activation = content.subscribe(to: AccessibilityEvents.Activate.self) { event in
                scene.activate(event.entity)
            }
        } update: { _ in
            scene.sync(agents, animates: !reduceMotion)
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { scene.activate($0.entity) })
        .overlay {
            if agents.isEmpty {
                ContentUnavailableView(
                    "All quiet", systemImage: "circle.hexagongrid",
                    description: Text(
                        model.activeProfile == nil
                            ? "Add a bb server to see its agents here."
                            : "Agents appear here while they work or need you.")
                )
                .frame(width: 420, height: 260)
                .glassBackgroundEffect()
            }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
            if !agents.isEmpty { AgentsSummary(threads: model.board.live) }
        }
        .task { await model.board.watch() }
    }

    private func open(_ thread: ThreadSummary) {
        guard let profile = model.activeProfile else { return }
        openWindow(
            id: WindowID.thread,
            value: ThreadReference(
                profileID: profile.id, threadID: thread.id, projectID: thread.projectID))
    }
}

private struct AgentsSummary: View {
    let threads: [ThreadSummary]

    var body: some View {
        HStack(spacing: 20) {
            ForEach(ThreadSummary.State.allCases.filter { $0 != .idle }, id: \.self) { state in
                let count = threads.count { $0.state == state }
                if count > 0 {
                    Label("\(count) \(state.label.lowercased())", systemImage: state.symbol)
                        .foregroundStyle(state.color)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .glassBackgroundEffect()
    }
}

private struct AgentLabel: View {
    let thread: ThreadSummary

    var body: some View {
        VStack(spacing: 2) {
            Text(thread.title).font(.callout.weight(.medium)).lineLimit(2)
            Text(thread.state.label).font(.caption).foregroundStyle(thread.state.color)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 190)
        .glassBackgroundEffect(in: .rect(cornerRadius: 16))
    }
}

/// Keeps one orb per agent, moving it when the order changes rather than
/// building the scene again.
@MainActor
final class AgentsScene {
    static let columns = 4
    static let radius: Float = 0.032

    let root = Entity()
    var onActivate: ((ThreadSummary) -> Void)?
    var activation: EventSubscription?
    private var orbs: [String: Orb] = [:]

    private struct Orb {
        let entity: ModelEntity
        let label: Entity
        var thread: ThreadSummary
        var isPulsing: Bool
    }

    func sync(_ threads: [ThreadSummary], animates: Bool) {
        let ids = Set(threads.map(\.id))
        for (id, orb) in orbs where !ids.contains(id) {
            orb.entity.removeFromParent()
            orbs[id] = nil
        }
        for (index, thread) in threads.enumerated() {
            let position = Self.position(index, of: threads.count)
            let pulses = animates && thread.state == .running
            if var orb = orbs[thread.id] {
                if orb.thread != thread {
                    orb.entity.model?.materials = [Self.material(thread.state)]
                    Self.describe(orb, thread)
                    orb.thread = thread
                }
                if orb.isPulsing != pulses {
                    orb.isPulsing = pulses
                    Self.pulse(orb.entity, pulses)
                }
                if distance(orb.entity.parent?.position ?? position, position) > 0.0005 {
                    orb.entity.parent?.move(
                        to: Transform(translation: position), relativeTo: root,
                        duration: animates ? 0.6 : 0, timingFunction: .easeInOut)
                }
                orbs[thread.id] = orb
            } else {
                orbs[thread.id] = add(thread, at: position, pulses: pulses)
            }
        }
    }

    func activate(_ entity: Entity) {
        guard let orb = orbs[entity.name] else { return }
        onActivate?(orb.thread)
    }

    private func add(_ thread: ThreadSummary, at position: SIMD3<Float>, pulses: Bool) -> Orb {
        // The holder places the orb, so its pulse is free to scale it.
        let holder = Entity()
        holder.position = position
        let entity = ModelEntity(
            mesh: .generateSphere(radius: Self.radius), materials: [Self.material(thread.state)])
        entity.name = thread.id
        // A target larger than the orb, wide enough for eyes.
        entity.components.set(
            CollisionComponent(shapes: [.generateSphere(radius: Self.radius * 1.4)]))
        entity.components.set(InputTargetComponent())
        entity.components.set(HoverEffectComponent(.spotlight(.default)))
        entity.components.set(GroundingShadowComponent(castsShadow: true))
        holder.addChild(entity)
        let label = Entity()
        label.position = [0, -Self.radius - 0.034, Self.radius]
        holder.addChild(label)
        root.addChild(holder)
        let orb = Orb(entity: entity, label: label, thread: thread, isPulsing: pulses)
        Self.describe(orb, thread)
        if pulses { Self.pulse(entity, true) }
        return orb
    }

    private static func describe(_ orb: Orb, _ thread: ThreadSummary) {
        orb.label.components.set(ViewAttachmentComponent(rootView: AgentLabel(thread: thread)))
        var accessibility = AccessibilityComponent()
        accessibility.isAccessibilityElement = true
        accessibility.label = "\(thread.title), \(thread.state.label)"
        accessibility.traits = .button
        accessibility.systemActions = [.activate]
        orb.entity.components.set(accessibility)
    }

    private static func pulse(_ entity: ModelEntity, _ isOn: Bool) {
        entity.stopAllAnimations()
        entity.scale = .one
        guard isOn else { return }
        let grow = FromToByAnimation<Transform>(
            from: Transform(scale: .init(repeating: 0.92)),
            to: Transform(scale: .init(repeating: 1.08)), duration: 1.4, timing: .easeInOut,
            bindTarget: .transform, repeatMode: .autoReverse)
        guard let animation = try? AnimationResource.generate(with: grow) else { return }
        entity.playAnimation(animation.repeat())
    }

    private static func material(_ state: ThreadSummary.State) -> any RealityKit.Material {
        let color = UIColor(state.color)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = 0.15
        material.clearcoat = 1.0
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = state == .idle ? 0 : 0.35
        return material
    }

    /// Two rows of four, the most urgent in front and the rest above and behind.
    static func position(_ index: Int, of count: Int) -> SIMD3<Float> {
        let row = index / columns
        let inRow = min(columns, count - row * columns)
        let x = (Float(index % columns) - Float(inRow - 1) / 2) * 0.17
        return [x, row == 0 ? -0.05 : 0.09, row == 0 ? 0.08 : -0.08]
    }
}
