import AVFoundation
import CallKit

/// Has the system treat the line as a call.
@MainActor
final class LineCall: NSObject {
    /// The system has turned the sound on, or the call is over.
    var onSound: () -> Void = {}
    var onEnd: () -> Void = {}

    private let provider: CXProvider
    private let controller = CXCallController()
    private let id = UUID()

    override init() {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = false
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        configuration.includesCallsInRecents = false
        provider = CXProvider(configuration: configuration)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    func start() async throws {
        let action = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: Word.app))
        try await controller.request(CXTransaction(action: action))
    }

    func isConnected() { provider.reportOutgoingCall(with: id, connectedAt: nil) }

    func end() {
        provider.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
        provider.invalidate()
    }
}

extension LineCall: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated { onEnd() }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        action.fulfill()
        MainActor.assumeIsolated { onEnd() }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated { onSound() }
    }
}
