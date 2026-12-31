import RealityKit
import SwiftUI

/// A talk as the orb itself, with what it's about beside it and its buttons below. Alike in the
/// room and in a volume.
struct OrbRoom: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @Environment(\.scenePhase) private var phase
    let home: OrbHome
    @State private var stage: OrbStage?
    @State private var watches: [EventSubscription] = []
    @State private var isThere = false
    @GestureState private var isTouching = false
    @GestureState private var isGrowing = false

    private enum Part { case below, beside }

    private var host: OrbHost { model.orb }
    private var shell: WebShell? { host.shell }
    private var state: OrbState { OrbState(shell?.talk.call) }
    /// Which page's talk it is. Another one has an orb of its own.
    private var page: ObjectIdentifier? { shell.map { ObjectIdentifier($0) } }

    var body: some View {
        RealityView { content, attachments in
            guard let shell, let figure = try? await host.takeFigure() else { return }
            let stage = OrbStage(shell.talk, figure, in: home, defaults: host.defaults)
            content.add(stage.root)
            stage.isCalm = isCalm
            stage.stand(below: attachments.entity(for: Part.below), beside: attachments.entity(for: Part.beside))
            stage.say(state)
            stage.onRead = {
                isThere = true
                // VoiceOver may have looked before, and isn't told of what RealityKit adds.
                UIAccessibility.post(notification: .screenChanged, argument: nil)
            }
            stage.onEnd = { [host, weak shell] in if host.shell === shell { host.end() } }
            watches = [
                content.subscribe(to: SceneEvents.Update.self) { [weak stage] in stage?.tick($0.deltaTime) },
                content.subscribe(to: ManipulationEvents.WillBegin.self) { [weak stage] in stage?.take($0.entity) },
                content.subscribe(to: ManipulationEvents.WillEnd.self) { [weak stage] _ in stage?.letGo() },
            ]
            self.stage = stage
            await stage.begin()
        } update: { _, attachments in
            stage?.stand(below: attachments.entity(for: Part.below), beside: attachments.entity(for: Part.beside))
        } attachments: {
            // A volume has them at its edges, where they need no room in it.
            Attachment(id: Part.below) {
                if home == .room, let shell { OrbFoot(shell: shell, home: home) }
            }
            Attachment(id: Part.beside) {
                if home == .room, let shell { OrbSide(shell: shell) }
            }
        }
        .id(page)
        .onChange(of: page) {
            stage?.end()
            (stage, watches, isThere) = (nil, [], false)
        }
        .gesture(touching.simultaneously(with: growing))
        // Also when the system takes the hands away.
        .onChange(of: isTouching) { if !isTouching { stage?.leaveIt() } }
        .onChange(of: isGrowing) { if !isGrowing { stage?.leaveSize() } }
        .onChange(of: state) { stage?.say(state) }
        .onChange(of: isCalm) { stage?.isCalm = isCalm }
        .onChange(of: phase) { stage?.isAway = phase == .background }
        .onDisappear { stage?.end() }
        .modifier(OrbTurns(home: home, stage: stage))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(!isThere)
        .accessibilityAction(.escape) { host.move(to: .volume) }
    }
}

extension OrbRoom {
    private var touching: some Gesture {
        DragGesture(minimumDistance: 0).targetedToEntity(where: .has(OrbSkin.self))
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { stage?.touch(at: $0.convert($0.location3D, from: .local, to: .scene)) }
    }

    private var growing: some Gesture {
        MagnifyGesture().targetedToEntity(where: .has(OrbSkin.self))
            .updating($isGrowing) { _, isGrowing, _ in isGrowing = true }
            .onChanged { stage?.grow(by: $0.magnification) }
    }
}

/// What each of its two homes tells it: where the person is, or that they want it back.
private struct OrbTurns: ViewModifier {
    let home: OrbHome
    let stage: OrbStage?

    func body(content: Content) -> some View {
        switch home {
        case .room: content.onWorldRecenter { stage?.comeBack() }
        case .volume: content.onVolumeViewpointChange { _, now in stage?.turn(to: now.squareAzimuth) }
        }
    }
}

/// The room, for as long as the talk is in it.
struct OrbSpace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissImmersiveSpace) private var close

    private var host: OrbHost { model.orb }

    /// A touch darker, and in the colour of what the talk is about.
    private var tint: Color {
        let colour = host.shell?.talk.mirrored?.above ?? [0.72, 0.68, 0.62]
        let light = colour * 0.06 + SIMD3(repeating: 0.84)
        return Color(red: Double(light.x), green: Double(light.y), blue: Double(light.z))
    }

    var body: some View {
        OrbRoom(home: .room)
            .preferredSurroundingsEffect(host.shell?.talk.isFull == true ? .colorMultiply(tint) : nil)
            // The Digital Crown closes it, and so may the system.
            .onDisappear { host.isWithoutRoom() }
            // Nothing needs it any more, as after a test.
            .task { if host.housing.now == nil { await close() } }
    }
}

/// The same beside other apps: no glass, only a bar to move it by.
struct OrbVolume: View {
    static let size = Size3D(width: 0.56, height: 0.42, depth: 0.42)

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    private var host: OrbHost { model.orb }

    var body: some View {
        OrbRoom(home: .volume)
            .volumeBaseplateVisibility(.hidden)
            .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
                if let shell = host.shell { OrbFoot(shell: shell, home: .volume).environment(model) }
            }
            .ornament(attachmentAnchor: .scene(.trailing), contentAlignment: .leading) {
                if let shell = host.shell { OrbSide(shell: shell).padding(.leading, 16).environment(model) }
            }
            .task { if host.housing.now == nil { dismiss() } }
            // Closing it from its own bar only sends it to the background.
            .onChange(of: phase) { if phase == .background { host.isWithoutVolume() } }
    }
}
