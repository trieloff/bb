import Foundation
import WatchConnectivity

/// The iPhone's half of signing in the watch. It says whenever the server or its
/// pairing is another, and hands both over when the watch asks.
final class WatchHandover: NSObject, WCSessionDelegate, Sendable {
    static let shared = WatchHandover()

    /// From the very launch: the watch may be what started the app, with no window.
    func start() {
        guard WCSession.isSupported() else { return }
        NotificationCenter.default.addObserver(
            forName: AppGroup.serverWasLeft, object: nil, queue: nil
        ) { [weak self] _ in self?.tell() }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func tell() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled
        else { return }
        let mark = Handover.current().mark
        guard session.applicationContext[Handover.markKey] as? String != mark else { return }
        try? session.updateApplicationContext([Handover.markKey: mark])
    }

    static func answer(to message: [String: Any], with handover: Handover = .current()) -> [String: Any] {
        guard message[Handover.askKey] != nil, let data = try? JSONEncoder().encode(handover)
        else { return [:] }
        return [Handover.answerKey: data]
    }

    func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
        error: (any Error)?
    ) {
        tell()
    }

    func sessionWatchStateDidChange(_ session: WCSession) { tell() }
    func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The person took another watch.
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(
        _ session: WCSession, didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        replyHandler(Self.answer(to: message))
    }
}
