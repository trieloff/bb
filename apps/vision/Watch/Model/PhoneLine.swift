import Foundation
import WatchConnectivity

/// The watch's half of signing in. It asks the iPhone for its server and the way in,
/// whenever the iPhone's isn't the one it has.
@MainActor
final class PhoneLine {
    /// Another server, or none any more.
    var onChange: () -> Void = {}
    private let kept: Kept
    private let credentials: CredentialStore
    private let wire = Wire()
    private var isAsking = false

    init(kept: Kept = .shared, credentials: CredentialStore = CredentialStore()) {
        self.kept = kept
        self.credentials = credentials
    }

    func open() {
        wire.onNews = { [weak self] in Task { @MainActor in self?.compare() } }
        WCSession.default.delegate = wire
        WCSession.default.activate()
    }

    /// Whether the iPhone has what this watch has. Nil if it never said.
    private func compare() {
        let mark = WCSession.default.receivedApplicationContext[Handover.markKey] as? String
        if mark == Handover().mark {
            take(Handover())
        } else if mark != Handover.current(credentials).mark, mark != nil || AppGroup.server == nil {
            ask()
        }
    }

    /// Wakes the app on the iPhone if it's near, and has it answer.
    func ask() {
        guard !isAsking, WCSession.default.activationState == .activated else { return }
        isAsking = true
        wire.ask { [weak self] data in
            Task { @MainActor in
                self?.isAsking = false
                guard let data, let handover = try? JSONDecoder().decode(Handover.self, from: data)
                else { return }
                self?.take(handover)
            }
        }
    }

    func take(_ handover: Handover) {
        guard handover.mark != Handover.current(credentials).mark else { return }
        kept.clear()
        try? handover.keep(credentials)
        onChange()
    }

    /// WatchConnectivity calls from a queue of its own.
    private final class Wire: NSObject, WCSessionDelegate, @unchecked Sendable {
        /// Set once, before the session is activated.
        var onNews: @Sendable () -> Void = {}

        func ask(_ answer: @escaping @Sendable (Data?) -> Void) {
            WCSession.default.sendMessage([Handover.askKey: "server"]) { reply in
                answer(reply[Handover.answerKey] as? Data)
            } errorHandler: { _ in
                answer(nil)
            }
        }

        func session(
            _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
            error: (any Error)?
        ) {
            onNews()
        }

        func session(
            _ session: WCSession, didReceiveApplicationContext context: [String: Any]
        ) {
            onNews()
        }

        func sessionReachabilityDidChange(_ session: WCSession) {
            if session.isReachable { onNews() }
        }

        func sessionCompanionAppInstalledDidChange(_ session: WCSession) { onNews() }
    }
}
