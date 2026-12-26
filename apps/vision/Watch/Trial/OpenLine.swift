import Foundation
import Observation

/// One conversation with bb, as the Audio plugin's page has it: sound both ways over
/// a socket. A trial of whether the watch keeps it open.
@MainActor
@Observable
final class OpenLine {
    enum State: Equatable { case idle, connecting, open, broken, over }

    private(set) var state = State.idle
    private(set) var log: LineLog?
    /// What was said last, and whether bb said it.
    private(set) var words: (text: String, isTheirs: Bool)?
    private(set) var isMuted = false

    @ObservationIgnored private let request: @MainActor () async throws -> URLRequest
    @ObservationIgnored private let makeSound: @MainActor (LineLog.Way) -> any LineSound
    @ObservationIgnored private var sound: (any LineSound)?
    @ObservationIgnored private var call: LineCall?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var item: String?
    @ObservationIgnored private var tries = 0

    private static let path = "plugins/audio/http/voice"
    private static let mostTries = 8
    private static let pause = Duration.seconds(5)

    init(
        request: @escaping @MainActor () async throws -> URLRequest = {
            try await ServerLink.current().socket(OpenLine.path)
        },
        sound: @escaping @MainActor (LineLog.Way) -> any LineSound = OpenLine.sound
    ) {
        self.request = request
        makeSound = sound
    }

    private static func sound(_ way: LineLog.Way) -> any LineSound {
        #if targetEnvironment(simulator)
            PretendSound()
        #else
            WatchSound(isCall: way == .call)
        #endif
    }

    // MARK: - What the person does

    func start(_ way: LineLog.Way) async {
        guard state == .idle || state == .over else { return }
        (state, words, isMuted, tries, item) = (.connecting, nil, false, 0, nil)
        log = LineLog(way: way)
        do {
            if way == .call {
                try await startCall()
            } else {
                try await listen(way)
            }
        } catch {
            finish(error.localizedDescription)
        }
    }

    private func startCall() async throws {
        #if !targetEnvironment(simulator)
            try WatchSound.prepare()
        #endif
        let call = LineCall()
        self.call = call
        call.onEnd = { [weak self] in self?.hangUp() }
        call.onSound = { [weak self] in
            Task {
                do { try await self?.listen(.call) } catch { self?.finish(error.localizedDescription) }
            }
        }
        try await call.start()
        log?.note("The system has the call")
    }

    private func listen(_ way: LineLog.Way) async throws {
        guard state == .connecting, sound == nil else { return }
        let sound = makeSound(way)
        self.sound = sound
        try await sound.start(
            onSound: { [weak self] data in
                Task { @MainActor in self?.socket?.send(.data(data)) { _ in } }
            }, onNews: { [weak self] in self?.log?.note($0) })
        // It may have been hung up while the system asked for the microphone.
        guard state == .connecting else { return sound.stop() }
        connect()
    }

    func setMuted(_ isMuted: Bool) {
        self.isMuted = isMuted
        sound?.setMuted(isMuted)
    }

    func hangUp() {
        guard state != .idle, state != .over else { return }
        tell(["type": "stop"])
        finish("hung up")
    }

    func isLowered(_ isLowered: Bool) {
        guard state != .idle, state != .over else { return }
        log?.isLowered(isLowered)
    }

    func note(_ what: String) {
        guard state != .idle, state != .over else { return }
        log?.note(what)
    }

    // MARK: - The connection

    private func connect() {
        reading?.cancel()
        reading = Task { [weak self] in
            do {
                guard let request = try await self?.request() else { return }
                let socket = URLSession.shared.webSocketTask(with: request)
                self?.socket = socket
                socket.resume()
                self?.tell([
                    "type": "start", "showsCards": true,
                    "view": ["threadId": NSNull(), "projectId": NSNull()],
                ])
                while !Task.isCancelled {
                    switch try await socket.receive() {
                    case .string(let text): self?.receive(text)
                    case .data(let data): self?.sound?.play(data)
                    @unknown default: break
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.broke(error)
            }
        }
    }

    private func broke(_ error: any Error) {
        guard state != .over else { return }
        let code = socket?.closeCode ?? .invalid
        let end = error as NSError
        log?.isConnected(false, code == .invalid ? "\(end.domain) \(end.code)" : "closed, \(code.rawValue)")
        asking?.cancel()
        state = .broken
        guard tries < Self.mostTries else { return finish("it didn’t come back") }
        let wait = Duration.milliseconds(500 * (1 << min(tries, 5)))
        tries += 1
        Task { [weak self] in
            try? await Task.sleep(for: wait)
            if self?.state == .broken { self?.connect() }
        }
    }

    private func tell(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    private struct Message: Decodable {
        let type: String
        var id: String?
        var itemId: String?
        var role: String?
        var text: String?
        var final: Bool?
        var reason: String?
        var message: String?
    }

    private func receive(_ text: String) {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(text.utf8)) else {
            return
        }
        switch message.type {
        case "ready":
            tries = 0
            state = .open
            log?.isConnected(true)
            call?.isConnected()
            keepAsking()
        case "reconnecting": log?.note("bb lost the voice service")
        case "item":
            item = message.itemId
            sound?.beginAnew()
        case "flush":
            guard let heard = sound?.hush(), let item else { return }
            tell(["type": "heard", "itemId": item, "heardMs": heard * 1000])
        case "transcript":
            guard let text = message.text else { return }
            let isTheirs = message.role == "agent"
            // Theirs comes in pieces, and at last as a whole.
            let isMore = isTheirs && message.final != true && words?.isTheirs == true
            words = (isMore ? (words?.text ?? "") + text : text, isTheirs)
        case "ui":
            // There's no window here to go anywhere.
            guard let id = message.id else { return }
            tell(["type": "ui_result", "id": id, "ok": false, "detail": "This is a watch without that screen."])
        case "ended":
            guard message.reason != "reload" else { return }
            finish(message.message ?? message.reason ?? "bb hung up")
        default: break
        }
    }

    /// Whether the server is still there, also while nobody speaks.
    private func keepAsking() {
        asking?.cancel()
        asking = Task { [weak self] in
            while !Task.isCancelled {
                guard let socket = self?.socket else { return }
                let began = ContinuousClock.now
                let isThere = await withCheckedContinuation { answer in
                    socket.sendPing { answer.resume(returning: $0 == nil) }
                }
                if isThere, !Task.isCancelled {
                    let delay = ContinuousClock.now - began
                    self?.log?.answered(after: delay / .seconds(1))
                }
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    private func finish(_ why: String) {
        guard state != .over else { return }
        state = .over
        asking?.cancel()
        reading?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        sound?.stop()
        call?.end()
        (socket, sound, call) = (nil, nil, nil)
        log?.end(why)
    }
}
