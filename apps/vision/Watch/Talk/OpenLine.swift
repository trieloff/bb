import Foundation
import Observation

/// A conversation with bb, as the Audio plugin's page has it: sound both ways over a
/// socket, and along with it what there is to show.
@MainActor
@Observable
final class OpenLine {
    enum State: Equatable { case idle, connecting, open, broken, over }
    /// Who is to be heard.
    enum Voice: Equatable { case nobody, person, doubbleV }

    struct Line: Equatable, Identifiable {
        enum Role: Equatable { case person, doubbleV }
        let id: String
        let role: Role
        var text: String
    }

    /// Something the voice did.
    struct Deed: Equatable {
        let text: String
        let isDone: Bool
    }

    /// What it's about: a thread, or something that waits there.
    struct Subject: Equatable {
        let threadID: String
        var entryID: String?
    }

    /// Given by the voice for the person, as long as it can be taken back.
    struct Answer: Equatable, Identifiable {
        let id: String
        let text: String
    }

    private(set) var state = State.idle { didSet { cue() } }
    private(set) var voice = Voice.nobody { didSet { cue() } }
    /// How loud whoever speaks is, from 0 to 1.
    private(set) var level = 0.0
    /// The last of what was said.
    private(set) var lines: [Line] = []
    var line: Line? { lines.last }
    private(set) var deed: Deed?
    private(set) var subject: Subject?
    private(set) var answers: [Answer] = []
    private(set) var isMuted = false { didSet { cue() } }
    /// Whether it does something for the person, such as looking for an answer.
    private(set) var isWorking = false
    /// When it ends by itself, as nobody has spoken for a while.
    private(set) var endsAt: Date?
    /// Why it's over, unless the person hung up.
    private(set) var reason: String?
    private(set) var log: LineLog?

    /// Told when something was answered or taken back.
    @ObservationIgnored var onAnswer: () -> Void = {}

    /// What's heard until the person is.
    @ObservationIgnored let cues: OrbCues
    @ObservationIgnored private let device: Device
    @ObservationIgnored private let request: @MainActor () async throws -> URLRequest
    @ObservationIgnored private let makeSound: @MainActor (LineLog.Way) -> any LineSound
    @ObservationIgnored private let kept: UserDefaults
    @ObservationIgnored private var sound: (any LineSound)?
    @ObservationIgnored private var call: LineCall?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var hasConnected = false
    /// Whether DoubbleV hung up, and only its goodbye is still to be heard.
    @ObservationIgnored private var isEnding = false
    @ObservationIgnored private var heardAt = Date.distantPast

    private static let path = "plugins/audio/http/voice"
    private static let wayKey = "line-way"
    private static let mostTries = 8
    /// Only a watch has to make a call of it to keep a connection, and only there is
    /// one to be made.
    private static let mayCall: Bool = {
        #if os(watchOS)
            true
        #else
            false
        #endif
    }()
    /// What the voice should know of where the person is.
    private static let whereabouts: String = {
        #if os(watchOS)
            "The user is on their Apple Watch, which has no message box and shows no projects."
        #else
            "The user is driving. The car shows what waits, but no message box and no projects."
        #endif
    }()
    /// As many as a watch has room for.
    private static let mostLines = 4
    /// After as many without a connection it's tried another way.
    private static let triesPerWay = 3
    private static let pause = Duration.seconds(5)
    /// How long the system may take to turn on the sound of a call.
    private static let patience = Duration.seconds(10)
    /// Louder than the room usually is.
    private static let speech = 0.15
    /// Nobody speaks without a breath.
    private static let breath: TimeInterval = 0.7

    /// - Parameter device: what the person talks on. The voice only counts what can be done there.
    init(
        on device: Device = .current,
        request: @escaping @MainActor () async throws -> URLRequest = {
            try await ServerLink.current().socket(OpenLine.path)
        },
        sound: @escaping @MainActor (LineLog.Way) -> any LineSound = OpenLine.sound,
        kept: UserDefaults = .standard, cues: OrbCues = OrbCues()
    ) {
        self.device = device
        self.cues = cues
        self.request = request
        self.kept = kept
        makeSound = sound
    }

    private static func sound(_ way: LineLog.Way) -> any LineSound {
        #if targetEnvironment(simulator)
            PretendSound()
        #else
            DeviceSound(isCall: way == .call)
        #endif
    }

    var isLive: Bool { state != .idle && state != .over }

    /// The microphone is on before it connects, and it's open once the voice service takes what's said.
    private func cue() {
        switch state {
        case .idle, .over: cues.follow(.none)
        case .connecting, .broken: cues.follow(.connecting)
        case .open:
            let isSpeaking = voice == .doubbleV || (sound?.remaining ?? 0) > 0
            cues.follow(.open(isMuted: isMuted, isSpeaking: isSpeaking))
        }
    }

    // MARK: - What the person does

    /// About what's on screen, or about nothing in particular.
    func start(about subject: Subject? = nil) async {
        guard !isLive else { return look(at: subject) }
        self.subject = subject
        (state, lines, deed, reason, endsAt) = (.connecting, [], nil, nil, nil)
        (voice, level, isMuted, answers) = (.nobody, 0, false, [])
        (tries, hasConnected, isEnding) = (0, false, false)
        let way = kept.string(forKey: Self.wayKey).flatMap(LineLog.Way.init) ?? .sound
        await begin(Self.mayCall ? way : .sound)
    }

    private func begin(_ way: LineLog.Way) async {
        log = LineLog(way: way)
        do {
            if way == .call {
                try await startCall()
            } else {
                try await listen(way)
            }
        } catch {
            finish("couldn’t begin", saying: error.localizedDescription)
        }
    }

    private func startCall() async throws {
        #if !targetEnvironment(simulator)
            try await DeviceSound.prepare()
        #endif
        let call = LineCall()
        self.call = call
        call.onEnd = { [weak self] in self?.hangUp() }
        call.onSound = { [weak self] in
            Task {
                do {
                    try await self?.listen(.call)
                } catch {
                    self?.finish("couldn’t listen", saying: error.localizedDescription)
                }
            }
        }
        try await call.start()
        log?.note("The system has the call")
        let before = log
        Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard let self, state == .connecting, sound == nil, log?.began == before?.began else { return }
            finish("the call got no sound", saying: "The sound didn’t start.")
        }
    }

    private func listen(_ way: LineLog.Way) async throws {
        guard state == .connecting, sound == nil else { return }
        let sound = makeSound(way)
        self.sound = sound
        try await sound.start(
            onSound: { [weak self] data in Task { @MainActor in self?.hear(data) } },
            onNews: { [weak self] in self?.log?.note($0) })
        // It may have been hung up while the system asked for the microphone.
        guard state == .connecting else { return sound.stop() }
        cues.place = sound
        connect()
    }

    /// What the microphone hears, about ten times a second.
    private func hear(_ data: Data) {
        guard let sound else { return }
        let isPlaying = sound.remaining > 0
        let isShut = isMuted || (isPlaying && sound.hearsItself)
        if state == .open, !isShut { socket?.send(.data(data)) { _ in } }
        let loudness = isShut ? 0 : LineFormat.peak(data)
        if loudness > Self.speech { heardAt = .now }
        let voice: Voice =
            state != .open
            ? .nobody
            : isPlaying ? .doubbleV : -heardAt.timeIntervalSinceNow < Self.breath ? .person : .nobody
        if voice != self.voice { self.voice = voice }
        let level = voice == .nobody ? 0 : voice == .doubbleV ? sound.level : loudness
        if abs(level - self.level) > 0.04 { self.level = level }
    }

    func setMuted(_ isMuted: Bool) {
        self.isMuted = isMuted
        heardAt = .distantPast
        sound?.setMuted(isMuted)
    }

    func hangUp() {
        guard isLive else { return }
        reportGaps()
        tell(["type": "stop"])
        finish("hung up")
    }

    /// Why the last one ended has been read.
    func forget() { reason = nil }

    /// Goes on about something else.
    func look(at subject: Subject?) {
        guard isLive, let subject else { return }
        self.subject = subject
        tell(["type": "view", "view": view])
    }

    func undo(_ answer: Answer) {
        tell(["type": "undo", "answerId": answer.id])
    }

    /// Tells the voice what the person answered by hand, so that it goes on from there.
    func answered(_ entryID: String, _ label: String, isUndone: Bool) {
        guard isLive else { return }
        tell([
            "type": "answered", "entryId": entryID, "label": String(label.prefix(200)),
            "isUndone": isUndone,
        ])
    }

    func isLowered(_ isLowered: Bool) {
        if isLive { log?.isLowered(isLowered) }
    }

    func note(_ what: String) {
        if isLive { log?.note(what) }
    }

    // MARK: - The connection

    private var view: [String: Any] {
        ["threadId": subject?.threadID as Any? ?? NSNull(), "projectId": NSNull()]
    }

    /// Said first, and again whenever the connection is another.
    var opening: [String: Any] {
        ["type": "start", "showsCards": true, "view": view, "device": device.rawValue]
    }

    private func connect() {
        reading?.cancel()
        reading = Task { [weak self] in
            do {
                guard let request = try await self?.request() else { return }
                let socket = URLSession.shared.webSocketTask(with: request)
                self?.socket = socket
                socket.resume()
                if let opening = self?.opening { self?.tell(opening) }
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
        guard isLive, !isEnding else { return }
        if let refusal = refusal(error) { return finish("refused", saying: refusal) }
        let code = socket?.closeCode ?? .invalid
        let end = error as NSError
        log?.isConnected(false, code == .invalid ? "\(end.domain) \(end.code)" : "closed, \(code.rawValue)")
        asking?.cancel()
        if hasConnected { state = .broken }
        (voice, level, isWorking) = (.nobody, 0, false)
        guard tries < Self.mostTries else {
            return finish("it didn’t come back", saying: "Connection lost.")
        }
        let wait = Duration.milliseconds(500 * (1 << min(tries, 5)))
        tries += 1
        let before = log
        Task { [weak self] in
            if Self.mayCall, self?.hasConnected == false, self?.tries == Self.triesPerWay,
                before?.way == .sound
            {
                return await self?.goOnAsCall()
            }
            // The system may have taken the way to the network.
            await self?.sound?.renew()
            try? await Task.sleep(for: wait)
            if self?.isLive == true, self?.log?.way == before?.way { self?.connect() }
        }
    }

    /// Where an app that streams sound gets no connection, one with a call may.
    private func goOnAsCall() async {
        guard isLive else { return }
        cues.place = nil
        sound?.stop()
        sound = nil
        await begin(.call)
    }

    /// What no further try would change.
    private func refusal(_ error: any Error) -> String? {
        if case ServerLink.Failure.needsApp = error { return "\(Word.openApp)." }
        return switch (socket?.response as? HTTPURLResponse)?.statusCode {
        case 401, 403: "\(Word.openApp)."
        case 404, 501: "Needs bb’s Audio plugin."
        default: nil
        }
    }

    private func tell(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    /// Only the server keeps a log.
    private func reportGaps() {
        guard let sound, let gaps = sound.takeGaps() else { return }
        tell([
            "type": "gaps", "count": gaps.count, "ms": (gaps.seconds * 1000).rounded(),
            "reserveMs": (sound.reserve * 1000).rounded(),
        ])
    }

    private struct Message: Decodable {
        struct About: Decodable {
            let threadId: String
            let entryId: String?
        }
        struct Command: Decodable {
            let kind: String
            let threadId: String?
        }
        let type: String
        var id: String?
        var itemId: String?
        var role: String?
        var text: String?
        var final: Bool?
        var reason: String?
        var message: String?
        var hangsUpInMs: Double?
        var subject: About?
        var label: String?
        var to: String?
        var undoMs: Double?
        var ok: Bool?
        var command: Command?
        var isWorking: Bool?
    }

    func receive(_ text: String) {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(text.utf8)) else {
            return
        }
        switch message.type {
        case "ready":
            (tries, hasConnected, state) = (0, true, .open)
            log?.isConnected(true)
            call?.isConnected()
            keepAsking()
        case "reconnecting":
            (state, isWorking) = (.broken, false)
            log?.note("bb lost the voice service")
        case "item":
            reportGaps()
            sound?.begin(message.itemId ?? "")
        case "flush":
            guard let heard = sound?.hush() else { return }
            tell(["type": "heard", "itemId": heard.item, "heardMs": heard.seconds * 1000])
        case "transcript": say(message)
        case "working":
            isWorking = message.isWorking == true
            if isWorking { endsAt = nil }
        case "quiet": endsAt = message.hangsUpInMs.map { .now.addingTimeInterval($0 / 1000) }
        case "subject":
            subject = message.subject.map { .init(threadID: $0.threadId, entryID: $0.entryId) }
        case "action":
            deed = message.label.map { .init(text: $0, isDone: message.ok != false) }
        case "answer":
            guard let id = message.id, let label = message.label else { return }
            answers.append(.init(id: id, text: message.to.map { "\(label), to \($0)" } ?? label))
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(message.undoMs ?? 0))
                self?.answers.removeAll { $0.id == id }
            }
            onAnswer()
        case "answer_undone":
            answers.removeAll { $0.id == message.id }
            onAnswer()
        case "ui": show(message)
        case "ended": end(message)
        default: break
        }
    }

    /// Whoever speaks also breaks the silence.
    private func say(_ message: Message) {
        guard let text = message.text else { return }
        endsAt = nil
        let isTheirs = message.role == "agent"
        let id = "\(message.role ?? ""):\(message.itemId ?? "")"
        // Theirs comes in pieces, and at last as a whole. Either goes on with what they were
        // saying after a word of the other's.
        if let place = lines.lastIndex(where: { $0.id == id }) {
            lines[place].text = isTheirs && message.final != true ? lines[place].text + text : text
        } else {
            lines = (lines + [Line(id: id, role: isTheirs ? .doubbleV : .person, text: text)])
                .suffix(Self.mostLines)
        }
        if !isTheirs { deed = nil }
    }

    /// A thread is all there's room to show.
    private func show(_ message: Message) {
        guard let id = message.id else { return }
        if message.command?.kind == "thread", let threadID = message.command?.threadId {
            tell(["type": "ui_result", "id": id, "ok": true])
            look(at: .init(threadID: threadID))
        } else {
            tell([
                "type": "ui_result", "id": id, "ok": false,
                "detail": Self.whereabouts,
            ])
        }
    }

    private func end(_ message: Message) {
        // The plugin was updated. The socket closes next, and there's another one then.
        guard message.reason != "reload" else { return }
        let words: String? =
            switch message.reason {
            case "user": nil
            case "idle": "Hung up after silence."
            case "replaced": "The talk moved to another device."
            default: message.message ?? "The voice service failed."
            }
        // Let the goodbye finish.
        isEnding = true
        let rest = message.reason == "user" ? sound?.remaining ?? 0 : 0
        asking?.cancel()
        Task { [weak self, log] in
            try? await Task.sleep(for: .seconds(rest))
            if self?.log?.began == log?.began {
                self?.finish(message.reason ?? "\(Word.app) hung up", saying: words)
            }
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

    private func finish(_ why: String, saying reason: String? = nil) {
        guard isLive else { return }
        state = .over
        self.reason = reason
        (voice, level, endsAt, answers, isWorking) = (.nobody, 0, nil, [], false)
        asking?.cancel()
        reading?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        sound?.stop()
        call?.end()
        (socket, sound, call) = (nil, nil, nil)
        log?.end(why)
        if let log { kept.set(log.nextWay.rawValue, forKey: Self.wayKey) }
    }
}
