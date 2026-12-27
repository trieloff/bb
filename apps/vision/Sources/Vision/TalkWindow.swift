import SwiftUI

/// The talk in a window of its own, to leave anywhere in the room. It keeps its
/// size whatever is said, so that its buttons stay where they are.
struct TalkWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    private var shell: WebShell? {
        guard let shell = model.talking, shell.talk.isFull else { return nil }
        return shell
    }

    var body: some View {
        ZStack {
            if let shell {
                let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
                TalkView(shell: shell, layout: .screen)
                    .padding(.vertical, 12)
                    .background(Shade.talkGround, in: shape)
                    .glassBackgroundEffect(in: shape)
                    .overlay { TalkRing(talk: shell.talk, shape: shape) }
            }
        }
        .frame(minWidth: 390, maxWidth: 640, minHeight: 520, maxHeight: 1000)
        .onChange(of: shell == nil, initial: true) { _, isOver in if isOver { dismiss() } }
        // Closing it from its own bar only sends it to the background. The talk goes
        // on, and has its small bar again.
        .onChange(of: phase) { if phase == .background { model.talking?.talk.isFull = false } }
    }
}
