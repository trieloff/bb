import RealityKit
import SwiftUI

/// The app's mark on the table: its eye is open while something waits in the Inbox, and
/// shut while nothing does. A tap goes there.
struct EyeVolume: View {
    static let size = Size3D(width: 0.24, height: 0.28, depth: 0.14)

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var phase
    @State private var mark: EyeMark?

    private var waiting: Int { model.board.desk.attention?.stops.count ?? 0 }

    var body: some View {
        RealityView { content in
            let mark = EyeMark(height: 0.2, isOpen: waiting > 0)
            for part in mark.root.children {
                part.components.set(GroundingShadowComponent(castsShadow: true))
            }
            mark.root.components.set([
                CollisionComponent(shapes: [.generateBox(width: 0.7, height: 1, depth: 0.25)]),
                InputTargetComponent(),
                HoverEffectComponent(),
            ])
            content.add(mark.root)
            self.mark = mark
        } update: { _ in
            mark?.set(isOpen: waiting > 0, animates: !reduceMotion)
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { _ in open() })
        .accessibilityElement()
        .accessibilityLabel(waiting > 0 ? "\(waiting) waiting for you" : "Nothing for you")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .task { await model.board.watch() }
        .task { await model.board.watchInbox() }
        // Closing the window from its own bar only sends it to the background.
        .onChange(of: phase, initial: true) { _, phase in model.isEyeOpen = phase != .background }
        .onDisappear { model.isEyeOpen = false }
    }

    private func open() {
        model.requestedVisit = .tab(.inbox)
        openWindow(id: WindowID.main)
    }
}
