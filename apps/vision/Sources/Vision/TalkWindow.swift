import SwiftUI

/// The talk in a window of its own, to leave anywhere in the room. It keeps its
/// size whatever is said, so that its buttons stay where they are.
///
/// visionOS tells no app where its windows are, and forgets the place of one that's dismissed.
/// So once the talk is over the window stays where the person put it, with nothing in it to
/// see or touch, until the next one.
struct TalkWindow: View {
    @Environment(AppModel.self) private var model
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
        .persistentSystemOverlays(shell == nil ? .hidden : .automatic)
        .background { LeavesLast(isEmpty: shell == nil) }
        // Closing it from its own bar only sends it to the background. The talk goes
        // on, and has its small bar again.
        .onChange(of: phase) { if phase == .background { model.talking?.talk.isFull = false } }
    }
}

/// Closes the empty window once the app has no other in view. The app would seem to be open
/// otherwise, and show nothing. SwiftUI doesn't dismiss an app's last window.
private struct LeavesLast: UIViewRepresentable {
    let isEmpty: Bool

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.isEmpty = isEmpty }

    final class Watcher: UIView {
        var isEmpty = false { didSet { if isEmpty != oldValue { check() } } }

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            for name in [UIScene.didEnterBackgroundNotification, UIScene.didDisconnectNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(left), name: name, object: nil)
            }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        @objc private func left(_ note: Notification) { check(without: note.object as? UIScene) }

        private func check(without gone: UIScene? = nil) {
            guard isEmpty, let own = window?.windowScene, own !== gone, own.activationState != .background
            else { return }
            let isLast = !UIApplication.shared.connectedScenes.contains {
                $0 !== own && $0 !== gone
                    && ($0.activationState == .foregroundActive || $0.activationState == .foregroundInactive)
            }
            if isLast { UIApplication.shared.requestSceneSessionDestruction(own.session, options: nil) }
        }
    }
}
